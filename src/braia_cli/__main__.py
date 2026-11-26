"""Linha de comando do `braia`."""
from __future__ import annotations

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

from . import motor, servico
from .nucleo import (COMANDO, MARCA, SAIDA_ERRO, SAIDA_INTERROMPIDO, SAIDA_USO, SISTEMA, TITULO, VERSAO, Ambiente,
                     ErroBraia, apagar_arvore, aviso, eco, em_execucao, garantir_token, gravar_atomico, informacoes_de_versao,
                     ler_execucao, ler_token, linha_de_comando, mascarar, preparar_processo, sonda)

USO = f"""{TITULO} {VERSAO} - Super Brain

Modo local (primeiro plano, neste terminal; encerra com Ctrl+C ou ao fechar a janela):
  {COMANDO}                      inicia a Braia              (igual a: {COMANDO} iniciar)
  {COMANDO} iniciar [--porta N] [--enxuto] [--sem-agendador] [--detalhado]
  {COMANDO} parar                encerra a Braia iniciada em outro terminal
  {COMANDO} estado [--json]      mostra se esta em execucao e respondendo
  {COMANDO} registros [N]        ultimas N linhas do servidor (padrao 60), sem credenciais
  {COMANDO} conversar            conversa no terminal (em outra janela, ou sem o servidor)
  {COMANDO} configurar           conecta o provedor de IA (fluxo do proprio motor)
  {COMANDO} conectar-app         grava no aplicativo de mesa a conexao com esta maquina
  {COMANDO} preparar [--enxuto]  instala o motor sem iniciar
  {COMANDO} desinstalar [--apagar-dados] --confirmo

Modo vps (servico do sistema; continua ativo sem terminal e volta apos reiniciar a maquina):
  {COMANDO} servico instalar [--porta N] [--enxuto] [--sem-agendador] [--permitir-usuario NOME]
  {COMANDO} servico estado [--json] | registros [N] | iniciar | parar | reiniciar
  {COMANDO} servico configurar   conecta o provedor de IA na conta do servico
  {COMANDO} servico token        imprime so a credencial de acesso (para canal seguro)
  {COMANDO} servico desinstalar [--apagar-dados] --confirmo

Geral:
  {COMANDO} versao [--json]
"""


def _cabecalho(modo: str) -> None:
    eco(f"{TITULO} {VERSAO}  |  modo {modo}  |  motor {motor.MOTOR['nome']} {motor.MOTOR['versao']}")


# ------------------------------------------------------------------------------ modo local
def cmd_iniciar(a) -> int:
    from .supervisor import Supervisor

    amb = Ambiente("local")
    if a.porta:
        conf = amb.ler_config()
        conf["porta"] = amb.porta(a.porta)
        amb.gravar_config(conf)             # a porta escolhida passa a valer nas proximas partidas
    porta = amb.porta(a.porta)
    _cabecalho("local (primeiro plano)")

    def esperando(_sup) -> None:
        eco(f"  iniciando o servidor em http://127.0.0.1:{porta} ...")

    def pronto(_sup) -> None:
        codigo, ms, _ = sonda(porta, ler_token(amb))
        eco(f"  iniciou com sucesso ..... SIM (respondeu {codigo} em {ms} ms)")
        eco(f"  endereco ................ http://127.0.0.1:{porta} (somente esta maquina)")
        eco("  inicio automatico ....... desativado (modo local): ao religar a maquina, rode de novo:  " + COMANDO)
        eco(f"  conversar no terminal ... {COMANDO} conversar        (em outra janela)")
        eco(f"  aplicativo de mesa ...... {COMANDO} conectar-app     (em outra janela)")
        eco("  encerrar ................ Ctrl+C aqui, ou feche esta janela")

        def conferir_provedor() -> None:
            if motor.provedor_configurado(amb) is False:
                eco(f"  etapa pendente .......... conectar um provedor de IA:  {COMANDO} configurar   (em outra janela)")

        threading.Thread(target=conferir_provedor, daemon=True).start()

    codigo = Supervisor(amb, porta, agendador=not a.sem_agendador, enxuto=a.enxuto, detalhado=a.detalhado,
                        ao_pronto=pronto, ao_iniciar_espera=esperando).executar()
    if codigo in (0, SAIDA_INTERROMPIDO):
        eco("  Braia encerrada (sessao do modo local finalizada).")
    return codigo


def cmd_parar(_a) -> int:
    amb = Ambiente("local")
    if not em_execucao(amb):
        eco("nao ha Braia em execucao no modo local")
        return 0
    amb.estado.mkdir(parents=True, exist_ok=True)
    pid = 0
    avisados: set[int] = set()
    fim = time.monotonic() + 90
    while time.monotonic() < fim:
        if not em_execucao(amb):
            try:                    # o pedido pode ter sido refeito depois de a Braia ja ter limpado o dela
                amb.parar_arq.unlink()
            except OSError:
                pass
            eco("Braia encerrada")
            return 0
        # O pedido e refeito a cada volta. Uma Braia que ainda esta iniciando apaga, ao partir, o pedido
        # que achar (pode ser sobra de uma sessao anterior) e so depois grava o proprio PID: um pedido
        # unico feito nessa janela se perdia e este comando esperava 90 s a toa.
        try:
            if not amb.parar_arq.exists():
                amb.parar_arq.write_text("parar\n", encoding="utf-8")
        except OSError:
            pass
        pid = int(ler_execucao(amb).get("pid") or 0) or pid
        if pid and pid not in avisados and SISTEMA != "windows":
            avisados.add(pid)
            # So um processo da Braia recebe o sinal: depois de uma queda, o PID guardado pode ja ser de outro programa.
            if "braia" in linha_de_comando(pid).casefold():
                try:
                    os.kill(pid, signal.SIGTERM)
                except OSError:
                    pass
        time.sleep(0.5)
    raise ErroBraia(f"a Braia (PID {pid or '?'}) nao encerrou em 90 s")


def cmd_estado(a) -> int:
    amb = Ambiente("local")
    rodando = em_execucao(amb)
    ex = ler_execucao(amb) if rodando else {}
    porta = int(ex.get("porta") or amb.porta())
    codigo, ms, _ = sonda(porta, ler_token(amb)) if rodando else (0, 0, b"")
    dados = {"modo": "local", "versao": VERSAO, "emExecucao": rodando, "pid": ex.get("pid"), "porta": porta,
             "http": codigo, "respostaMs": ms, "inicio": ex.get("inicio", ""), "motorInstalado": motor.instalado(amb),
             "inicioAutomatico": False}
    if a.json:
        eco(json.dumps(dados))
        return 0 if codigo == 200 else SAIDA_ERRO
    _cabecalho("local")
    if rodando:
        eco(f"  em execucao ............. sim (PID {ex.get('pid', '?')}, desde {ex.get('inicio', '?')})")
        eco(f"  endereco ................ http://127.0.0.1:{porta} (somente esta maquina)")
        eco(f"  resposta ................ {'200 em ' + str(ms) + ' ms' if codigo == 200 else 'SEM RESPOSTA (codigo ' + str(codigo) + ')'}")
    else:
        eco(f"  em execucao ............. nao (para iniciar: {COMANDO})")
    eco(f"  motor ................... {'instalado' if dados['motorInstalado'] else 'ainda nao instalado (a primeira partida instala)'}")
    eco("  inicio automatico ....... desativado (modo local)")
    eco(f"  dados ................... {amb.base}")
    return 0 if (codigo == 200 or not rodando) else SAIDA_ERRO


def cmd_registros(a) -> int:
    amb = Ambiente("local")
    servico._mostrar_arquivo(amb.registros / "servidor.log", a.n, "servidor e agendador")
    return 0


def cmd_preparar(a) -> int:
    amb = Ambiente("local")
    _cabecalho("local")
    if motor.instalado(amb):
        eco("  motor ja instalado na versao fixada")
    else:
        motor.requisitos(amb)
        motor.instalar(amb, a.enxuto)
    if garantir_token(amb):
        eco("  credencial de acesso gerada nesta maquina (arquivo so do dono; nao exibida)")
    motor.provisionar_padrao(amb)
    eco(f"  pronto. Para iniciar: {COMANDO}")
    return 0


def _repassar(args_do_motor: list[str]) -> int:
    amb = Ambiente("local")
    if not motor.instalado(amb):
        raise ErroBraia(f"o motor ainda nao esta instalado; rode primeiro: {COMANDO}   (ou: {COMANDO} preparar)")
    return int(motor.cli(amb, args_do_motor).returncode)


def cmd_conversar(a) -> int:
    return _repassar(["chat", *a.resto])


def cmd_configurar(a) -> int:
    return _repassar(a.resto or ["model"])


def cmd_motor(a) -> int:
    return _repassar([x for x in a.resto if x != "--"] or ["--help"])


def cmd_conectar_app(_a) -> int:
    """Grava no aplicativo de mesa da Braia a conexao com o servidor desta maquina (modo local)."""
    amb = Ambiente("local")
    token = ler_token(amb)
    if not token:
        raise ErroBraia(f"a Braia ainda nao foi iniciada nesta maquina; rode primeiro: {COMANDO}")
    porta = int(ler_execucao(amb).get("porta") or amb.porta())
    url = f"http://127.0.0.1:{porta}"
    nome = os.environ.get("BRAIA_APP_DADOS_NOME", "BraiaTestes-braia-testes")
    if os.environ.get("BRAIA_APP_DADOS"):
        pasta = Path(os.environ["BRAIA_APP_DADOS"])
    elif SISTEMA == "windows":
        pasta = Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming") / nome
    elif SISTEMA == "macos":
        pasta = Path.home() / "Library" / "Application Support" / nome
    else:
        pasta = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / nome
    arq = pasta / "connection.json"
    carimbo = time.strftime("%Y%m%d-%H%M%S")
    pasta.mkdir(parents=True, exist_ok=True)
    for f in (arq, pasta / "connections.json"):
        if not f.is_file():
            continue
        atual = f.read_text(encoding="utf-8", errors="replace")
        if f == arq and f'"{url}"' in atual and f'"{token}"' in atual:
            eco(f"aplicativo ja configurado para {url}")
            return 0
        if f'"{url}"' in atual and '"Braia Local"' in atual:
            continue        # conexao antiga da propria Braia local: nao serve mais e nao e guardada
        shutil.copy2(f, f.with_name(f"{f.name}.antes-do-braia-local-{carimbo}"))
    (pasta / "connections.json").unlink(missing_ok=True)
    dados = {"mode": "remote", "remote": {"url": url, "label": "Braia Local", "authMode": "token",
                                          "token": {"encoding": "plain", "value": token}}, "profiles": {}}
    gravar_atomico(arq, json.dumps(dados, indent=2) + "\n", 0o600)
    eco(f"aplicativo configurado para o servidor desta maquina ({url}); conexoes anteriores guardadas ao lado")
    eco("feche e abra o aplicativo de mesa para ele usar a nova conexao")
    return 0


def cmd_desinstalar(a) -> int:
    amb = Ambiente("local")
    if not a.confirmo:
        raise ErroBraia("desinstalar remove o programa da Braia deste usuario"
                        + (" E TODOS OS DADOS" if a.apagar_dados else " (os dados ficam)") + "; repita com --confirmo", SAIDA_USO)
    if em_execucao(amb):
        cmd_parar(a)
    motor.remover_atalhos(amb)
    if SISTEMA == "windows":
        motor.conter_path_usuario(amb)      # o que o motor tenha deixado no PATH (versoes ate a 0.3.0 deixavam)
        _tirar_do_path_do_usuario(amb.bin_dir)
    else:
        servico._remover_comandos(amb, [Path.home() / ".local" / "bin"])
    alvos = [amb.rt, amb.hh / "tools", amb.hh / "cache", amb.hh / "installs", amb.casa_inst, amb.prog / "versoes"]
    if a.apagar_dados:
        alvos = [amb.base, amb.conf]
    if SISTEMA == "windows":
        # Este executavel esta em uso: a pasta bin e esvaziada para uma pasta de descarte ao lado.
        servico.remover_pasta_em_uso(amb.bin_dir, amb.base.parent)
    else:
        shutil.rmtree(amb.bin_dir, ignore_errors=True)
    sobrou = [alvo for alvo in alvos if not apagar_arvore(alvo)]
    if sobrou:
        # Nunca dizer "removido" sobre o que continua no disco (arquivo aberto por outro programa, por exemplo).
        eco("programa removido; ATENCAO: nao foi possivel apagar tudo. Feche o que estiver usando estas pastas e apague-as:")
        for alvo in sobrou:
            eco(f"  {alvo}")
        return SAIDA_ERRO
    eco("programa removido" + ("; dados removidos" if a.apagar_dados else f"; dados preservados em {amb.base} (reinstalar aproveita)"))
    return 0


def _tirar_do_path_do_usuario(pasta: Path) -> None:
    try:
        import winreg

        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment", 0, winreg.KEY_SET_VALUE | winreg.KEY_QUERY_VALUE) as k:
            valor, tipo = winreg.QueryValueEx(k, "Path")
            alvo = str(pasta).rstrip("\\").lower()
            partes = str(valor).split(";")
            novas = [p for p in partes if p.strip().rstrip("\\").lower() != alvo]
            if len(novas) != len(partes):       # so regrava se a nossa pasta estava la; o resto fica identico
                winreg.SetValueEx(k, "Path", 0, tipo, ";".join(novas))
    except OSError:
        pass


# ------------------------------------------------------------------------------ modo vps
def cmd_servico(a) -> int:
    amb = Ambiente("vps")
    impl = servico.implementacao()
    acao = a.acao
    if acao == "executar":
        return servico.executar(amb)
    if acao == "instalar":
        _cabecalho("vps (servico do sistema)")
        return impl.instalar(amb, {"porta": a.porta, "enxuto": a.enxuto, "sem_agendador": a.sem_agendador,
                                   "permitidos": a.permitir_usuario or [], "usuario": a.usuario})
    if acao == "estado":
        return impl.estado(amb, a.json)
    if acao == "registros":
        return impl.registros(amb, a.n)
    if acao in ("iniciar", "parar", "reiniciar"):
        return impl.controlar(amb, acao)
    if acao == "token":
        servico._exigir_admin("token")
        token = ler_token(amb)
        if not token:
            raise ErroBraia("credencial ausente: o servico ainda nao foi instalado nesta maquina")
        eco(token)
        return 0
    if acao == "configurar":
        servico._exigir_admin("configurar")
        return int(subprocess.run(impl.cli_do_motor(amb, a.resto or ["model"])).returncode)
    if acao == "desinstalar":
        if not a.confirmo:
            raise ErroBraia("desinstalar remove o servico e o programa" + (" E TODOS OS DADOS" if a.apagar_dados else " (os dados ficam)")
                            + "; repita com --confirmo", SAIDA_USO)
        return impl.desinstalar(amb, a.apagar_dados)
    raise ErroBraia(f"acao desconhecida: servico {acao}", SAIDA_USO)


def cmd_versao(a) -> int:
    info = informacoes_de_versao()
    if a.json:
        eco(json.dumps(info))
    else:
        eco(f"{TITULO} {VERSAO} ({info['sistema']}-{info['arquitetura']}; motor {info['motor']} {info['motorVersao']}, "
            f"commit {info['motorCommit'][:12]})")
    return 0


# ------------------------------------------------------------------------------ analise dos argumentos
def _analisador() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog=COMANDO, add_help=False, usage=argparse.SUPPRESS)
    p.add_argument("-h", "--help", "--ajuda", action="store_true", dest="ajuda")
    p.add_argument("--versao", "--version", action="store_true", dest="so_versao")
    sub = p.add_subparsers(dest="comando")

    def novo(nome: str, func, apelidos=()):
        s = sub.add_parser(nome, aliases=list(apelidos), add_help=False, usage=argparse.SUPPRESS)
        s.set_defaults(func=func)
        return s

    s = novo("iniciar", cmd_iniciar)
    s.add_argument("--porta", type=int)
    s.add_argument("--enxuto", action="store_true")
    s.add_argument("--sem-agendador", action="store_true")
    s.add_argument("--detalhado", action="store_true")
    novo("parar", cmd_parar)
    novo("estado", cmd_estado).add_argument("--json", action="store_true")
    novo("registros", cmd_registros).add_argument("n", nargs="?", type=int, default=60)
    novo("preparar", cmd_preparar).add_argument("--enxuto", action="store_true")
    novo("conversar", cmd_conversar).add_argument("resto", nargs=argparse.REMAINDER)
    novo("configurar", cmd_configurar).add_argument("resto", nargs=argparse.REMAINDER)
    novo("motor", cmd_motor).add_argument("resto", nargs=argparse.REMAINDER)
    novo("conectar-app", cmd_conectar_app)
    s = novo("desinstalar", cmd_desinstalar)
    s.add_argument("--apagar-dados", action="store_true")
    s.add_argument("--confirmo", action="store_true")
    novo("versao", cmd_versao).add_argument("--json", action="store_true")

    s = novo("servico", cmd_servico, apelidos=("serviço",))
    s.add_argument("acao", choices=["instalar", "desinstalar", "estado", "registros", "iniciar", "parar", "reiniciar",
                                    "token", "configurar", "executar"])
    s.add_argument("--porta", type=int)
    s.add_argument("--enxuto", action="store_true")
    s.add_argument("--sem-agendador", action="store_true")
    s.add_argument("--permitir-usuario", action="append")
    s.add_argument("--usuario")
    s.add_argument("--apagar-dados", action="store_true")
    s.add_argument("--confirmo", action="store_true")
    s.add_argument("--json", action="store_true")
    # Nunca argparse.REMAINDER aqui: ele engole as opcoes que vem depois da acao (--porta, --enxuto...).
    s.add_argument("resto", nargs="*")
    return p


def main(argv: list[str] | None = None) -> int:
    preparar_processo()
    argv = list(sys.argv[1:] if argv is None else argv)
    if not argv:
        argv = ["iniciar"]
    elif argv[0].startswith("--") and argv[0] not in ("--help", "--ajuda", "-h", "--versao", "--version"):
        argv = ["iniciar", *argv]           # `braia --porta N` e o mesmo que `braia iniciar --porta N`
    analisador = _analisador()
    try:
        a = analisador.parse_args(argv)
    except SystemExit:
        print(USO, file=sys.stderr)
        return SAIDA_USO
    if a.ajuda:
        eco(USO)
        return 0
    if a.so_versao:
        a.json = False
        return cmd_versao(a)
    if getattr(a, "comando", None) in ("servico", "serviço") and a.acao == "registros":
        a.n = int(a.resto[0]) if a.resto and a.resto[0].isdigit() else 60
    try:
        return int(a.func(a) or 0)
    except ErroBraia as e:
        print(f"ERRO: {mascarar(str(e))}", file=sys.stderr, flush=True)
        return e.codigo
    except KeyboardInterrupt:
        return SAIDA_INTERROMPIDO


if __name__ == "__main__":
    sys.exit(main())
