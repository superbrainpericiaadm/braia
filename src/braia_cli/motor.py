"""O motor da Braia: Hermes Agent na versao fixada, vindo da copia da Braia (superbrainpericiaadm/braia-motor).

O motor nao e congelado no executavel (ele instala dependencias, plugins e skills em tempo de
execucao). O que este modulo faz e o mesmo que o roteiro `braia-servidor.sh` ja homologado:
baixa o instalador oficial NO COMMIT FIXADO, confere o SHA-256 dele contra o valor gravado na
compilacao e o executa apontando para uma pasta propria da Braia.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import threading
import time
from pathlib import Path

from .nucleo import (ARQ, MOTOR, SAIDA_FALHA_MOTOR, SAIDA_INTERROMPIDO, SAIDA_REQUISITO, SISTEMA, Ambiente, ErroBraia,
                     aviso, baixar_https, eco, ler_token, limpar_env_filho, mascarar, sha256_arquivo)

_NOME_INSTALADOR = "install.ps1" if SISTEMA == "windows" else "install.sh"
_REPO_MOTOR = MOTOR["repositorio"].removeprefix("https://github.com/").removesuffix(".git")     # copia fixada da Braia (braia-motor)
URL_INSTALADOR = f"https://raw.githubusercontent.com/{_REPO_MOTOR}/{MOTOR['commit']}/scripts/{_NOME_INSTALADOR}"
_SHA_INSTALADOR = MOTOR["instalador_ps1_sha256" if SISTEMA == "windows" else "instalador_sh_sha256"]


def motor_alternativo() -> Path | None:
    """Motor indicado por BRAIA_MOTOR_BIN (desenvolvimento e testes automatizados do proprio `braia`)."""
    valor = os.environ.get("BRAIA_MOTOR_BIN")
    return Path(valor) if valor else None


def caminho_bin(amb: Ambiente) -> Path | None:
    alt = motor_alternativo()
    if alt:
        return alt if alt.is_file() else None
    if SISTEMA == "windows":
        candidatos = [amb.hh / "bin" / n for n in ("hermes.exe", "hermes.cmd", "hermes.bat")]
        candidatos += [amb.rt / ".hermes" / "bin" / n for n in ("hermes.exe", "hermes.cmd")]
        candidatos.append(amb.rt / "venv" / "Scripts" / "hermes.exe")
    else:
        candidatos = [amb.rt / ".hermes" / "bin" / "hermes"]
    for c in candidatos:
        if c.is_file():
            return c
    return None


def commit_instalado(amb: Ambiente) -> str:
    """Commit do motor instalado: do marcador que o instalador oficial grava ou do proprio git."""
    try:
        with open(amb.rt / ".hermes-bootstrap-complete", encoding="utf-8-sig") as f:
            valor = str(json.load(f).get("pinnedCommit", "")).strip()
        if valor:
            return valor
    except (OSError, ValueError):
        pass
    try:
        cabeca = (amb.rt / ".git" / "HEAD").read_text(encoding="utf-8").strip()
        if cabeca.startswith("ref:"):
            return (amb.rt / ".git" / cabeca.split(None, 1)[1]).read_text(encoding="utf-8").strip()
        return cabeca
    except OSError:
        return ""


def instalado(amb: Ambiente) -> bool:
    if motor_alternativo():
        return caminho_bin(amb) is not None
    return caminho_bin(amb) is not None and commit_instalado(amb) == MOTOR["commit"]


def falta_biblioteca(nome: str) -> bool:
    """True so quando o proprio sistema informa que a biblioteca nao esta instalada (`ldconfig -p`).
    Sem como perguntar, nao acusa: uma falta inventada impediria uma instalacao que funcionaria."""
    for prog in ("/sbin/ldconfig", "/usr/sbin/ldconfig", "ldconfig"):
        try:
            r = subprocess.run([prog, "-p"], capture_output=True, text=True, timeout=20, env=limpar_env_filho(dict(os.environ)))
        except (OSError, subprocess.SubprocessError):
            continue
        if r.returncode == 0 and "=>" in (r.stdout or ""):
            return nome not in r.stdout
    return False


def requisitos(amb: Ambiente) -> None:
    """Confere o que o instalador do motor precisa. Nao altera nada."""
    faltas = []
    if SISTEMA != "windows":
        for prog, pacote in (("bash", "bash"), ("curl", "curl"), ("git", "git")):
            if not shutil.which(prog):
                faltas.append(f"falta o programa '{prog}' (instale o pacote {pacote})")
    if SISTEMA == "linux" and falta_biblioteca("libatomic.so.1"):
        # Comum em imagens minimas de servidor. O instalador do motor tentaria `sudo apt-get install`, que
        # a conta de um servico nao pode usar: o servico cairia na partida com um erro dificil de ler.
        faltas.append("falta a biblioteca libatomic.so.1, de que o Node do motor precisa "
                      "(Debian/Ubuntu: sudo apt-get install -y libatomic1 | Fedora/RHEL: sudo dnf install -y libatomic)")
    pasta = amb.base
    while not pasta.exists() and pasta != pasta.parent:
        pasta = pasta.parent
    try:
        livre_mb = shutil.disk_usage(pasta).free // (1 << 20)
        if livre_mb < 6000:
            faltas.append(f"disco livre insuficiente em {pasta}: {livre_mb} MB (minimo 6 GB; recomendado 8 GB)")
    except OSError:
        pass
    if faltas:
        raise ErroBraia("requisitos nao atendidos; nada foi instalado:\n  - " + "\n  - ".join(faltas), SAIDA_REQUISITO)


def env_motor(amb: Ambiente, com_token: bool = True) -> dict:
    env = limpar_env_filho(dict(os.environ))
    env["HERMES_HOME"] = str(amb.hh)
    # O motor permite um servidor e um agendador por usuario do sistema, controlados por uma pasta
    # de travas na pasta pessoal. Pasta de travas propria: a Braia convive com um Hermes da pessoa.
    env["HERMES_GATEWAY_LOCK_DIR"] = str(amb.travas)
    env.pop("HERMES_DASHBOARD_SESSION_TOKEN", None)
    if com_token:
        token = ler_token(amb)
        if token:
            env["HERMES_DASHBOARD_SESSION_TOKEN"] = token     # vai pelo ambiente, nunca pela linha de comando
    return env


def comando(amb: Ambiente, *args: str) -> list[str]:
    binario = caminho_bin(amb)
    if binario is None:
        raise ErroBraia("o motor ainda nao esta instalado; rode: braia preparar", SAIDA_FALHA_MOTOR)
    return [str(binario), *args]


def _ler_path_usuario() -> str | None:
    try:
        import winreg

        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment") as k:
            return str(winreg.QueryValueEx(k, "Path")[0])
    except OSError:
        return None


def _separar_path(valor: str, amb: Ambiente) -> tuple[list[str], list[str]]:
    """Entradas do PATH em (mantidas, do motor). Do motor e tudo o que aponta para dentro da pasta
    do motor da Braia (o HERMES_HOME dela)."""
    raiz = os.path.normcase(os.path.normpath(str(amb.hh)))
    mantidas: list[str] = []
    do_motor: list[str] = []
    for entrada in valor.split(";"):
        if not entrada.strip():
            continue
        alvo = os.path.normcase(os.path.normpath(os.path.expandvars(entrada.strip().strip('"'))))
        (do_motor if alvo == raiz or alvo.startswith(raiz + os.sep) else mantidas).append(entrada)
    return mantidas, do_motor


def _avisar_mudanca_de_ambiente() -> None:
    """Avisa o Windows de que o ambiente mudou, para os proximos terminais ja abrirem com o PATH certo."""
    try:
        import ctypes

        ctypes.windll.user32.SendMessageTimeoutW(0xFFFF, 0x1A, 0, "Environment", 0x0002, 5000, None)  # type: ignore[attr-defined]
    except Exception:
        pass


def conter_path_usuario(amb: Ambiente, referencia: str | None = None) -> bool:
    """Windows: tira do PATH do usuario o que aponta para a pasta do motor. True se tirou algo.

    O instalador oficial registra a pasta do comando `hermes` do motor no INICIO do PATH do usuario,
    e o proprio motor repete isso toda vez que sincroniza as dependencias (na partida do servidor e
    em comandos como `hermes model`); no Windows ele nao tem opcao para desligar. Na Braia isso
    faria o `hermes` de um terminal novo passar a ser o motor da Braia, no lugar do Hermes que a
    pessoa ja tenha. `referencia` e o PATH visto antes de o motor mexer: se o que sobra tem as
    mesmas entradas, ele volta identico (o motor regrava o valor sem as entradas vazias).
    """
    if SISTEMA != "windows":
        return False
    try:
        import winreg

        atual = _ler_path_usuario()
        if atual is None or not _separar_path(atual, amb)[1]:
            return False
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment", 0, winreg.KEY_SET_VALUE | winreg.KEY_QUERY_VALUE) as k:
            valor, tipo = winreg.QueryValueEx(k, "Path")
            mantidas, do_motor = _separar_path(str(valor), amb)
            if not do_motor:
                return False
            novo = ";".join(mantidas)
            if referencia is not None and _separar_path(referencia, amb) == (mantidas, []):
                novo = referencia
            if tipo not in (winreg.REG_SZ, winreg.REG_EXPAND_SZ):
                tipo = winreg.REG_EXPAND_SZ
            winreg.SetValueEx(k, "Path", 0, tipo, novo)
        _avisar_mudanca_de_ambiente()
        return True
    except Exception as e:      # nunca derruba a Braia por causa disto
        aviso(f"nao foi possivel conferir o PATH do usuario: {e}")
        return False


class GuardaDoPath:
    """Windows: enquanto o motor roda, a pasta dele nao fica no PATH do usuario.

    O motor recoloca a propria pasta no PATH quando quer (ver `conter_path_usuario`), entao conferir
    uma vez so, depois de instalar, nao basta: a primeira instalacao real mostrou a pasta de volta
    logo apos a partida do servidor. A guarda confere a cada 2 s nos primeiros 5 minutos (e a
    sincronizacao do motor acontece na partida) e depois a cada 20 s; ao sair, confere uma ultima vez.
    """

    def __init__(self, amb: Ambiente, ao_retirar=None):
        self.amb = amb
        self.ao_retirar = ao_retirar
        self.retiradas = 0
        self._fim = threading.Event()
        self._fio: threading.Thread | None = None
        self._referencia: str | None = None

    def conferir(self) -> None:
        atual = _ler_path_usuario()
        if atual is None:
            return
        if not _separar_path(atual, self.amb)[1]:
            self._referencia = atual        # PATH sem nada do motor: e para este valor que se volta
            return
        if conter_path_usuario(self.amb, self._referencia):
            self.retiradas += 1
            if self.ao_retirar:
                try:
                    self.ao_retirar()
                except Exception:
                    pass

    def _rodar(self) -> None:
        inicio = time.monotonic()
        while not self._fim.wait(2.0 if time.monotonic() - inicio < 300 else 20.0):
            self.conferir()

    def __enter__(self) -> "GuardaDoPath":
        if SISTEMA == "windows" and self._fio is None:
            self.conferir()
            self._fio = threading.Thread(target=self._rodar, daemon=True)
            self._fio.start()
        return self

    def __exit__(self, *_exc) -> bool:
        if self._fio is not None:
            self._fim.set()
            self._fio.join(5)
            self._fio = None
            self.conferir()
        return False


def causa_conhecida(registro: Path) -> str:
    """Explicacao para uma falha de instalacao do motor que ja foi vista e tem causa conhecida; senao, vazio."""
    try:
        texto = registro.read_text(encoding="utf-8", errors="replace")[-200_000:]
    except OSError:
        return ""
    if "maturin" in texto and ("cargo" in texto or "rustc" in texto) and "Failed to build" in texto:
        return (f"\n\n  CAUSA: neste sistema ({SISTEMA}-{ARQ}) uma dependencia do motor nao tem pacote pronto e precisaria ser "
                "compilada (exige o conjunto de ferramentas Rust). Visto no macOS com processador Intel, com a dependencia "
                "`cryptography`.\n  Esta versao da Braia nao tem suporte ao modo LOCAL neste sistema. Alternativa: o modo VPS, "
                "em que o motor roda no seu servidor e este computador so abre a interface.")
    return ""


def instalar(amb: Ambiente, enxuto: bool = False, cancelado=lambda: False) -> int:
    """Instala o motor na versao fixada. Devolve os segundos gastos. Erro -> ErroBraia(21)."""
    if motor_alternativo():
        raise ErroBraia(f"BRAIA_MOTOR_BIN aponta para um arquivo que nao existe: {motor_alternativo()}", SAIDA_FALHA_MOTOR)
    for pasta in (amb.base, amb.hh, amb.registros, amb.casa_inst):
        pasta.mkdir(parents=True, exist_ok=True)
    instalador = amb.casa_inst / ("install-hermes" + (".ps1" if SISTEMA == "windows" else ".sh"))
    eco(f"  baixando o instalador oficial do motor ({MOTOR['nome']} {MOTOR['versao']}, commit {MOTOR['commit'][:12]})")
    baixar_https(URL_INSTALADOR, instalador)
    obtido = sha256_arquivo(instalador)
    if obtido != _SHA_INSTALADOR:
        instalador.unlink(missing_ok=True)
        raise ErroBraia("o instalador do motor nao confere com o SHA-256 fixado nesta versao da Braia "
                        f"(esperado {_SHA_INSTALADOR[:16]}..., obtido {obtido[:16]}...); nada foi instalado", SAIDA_FALHA_MOTOR)
    eco(f"  instalador conferido (sha256 {obtido[:16]}...)")

    c = MOTOR["commit"]
    env = limpar_env_filho(dict(os.environ))
    env["HERMES_REPO_URL"] = MOTOR["repositorio"] + ".git"     # o motor vem da copia fixada da Braia, nao do repositorio oficial
    for nome in ("BRAIA_GITHUB_TOKEN", "GH_TOKEN", "GITHUB_TOKEN"):
        env.pop(nome, None)     # credencial de download da Braia: o instalador do motor nao precisa dela
    if SISTEMA == "windows":
        cmd = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(instalador), "-Branch", MOTOR["ramo"], "-Commit", c,
               "-HermesHome", str(amb.hh), "-InstallDir", str(amb.rt), "-NonInteractive"]
        if enxuto:
            cmd += ["-SkipBrowser", "-SkipComputerUse"]
    else:
        cmd = ["bash", str(instalador), "--branch", MOTOR["ramo"], "--commit", c, "--hermes-home", str(amb.hh), "--dir", str(amb.rt),
               "--skip-setup", "--non-interactive"]
        if enxuto:
            cmd += ["--skip-browser", "--skip-computer-use"]
        if amb.modo == "local":
            # O instalador oficial ajusta o PATH nos arquivos de inicializacao do terminal e publica
            # comandos em ~/.local/bin. Com HOME proprio so durante a instalacao, isso fica contido na
            # pasta da Braia e os arquivos da pessoa ficam intactos (medido na Braia Local).
            env["HOME"] = str(amb.casa_inst)
    registro = amb.registros / "instalacao-motor.log"
    eco(f"  instalando o motor (primeira vez: varios minutos e cerca de 3 GB; registro em {registro})")
    path_antes = _ler_path_usuario() if SISTEMA == "windows" else None
    t0 = time.monotonic()
    ultima = {"linha": ""}
    with open(registro, "w", encoding="utf-8", errors="replace") as log:
        try:
            proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    env=env, cwd=str(amb.casa_inst), text=True, encoding="utf-8", errors="replace")
        except OSError as e:
            raise ErroBraia(f"nao foi possivel executar o instalador do motor: {e}", SAIDA_FALHA_MOTOR)

        def bombear() -> None:
            assert proc.stdout is not None
            for linha in proc.stdout:
                limpa = mascarar(linha.rstrip())
                log.write(limpa + "\n")
                log.flush()
                if limpa.strip():
                    ultima["linha"] = limpa.strip()

        leitor = threading.Thread(target=bombear, daemon=True)
        leitor.start()
        proximo = 20.0
        while proc.poll() is None:
            if cancelado():
                proc.kill()
                proc.wait()
                leitor.join(5)
                raise ErroBraia("instalacao do motor interrompida; rode de novo para continuar", SAIDA_INTERROMPIDO)
            decorrido = time.monotonic() - t0
            if decorrido >= proximo:
                eco(f"  ... {int(decorrido)} s  {_para_tela(ultima['linha'])[:90]}")
                proximo += 30.0
            time.sleep(0.5)
        leitor.join(10)
    if SISTEMA == "windows" and conter_path_usuario(amb, path_antes):
        eco("  PATH do usuario preservado (a pasta do motor nao fica no PATH)")
    segundos = int(time.monotonic() - t0)
    if proc.returncode != 0 or not instalado(amb):
        cauda = _cauda(registro, 15)
        raise ErroBraia(f"a instalacao do motor falhou (codigo {proc.returncode}); ultimas linhas de {registro}:\n{cauda}"
                        + causa_conhecida(registro), SAIDA_FALHA_MOTOR)
    eco(f"  motor instalado em {segundos} s")
    return segundos


def _para_tela(linha: str) -> str:
    """Linha do instalador do motor para a tela de progresso, so com ASCII.

    O instalador oficial usa setas, vistos e reticencias; com a saida redirecionada num Windows de
    outra pagina de codigo eles viravam "?" e letras acentuadas soltas (visto na primeira instalacao
    real). O registro em arquivo continua com o texto original.
    """
    return " ".join("".join(c if " " <= c <= "~" else " " for c in linha).split())


def _cauda(arquivo: Path, n: int) -> str:
    try:
        with open(arquivo, encoding="utf-8", errors="replace") as f:
            linhas = f.readlines()[-n:]
        return "".join("    " + mascarar(linha) for linha in linhas).rstrip()
    except OSError:
        return "    (registro indisponivel)"


def cli(amb: Ambiente, args: list[str], capturar: bool = False, limite: float | None = None):
    """Roda um comando do motor com o ambiente da Braia. Sem capturar: ligado ao terminal."""
    cmd = comando(amb, *args)
    amb.travas.mkdir(parents=True, exist_ok=True)
    with GuardaDoPath(amb):         # qualquer comando do motor pode recolocar a pasta dele no PATH
        if capturar:
            return subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8",
                                  errors="replace", env=env_motor(amb, com_token=False), cwd=str(amb.base), timeout=limite)
        return subprocess.run(cmd, env=env_motor(amb, com_token=False), cwd=str(amb.base))


def provisionar_padrao(amb: Ambiente) -> None:
    """Provisionamento padrao do produto: UM perfil (o "default") com UM bot chamado Braia.

    Roda uma vez por instalacao (marca em HERMES_HOME). Se o perfil padrao ja tem nome (a pessoa
    ou uma instalacao anterior o nomeou), o nome e preservado e so a marca e gravada.
    """
    if amb.marca_padrao.exists() or motor_alternativo():
        return
    perfil = amb.hh / "profile.yaml"
    if not perfil.exists():
        try:
            cli(amb, ["profile", "rename", "default", "Braia"], capturar=True, limite=180)
        except (subprocess.SubprocessError, OSError, ErroBraia):
            pass
        try:
            ok = "display_name: Braia" in perfil.read_text(encoding="utf-8")
        except OSError:
            ok = False
        if not ok:
            aviso("nao foi possivel nomear o bot padrao como Braia (o motor segue funcionando com o nome padrao)")
            return
    try:
        amb.marca_padrao.write_text(time.strftime("%Y-%m-%dT%H:%M:%SZ\n", time.gmtime()), encoding="utf-8")
    except OSError:
        pass


def provedor_configurado(amb: Ambiente) -> bool | None:
    """Ha algum provedor de IA conectado? None quando nao deu para saber."""
    if motor_alternativo():
        return None
    try:
        r = cli(amb, ["auth", "list"], capturar=True, limite=90)
    except (subprocess.SubprocessError, OSError, ErroBraia):
        return None
    if r.returncode != 0:
        return None
    return bool((r.stdout or "").strip())


def remover_atalhos(amb: Ambiente) -> None:
    """O motor publica `hermes`, `hermes-acp` e `hermes-agent` em ~/.local/bin na primeira execucao,
    quando ainda nao existem. Na remocao saem so os que apontam para ESTA instalacao."""
    if SISTEMA == "windows":
        return
    for nome in ("hermes", "hermes-acp", "hermes-agent"):
        atalho = Path.home() / ".local" / "bin" / nome
        try:
            if atalho.is_file() and (str(amb.rt) + "/") in atalho.read_text(encoding="utf-8", errors="replace"):
                atalho.unlink()
        except OSError:
            pass
