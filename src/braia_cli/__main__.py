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

from . import baixar, cliente, motor, servico, supervisor, vps
from .nucleo import (COMANDO, MARCA, SAIDA_ERRO, SAIDA_INTERROMPIDO, SAIDA_USO, SISTEMA, TITULO, VERSAO, Ambiente,
                     ErroBraia, apagar_arvore, aviso, eco, em_execucao, garantir_token, gravar_atomico, informacoes_de_versao,
                     ler_execucao, ler_token, linha_de_comando, mascarar, preparar_processo, sonda)
from .nucleo import ARQ, ROTA_COM_CREDENCIAL, SAIDA_REQUISITO

USO = f"""{TITULO} {VERSAO} - Super Brain

Uso do dia a dia (vale para o modo em que este computador foi instalado, LOCAL ou VPS):
  {COMANDO} abrir                abre a Braia: garante o motor (LOCAL) ou o tunel (VPS) e abre a interface
  {COMANDO} parar                LOCAL: encerra o motor e tudo o que ele iniciou | VPS: fecha so o tunel
  {COMANDO} estado [--json]      modo, o que roda onde, conexao e resposta do servidor
  {COMANDO} registros [N]        ultimas N linhas do servidor (padrao 60), sem credenciais
  {COMANDO} configurar           conecta o provedor de IA (fluxo do proprio motor; no modo VPS, no servidor)
  {COMANDO} conversar            conversa no terminal
  {COMANDO} recuperacao          o que ficou interrompido na ultima queda e o que o motor fez com isso
  {COMANDO} modo                 mostra o modo gravado (local ou vps)

Modo LOCAL (motor, agendador, dados e interface neste computador; desligado ou suspenso, nada roda):
  {COMANDO} iniciar [--segundo-plano] [--porta N] [--enxuto] [--sem-agendador] [--detalhado]
                               sem --segundo-plano: primeiro plano neste terminal (Ctrl+C encerra)
  {COMANDO} preparar [--enxuto]  instala o motor sem iniciar
  {COMANDO} conectar-app         grava no aplicativo de mesa a conexao desta instalacao

Modo VPS (motor, agendador e dados no SEU servidor; este computador so abre a interface por tunel SSH):
  {COMANDO} vps conectar --destino usuario@endereco[:porta] [--porta-remota N] [--sim] [--so-conectar]
                               mostra o destino, instala/atualiza o servico la e guarda a conexao aqui
  {COMANDO} vps estado [--json] | registros [N] | reiniciar | configurar | desconectar
  {COMANDO} vps remover-servidor --confirmo [--apagar-dados]

No servidor (maquina que roda a Braia como servico; continua sem terminal e volta apos reiniciar):
  {COMANDO} servico instalar [--porta N] [--enxuto] [--sem-agendador] [--permitir-usuario NOME]
  {COMANDO} servico estado [--json] | registros [N] | iniciar | parar | reiniciar
  {COMANDO} servico configurar   conecta o provedor de IA na conta do servico
  {COMANDO} servico token        imprime so a credencial de acesso (para canal seguro)
  {COMANDO} servico desinstalar [--apagar-dados] --confirmo

Instalacao e remocao neste computador:
  {COMANDO} atalho criar | remover            atalho "Braia" (area de trabalho e menu)
  {COMANDO} app instalar | remover | estado   aplicativo de mesa (interface com a identidade Braia)
  {COMANDO} desinstalar [--apagar-dados] --confirmo
  {COMANDO} versao [--json]
"""


def _cabecalho(modo: str) -> None:
    eco(f"{TITULO} {VERSAO}  |  modo {modo}  |  motor {motor.MOTOR['nome']} {motor.MOTOR['versao']}")


# ------------------------------------------------------------------------------ modo local
def cmd_iniciar(a) -> int:
    from .supervisor import Supervisor

    amb = Ambiente("local")
    if cliente.modo_atual(amb) == "vps":
        destino = (cliente.ler_cliente(amb).get("vps") or {}).get("destino", "?")
        raise ErroBraia(f"este computador esta no modo VPS: o motor roda no servidor ({destino}), nao aqui. Para abrir a interface:  "
                        f"{COMANDO} abrir\n  Para passar a rodar tudo neste computador, repita a instalacao com --modo local.", SAIDA_USO)
    if a.porta:
        conf = amb.ler_config()
        conf["porta"] = amb.porta(a.porta)
        amb.gravar_config(conf)             # a porta escolhida passa a valer nas proximas partidas
    porta = amb.porta(a.porta)
    if getattr(a, "segundo_plano", False):
        _cabecalho("local (segundo plano)")
        porta = cliente.iniciar_em_segundo_plano(amb, a.porta, a.enxuto, a.sem_agendador)
        eco(f"  iniciou com sucesso ..... SIM (http://127.0.0.1:{porta}, somente este computador)")
        eco(f"  continua em execucao .... sim, sem este terminal. Para encerrar:  {COMANDO} parar")
        return 0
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


def cmd_parar(a) -> int:
    amb = Ambiente("local")
    fechou_tunel = False
    if vps.tunel_vivo(amb):
        destino = (cliente.ler_cliente(amb).get("vps") or {}).get("destino", "?")
        vps.parar_tunel(amb)
        fechou_tunel = True
        eco(f"tunel fechado. A Braia CONTINUA em execucao no servidor ({destino}); as tarefas de la nao param.")
        if getattr(a, "aviso", False):
            cliente.notificar("Tunel fechado. A Braia continua em execucao no servidor.")
    codigo = _parar_local(amb, calado=fechou_tunel)
    if getattr(a, "aviso", False) and not fechou_tunel:
        cliente.notificar("Braia encerrada neste computador." if codigo == 0 else "A Braia nao encerrou.")
    return codigo


def _parar_local(amb: Ambiente, calado: bool = False) -> int:
    if not em_execucao(amb):
        # Sessao que caiu de repente: o que tiver sobrado do motor desta instalacao e encerrado aqui.
        sobras = supervisor.encerrar_sobras(amb)
        if sobras:
            eco(f"a sessao anterior nao tinha encerrado normalmente: {sobras} processo(s) do motor que sobraram foram encerrados")
        elif not calado:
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


def _estado_vps(amb: Ambiente, a) -> int:
    v = vps.config(amb)
    vivo = vps.tunel_vivo(amb)
    t = vps.ler_tunel(amb) if vivo else {}
    porta = int(t.get("porta") or v.get("porta_tunel") or 0)
    token = vps.ler_token_vps(amb)
    codigo, ms, corpo = sonda(porta, token, limite=6) if vivo and porta else (0, 0, b"")
    aceita = sonda(porta, token, limite=6, caminho=ROTA_COM_CREDENCIAL)[0] if codigo == 200 else 0
    try:
        st = json.loads(corpo.decode("utf-8", "replace")) if corpo else {}
    except ValueError:
        st = {}
    if not isinstance(st, dict):
        st = {}
    dados = {"modo": "vps", "papel": "ponto de acesso", "versao": VERSAO, "destino": v.get("destino"), "host": v.get("host"),
             "usuario": v.get("usuario"), "portaRemota": v.get("porta_remota"),
             "tunel": t.get("estado", "fechado") if vivo else "fechado", "tunelPid": t.get("pid"), "porta": porta, "http": codigo,
             "respostaMs": ms, "credencialAceita": aceita == 200, "emExecucao": vivo,
             "servidorAgendador": st.get("gateway_running"), "servidorSessoesAtivas": st.get("active_sessions"),
             "interface": str(cliente.app_executavel(amb) or ""), "inicioAutomatico": False,
             "motorLocalEmExecucao": em_execucao(amb)}
    if a.json:
        eco(json.dumps(dados))
        return 0 if (codigo == 200 or not vivo) else SAIDA_ERRO
    _cabecalho("VPS (este computador e o ponto de acesso)")
    eco(f"  servidor (VPS) .......... {v.get('destino')}  (host {v.get('host') or '?'}, usuario {v.get('usuario') or '?'})")
    eco("  onde roda ............... motor, agendador, filas e dados: NO SERVIDOR | neste computador: so a interface e o tunel")
    if vivo:
        eco(f"  tunel SSH ............... {t.get('estado', '?')} (PID {t.get('pid', '?')}; 127.0.0.1:{porta} -> servidor 127.0.0.1:{v.get('porta_remota')})")
        if t.get("ultima_falha") and t.get("estado") != "conectado":
            eco(f"  ultima falha do tunel ... {t['ultima_falha']}")
        eco(f"  resposta do servidor .... {'200 em ' + str(ms) + ' ms' if codigo == 200 else 'SEM RESPOSTA (codigo ' + str(codigo) + ')'}"
            + (f"; credencial {'aceita' if aceita == 200 else 'RECUSADA (' + str(aceita) + ')'}" if codigo == 200 else ""))
        if st:
            eco(f"  no servidor ............. agendador {'em execucao' if st.get('gateway_running') else 'PARADO'}; "
                f"sessoes ativas: {st.get('active_sessions', '?')}")
    else:
        eco(f"  tunel SSH ............... fechado (para abrir: {COMANDO} abrir). O servidor continua em execucao sem ele.")
        eco(f"  estado do servidor ...... {COMANDO} vps estado      (consulta direta por SSH)")
    eco(f"  interface ............... {cliente.app_executavel(amb) or 'aplicativo de mesa nao instalado'}")
    if em_execucao(amb):
        eco(f"  ATENCAO ................. ha tambem um motor LOCAL em execucao neste computador (sobra do modo anterior); "
            f"para encerra-lo:  {COMANDO} parar")
    if getattr(a, "aviso", False):
        cliente.notificar(f"Modo VPS ({v.get('destino')}): tunel {t.get('estado', 'fechado') if vivo else 'fechado'}; "
                          f"servidor {'respondendo' if codigo == 200 else 'sem resposta por aqui'}.")
    return 0 if (codigo == 200 or not vivo) else SAIDA_ERRO


def cmd_estado(a) -> int:
    amb = Ambiente("local")
    if cliente.modo_atual(amb) == "vps":
        return _estado_vps(amb, a)
    rodando = em_execucao(amb)
    ex = ler_execucao(amb) if rodando else {}
    porta = int(ex.get("porta") or amb.porta())
    codigo, ms, _ = sonda(porta, ler_token(amb)) if rodando else (0, 0, b"")
    dados = {"modo": "local", "versao": VERSAO, "emExecucao": rodando, "pid": ex.get("pid"), "porta": porta,
             "http": codigo, "respostaMs": ms, "inicio": ex.get("inicio", ""), "motorInstalado": motor.instalado(amb),
             "inicioAutomatico": False, "ultimaQueda": _ultima_queda(amb), "interface": str(cliente.app_executavel(amb) or ""),
             "motorLocalEmExecucao": rodando}
    if a.json:
        eco(json.dumps(dados))
        return 0 if codigo == 200 else SAIDA_ERRO
    _cabecalho("local")
    if rodando:
        eco(f"  em execucao ............. sim (PID {ex.get('pid', '?')}, desde {ex.get('inicio', '?')})")
        eco(f"  endereco ................ http://127.0.0.1:{porta} (somente esta maquina)")
        eco(f"  resposta ................ {'200 em ' + str(ms) + ' ms' if codigo == 200 else 'SEM RESPOSTA (codigo ' + str(codigo) + ')'}")
    else:
        eco(f"  em execucao ............. nao (para abrir: {COMANDO} abrir)")
    eco(f"  motor ................... {'instalado' if dados['motorInstalado'] else 'ainda nao instalado (a primeira partida instala)'}")
    eco("  inicio automatico ....... desativado (modo local)")
    eco("  onde roda ............... tudo neste computador; com ele desligado ou suspenso, nada desta instalacao roda")
    queda = dados["ultimaQueda"]
    if queda:
        eco(f"  ultima queda ............ a sessao iniciada em {queda.get('sessaoIniciadaEm') or '?'} nao encerrou normalmente "
            f"(vista em {queda.get('detectadaEm', '?')}); detalhes:  {COMANDO} recuperacao")
    eco(f"  interface ............... {cliente.app_executavel(amb) or 'aplicativo de mesa nao instalado'}")
    eco(f"  dados ................... {amb.base}")
    if getattr(a, "aviso", False):
        cliente.notificar("Modo LOCAL: " + ("em execucao e respondendo." if codigo == 200 else "em execucao, SEM resposta." if rodando else "parada."))
    return 0 if (codigo == 200 or not rodando) else SAIDA_ERRO


def _ultima_queda(amb: Ambiente) -> dict:
    try:
        dados = json.loads((amb.estado / "ultima-queda.json").read_text(encoding="utf-8"))
        return dados if isinstance(dados, dict) else {}
    except (OSError, ValueError):
        return {}


def cmd_recuperacao(_a) -> int:
    """O que se sabe da ultima queda e o que o motor faz com o que estava em andamento."""
    amb = Ambiente("local")
    if cliente.modo_atual(amb) == "vps" and not motor.instalado(amb):
        eco("Modo VPS: o que roda fica no servidor. Execucoes recentes de agendamentos, consultadas la:")
        return vps.comando_remoto(amb, ["configurar", "cron", "runs", "--limit", "15"])
    _cabecalho("local")
    queda = _ultima_queda(amb)
    if queda:
        eco(f"  ultima queda ............ a sessao iniciada em {queda.get('sessaoIniciadaEm') or '?'} (versao {queda.get('versao', '?')}) "
            f"nao encerrou normalmente; vista na partida de {queda.get('detectadaEm', '?')}")
    else:
        eco("  ultima queda ............ nenhuma registrada (as sessoes anteriores encerraram normalmente)")
    eco("  politica do motor depois de uma queda ou de um desligamento (a Braia nao muda essa politica):")
    eco("    - sessoes e historico ficam gravados; a conversa interrompida pode ser retomada por voce, na interface")
    eco("    - execucao de agendamento interrompida fica marcada como 'unknown' e NAO e repetida sozinha")
    eco("      (o motor nao sabe se os efeitos ja aconteceram); o proximo horario vale normalmente")
    eco("    - agendamento recorrente perdido com o computador desligado: UMA execucao ao voltar; de execucao")
    eco("      unica: so se o atraso for de ate 2 minutos, senao e arquivado sem rodar, com diagnostico")
    eco("    - tarefa do quadro (kanban) interrompida volta para a fila e e tentada de novo, com limite de falhas")
    if not motor.instalado(amb) or motor.motor_alternativo():
        return 0
    for titulo, args in (("execucoes recentes de agendamentos", ["cron", "runs", "--limit", "15"]),
                         ("incidentes de agendamento", ["cron", "incidents", "list"])):
        eco(f"--- {titulo}")
        try:
            r = motor.cli(amb, args, capturar=True, limite=120)
            eco(mascarar(((r.stdout or "") + (r.stderr or "")).strip()) or "(nada)")
        except (subprocess.SubprocessError, OSError, ErroBraia) as e:
            eco(f"(nao foi possivel consultar: {e})")
    return 0


def cmd_registros(a) -> int:
    amb = Ambiente("local")
    if cliente.modo_atual(amb) == "vps":
        servico._mostrar_arquivo(amb.registros / "tunel.log", a.n, "tunel SSH (este computador)")
        if not (amb.registros / "servidor.log").exists():
            eco(f"(os registros do servidor ficam la:  {COMANDO} vps registros)")
            return 0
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
    if cliente.modo_atual(amb) == "vps":
        return vps.comando_remoto(amb, ["configurar", *args_do_motor])      # o motor esta no servidor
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
    """Grava no aplicativo de mesa da Braia a conexao desta instalacao (motor local, ou tunel ate a VPS)."""
    amb = Ambiente("local")
    if cliente.modo_atual(amb) == "vps":
        v = vps.config(amb)
        token, porta = vps.ler_token_vps(amb), int(vps.ler_tunel(amb).get("porta") or v.get("porta_tunel") or 0)
        rotulo = cliente.rotulo_vps(v)
    else:
        token, porta, rotulo = ler_token(amb), int(ler_execucao(amb).get("porta") or amb.porta()), cliente.ROTULO_LOCAL
    if not token or not porta:
        raise ErroBraia(f"a Braia ainda nao foi iniciada nesta maquina; rode primeiro: {COMANDO} abrir")
    url = f"http://127.0.0.1:{porta}"
    if cliente.gravar_conexao_do_app(url, token, rotulo):
        eco(f"aplicativo configurado para {rotulo} ({url}); conexoes anteriores guardadas ao lado")
        eco("feche e abra o aplicativo de mesa para ele usar a nova conexao")
    else:
        eco(f"aplicativo ja configurado para {url}")
    return 0


def cmd_desinstalar(a) -> int:
    amb = Ambiente("local")
    if not a.confirmo:
        raise ErroBraia("desinstalar remove o programa da Braia deste usuario"
                        + (" E TODOS OS DADOS" if a.apagar_dados else " (os dados ficam)") + "; repita com --confirmo", SAIDA_USO)
    if em_execucao(amb) or vps.tunel_vivo(amb):
        cmd_parar(a)
    for item in cliente.atalho_remover(amb):
        eco(f"atalho removido: {item}")
    if cliente.app_executavel(amb) is not None and not os.environ.get("BRAIA_APP_EXE"):
        cliente.app_remover(amb)
        eco("aplicativo de mesa removido")
    era_vps = cliente.modo_atual(amb) == "vps"
    destino = (cliente.ler_cliente(amb).get("vps") or {}).get("destino", "")
    motor.remover_atalhos(amb)
    if SISTEMA == "windows":
        motor.conter_path_usuario(amb)      # o que o motor tenha deixado no PATH (versoes ate a 0.3.0 deixavam)
        _tirar_do_path_do_usuario(amb.bin_dir)
    else:
        servico._remover_comandos(amb, [Path.home() / ".local" / "bin"])
    alvos = [amb.rt, amb.hh / "tools", amb.hh / "cache", amb.hh / "installs", amb.casa_inst, amb.prog / "versoes",
             amb.base / "app", amb.base / "recursos"]
    if a.apagar_dados:
        alvos = [amb.base, amb.conf]
        if not os.environ.get("BRAIA_BASE") or os.environ.get("BRAIA_APP_DADOS"):
            alvos.append(cliente.pasta_de_dados_do_app())       # conexao e preferencias do aplicativo de mesa da Braia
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
    if era_vps and destino:
        eco(f"ATENCAO: nada foi alterado no servidor ({destino}); a Braia continua em execucao la. Para remover, no servidor:")
        eco(f"  sudo {COMANDO} servico desinstalar --confirmo        (com --apagar-dados, remove tambem os dados)")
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


# ------------------------------------------------------------------------------ computador do cliente
def cmd_modo(a) -> int:
    amb = Ambiente("local")
    dados = cliente.ler_cliente(amb)
    modo = cliente.modo_atual(amb)
    if a.json:
        eco(json.dumps({"modo": modo, "gravado": bool(dados.get("modo")), "destino": (dados.get("vps") or {}).get("destino", "")}))
    else:
        eco(modo)
    return 0


def cmd_abrir(a) -> int:
    amb = Ambiente("local")
    if a.aviso and not (em_execucao(amb) or vps.tunel_vivo(amb)):
        cliente.notificar("Abrindo a Braia...")     # atalho sem janela de terminal: mostra que o clique valeu
    try:
        codigo = cliente.abrir(amb, so_motor=a.so_motor)
    except ErroBraia as e:
        if a.aviso:
            cliente.notificar(f"A Braia nao abriu: {mascarar(str(e)).splitlines()[0][:180]}")
        raise
    if a.aviso and codigo != 0:
        cliente.notificar("A Braia nao abriu a interface. Rode `braia estado` num terminal para ver o motivo.")
    return codigo


def cmd_atalho(a) -> int:
    amb = Ambiente("local")
    if a.acao == "criar":
        criados = cliente.atalho_criar(amb)
        for item in criados:
            eco(f"atalho criado: {item}")
        if not criados:
            eco("nenhum atalho criado (instalacao portatil ou sem area de trabalho nesta sessao)")
        return 0
    for item in cliente.atalho_remover(amb):
        eco(f"atalho removido: {item}")
    return 0


def cmd_app(a) -> int:
    amb = Ambiente("local")
    entrada = cliente.app_entrada()
    if a.acao == "estado":
        alvo = cliente.app_executavel(amb)
        eco(f"aplicativo de mesa (interface com a identidade Braia), versao {cliente.APLICATIVO.get('versao', '?')}")
        eco(f"  para {SISTEMA}-{ARQ} ....... {'disponivel: ' + entrada['arquivo'] if entrada else 'NAO disponivel nesta versao'}")
        eco(f"  instalado ............... {alvo or 'nao'}")
        eco(f"  em execucao ............. {'sim' if cliente.app_em_execucao(amb) else 'nao'}")
        eco(f"  dados do aplicativo ..... {cliente.pasta_de_dados_do_app()}")
        return 0 if alvo else SAIDA_ERRO
    if a.acao == "fechar":
        fechou = cliente.app_fechar(amb)
        eco("aplicativo de mesa fechado (o motor e as tarefas nao sao afetados)" if fechou else "o aplicativo de mesa nao estava aberto")
        return 0
    if a.acao == "remover":
        cliente.app_remover(amb)
        eco("aplicativo de mesa removido (os dados do aplicativo ficam)")
        return 0
    if not entrada:
        raise ErroBraia(f"nao ha aplicativo de mesa da Braia para {SISTEMA}-{ARQ} nesta versao.", SAIDA_REQUISITO)
    alvo = cliente.app_instalar(amb, forcar=a.forcar)
    eco(f"  aplicativo de mesa ...... instalado: {alvo}")
    if cliente.ler_cliente(amb).get("modo"):
        try:
            cliente.atalho_criar(amb)       # o instalador do aplicativo (Windows) recria os atalhos dele; o da Braia volta a valer
        except (ErroBraia, OSError, subprocess.SubprocessError):
            pass
    return 0


def cmd_sentinela(a) -> int:
    """Uso interno (macOS): ver supervisor.lancar_sentinela."""
    return supervisor.sentinela(Ambiente(a.modo), a.supervisor)


def cmd_vps(a) -> int:
    amb = Ambiente("local")
    acao = a.acao
    if acao == "tunel":
        return vps.executar_tunel(amb)
    if acao == "conectar":
        destino = a.destino or os.environ.get("BRAIA_VPS") or ""
        if not destino:
            destino = (cliente.ler_cliente(amb).get("vps") or {}).get("destino", "")
        if not destino:
            destino = cliente.perguntar("  Endereco SSH da sua VPS (usuario@endereco[:porta]): ")
        _cabecalho("VPS (este computador e o ponto de acesso)")
        vps.conectar(amb, destino, a.porta_remota, a.enxuto, a.sim, a.so_conectar)
        eco(f"  pronto. Para abrir a interface:  {COMANDO} abrir")
        return 0
    if acao == "desconectar":
        if vps.parar_tunel(amb):
            eco("tunel fechado. A Braia continua em execucao no servidor.")
        else:
            eco("nao ha tunel aberto neste computador")
        return 0
    if acao == "estado":
        return vps.estado_remoto(amb, a.json)
    if acao == "registros":
        return vps.comando_remoto(amb, ["registros", str(int(a.resto[0])) if a.resto and a.resto[0].isdigit() else "60"])
    if acao == "reiniciar":
        return vps.comando_remoto(amb, ["reiniciar"])
    if acao == "configurar":
        return vps.comando_remoto(amb, ["configurar", *a.resto])
    if acao == "remover-servidor":
        if not a.confirmo:
            raise ErroBraia("remover-servidor desinstala o servico da Braia NO SERVIDOR" + (" E APAGA TODOS OS DADOS DE LA" if a.apagar_dados else " (os dados de la ficam)")
                            + "; repita com --confirmo", SAIDA_USO)
        vps.parar_tunel(amb)
        return vps.remover_servidor(amb, a.apagar_dados)
    raise ErroBraia(f"acao desconhecida: vps {acao}", SAIDA_USO)


def _no_terminal(amb: Ambiente, args_do_motor: list[str]) -> int:
    """Fluxo interativo do motor (provedor de IA) ligado ao terminal de verdade, mesmo sob `curl | bash`."""
    entrada = cliente._entrada_do_terminal()
    try:
        with motor.GuardaDoPath(amb):
            return int(subprocess.run(motor.comando(amb, *args_do_motor), stdin=entrada, env=motor.env_motor(amb, com_token=False),
                                      cwd=str(amb.base)).returncode)
    finally:
        if entrada not in (None, subprocess.DEVNULL):
            entrada.close()         # type: ignore[union-attr]


def cmd_concluir(a) -> int:
    """Etapa final da instalacao, chamada pelos instaladores depois de gravar o executavel: grava o
    modo, instala a interface, cria o atalho, inicia (LOCAL) ou conecta (VPS) e abre a Braia."""
    amb = Ambiente("local")
    modo = (a.modo or cliente.modo_atual(amb)).lower()
    if modo not in ("local", "vps"):
        raise ErroBraia(f"modo invalido: '{modo}' (use: --modo local  ou  --modo vps --vps usuario@endereco)", SAIDA_USO)
    v: dict = {}
    s: dict = {}
    if modo == "vps":
        destino = a.vps or os.environ.get("BRAIA_VPS") or (cliente.ler_cliente(amb).get("vps") or {}).get("destino", "")
        if not destino:
            if not cliente.interativo():
                raise ErroBraia("o modo VPS precisa do endereco SSH do SEU servidor e nao ha terminal interativo para perguntar: "
                                "informe --vps usuario@endereco[:porta] (instalador do Windows: -Vps usuario@endereco).", SAIDA_USO)
            eco("")
            eco("Modo VPS: a Braia roda no SEU servidor (Linux com systemd). Este computador so abre a interface.")
            destino = cliente.perguntar("  Endereco SSH da sua VPS (usuario@endereco[:porta]): ")
        eco("")
        _cabecalho("VPS (este computador e o ponto de acesso)")
        v = vps.conectar(amb, destino, a.porta_remota, a.enxuto, a.sim)
        s = v.pop("_sonda", {})
        if em_execucao(amb):
            eco(f"  ATENCAO ................. o motor LOCAL deste computador continua em execucao (nada foi interrompido); "
                f"para encerra-lo:  {COMANDO} parar")
    else:
        dados = cliente.ler_cliente(amb)
        if dados.get("modo") == "vps" and vps.tunel_vivo(amb):
            vps.parar_tunel(amb)
            eco("  modo anterior ........... VPS: o tunel deste computador foi fechado; no servidor nada foi parado nem removido")
        dados["modo"] = "local"
        cliente.gravar_cliente(amb, dados)
        if a.porta:
            conf = amb.ler_config()
            conf["porta"] = amb.porta(a.porta)
            amb.gravar_config(conf)
        eco("")
        _cabecalho("LOCAL (tudo neste computador)")

    # ---- interface (aplicativo de mesa com a identidade Braia) e atalho
    interface = "NAO INSTALADA"
    if os.environ.get("BRAIA_APP_EXE"):
        interface = "instalada" if cliente.app_executavel(amb) else "NAO INSTALADA (BRAIA_APP_EXE nao existe)"
    elif a.sem_app or os.environ.get("BRAIA_SEM_APP") == "1" or cliente.portatil():
        interface = "instalada" if cliente.app_executavel(amb) else (
            "NAO INSTALADA (instalacao em pasta propria: BRAIA_BASE)" if cliente.portatil() else "NAO INSTALADA (pedido)")
    elif cliente.app_entrada() is None and cliente.app_executavel(amb) is None:
        interface = f"NAO DISPONIVEL para {SISTEMA}-{ARQ}"
        eco(f"  aplicativo de mesa ...... NAO DISPONIVEL para {SISTEMA}-{ARQ} nesta versao (a interface com a identidade Braia fica pendente)")
    else:
        try:
            alvo = cliente.app_instalar(amb) or cliente.app_executavel(amb)
            if alvo:
                interface = "instalada"
                eco(f"  aplicativo de mesa ...... instalado ({alvo})")
        except (ErroBraia, OSError, subprocess.SubprocessError) as e:
            aviso(f"o aplicativo de mesa nao foi instalado ({mascarar(str(e))[:300]}). O restante segue; para tentar de novo:  {COMANDO} app instalar")
    if not a.sem_atalho:
        try:
            for item in cliente.atalho_criar(amb):
                eco(f"  atalho .................. {item}")
        except (ErroBraia, OSError, subprocess.SubprocessError) as e:
            aviso(f"o atalho nao foi criado ({mascarar(str(e))[:300]}); para tentar de novo:  {COMANDO} atalho criar")

    onde = ("motor, agendador, filas e dados no servidor " + v.get("destino", "") + "; neste computador, so a interface e o tunel SSH"
            if modo == "vps" else "tudo neste computador; com ele desligado ou suspenso, nada roda, e ao abrir de novo continua do que ficou gravado")
    if a.nao_iniciar:
        eco("")
        eco(f"{TITULO} {VERSAO} instalada | modo {modo.upper()} | NAO iniciada (pedido: --nao-iniciar) | interface: {interface}")
        eco(f"  onde roda ............... {onde}")
        eco(f"  abrir ................... atalho \"Braia\", ou:  {COMANDO} abrir")
        return 0

    # ---- motor (LOCAL) ou tunel (VPS)
    if modo == "local":
        porta = cliente.iniciar_em_segundo_plano(amb, a.porta, a.enxuto)
        eco(f"  motor ................... em execucao em segundo plano (http://127.0.0.1:{porta}, somente este computador)")
        provedor = motor.provedor_configurado(amb)
    else:
        if vps.tunel_vivo(amb):
            vps.parar_tunel(amb)        # reabre com o executavel e a configuracao desta instalacao; no servidor nada para
        porta = vps.garantir_tunel(amb)
        eco(f"  tunel SSH ............... no ar (127.0.0.1:{porta} -> servidor 127.0.0.1:{v.get('porta_remota')}); o servidor respondeu por ele")
        provedor = vps.provedor_remoto(v, s)

    # ---- provedor de IA: etapa separada da instalacao do motor
    if provedor is False:
        eco("  provedor de IA .......... NAO conectado (sem ele a Braia abre, mas nao responde)")
        if cliente.interativo() and not a.sem_perguntas and not motor.motor_alternativo():
            if cliente.confirmar("  Conectar o provedor de IA agora? (fluxo do proprio motor)", padrao=True):
                rc = _no_terminal(amb, ["model"]) if modo == "local" else vps.comando_remoto(amb, ["configurar"])
                provedor = (motor.provedor_configurado(amb) if modo == "local" else vps.provedor_remoto(v, s)) if rc == 0 else False
    if provedor:
        eco("  provedor de IA .......... conectado (a resposta da IA so e dada como certa depois de uma conversa de verdade)")

    # ---- interface
    aberta = "nao aberta"
    if interface.startswith("instalada"):
        aberta = "ABERTA" if cliente.abrir(amb, mostrar=False) == 0 else "NAO ABRIU"
    eco("")
    eco(f"{TITULO} {VERSAO} instalada | modo {modo.upper()} | iniciou com sucesso: SIM | interface: "
        f"{aberta if interface.startswith('instalada') else interface} | provedor de IA: "
        f"{'conectado' if provedor else 'PENDENTE' if provedor is False else 'nao verificado'}")
    eco(f"  onde roda ............... {onde}")
    eco(f"  abrir ................... atalho \"Braia\", ou:  {COMANDO} abrir")
    if modo == "local":
        eco(f"  parar ................... {COMANDO} parar     (fechar a janela NAO para o motor: as tarefas continuam ate voce parar ou desligar)")
    else:
        eco(f"  parar ................... {COMANDO} parar     (fecha so o tunel; no servidor nada para)")
        eco(f"  servidor ................ {COMANDO} vps estado | registros | reiniciar")
    eco(f"  estado .................. {COMANDO} estado")
    if not provedor:
        eco(f"  provedor de IA .......... {COMANDO} configurar")
    return 0


# ------------------------------------------------------------------------------ servidor
def cmd_servico(a) -> int:
    amb = Ambiente("vps")
    impl = servico.implementacao()
    acao = a.acao
    if acao == "executar":
        return servico.executar(amb)
    if acao == "instalar":
        _cabecalho("servidor (servico do sistema)")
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
    s.add_argument("--segundo-plano", action="store_true")
    s = novo("parar", cmd_parar)
    s.add_argument("--aviso", action="store_true")
    s.add_argument("--pausar", action="store_true")
    s = novo("estado", cmd_estado)
    s.add_argument("--json", action="store_true")
    s.add_argument("--aviso", action="store_true")
    s.add_argument("--pausar", action="store_true")
    s = novo("abrir", cmd_abrir)
    s.add_argument("--aviso", action="store_true")
    s.add_argument("--so-motor", action="store_true")
    s.add_argument("--pausar", action="store_true")
    novo("modo", cmd_modo).add_argument("--json", action="store_true")
    novo("recuperacao", cmd_recuperacao, apelidos=("recuperação",))
    novo("atalho", cmd_atalho).add_argument("acao", choices=["criar", "remover"])
    s = novo("app", cmd_app)
    s.add_argument("acao", choices=["instalar", "remover", "estado", "fechar"])
    s.add_argument("--forcar", action="store_true")
    s = novo("vps", cmd_vps)
    s.add_argument("acao", choices=["conectar", "desconectar", "estado", "registros", "reiniciar", "configurar",
                                    "remover-servidor", "tunel"])
    s.add_argument("--destino")
    s.add_argument("--porta-remota", type=int)
    s.add_argument("--enxuto", action="store_true")
    s.add_argument("--sim", action="store_true")
    s.add_argument("--so-conectar", action="store_true")
    s.add_argument("--json", action="store_true")
    s.add_argument("--confirmo", action="store_true")
    s.add_argument("--apagar-dados", action="store_true")
    s.add_argument("resto", nargs="*")
    s = novo("concluir", cmd_concluir)
    s.add_argument("--modo")
    s.add_argument("--vps")
    s.add_argument("--porta", type=int)
    s.add_argument("--porta-remota", type=int)
    s.add_argument("--enxuto", action="store_true")
    s.add_argument("--nao-iniciar", action="store_true")
    s.add_argument("--sem-app", action="store_true")
    s.add_argument("--sem-atalho", action="store_true")
    s.add_argument("--sem-perguntas", action="store_true")
    s.add_argument("--sim", action="store_true")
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
    s = novo("sentinela", cmd_sentinela)        # uso interno
    s.add_argument("modo", choices=["local", "vps"])
    s.add_argument("supervisor", type=int)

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
    baixar.tomar_credencial()       # a credencial de download do instalador sai do ambiente: nenhum filho a herda
    argv = list(sys.argv[1:] if argv is None else argv)
    if not argv:
        # Instalacao concluida no modo LOCAL ou VPS (0.4.0 em diante): o comando sozinho abre a Braia, como o
        # atalho. Instalacao em primeiro plano (0.3.x ou --primeiro-plano): inicia neste terminal, como antes.
        argv = ["abrir"] if cliente.ler_cliente(Ambiente("local")).get("modo") else ["iniciar"]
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
        codigo = int(a.func(a) or 0)
    except ErroBraia as e:
        print(f"ERRO: {mascarar(str(e))}", file=sys.stderr, flush=True)
        codigo = e.codigo
    except KeyboardInterrupt:
        return SAIDA_INTERROMPIDO
    if getattr(a, "pausar", False) or (codigo != 0 and getattr(a, "comando", "") == "abrir" and not getattr(a, "aviso", False)
                                       and SISTEMA == "windows" and _janela_propria()):
        try:        # janela aberta por um atalho: da tempo de ler antes de fechar
            input("\nPressione Enter para fechar esta janela. ")
        except (EOFError, KeyboardInterrupt, OSError):
            pass
    return codigo


def _janela_propria() -> bool:
    """Windows: este processo e o unico dono do console (janela aberta por um atalho, nao um terminal)?"""
    try:
        import ctypes

        lista = (ctypes.c_uint * 4)()
        return int(ctypes.windll.kernel32.GetConsoleProcessList(lista, 4)) <= 2      # o executavel de arquivo unico sao dois processos
    except Exception:
        return False


if __name__ == "__main__":
    sys.exit(main())
