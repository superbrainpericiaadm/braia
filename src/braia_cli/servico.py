"""Modo VPS: a Braia como servico do sistema.

  Linux    systemd (unidade do sistema, usuario de sistema proprio, porta restrita por nftables)
  macOS    LaunchDaemon (inicia com a maquina, sem depender de login)
  Windows  Windows Service (conta virtual do proprio servico, reinicio em caso de falha)

Em todos, o processo do servico e este mesmo executavel (`braia servico executar`), que roda o
supervisor. Inicio junto com a maquina e reinicio em caso de falha ficam por conta do
gerenciador de servicos do sistema.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

from . import motor
from .nucleo import (COMANDO, COMANDOS_PUBLICADOS, CONGELADO, MARCA, SAIDA_ERRO, SAIDA_FALHA_INICIO, SAIDA_PORTA_OCUPADA,
                     SAIDA_PRIVILEGIO, SAIDA_REQUISITO,
                     SAIDA_USO, SERVICO_ISOLAMENTO, SERVICO_ROTULO, SERVICO_UNIDADE, SERVICO_USUARIO,
                     SERVICO_WINDOWS, SISTEMA, TITULO, VERSAO, Ambiente, ErroBraia, apagar_arvore, aviso, e_admin, eco,
                     garantir_token, gravar_atomico, ler_execucao, ler_token, limpar_env_filho, mascarar, pid_vivo, porta_em_uso,
                     sonda, validar_porta)
from .supervisor import ESPERA_INICIO

ESPERA_MOTOR = int(os.environ.get("BRAIA_ESPERA_MOTOR", "2700"))   # primeira partida: instala o motor (minutos)


def _rodar(cmd: list[str], limite: int = 180) -> tuple[int, str]:
    try:
        r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8",
                           errors="replace", timeout=limite, env=limpar_env_filho(dict(os.environ)))
    except FileNotFoundError:
        return 127, f"programa nao encontrado: {cmd[0]}"
    except subprocess.TimeoutExpired:
        return 124, f"tempo esgotado: {' '.join(cmd[:3])}"
    return r.returncode, ((r.stdout or "") + (r.stderr or "")).strip()


def _exigir(cmd: list[str], o_que: str) -> str:
    codigo, saida = _rodar(cmd)
    if codigo != 0:
        raise ErroBraia(f"{o_que} falhou (codigo {codigo}): {mascarar(saida)[-600:]}")
    return saida


def _exigir_admin(acao: str) -> None:
    if not e_admin():
        como = "abra o PowerShell como Administrador e repita" if SISTEMA == "windows" else "repita com sudo"
        raise ErroBraia(f"'{COMANDO} servico {acao}' altera um servico do sistema e precisa de elevacao: {como}.",
                        SAIDA_PRIVILEGIO)


def _apagar(pasta: Path) -> None:
    """rm -rf so de pasta absoluta, com pelo menos tres niveis e que seja da Braia."""
    pasta = Path(pasta)
    if not pasta.is_absolute() or len(pasta.parts) < 3 or MARCA not in pasta.parts[-1]:
        raise ErroBraia(f"recusei apagar um caminho que nao e uma pasta da Braia: '{pasta}'")
    apagar_arvore(pasta)


def _garantir_executavel(amb: Ambiente) -> Path:
    """O servico aponta para o executavel no lugar fixo do sistema. Se este processo roda de outro
    lugar (por exemplo, de uma pasta de downloads), ele se copia para la."""
    if not CONGELADO:
        raise ErroBraia("o modo servidor precisa do executavel compilado (instale pelo instalador da release).", SAIDA_USO)
    atual = Path(sys.executable).resolve()
    alvo = amb.executavel
    if atual == alvo.resolve() if alvo.exists() else False:
        return alvo
    alvo.parent.mkdir(parents=True, exist_ok=True)
    novo = alvo.with_name(alvo.name + ".novo")
    shutil.copy2(atual, novo)
    if SISTEMA != "windows":
        os.chmod(novo, 0o755)
    elif alvo.exists():
        antigo = alvo.with_name(alvo.name + ".antigo")
        try:
            antigo.unlink()
        except OSError:
            pass
        try:
            os.replace(alvo, antigo)        # um .exe em uso pode ser renomeado, nao sobrescrito
        except OSError:
            pass
    os.replace(novo, alvo)
    return alvo


def remover_pasta_em_uso(pasta: Path, descarte_em: Path) -> None:
    """Windows: o executavel em uso nao pode ser apagado, mas pode ser movido. Tudo o que esta em
    `pasta` vai para uma pasta de descarte de nome unico, e so ESSA pasta e apagada alguns segundos
    depois. Assim a limpeza atrasada nunca atinge uma reinstalacao feita logo em seguida."""
    if not pasta.exists():
        return
    lixo = descarte_em / f"{MARCA}.removendo-{os.getpid()}-{int(time.time())}"
    try:
        os.replace(pasta, lixo)                 # so funciona quando nada la dentro esta em uso
    except OSError:
        lixo.mkdir(parents=True, exist_ok=True)
        n = 0
        for raiz, pastas, arquivos in os.walk(pasta, topdown=False):
            for nome in arquivos:
                n += 1
                try:
                    os.replace(Path(raiz) / nome, lixo / f"{n}-{nome}")
                except OSError:
                    pass
            for nome in pastas:
                try:
                    os.rmdir(Path(raiz) / nome)
                except OSError:
                    pass
        try:
            os.rmdir(pasta)
        except OSError:
            pass
    # Linha unica (e nao lista): o Python escaparia as aspas de um jeito que o cmd nao entende, e a
    # pasta nunca seria apagada. Com /s o cmd tira so as aspas de fora.
    # A remocao e repetida a cada 3 s, por ate 3 minutos: o executavel so pode ser apagado depois que
    # este processo termina, e com o motor real a desinstalacao leva mais do que os 3 s de uma unica
    # tentativa (a pasta de descarte, 9 MB, ficava para sempre ate a versao 0.3.1).
    linha = (f'cmd.exe /d /s /c "for /l %i in (1,1,60) do @(ping -n 4 127.0.0.1 >nul & '
             f'rmdir /s /q "{lixo}" 2>nul & if not exist "{lixo}" exit)"')
    sem_janela, novo_grupo, fora_do_job = 0x08000000, 0x00000200, 0x01000000
    for opcoes in (sem_janela | novo_grupo | fora_do_job, sem_janela | novo_grupo):
        try:
            subprocess.Popen(linha, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             creationflags=opcoes, close_fds=True)
            break
        except OSError:
            continue        # sem permissao para sair do job: tenta dentro dele


def _config_mesclada(amb: Ambiente, op: dict) -> dict:
    """Reinstalar preserva o que ja estava configurado; so muda o que foi pedido agora."""
    conf = amb.ler_config()
    if op.get("porta"):
        conf["porta"] = validar_porta(op["porta"])
    conf.setdefault("porta", amb.porta_padrao)
    if op.get("enxuto"):
        conf["enxuto"] = True
    conf.setdefault("enxuto", False)
    if op.get("sem_agendador"):
        conf["agendador"] = False
    conf.setdefault("agendador", True)
    if op.get("permitidos"):
        conf["permitidos"] = sorted(set(conf.get("permitidos", [])) | set(op["permitidos"]))
    conf.setdefault("permitidos", [])
    if op.get("usuario"):
        conf["usuario"] = op["usuario"]
    # Bancada de testes (inclusive a do GitHub Actions): o servico usa o motor indicado em
    # BRAIA_MOTOR_BIN no momento da instalacao. Sem a variavel, a marca sai e vale o motor de verdade.
    if motor.motor_alternativo():
        conf["motor_de_teste"] = str(motor.motor_alternativo())
    else:
        conf.pop("motor_de_teste", None)
    return conf


def _ultima_linha(arquivo: Path) -> str:
    try:
        with open(arquivo, "rb") as f:
            f.seek(0, os.SEEK_END)
            f.seek(max(0, f.tell() - 4096))
            linhas = [linha for linha in f.read().decode("utf-8", "replace").splitlines() if linha.strip()]
        return mascarar(linhas[-1].strip())[:90] if linhas else ""
    except OSError:
        return ""


def _nosso_servidor_responde(amb: Ambiente, porta: int, desde: float) -> bool:
    """So vale a resposta do NOSSO servidor: o supervisor grava a marca da partida depois que o
    servidor que ele mesmo lancou respondeu. Uma resposta 200 de outro programa na mesma porta
    nao conta (defeito visto em 26/11/2026 na VPS de testes)."""
    try:
        marca = amb.estado / "ultima-partida.json"
        if marca.stat().st_mtime < desde - 2:
            return False
        if int(json.loads(marca.read_text(encoding="utf-8")).get("porta") or 0) != porta:
            return False
    except (OSError, ValueError):
        return False
    return sonda(porta, ler_token(amb), limite=4)[0] == 200


def _porta_disponivel(amb: Ambiente, porta: int, servico_ativo: bool) -> None:
    """Antes de qualquer mudanca: a porta tem de estar livre, ou ser a do nosso proprio servico."""
    if not porta_em_uso(porta):
        return
    ex = ler_execucao(amb)
    if servico_ativo and int(ex.get("porta") or 0) == porta and pid_vivo(int(ex.get("pid") or 0)):
        return      # reinstalacao: quem ocupa a porta e o servico da Braia que ja esta instalado
    raise ErroBraia(f"a porta {porta} ja esta em uso por outro programa nesta maquina; nada foi alterado. "
                    f"Escolha outra porta: --porta N", SAIDA_PORTA_OCUPADA)


def _esperar_saude(amb: Ambiente, porta: int, vivo, reinicios, tinha_motor: bool, desde: float) -> tuple[bool, str]:
    """Espera o servico responder. Devolve (respondeu, motivo da falha)."""
    limite = (ESPERA_INICIO + 90) if tinha_motor else ESPERA_MOTOR
    if not tinha_motor:
        eco("  primeira partida: o servico esta instalando o motor (varios minutos; cerca de 3 GB)")
    t0 = time.monotonic()
    base_reinicios = reinicios()
    proximo = 30.0
    while time.monotonic() - t0 < limite:
        if _nosso_servidor_responde(amb, porta, desde):
            return True, ""
        r = reinicios()
        if r is not None and base_reinicios is not None and r - base_reinicios >= 2:
            return False, "o servico encerrou e foi reiniciado mais de uma vez durante a partida"
        if not vivo() and time.monotonic() - t0 > 20:
            return False, "o servico nao esta em execucao"
        decorrido = time.monotonic() - t0
        if decorrido >= proximo:
            eco(f"  ... {int(decorrido)} s  {_ultima_linha(amb.registros / 'instalacao-motor.log')}")
            proximo += 30.0
        time.sleep(3)
    return False, f"o servico nao respondeu em {limite} s"


class _Base:
    nome_nativo = ""

    def cli_do_motor(self, amb: Ambiente, args: list[str]) -> list[str]:
        raise NotImplementedError

    def provedor_configurado(self, amb: Ambiente) -> bool | None:
        if motor.caminho_bin(amb) is None or motor.motor_alternativo():
            return None
        try:
            codigo, saida = _rodar(self.cli_do_motor(amb, ["auth", "list"]), limite=90)
        except ErroBraia:
            return None
        return bool(saida.strip()) if codigo == 0 else None

    def resumo(self, amb: Ambiente, conf: dict, iniciou: bool, motivo: str = "") -> None:
        porta = conf["porta"]
        codigo, ms, _ = sonda(porta, ler_token(amb))
        s = "sudo " if SISTEMA != "windows" else ""
        eco("")
        eco(f"{TITULO} {VERSAO}  |  modo servidor (servico do sistema)  |  motor {motor.MOTOR['nome']} {motor.MOTOR['versao']}")
        eco(f"  servico ................. {self.nome_nativo}: {self.situacao()}")
        eco(f"  inicia com a maquina .... {self.inicio_automatico()}")
        eco(f"  reinicio em falha ....... {self.politica_de_reinicio()}")
        eco(f"  independe de login ...... sim ({self.independencia()})")
        eco(f"  endereco ................ http://127.0.0.1:{porta} (somente esta maquina)")
        if conf.get("motor_de_teste"):
            eco(f"  ATENCAO ................. motor de TESTE ({conf['motor_de_teste']}); nao e uma instalacao de uso real")
        if iniciou:
            eco(f"  iniciou com sucesso ..... SIM (respondeu {codigo} em {ms} ms)")
            if self.provedor_configurado(amb) is False:
                eco(f"  etapa pendente .......... conectar um provedor de IA:  {s}{COMANDO} servico configurar")
        else:
            eco(f"  iniciou com sucesso ..... NAO ({motivo})")
        eco("Como consultar e operar:")
        eco(f"  estado ......... {s}{COMANDO} servico estado")
        eco(f"  registros ...... {s}{COMANDO} servico registros")
        eco(f"  reiniciar ...... {s}{COMANDO} servico reiniciar")
        eco(f"  parar/iniciar .. {s}{COMANDO} servico parar   |   {s}{COMANDO} servico iniciar")
        eco(f"  credencial ..... {s}{COMANDO} servico token      (imprime so a credencial; use canal seguro)")
        eco(f"  desinstalar .... {s}{COMANDO} servico desinstalar --confirmo   (dados preservados; --apagar-dados remove tudo)")
        eco(f"  nativo ......... {self.comandos_nativos()}")


# ============================================================================== Linux (systemd)
class _Linux(_Base):
    nome_nativo = SERVICO_UNIDADE
    unidade = Path("/etc/systemd/system") / SERVICO_UNIDADE
    unidade_iso = Path("/etc/systemd/system") / SERVICO_ISOLAMENTO
    tabela = MARCA.replace("-", "_")

    def _sc(self, *args: str) -> tuple[int, str]:
        return _rodar(["systemctl", *args])

    def _prop(self, nome: str) -> str:
        return self._sc("show", "-p", nome, "--value", SERVICO_UNIDADE)[1].strip()

    def situacao(self) -> str:
        return self._sc("is-active", SERVICO_UNIDADE)[1].strip() or "ausente"

    def inicio_automatico(self) -> str:
        h = self._sc("is-enabled", SERVICO_UNIDADE)[1].strip()
        return "sim (enabled, multi-user.target)" if h == "enabled" else f"NAO ({h or 'ausente'})"

    def politica_de_reinicio(self) -> str:
        return f"Restart={self._prop('Restart') or '?'}, a cada 5 s"

    def independencia(self) -> str:
        return f"unidade do sistema, usuario {SERVICO_USUARIO} sem sessao de login"

    def comandos_nativos(self) -> str:
        return f"systemctl status {MARCA}   |   journalctl -u {MARCA} -f"

    def cli_do_motor(self, amb: Ambiente, args: list[str]) -> list[str]:
        binario = motor.caminho_bin(amb)
        if binario is None:
            raise ErroBraia("o motor ainda nao esta instalado (o servico o instala na primeira partida).")
        return ["runuser", "-u", SERVICO_USUARIO, "--", "env", f"HOME={amb.base}", f"HERMES_HOME={amb.hh}",
                f"HERMES_GATEWAY_LOCK_DIR={amb.travas}", str(binario), *args]

    def _regra(self, amb: Ambiente, conf: dict) -> Path:
        import pwd

        uids = ["0", str(pwd.getpwnam(SERVICO_USUARIO).pw_uid)]
        for nome in conf.get("permitidos", []):
            try:
                uids.append(str(pwd.getpwnam(nome).pw_uid))      # so numero entra na regra
            except KeyError:
                raise ErroBraia(f"--permitir-usuario: o usuario '{nome}' nao existe nesta maquina.", SAIDA_USO)
        regra = amb.conf / "isolamento.nft"
        # Em 127.0.0.1 o servidor entrega a credencial a qualquer programa da maquina. Esta regra faz a
        # porta existir so para o root, o usuario do servico e os usuarios autorizados. O arquivo pode
        # ser aplicado quantas vezes for preciso, exista a tabela ou nao.
        gravar_atomico(regra, f"""table inet {self.tabela}
delete table inet {self.tabela}
table inet {self.tabela} {{
  chain saida {{
    type filter hook output priority 0; policy accept;
    oifname "lo" tcp dport {conf['porta']} meta skuid != {{ {', '.join(dict.fromkeys(uids))} }} reject with tcp reset
  }}
}}
""", 0o600)
        return regra

    def instalar(self, amb: Ambiente, op: dict) -> int:
        import pwd

        _exigir_admin("instalar")
        if not motor.instalado(amb):
            motor.requisitos(amb)       # falta de git ou de disco aparece agora, antes de qualquer mudanca
        if not Path("/run/systemd/system").is_dir() or not shutil.which("systemctl"):
            raise ErroBraia("o modo servidor no Linux usa o systemd, que nao esta ativo nesta maquina.", SAIDA_REQUISITO)
        nft = shutil.which("nft") or next((p for p in ("/usr/sbin/nft", "/sbin/nft") if os.path.exists(p)), None)
        if not nft:
            raise ErroBraia("falta o nftables: ele e obrigatorio para restringir a porta do servidor ao usuario do "
                            "servico (instale o pacote nftables e repita). Nada foi instalado.", SAIDA_REQUISITO)
        conf = _config_mesclada(amb, op)
        _porta_disponivel(amb, conf["porta"], self.situacao() == "active")
        exe = _garantir_executavel(amb)
        u = SERVICO_USUARIO
        try:
            dono = pwd.getpwnam(u)
        except KeyError:
            casca = next((p for p in ("/usr/sbin/nologin", "/sbin/nologin", "/bin/false") if os.path.exists(p)), "/bin/false")
            _exigir(["useradd", "--system", "--user-group", "--create-home", "--home-dir", str(amb.base), "--shell", casca, u],
                    "criar o usuario do servico")
            dono = pwd.getpwnam(u)
            eco(f"  usuario de sistema {u} criado (sem login, sem senha)")
        if Path(dono.pw_dir) != amb.base:
            raise ErroBraia(f"o usuario {u} ja existe com outra pasta ({dono.pw_dir}); nao e o usuario da Braia.")
        tinha_motor = motor.instalado(amb)
        for pasta in (amb.base, amb.hh, amb.registros, amb.estado, amb.travas, amb.casa_inst):
            pasta.mkdir(parents=True, exist_ok=True)
            shutil.chown(pasta, u, u)
        os.chmod(amb.base, 0o750)
        amb.conf.mkdir(parents=True, exist_ok=True)
        shutil.chown(amb.conf, "root", u)
        os.chmod(amb.conf, 0o750)
        amb.gravar_config(conf)
        if garantir_token(amb):
            eco("  credencial de acesso gerada nesta maquina (nao exibida)")
        for arquivo in (amb.env_arq, amb.conf_arq):     # o usuario do servico le; so o root altera
            shutil.chown(arquivo, "root", u)
            os.chmod(arquivo, 0o640)

        regra = self._regra(amb, conf)
        _exigir([nft, "-c", "-f", str(regra)], "conferir a regra de isolamento da porta")
        _exigir([nft, "-f", str(regra)], "aplicar a regra de isolamento da porta")
        gravar_atomico(self.unidade_iso, f"""[Unit]
Description={TITULO} - isolamento da porta local
After=nftables.service
PartOf=nftables.service
ReloadPropagatedFrom=nftables.service
Before={SERVICO_UNIDADE}

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart={nft} -f {regra}
ExecReload={nft} -f {regra}

[Install]
WantedBy=multi-user.target
""")
        gravar_atomico(self.unidade, f"""[Unit]
Description={TITULO} - servidor (modo servidor)
After=network-online.target {SERVICO_ISOLAMENTO}
Wants=network-online.target
Requires={SERVICO_ISOLAMENTO}
StartLimitIntervalSec=0

[Service]
Type=simple
User={u}
Group={u}
WorkingDirectory={amb.base}
Environment=HOME={amb.base}
ExecStart={exe} servico executar
Restart=always
RestartSec=5
KillMode=mixed
KillSignal=SIGTERM
TimeoutStopSec=90
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ProtectHome=true

[Install]
WantedBy=multi-user.target
""")
        self._sc("daemon-reload")
        _exigir(["systemctl", "enable", SERVICO_ISOLAMENTO, SERVICO_UNIDADE], "habilitar o servico")
        # "start", nunca "restart", na unidade da regra: o servidor a exige, e reinicia-la o reiniciaria.
        _exigir(["systemctl", "start", SERVICO_ISOLAMENTO], "iniciar o isolamento da porta")
        # Reinstalar: a mesma unidade e reiniciada com o executavel novo. Nunca ha dois servicos.
        desde = time.time()
        _exigir(["systemctl", "restart", SERVICO_UNIDADE], "iniciar o servico")
        eco(f"  servico {SERVICO_UNIDADE} habilitado e iniciado; porta {conf['porta']} restrita ao usuario do servico")
        ok, motivo = _esperar_saude(amb, conf["porta"], lambda: self.situacao() in ("active", "activating"),
                                    lambda: int(self._prop("NRestarts") or 0), tinha_motor, desde)
        if not ok:
            cauda = _rodar(["journalctl", "-u", SERVICO_UNIDADE, "-n", "25", "--no-pager", "-o", "cat"])[1]
            self._sc("stop", SERVICO_UNIDADE)
            self.resumo(amb, conf, False, motivo)
            raise ErroBraia(f"a Braia nao iniciou como servico: {motivo}. O servico foi parado. Ultimos registros:\n"
                            + "\n".join("    " + linha for linha in mascarar(cauda).splitlines()[-25:]), SAIDA_FALHA_INICIO)
        self.resumo(amb, conf, True)
        return 0

    def estado(self, amb: Ambiente, como_json: bool) -> int:
        conf = amb.ler_config()
        porta = conf.get("porta", amb.porta_padrao)
        ativo = self.situacao() == "active"
        codigo, ms = 0, 0
        if ativo:
            codigo, ms, _ = sonda(porta, ler_token(amb)) if e_admin() or os.access(amb.env_arq, os.R_OK) else sonda(porta)
        dados = {"modo": "servidor", "versao": VERSAO, "servico": self.situacao(),
                 "inicioAutomatico": self._sc("is-enabled", SERVICO_UNIDADE)[1].strip() == "enabled",
                 "porta": porta, "http": codigo, "respostaMs": ms, "ativoDesde": self._prop("ActiveEnterTimestamp"),
                 "reinicios": int(self._prop("NRestarts") or 0), "pid": int(self._prop("MainPID") or 0),
                 "portaRestrita": self._sc("is-active", SERVICO_ISOLAMENTO)[1].strip() == "active",
                 "motorInstalado": motor.instalado(amb)}
        if como_json:
            eco(json.dumps(dados))
            return 0 if codigo == 200 else SAIDA_ERRO
        if not self.unidade.exists():
            eco(f"{TITULO} - modo servidor: servico NAO INSTALADO nesta maquina")
            return SAIDA_ERRO
        eco(f"{TITULO} {VERSAO} - estado do servico (modo servidor)")
        eco(f"  servico ................. {SERVICO_UNIDADE}: {dados['servico']}" + (f" desde {dados['ativoDesde']}" if dados["servico"] == "active" else ""))
        eco(f"  inicia com a maquina .... {self.inicio_automatico()}")
        eco(f"  reinicio em falha ....... {self.politica_de_reinicio()} (reinicios desde a carga: {dados['reinicios']})")
        eco(f"  processo ................ PID {dados['pid']} (usuario {SERVICO_USUARIO})")
        eco(f"  endereco ................ http://127.0.0.1:{porta} (somente esta maquina)")
        eco(f"  porta restrita .......... {'sim' if dados['portaRestrita'] else 'NAO (rode: sudo ' + COMANDO + ' servico instalar)'}")
        eco(f"  resposta ................ {'200 em ' + str(ms) + ' ms' if codigo == 200 else 'SEM RESPOSTA (codigo ' + str(codigo) + ')'}")
        eco(f"  motor ................... {'instalado' if dados['motorInstalado'] else 'ainda nao instalado'} ({motor.MOTOR['nome']} {motor.MOTOR['versao']})")
        return 0 if codigo == 200 else SAIDA_ERRO

    def registros(self, amb: Ambiente, n: int) -> int:
        eco(f"--- servico ({SERVICO_UNIDADE})")
        eco(mascarar(_rodar(["journalctl", "-u", SERVICO_UNIDADE, "-n", str(n), "--no-pager", "-o", "short-iso"])[1]))
        _mostrar_arquivo(amb.registros / "servidor.log", n, "servidor e agendador")
        return 0

    def controlar(self, amb: Ambiente, acao: str) -> int:
        _exigir_admin(acao)
        desde = time.time()
        if acao == "iniciar" and self.situacao() == "active":
            desde = 0.0         # ja estava em execucao: vale a partida que ja aconteceu
        _exigir(["systemctl", {"iniciar": "start", "parar": "stop", "reiniciar": "restart"}[acao], SERVICO_UNIDADE], acao)
        if acao == "parar":
            eco("servico parado (volta a iniciar junto com a maquina; para impedir: desinstalar)")
            return 0
        return _confirmar_resposta(amb, desde)

    def desinstalar(self, amb: Ambiente, apagar: bool) -> int:
        _exigir_admin("desinstalar")
        self._sc("disable", "--now", SERVICO_UNIDADE)
        self._sc("disable", "--now", SERVICO_ISOLAMENTO)
        for arquivo in (self.unidade, self.unidade_iso):
            arquivo.unlink(missing_ok=True)
        self._sc("daemon-reload")
        _rodar(["nft", "delete", "table", "inet", self.tabela])
        _remover_comandos(amb, [Path("/usr/local/bin"), Path("/usr/bin")])
        if apagar:
            _rodar(["pkill", "-u", SERVICO_USUARIO])
            time.sleep(1)
            _rodar(["userdel", SERVICO_USUARIO])
            _apagar(amb.base)
            _apagar(amb.conf)
            eco("servico, programa, usuario do servico e TODOS os dados removidos")
        else:
            eco(f"servico e programa removidos; dados preservados em {amb.base} e {amb.conf} (reinstalar aproveita)")
        _apagar(amb.prog)
        return 0


# ============================================================================== macOS (LaunchDaemon)
class _Mac(_Base):
    nome_nativo = SERVICO_ROTULO
    plist = Path("/Library/LaunchDaemons") / (SERVICO_ROTULO + ".plist")
    alvo = f"system/{SERVICO_ROTULO}"

    def _imprimir(self) -> str:
        return _rodar(["launchctl", "print", self.alvo])[1]

    def situacao(self) -> str:
        texto = self._imprimir()
        for linha in texto.splitlines():
            if linha.strip().startswith("state ="):
                return linha.split("=", 1)[1].strip()
        return "ausente"

    def inicio_automatico(self) -> str:
        return "sim (LaunchDaemon com RunAtLoad)" if self.plist.exists() else "NAO (ausente)"

    def politica_de_reinicio(self) -> str:
        return "KeepAlive (o launchd reinicia o processo sempre que ele encerra)"

    def independencia(self) -> str:
        return "LaunchDaemon do dominio do sistema, carregado no boot"

    def comandos_nativos(self) -> str:
        return f"sudo launchctl print {self.alvo}"

    def _usuario(self, amb: Ambiente) -> str:
        return amb.ler_config().get("usuario", "")

    def _descarregar(self, limite: float = 30.0) -> None:
        """`launchctl bootout` responde antes de o servico sair do dominio do sistema. Sem esperar a
        saida, o `bootstrap` seguinte falha com "Bootstrap failed: 5: Input/output error" (visto na
        reinstalacao e na troca de versao) e os processos antigos ainda podem estar vivos."""
        _rodar(["launchctl", "bootout", self.alvo])
        fim = time.monotonic() + limite
        while time.monotonic() < fim and self.situacao() != "ausente":
            time.sleep(0.5)

    def _carregar(self, o_que: str, limite: float = 30.0) -> None:
        """Carrega o LaunchDaemon. Repete por alguns segundos: logo depois de um descarregamento o
        launchd ainda pode recusar a carga, mesmo ja sem listar o servico."""
        _rodar(["launchctl", "enable", self.alvo])
        fim = time.monotonic() + limite
        while True:
            codigo, saida = _rodar(["launchctl", "bootstrap", "system", str(self.plist)])
            if codigo == 0:
                return
            if time.monotonic() >= fim:
                raise ErroBraia(f"{o_que} falhou (codigo {codigo}): {mascarar(saida)[-600:]}")
            time.sleep(1.0)

    def cli_do_motor(self, amb: Ambiente, args: list[str]) -> list[str]:
        binario = motor.caminho_bin(amb)
        if binario is None:
            raise ErroBraia("o motor ainda nao esta instalado (o servico o instala na primeira partida).")
        return ["sudo", "-u", self._usuario(amb), "env", f"HERMES_HOME={amb.hh}", f"HERMES_GATEWAY_LOCK_DIR={amb.travas}",
                str(binario), *args]

    def instalar(self, amb: Ambiente, op: dict) -> int:
        import plistlib
        import pwd

        _exigir_admin("instalar")
        if not motor.instalado(amb):
            motor.requisitos(amb)       # falta de git ou de disco aparece agora, antes de qualquer mudanca
        op = dict(op)
        op.setdefault("usuario", None)
        if not op["usuario"]:
            op["usuario"] = amb.ler_config().get("usuario") or os.environ.get("SUDO_USER") or ""
        if not op["usuario"] or op["usuario"] == "root":
            raise ErroBraia("informe a conta que vai rodar o servico (menor privilegio; nunca root): --usuario NOME", SAIDA_USO)
        try:
            dono = pwd.getpwnam(op["usuario"])
        except KeyError:
            raise ErroBraia(f"--usuario: a conta '{op['usuario']}' nao existe nesta maquina.", SAIDA_USO)
        conf = _config_mesclada(amb, op)
        _porta_disponivel(amb, conf["porta"], self.situacao() == "running")
        exe = _garantir_executavel(amb)
        tinha_motor = motor.instalado(amb)
        for pasta in (amb.base, amb.hh, amb.registros, amb.estado, amb.travas, amb.casa_inst):
            pasta.mkdir(parents=True, exist_ok=True)
            os.chown(pasta, dono.pw_uid, dono.pw_gid)
        os.chmod(amb.base, 0o750)
        amb.conf.mkdir(parents=True, exist_ok=True)
        os.chown(amb.conf, 0, dono.pw_gid)
        os.chmod(amb.conf, 0o750)
        amb.gravar_config(conf)
        if garantir_token(amb):
            eco("  credencial de acesso gerada nesta maquina (nao exibida)")
        os.chown(amb.env_arq, 0, dono.pw_gid)
        os.chmod(amb.env_arq, 0o640)
        registro = amb.registros / "servico.log"
        dados = {
            "Label": SERVICO_ROTULO,
            "ProgramArguments": [str(exe), "servico", "executar"],
            "UserName": dono.pw_name,
            "RunAtLoad": True,
            "KeepAlive": True,
            "ThrottleInterval": 10,
            "WorkingDirectory": str(amb.base),
            "StandardOutPath": str(registro),
            "StandardErrorPath": str(registro),
            "EnvironmentVariables": {"HOME": dono.pw_dir, "USER": dono.pw_name,
                                     "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"},
        }
        novo = self.plist.with_name(self.plist.name + ".novo")
        with open(novo, "wb") as f:
            plistlib.dump(dados, f)
        os.chown(novo, 0, 0)
        os.chmod(novo, 0o644)
        self._descarregar()                               # reinstalar: descarrega o anterior (nunca ha dois)
        os.replace(novo, self.plist)
        desde = time.time()
        self._carregar("carregar o LaunchDaemon")
        eco(f"  LaunchDaemon {SERVICO_ROTULO} carregado (conta {dono.pw_name})")
        ok, motivo = _esperar_saude(amb, conf["porta"], lambda: self.situacao() != "ausente", lambda: None, tinha_motor, desde)
        if not ok:
            self._descarregar()
            self.resumo(amb, conf, False, motivo)
            raise ErroBraia(f"a Braia nao iniciou como servico: {motivo}. O servico foi descarregado. Veja {registro}.",
                            SAIDA_FALHA_INICIO)
        aviso("no macOS nao ha restricao da porta por usuario: outros usuarios desta maquina alcancam o servidor em "
              "127.0.0.1. Use um host dedicado.")
        self.resumo(amb, conf, True)
        return 0

    def estado(self, amb: Ambiente, como_json: bool) -> int:
        conf = amb.ler_config()
        porta = conf.get("porta", amb.porta_padrao)
        codigo, ms, _ = sonda(porta, ler_token(amb)) if self.situacao() == "running" else (0, 0, b"")
        dados = {"modo": "servidor", "versao": VERSAO, "servico": self.situacao(), "inicioAutomatico": self.plist.exists(),
                 "porta": porta, "http": codigo, "respostaMs": ms, "motorInstalado": motor.instalado(amb)}
        if como_json:
            eco(json.dumps(dados))
            return 0 if codigo == 200 else SAIDA_ERRO
        if not self.plist.exists():
            eco(f"{TITULO} - modo servidor: servico NAO INSTALADO nesta maquina")
            return SAIDA_ERRO
        eco(f"{TITULO} {VERSAO} - estado do servico (modo servidor)")
        eco(f"  servico ................. {SERVICO_ROTULO}: {dados['servico']} (conta {self._usuario(amb) or '?'})")
        eco(f"  inicia com a maquina .... {self.inicio_automatico()}")
        eco(f"  reinicio em falha ....... {self.politica_de_reinicio()}")
        eco(f"  endereco ................ http://127.0.0.1:{porta} (somente esta maquina)")
        eco(f"  resposta ................ {'200 em ' + str(ms) + ' ms' if codigo == 200 else 'SEM RESPOSTA (codigo ' + str(codigo) + ')'}")
        return 0 if codigo == 200 else SAIDA_ERRO

    def registros(self, amb: Ambiente, n: int) -> int:
        _mostrar_arquivo(amb.registros / "servico.log", n, "servico")
        _mostrar_arquivo(amb.registros / "servidor.log", n, "servidor e agendador")
        return 0

    def controlar(self, amb: Ambiente, acao: str) -> int:
        _exigir_admin(acao)
        if acao == "parar":
            self._descarregar()
            eco("servico parado (volta a iniciar junto com a maquina; para impedir: desinstalar)")
            return 0
        desde = time.time()
        if acao == "reiniciar" and self.situacao() != "ausente":
            _exigir(["launchctl", "kickstart", "-k", self.alvo], "reiniciar")
        elif self.situacao() != "ausente":
            desde = 0.0         # ja estava carregado: vale a partida que ja aconteceu
        else:
            self._carregar("iniciar")
        return _confirmar_resposta(amb, desde)

    def desinstalar(self, amb: Ambiente, apagar: bool) -> int:
        _exigir_admin("desinstalar")
        self._descarregar()
        self.plist.unlink(missing_ok=True)
        _remover_comandos(amb, [Path("/usr/local/bin")])
        if apagar:
            _apagar(amb.base)
            _apagar(amb.conf)
            eco("servico, programa e TODOS os dados removidos")
        else:
            eco(f"servico e programa removidos; dados preservados em {amb.base} e {amb.conf} (reinstalar aproveita)")
        _apagar(amb.prog)
        return 0


# ============================================================================== Windows (Service)
class _Windows(_Base):
    nome_nativo = SERVICO_WINDOWS
    conta = f"NT SERVICE\\{SERVICO_WINDOWS}"

    def _consulta(self) -> str:
        return _rodar(["sc.exe", "query", SERVICO_WINDOWS])[1]

    def _existe(self) -> bool:
        return _rodar(["sc.exe", "query", SERVICO_WINDOWS])[0] == 0

    def situacao(self) -> str:
        for linha in self._consulta().splitlines():
            if "STATE" in linha or "ESTADO" in linha:
                partes = linha.split()
                return partes[-1].lower() if partes else "?"
        return "ausente"

    def inicio_automatico(self) -> str:
        texto = _rodar(["sc.exe", "qc", SERVICO_WINDOWS])[1]
        return "sim (AUTO_START, inicio atrasado)" if "AUTO_START" in texto else "NAO"

    def politica_de_reinicio(self) -> str:
        return "acoes de falha do servico: reiniciar em 5 s, 5 s e 60 s (tambem para saida com erro)"

    def independencia(self) -> str:
        return f"Windows Service na conta virtual {self.conta}, iniciado no boot"

    def comandos_nativos(self) -> str:
        return f"sc.exe query {SERVICO_WINDOWS}   |   Get-Service {SERVICO_WINDOWS}"

    def cli_do_motor(self, amb: Ambiente, args: list[str]) -> list[str]:
        return motor.comando(amb, *args)

    def _esperar_estado(self, alvo: str, limite: int = 120) -> bool:
        fim = time.monotonic() + limite
        while time.monotonic() < fim:
            atual = self.situacao()
            if atual == alvo or (alvo == "stopped" and atual == "ausente"):
                return True
            time.sleep(1.5)
        return False

    def instalar(self, amb: Ambiente, op: dict) -> int:
        _exigir_admin("instalar")
        if not motor.instalado(amb):
            motor.requisitos(amb)       # falta de git ou de disco aparece agora, antes de qualquer mudanca
        conf = _config_mesclada(amb, op)
        _porta_disponivel(amb, conf["porta"], self.situacao() == "running")
        exe = _garantir_executavel(amb)
        tinha_motor = motor.instalado(amb)
        for pasta in (amb.base, amb.conf, amb.hh, amb.registros, amb.estado, amb.travas, amb.casa_inst):
            pasta.mkdir(parents=True, exist_ok=True)
        amb.gravar_config(conf)
        if garantir_token(amb):
            eco("  credencial de acesso gerada nesta maquina (nao exibida)")
        caminho = f'"{exe}" servico executar'
        if self._existe():
            # Reinstalar: o MESMO servico e reconfigurado e reiniciado. Nunca ha dois.
            _rodar(["sc.exe", "stop", SERVICO_WINDOWS])
            self._esperar_estado("stopped")
            _exigir(["sc.exe", "config", SERVICO_WINDOWS, "binPath=", caminho, "start=", "delayed-auto", "obj=", self.conta],
                    "reconfigurar o servico")
        else:
            _exigir(["sc.exe", "create", SERVICO_WINDOWS, "binPath=", caminho, "start=", "delayed-auto", "obj=", self.conta,
                     "DisplayName=", TITULO], "criar o servico")
        _rodar(["sc.exe", "description", SERVICO_WINDOWS, f"{TITULO} - servidor (modo servidor). Super Brain."])
        _exigir(["sc.exe", "failure", SERVICO_WINDOWS, "reset=", "86400", "actions=", "restart/5000/restart/5000/restart/60000"],
                "configurar o reinicio em caso de falha")
        _rodar(["sc.exe", "failureflag", SERVICO_WINDOWS, "1"])
        # Menor privilegio: a conta virtual do servico so escreve na pasta de dados e so le a
        # configuracao. Administradores e SYSTEM mantem controle total (SIDs fixos, sem depender do idioma).
        adm, sistema = "*S-1-5-32-544:(OI)(CI)F", "*S-1-5-18:(OI)(CI)F"
        _exigir(["icacls.exe", str(amb.base), "/inheritance:r", "/grant:r", adm, sistema, f"{self.conta}:(OI)(CI)M"],
                "ajustar as permissoes da pasta de dados")
        _exigir(["icacls.exe", str(amb.conf), "/inheritance:r", "/grant:r", adm, sistema, f"{self.conta}:(OI)(CI)R"],
                "ajustar as permissoes da pasta de configuracao")
        desde = time.time()
        _exigir(["sc.exe", "start", SERVICO_WINDOWS], "iniciar o servico")
        eco(f"  servico {SERVICO_WINDOWS} registrado e iniciado (conta {self.conta})")
        ok, motivo = _esperar_saude(amb, conf["porta"], lambda: self.situacao() in ("running", "start_pending"),
                                    lambda: None, tinha_motor, desde)
        if not ok:
            _rodar(["sc.exe", "stop", SERVICO_WINDOWS])
            self.resumo(amb, conf, False, motivo)
            raise ErroBraia(f"a Braia nao iniciou como servico: {motivo}. O servico foi parado. "
                            f"Veja {amb.registros / 'servico.log'}.", SAIDA_FALHA_INICIO)
        aviso("no Windows nao ha restricao da porta por usuario: outros usuarios desta maquina alcancam o servidor "
              "em 127.0.0.1. Use um host dedicado.")
        self.resumo(amb, conf, True)
        return 0

    def estado(self, amb: Ambiente, como_json: bool) -> int:
        conf = amb.ler_config()
        porta = conf.get("porta", amb.porta_padrao)
        codigo, ms, _ = sonda(porta, ler_token(amb)) if self.situacao() == "running" else (0, 0, b"")
        dados = {"modo": "servidor", "versao": VERSAO, "servico": self.situacao(),
                 "inicioAutomatico": "AUTO_START" in _rodar(["sc.exe", "qc", SERVICO_WINDOWS])[1],
                 "porta": porta, "http": codigo, "respostaMs": ms, "motorInstalado": motor.instalado(amb)}
        if como_json:
            eco(json.dumps(dados))
            return 0 if codigo == 200 else SAIDA_ERRO
        if not self._existe():
            eco(f"{TITULO} - modo servidor: servico NAO INSTALADO nesta maquina")
            return SAIDA_ERRO
        eco(f"{TITULO} {VERSAO} - estado do servico (modo servidor)")
        eco(f"  servico ................. {SERVICO_WINDOWS}: {dados['servico']} (conta {self.conta})")
        eco(f"  inicia com a maquina .... {self.inicio_automatico()}")
        eco(f"  reinicio em falha ....... {self.politica_de_reinicio()}")
        eco(f"  endereco ................ http://127.0.0.1:{porta} (somente esta maquina)")
        eco(f"  resposta ................ {'200 em ' + str(ms) + ' ms' if codigo == 200 else 'SEM RESPOSTA (codigo ' + str(codigo) + ')'}")
        return 0 if codigo == 200 else SAIDA_ERRO

    def registros(self, amb: Ambiente, n: int) -> int:
        _mostrar_arquivo(amb.registros / "servico.log", n, "servico")
        _mostrar_arquivo(amb.registros / "servidor.log", n, "servidor e agendador")
        return 0

    def controlar(self, amb: Ambiente, acao: str) -> int:
        _exigir_admin(acao)
        if acao in ("parar", "reiniciar"):
            _rodar(["sc.exe", "stop", SERVICO_WINDOWS])
            if not self._esperar_estado("stopped"):
                raise ErroBraia("o servico nao parou em 120 s")
            if acao == "parar":
                eco("servico parado (volta a iniciar junto com a maquina; para impedir: desinstalar)")
                return 0
        desde = time.time()
        if self.situacao() == "running":
            return _confirmar_resposta(amb, 0.0)        # ja estava em execucao
        _exigir(["sc.exe", "start", SERVICO_WINDOWS], "iniciar o servico")
        return _confirmar_resposta(amb, desde)

    def desinstalar(self, amb: Ambiente, apagar: bool) -> int:
        _exigir_admin("desinstalar")
        _rodar(["sc.exe", "stop", SERVICO_WINDOWS])
        self._esperar_estado("stopped")
        _rodar(["sc.exe", "delete", SERVICO_WINDOWS])
        if apagar:
            _apagar(amb.base)
            eco("servico e TODOS os dados removidos")
        else:
            eco(f"servico removido; dados preservados em {amb.base} (reinstalar aproveita)")
        remover_pasta_em_uso(amb.prog, amb.prog.parent)
        eco(f"a pasta do programa ({amb.prog}) foi removida; a entrada no PATH do sistema sai junto "
            "com a desinstalacao feita pelo instalador (install.ps1 -Desinstalar)")
        return 0


# ============================================================================== comum
def _mostrar_arquivo(arquivo: Path, n: int, titulo: str) -> None:
    eco(f"--- {titulo} ({arquivo})")
    try:
        with open(arquivo, encoding="utf-8", errors="replace") as f:
            for linha in f.readlines()[-n:]:
                eco(mascarar(linha.rstrip()))
    except OSError:
        eco("(sem registro ainda, ou sem permissao de leitura: repita com elevacao)")


def _confirmar_resposta(amb: Ambiente, desde: float) -> int:
    porta = amb.porta()
    fim = time.monotonic() + ESPERA_INICIO
    while time.monotonic() < fim:
        if _nosso_servidor_responde(amb, porta, desde):
            eco(f"servico em execucao e respondendo em http://127.0.0.1:{porta}")
            return 0
        time.sleep(2)
    raise ErroBraia(f"o servico nao respondeu em {ESPERA_INICIO} s (veja: {COMANDO} servico registros)", SAIDA_FALHA_INICIO)


def _remover_comandos(amb: Ambiente, pastas: list[Path]) -> None:
    """Remove os comandos publicados pelo instalador, so se apontarem para ESTA instalacao."""
    for pasta in pastas:
        for nome in COMANDOS_PUBLICADOS:
            atalho = pasta / nome
            try:
                if atalho.is_symlink() and str(amb.prog) in os.readlink(atalho):
                    atalho.unlink()
            except OSError:
                pass


def implementacao() -> _Base:
    if SISTEMA == "linux":
        return _Linux()
    if SISTEMA == "macos":
        return _Mac()
    if SISTEMA == "windows":
        return _Windows()
    raise ErroBraia(f"o modo servidor nao existe para este sistema ({SISTEMA}).", SAIDA_REQUISITO)


def executar(amb: Ambiente) -> int:
    """Ponto de entrada do gerenciador de servicos: roda o supervisor com a configuracao do modo servidor."""
    from .supervisor import Supervisor

    conf = amb.ler_config()
    porta = validar_porta(conf.get("porta", amb.porta_padrao))
    if conf.get("motor_de_teste"):
        os.environ["BRAIA_MOTOR_BIN"] = str(conf["motor_de_teste"])
        eco(f"ATENCAO: servico configurado com motor de TESTE ({conf['motor_de_teste']}); nao e uma instalacao de uso real")

    def rodar(parar_evento=None) -> int:
        def pronto(_sup) -> None:
            eco(f"{TITULO} {VERSAO} | modo servidor | iniciou com sucesso em http://127.0.0.1:{porta}")

        try:
            return Supervisor(amb, porta, agendador=bool(conf.get("agendador", True)), enxuto=bool(conf.get("enxuto")),
                              parar_evento=parar_evento, ao_pronto=pronto).executar()
        except ErroBraia as e:
            print(f"ERRO: {e}", file=sys.stderr, flush=True)
            return e.codigo

    if SISTEMA != "windows":
        return rodar()
    from . import winsvc

    amb.registros.mkdir(parents=True, exist_ok=True)
    try:
        registro = open(amb.registros / "servico.log", "a", encoding="utf-8", errors="replace", buffering=1)
    except OSError:
        registro = None
    saidas = sys.stdout, sys.stderr
    if registro is not None:
        sys.stdout = sys.stderr = registro      # como servico nao ha console
    try:
        winsvc.rodar_como_servico(SERVICO_WINDOWS, rodar)
        return 0
    except winsvc.NaoIniciadoPeloSCM:
        sys.stdout, sys.stderr = saidas         # chamado num console: roda em primeiro plano, para diagnostico
        return rodar()
