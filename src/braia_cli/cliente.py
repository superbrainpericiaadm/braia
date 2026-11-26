"""O computador do cliente: modo de uso (LOCAL ou VPS), aplicativo de mesa, atalho e abertura.

LOCAL  motor, agendador, dados e interface neste computador. Nada desta instalacao roda em outro
       lugar: com o computador desligado ou suspenso a Braia esta parada, e na proxima abertura
       ela continua do que ficou gravado (sessoes, historico, agendamentos).
VPS    motor, agendador, filas e dados na VPS do cliente (servico do sistema, ver servico.py).
       Este computador e so o ponto de acesso: abre a interface por um tunel SSH. Fechar a
       interface, o tunel ou o computador nao para o que roda no servidor.

O modo fica gravado em <config>/cliente.json; reinstalar e atualizar preservam.
"""
from __future__ import annotations

import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

from .nucleo import (APLICATIVO, ARQ, COMANDO, COMANDOS_PUBLICADOS, CONGELADO, MARCA, PORTA_TUNEL, SAIDA_ERRO, SAIDA_FALHA_INICIO,
                     SAIDA_REQUISITO, SAIDA_USO, SISTEMA, TITULO, VERSAO, Ambiente, ErroBraia, aviso, eco, em_execucao,
                     gravar_atomico, ler_execucao, ler_token, limpar_env_filho, mascarar, porta_em_uso, recurso,
                     sha256_arquivo, sonda)

NOME_ATALHO = "Braia"
ROTULO_LOCAL = "Braia LOCAL (este computador)"
PASTA_DADOS_APP = "BraiaTestes-braia-testes"       # pasta de dados do aplicativo de mesa (marca de testes)


# ------------------------------------------------------------------------------ modo gravado
def arquivo_cliente(amb: Ambiente) -> Path:
    return amb.conf / "cliente.json"


def ler_cliente(amb: Ambiente) -> dict:
    try:
        with open(arquivo_cliente(amb), encoding="utf-8") as f:
            dados = json.load(f)
        return dados if isinstance(dados, dict) else {}
    except (OSError, ValueError):
        return {}


def gravar_cliente(amb: Ambiente, dados: dict) -> None:
    gravar_atomico(arquivo_cliente(amb), json.dumps(dados, indent=2, ensure_ascii=False) + "\n", 0o600)


def modo_atual(amb: Ambiente) -> str:
    """'local' ou 'vps'. Uma instalacao anterior a 0.4.0 (sem cliente.json) e local."""
    modo = str(ler_cliente(amb).get("modo") or "local")
    return modo if modo in ("local", "vps") else "local"


def rotulo_vps(v: dict) -> str:
    return f"Braia VPS ({v.get('usuario') + '@' if v.get('usuario') else ''}{v.get('host') or v.get('destino', '?')})"


# ------------------------------------------------------------------------------ terminal de verdade
def _console_windows() -> bool:
    try:
        import ctypes
        import msvcrt

        k = ctypes.windll.kernel32
        k.GetConsoleWindow.restype = ctypes.c_void_p
        if not k.GetConsoleWindow():
            # Console sem janela: o processo foi criado oculto por uma automacao. A entrada ainda e um
            # "console", mas nao ha ninguem para responder; perguntar ali e esperar para sempre.
            return False
        modo = ctypes.c_ulong()
        return bool(k.GetConsoleMode(msvcrt.get_osfhandle(sys.stdin.fileno()), ctypes.byref(modo)))
    except Exception:
        return False


def interativo() -> bool:
    """Ha uma pessoa num terminal de verdade? O instalador chega por `curl | bash`: a entrada padrao
    e o proprio roteiro, entao as perguntas nunca sao lidas dela, e sim do terminal."""
    if os.environ.get("BRAIA_NAO_INTERATIVO") == "1":
        return False
    if SISTEMA == "windows":
        return _console_windows()
    try:
        with open("/dev/tty", "r+b", buffering=0):
            return True
    except OSError:
        return False


def perguntar(texto: str, oculto: bool = False) -> str:
    """Le uma resposta do terminal (nunca da entrada padrao). Oculto: nada aparece na tela."""
    if not interativo():
        raise ErroBraia("esta etapa precisa de uma resposta e nao ha terminal interativo; informe o valor por parametro.", SAIDA_USO)
    if oculto:
        import getpass

        return getpass.getpass(texto).strip()       # le do terminal (/dev/tty ou console), sem eco
    if SISTEMA == "windows":
        sys.stdout.write(texto)
        sys.stdout.flush()
        return sys.stdin.readline().strip()
    # O terminal nao e um arquivo com posicao: aberto em modo de texto para ler e escrever ("r+"), o
    # Python recusa ("not seekable"). Le-se e escreve-se direto no descritor, um byte por vez, para
    # nao consumir o que a pessoa digitar para a pergunta seguinte.
    fd = os.open("/dev/tty", os.O_RDWR | getattr(os, "O_NOCTTY", 0))
    try:
        os.write(fd, texto.encode("utf-8", "replace"))
        lido = bytearray()
        while True:
            b = os.read(fd, 1)
            if not b or b == b"\n":
                break
            lido += b
        return lido.decode("utf-8", "replace").strip()
    finally:
        os.close(fd)


def confirmar(texto: str, padrao: bool = False) -> bool:
    resposta = perguntar(f"{texto} [{'S/n' if padrao else 's/N'}] ").lower()
    if not resposta:
        return padrao
    return resposta[0] in ("s", "y")


def _entrada_do_terminal():
    """Entrada para um programa interativo lancado por nos (ssh pedindo senha, fluxo do provedor)."""
    if SISTEMA == "windows":
        return None                 # herda o console
    try:
        return open("/dev/tty", "rb")
    except OSError:
        return subprocess.DEVNULL


# ------------------------------------------------------------------------------ este executavel
def proprio(*args: str) -> list[str]:
    if CONGELADO:
        return [sys.executable, *args]
    return [sys.executable, "-m", "braia_cli", *args]


def env_proprio() -> dict:
    env = limpar_env_filho(dict(os.environ))
    env["PYINSTALLER_RESET_ENVIRONMENT"] = "1"      # nova instancia independente do executavel de arquivo unico
    if not CONGELADO:
        fonte = str(Path(__file__).resolve().parents[1])
        env["PYTHONPATH"] = fonte + (os.pathsep + env["PYTHONPATH"] if env.get("PYTHONPATH") else "")
    return env


def executavel_instalado(amb: Ambiente) -> Path:
    """Alvo dos atalhos: o executavel no lugar fixo da instalacao (nao o de uma pasta temporaria)."""
    alvo = amb.executavel
    if alvo.is_file():
        return alvo
    return Path(sys.executable)


def lancar_solto(cmd: list[str], registro: Path, env: dict | None = None) -> subprocess.Popen:
    """Inicia um processo que continua depois que este termina e que o terminal fecha, sem janela."""
    registro.parent.mkdir(parents=True, exist_ok=True)
    with open(registro, "ab") as saida:
        opcoes: dict = dict(stdin=subprocess.DEVNULL, stdout=saida, stderr=subprocess.STDOUT, env=env or env_proprio(),
                            close_fds=True)
        if SISTEMA != "windows":
            return subprocess.Popen(cmd, start_new_session=True, **opcoes)
        sem_janela, novo_grupo, fora_do_job = 0x08000000, 0x00000200, 0x01000000
        ultimo: OSError | None = None
        for marcas in (sem_janela | novo_grupo | fora_do_job, sem_janela | novo_grupo):
            try:
                return subprocess.Popen(cmd, creationflags=marcas, **opcoes)
            except OSError as e:        # sem permissao para sair do job de quem chamou: fica dentro dele
                ultimo = e
        raise ErroBraia(f"nao foi possivel iniciar em segundo plano: {ultimo}", SAIDA_FALHA_INICIO)


def notificar(texto: str) -> None:
    """Aviso da area de trabalho, quando o comando veio de um atalho sem terminal (Linux e macOS)."""
    try:
        if SISTEMA == "linux" and shutil.which("notify-send"):
            subprocess.run(["notify-send", "-a", NOME_ATALHO, "-i", str(recurso("braia.png")), NOME_ATALHO, texto],
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
        elif SISTEMA == "macos":
            limpo = texto.replace("\\", " ").replace('"', "'")
            subprocess.run(["osascript", "-e", f'display notification "{limpo}" with title "{NOME_ATALHO}"'],
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
    except (OSError, subprocess.SubprocessError):
        pass


# ------------------------------------------------------------------------------ LOCAL em segundo plano
def _cauda(arquivo: Path, n: int = 12) -> str:
    try:
        with open(arquivo, encoding="utf-8", errors="replace") as f:
            return "".join("    " + mascarar(linha) for linha in f.readlines()[-n:]).rstrip()
    except OSError:
        return "    (sem registro)"


def iniciar_em_segundo_plano(amb: Ambiente, porta: int | None = None, enxuto: bool = False, sem_agendador: bool = False,
                             mostrar: bool = True) -> int:
    """Modo LOCAL: inicia o motor desta instalacao sem prender o terminal e espera ele responder.

    Devolve a porta. O processo iniciado e o mesmo `braia iniciar` do primeiro plano (supervisor,
    trava, registro); quem o encerra e `braia parar`, o desligamento da sessao ou do computador.
    """
    from . import motor, servico

    if em_execucao(amb):
        ex = ler_execucao(amb)
        em_uso = int(ex.get("porta") or amb.porta())
        if sonda(em_uso, ler_token(amb), limite=4)[0] == 200:
            return em_uso
        # iniciando (ou instalando o motor) por outra chamada: espera a mesma partida
        return _esperar_partida(amb, em_uso, time.time() - 3600, None, motor.instalado(amb), mostrar)
    porta = amb.porta(porta)
    cmd = proprio("iniciar", "--porta", str(porta))
    if enxuto:
        cmd.append("--enxuto")
    if sem_agendador:
        cmd.append("--sem-agendador")
    registro = amb.registros / "partida.log"
    try:
        registro.parent.mkdir(parents=True, exist_ok=True)
        registro.write_text("", encoding="utf-8")       # so a partida atual
    except OSError:
        pass
    tinha_motor = motor.instalado(amb)
    if not tinha_motor:
        motor.requisitos(amb)       # falta de git ou de disco aparece aqui, na tela, antes de iniciar
    desde = time.time()
    proc = lancar_solto(cmd, registro)
    _ = servico     # (importado para a espera abaixo)
    return _esperar_partida(amb, porta, desde, proc, tinha_motor, mostrar)


def _esperar_partida(amb: Ambiente, porta: int, desde: float, proc, tinha_motor: bool, mostrar: bool) -> int:
    from . import servico
    from .supervisor import ESPERA_INICIO

    limite = (ESPERA_INICIO + 90) if tinha_motor else servico.ESPERA_MOTOR
    if mostrar and not tinha_motor:
        eco("  primeira partida: instalando o motor (varios minutos; cerca de 3 GB). Pode acompanhar aqui.")
    t0 = time.monotonic()
    proximo = 20.0
    while time.monotonic() - t0 < limite:
        if servico._nosso_servidor_responde(amb, porta, desde):
            return porta
        if proc is not None and proc.poll() is not None:
            codigo = proc.returncode
            raise ErroBraia(f"a Braia nao iniciou (codigo {codigo}); registro da partida ({amb.registros / 'partida.log'}):\n"
                            + _cauda(amb.registros / "partida.log"), codigo if codigo not in (0, None) else SAIDA_FALHA_INICIO)
        if proc is None and not em_execucao(amb):
            raise ErroBraia("a Braia que estava iniciando encerrou antes de responder; tente de novo.", SAIDA_FALHA_INICIO)
        decorrido = time.monotonic() - t0
        if mostrar and decorrido >= proximo:
            linha = servico._ultima_linha(amb.registros / ("instalacao-motor.log" if not tinha_motor else "partida.log"))
            eco(f"  ... {int(decorrido)} s  {linha}")
            proximo += 30.0
        time.sleep(1.5)
    raise ErroBraia(f"a Braia nao respondeu em {limite} s; veja: {COMANDO} registros", SAIDA_FALHA_INICIO)


# ------------------------------------------------------------------------------ aplicativo de mesa
def app_entrada() -> dict | None:
    """Arquivo do aplicativo de mesa (interface com a identidade Braia) para ESTE sistema e arquitetura."""
    return (APLICATIVO.get("arquivos") or {}).get(f"{SISTEMA}-{ARQ}")


def pasta_do_app(amb: Ambiente) -> Path:
    return amb.base / "app"


def portatil() -> bool:
    """Instalacao em pasta propria (BRAIA_BASE): bancada de testes ou uso portatil. Ela nunca usa o
    aplicativo de mesa, os dados do aplicativo nem a area de trabalho da pessoa: so o que estiver
    dentro da propria pasta ou o que for indicado por BRAIA_APP_EXE, BRAIA_APP_DADOS e BRAIA_ATALHOS_EM."""
    return bool(os.environ.get("BRAIA_BASE"))


def app_executavel(amb: Ambiente) -> Path | None:
    """Caminho do aplicativo instalado, ou None. So procura nos lugares desta marca de testes."""
    if os.environ.get("BRAIA_APP_EXE"):
        alvo = Path(os.environ["BRAIA_APP_EXE"])
        return alvo if alvo.exists() else None
    if portatil():
        return None
    if SISTEMA == "windows":
        candidatos = [Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local") / "Programs" / "BraiaTestes" / "Braia.exe"]
    elif SISTEMA == "macos":
        candidatos = [pasta_do_app(amb) / "Braia.app"]
    else:
        candidatos = [pasta_do_app(amb) / "Braia.AppImage"]
    for c in candidatos:
        if c.exists():
            return c
    return None


def pasta_de_dados_do_app() -> Path:
    nome = os.environ.get("BRAIA_APP_DADOS_NOME", PASTA_DADOS_APP)
    if os.environ.get("BRAIA_APP_DADOS"):
        return Path(os.environ["BRAIA_APP_DADOS"])
    if portatil():
        return Path(os.environ["BRAIA_BASE"]) / "app-dados"
    if SISTEMA == "windows":
        return Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming") / nome
    if SISTEMA == "macos":
        return Path.home() / "Library" / "Application Support" / nome
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / nome


def gravar_conexao_do_app(url: str, token: str, rotulo: str) -> bool:
    """Aponta o aplicativo de mesa para o servidor desta instalacao. True se o arquivo mudou.

    Conexoes que a pessoa tenha criado no aplicativo sao guardadas ao lado antes de qualquer troca;
    as que a propria Braia gravou (mesmo endereco local) sao simplesmente substituidas.
    """
    pasta = pasta_de_dados_do_app()
    arq = pasta / "connection.json"
    dados = {"mode": "remote", "remote": {"url": url, "label": rotulo, "authMode": "token",
                                          "token": {"encoding": "plain", "value": token}}, "profiles": {}}
    try:
        atual = json.loads(arq.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        atual = None
    if isinstance(atual, dict) and atual.get("remote") == dados["remote"] and atual.get("mode") == "remote":
        return False
    pasta.mkdir(parents=True, exist_ok=True)
    carimbo = time.strftime("%Y%m%d-%H%M%S")
    nossas = ('"Braia Local"', '"Braia LOCAL', '"Braia VPS')
    for f in (arq, pasta / "connections.json"):
        if not f.is_file():
            continue
        texto = f.read_text(encoding="utf-8", errors="replace")
        if any(n in texto for n in nossas) and "127.0.0.1" in texto:
            continue        # conexao antiga gravada pela propria Braia: nao serve mais e nao e guardada
        shutil.copy2(f, f.with_name(f"{f.name}.antes-da-braia-{carimbo}"))
    (pasta / "connections.json").unlink(missing_ok=True)
    gravar_atomico(arq, json.dumps(dados, indent=2) + "\n", 0o600)
    return True


def _baixar_da_release(tag: str, nome: str, destino: Path) -> str:
    """Baixa um arquivo de uma release do repositorio, so por HTTPS. Devolve de onde veio."""
    from . import baixar

    return baixar.da_release(tag, nome, destino)


def app_instalar(amb: Ambiente, forcar: bool = False) -> Path | None:
    """Instala o aplicativo de mesa deste sistema, conferindo o SHA-256 fixado nesta versao da Braia.

    Sem administrador: instalador por usuario no Windows; pacote dentro da pasta da Braia no Linux
    e no macOS. Devolve o caminho do aplicativo, ou None quando nao ha aplicativo para este sistema.
    """
    entrada = app_entrada()
    if not entrada:
        return None
    marca = pasta_do_app(amb) / "versao.json"
    instalado = app_executavel(amb)
    if instalado and not forcar:
        try:
            if json.loads(marca.read_text(encoding="utf-8")).get("sha256") == entrada["sha256"]:
                return instalado
        except (OSError, ValueError):
            pass        # instalado por uma versao anterior do instalador (sem marca): instala a versao fixada por cima
    tmp = pasta_do_app(amb) / ".baixando"
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True, exist_ok=True)
    arquivo = tmp / entrada["arquivo"]
    try:
        eco(f"  aplicativo de mesa ...... baixando {entrada['arquivo']}")
        origem = _baixar_da_release(APLICATIVO["tag"], entrada["arquivo"], arquivo)
        obtido = sha256_arquivo(arquivo)
        if obtido != entrada["sha256"]:
            raise ErroBraia("o aplicativo baixado NAO confere com o SHA-256 fixado nesta versao da Braia "
                            f"(esperado {entrada['sha256'][:16]}..., obtido {obtido[:16]}...; origem: {origem}). "
                            "O arquivo foi descartado.", 31)
        if instalado is not None and app_fechar(amb):
            eco("  aplicativo de mesa ...... estava aberto: fechado para a troca de versao")
        if SISTEMA == "windows":
            # Instalador NSIS por usuario, em silencio. --no-desktop-shortcut nao existe: o atalho e nosso (atalho_criar).
            r = subprocess.run([str(arquivo), "/S"], stdin=subprocess.DEVNULL, timeout=900)
            alvo = app_executavel(amb)
            if r.returncode != 0 or alvo is None:
                raise ErroBraia(f"o instalador do aplicativo terminou com codigo {r.returncode}")
        elif SISTEMA == "macos":
            destino = pasta_do_app(amb) / "Braia.app"
            novo = tmp / "extraido"
            r = subprocess.run(["ditto", "-x", "-k", str(arquivo), str(novo)], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=600)
            achado = next(iter(sorted(novo.glob("*.app"))), None) if r.returncode == 0 else None
            if achado is None:
                raise ErroBraia(f"nao foi possivel extrair o aplicativo: {(r.stderr or '').strip()[-300:] or 'pacote sem .app'}")
            shutil.rmtree(destino, ignore_errors=True)
            os.replace(achado, destino)
            alvo = destino
        else:
            destino = pasta_do_app(amb) / "Braia.AppImage"
            os.chmod(arquivo, 0o755)
            os.replace(arquivo, destino)
            alvo = destino
        gravar_atomico(marca, json.dumps({"versao": APLICATIVO.get("versao"), "arquivo": entrada["arquivo"],
                                          "sha256": entrada["sha256"], "origem": origem}) + "\n")
        return alvo
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def app_remover(amb: Ambiente) -> None:
    """Tira o aplicativo de mesa instalado pela Braia (os dados do aplicativo nao sao tocados aqui)."""
    app_fechar(amb)
    if SISTEMA == "windows" and not portatil():
        desinstalador = Path(os.environ.get("LOCALAPPDATA") or "") / "Programs" / "BraiaTestes" / "Uninstall Braia.exe"
        if desinstalador.is_file():
            try:
                subprocess.run([str(desinstalador), "/S"], stdin=subprocess.DEVNULL, timeout=300)
            except (OSError, subprocess.SubprocessError):
                pass
    shutil.rmtree(pasta_do_app(amb), ignore_errors=True)


def app_em_execucao(amb: Ambiente) -> bool:
    alvo = app_executavel(amb)
    if alvo is None:
        return False
    try:
        if SISTEMA == "windows":
            r = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
                                "@(Get-Process -Name Braia -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $env:BRAIA_ALVO }).Count"],
                               stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30,
                               env={**os.environ, "BRAIA_ALVO": str(alvo)})
            return r.stdout.strip() not in ("", "0")
        r = subprocess.run(["pgrep", "-f", str(alvo)], stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=15)
        return r.returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def _processos_do_app(alvo: Path) -> list[int]:
    """Processos DESTE usuario que pertencem ao aplicativo de mesa desta instalacao (Linux e macOS)."""
    eu = os.getuid()
    pids: set[int] = set()
    try:
        r = subprocess.run(["pgrep", "-u", str(eu), "-f", str(alvo)], stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, timeout=15)
        pids.update(int(x) for x in r.stdout.split() if x.isdigit())
    except (OSError, subprocess.SubprocessError):
        pass
    if SISTEMA == "linux":
        # O AppImage troca o proprio comando pelo do programa montado; o que identifica os processos do
        # aplicativo e a variavel APPIMAGE, que o inicializador define com o caminho deste arquivo.
        marca = b"\0APPIMAGE=" + os.fsencode(str(alvo)) + b"\0"
        for p in Path("/proc").iterdir():
            if not p.name.isdigit():
                continue
            try:
                if p.stat().st_uid == eu and marca in b"\0" + (p / "environ").read_bytes() + b"\0":
                    pids.add(int(p.name))
            except OSError:
                continue
    # Nunca este processo nem quem o chamou (um terminal aberto de dentro do aplicativo, por exemplo).
    pid = os.getpid()
    for _ in range(64):
        pids.discard(pid)
        try:
            if SISTEMA == "linux":
                pid = int(Path(f"/proc/{pid}/stat").read_text(encoding="ascii", errors="replace").rsplit(")", 1)[1].split()[1])
            else:
                pid = int(subprocess.run(["ps", "-o", "ppid=", "-p", str(pid)], stdin=subprocess.DEVNULL,
                                         capture_output=True, text=True, timeout=10).stdout.strip() or 0)
        except (OSError, ValueError, IndexError, subprocess.SubprocessError):
            break
        if pid <= 1:
            break
    return sorted(pids)


def app_fechar(amb: Ambiente, espera: float = 10.0) -> bool:
    """Fecha o aplicativo de mesa DESTA instalacao, se estiver aberto. True se havia o que fechar.

    So os processos do proprio aplicativo (pelo caminho do executavel): o motor, o tunel e outros
    aplicativos ficam como estao. Em instalacao portatil ou de bancada nao faz nada."""
    alvo = app_executavel(amb)
    if alvo is None or portatil() or os.environ.get("BRAIA_APP_EXE"):
        return False
    if SISTEMA == "windows":
        roteiro = ("$p = @(Get-Process -Name Braia -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $env:BRAIA_ALVO }); "
                   "$p | Stop-Process -Force -ErrorAction SilentlyContinue; $p.Count")
        try:
            r = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", roteiro], stdin=subprocess.DEVNULL,
                               capture_output=True, text=True, timeout=60, env={**os.environ, "BRAIA_ALVO": str(alvo)})
            return r.stdout.strip() not in ("", "0")
        except (OSError, subprocess.SubprocessError):
            return False
    pids = _processos_do_app(alvo)
    if not pids:
        return False
    for sinal in (signal.SIGTERM, signal.SIGKILL):
        for pid in pids:
            try:
                os.kill(pid, sinal)
            except OSError:
                pass
        t0 = time.monotonic()
        while time.monotonic() - t0 < espera:
            time.sleep(0.5)
            pids = _processos_do_app(alvo)
            if not pids:
                return True
    return True


def app_adotou_conexao(url: str) -> bool:
    """O aplicativo, ao carregar, le o connection.json e regrava o proprio registro de conexoes
    (connections.json) com ela como principal. Esse arquivo, que so o aplicativo escreve, e a
    evidencia de que a interface subiu e carregou a conexao desta instalacao."""
    try:
        dados = json.loads((pasta_de_dados_do_app() / "connections.json").read_text(encoding="utf-8"))
        principal = dados.get("primary")
        return any(c.get("url") == url and c.get("id") == principal for c in dados.get("connections") or [])
    except (OSError, ValueError, AttributeError):
        return False


def app_abrir(amb: Ambiente, url: str = "") -> tuple[bool, str]:
    """Abre o aplicativo de mesa. Devolve (aberto, detalhe). 'Aberto' = o processo ficou vivo e, quando
    `url` e dada, o aplicativo carregou a conexao desta instalacao (app_adotou_conexao)."""
    alvo = app_executavel(amb)
    if alvo is None:
        return False, "aplicativo de mesa nao instalado"
    env = limpar_env_filho(dict(os.environ))
    for chave in ("HERMES_HOME", "HERMES_DASHBOARD_SESSION_TOKEN", "BRAIA_DOWNLOAD_TOKEN"):
        env.pop(chave, None)
    try:
        if SISTEMA == "windows":
            p = subprocess.Popen([str(alvo)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                 env=env, creationflags=0x00000008 | 0x00000200, close_fds=True)   # sem o nosso console
        elif SISTEMA == "macos" and alvo.is_dir():
            r = subprocess.run(["open", "-a", str(alvo)], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, env=env)
            if r.returncode != 0:
                return False, (r.stderr or "").strip()[-300:] or f"open terminou com codigo {r.returncode}"
            p = None
        else:
            cmd = [str(alvo)]
            if not _fuse_disponivel():
                cmd.append("--appimage-extract-and-run")
            p = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                 env=env, start_new_session=True, close_fds=True)
    except OSError as e:
        return False, str(e)
    limite = float(os.environ.get("BRAIA_ESPERA_APP", "45"))
    t0 = time.monotonic()
    while time.monotonic() - t0 < limite:
        time.sleep(1.0)
        if p is not None and p.poll() is not None:
            if p.returncode == 0 and app_em_execucao(amb):
                if url and not app_adotou_conexao(url):
                    return True, "ja estava aberto com OUTRA conexao: feche o aplicativo (inclusive na bandeja) e abra de novo"
                return True, "ja estava aberto (janela trazida para a frente)"
            return False, f"o aplicativo encerrou logo ao abrir (codigo {p.returncode})"
        if url and app_adotou_conexao(url):
            return True, "aberto; o aplicativo carregou a conexao desta instalacao"
        if not url and time.monotonic() - t0 >= 12:
            break
    if p is None and not app_em_execucao(amb):
        return False, "o aplicativo nao ficou em execucao"
    if url:
        return False, f"o aplicativo abriu, mas em {int(limite)} s nao carregou a conexao desta instalacao"
    return True, "aberto"


def _fuse_disponivel() -> bool:
    return bool(shutil.which("fusermount") or shutil.which("fusermount3")) and os.path.exists("/dev/fuse")


# ------------------------------------------------------------------------------ atalho
def _pasta_da_area_de_trabalho() -> Path | None:
    forcada = os.environ.get("BRAIA_ATALHOS_EM")
    if forcada:
        return Path(forcada)
    if os.environ.get("BRAIA_BASE"):
        return None             # instalacao portatil ou de bancada: nunca toca na area de trabalho real
    if SISTEMA == "windows":
        return None             # resolvida pelo proprio Windows (redirecionamento e OneDrive) em _atalhos_windows
    if SISTEMA == "linux" and shutil.which("xdg-user-dir"):
        try:
            r = subprocess.run(["xdg-user-dir", "DESKTOP"], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
            pasta = Path(r.stdout.strip())
            if r.returncode == 0 and r.stdout.strip() and pasta != Path.home() and pasta.is_dir():
                return pasta
        except (OSError, subprocess.SubprocessError):
            pass
    pasta = Path.home() / "Desktop"
    return pasta if pasta.is_dir() else None


def texto_desktop(exe: Path, icone: Path) -> str:
    """Conteudo do arquivo .desktop (Linux, padrao XDG)."""
    alvo = str(exe).replace("\\", "\\\\").replace('"', '\\"')
    return f"""[Desktop Entry]
Type=Application
Version=1.0
Name={NOME_ATALHO}
GenericName=Assistente de IA
Comment={TITULO} (Super Brain)
Exec="{alvo}" abrir --aviso
Icon={icone}
Terminal=false
Categories=Office;
StartupNotify=true
Actions=parar;estado;

[Desktop Action parar]
Name=Parar a Braia
Exec="{alvo}" parar --aviso

[Desktop Action estado]
Name=Estado da Braia
Exec="{alvo}" estado --aviso
"""


_PS_ATALHOS = r"""
$ErrorActionPreference = 'Stop'
$w = New-Object -ComObject WScript.Shell
$mesa = if ($env:BRAIA_ATALHOS_EM) { $env:BRAIA_ATALHOS_EM } else { [Environment]::GetFolderPath('Desktop') }
$menu = if ($env:BRAIA_ATALHOS_EM) { Join-Path $env:BRAIA_ATALHOS_EM 'menu' } else { [Environment]::GetFolderPath('Programs') }
New-Item -ItemType Directory -Force -Path $mesa, $menu | Out-Null
function Novo([string]$Caminho, [string]$Argumentos, [string]$Descricao) {
  $s = $w.CreateShortcut($Caminho)
  $s.TargetPath = $env:BRAIA_ALVO
  $s.Arguments = $Argumentos
  $s.WorkingDirectory = (Split-Path -Parent $env:BRAIA_ALVO)
  $s.IconLocation = "$($env:BRAIA_ALVO),0"
  $s.Description = $Descricao
  $s.Save()
  Write-Output $Caminho
}
Novo (Join-Path $mesa "$($env:BRAIA_NOME).lnk") 'abrir' 'Abrir a Braia'
Novo (Join-Path $menu "$($env:BRAIA_NOME).lnk") 'abrir' 'Abrir a Braia'
Novo (Join-Path $menu "$($env:BRAIA_NOME) - Parar.lnk") 'parar --pausar' 'Parar a Braia neste computador'
Novo (Join-Path $menu "$($env:BRAIA_NOME) - Estado.lnk") 'estado --pausar' 'Ver se a Braia esta em execucao'
"""

_PS_REMOVER = r"""
$mesa = if ($env:BRAIA_ATALHOS_EM) { $env:BRAIA_ATALHOS_EM } else { [Environment]::GetFolderPath('Desktop') }
$menu = if ($env:BRAIA_ATALHOS_EM) { Join-Path $env:BRAIA_ATALHOS_EM 'menu' } else { [Environment]::GetFolderPath('Programs') }
$w = New-Object -ComObject WScript.Shell
foreach ($f in (Join-Path $mesa "$($env:BRAIA_NOME).lnk"), (Join-Path $menu "$($env:BRAIA_NOME).lnk"), (Join-Path $menu "$($env:BRAIA_NOME) - Parar.lnk"), (Join-Path $menu "$($env:BRAIA_NOME) - Estado.lnk")) {
  if (Test-Path -LiteralPath $f) {
    # So sai o atalho que aponta para ESTA instalacao (qualquer um dos nomes do comando na pasta bin dela).
    $alvo = [string]$w.CreateShortcut($f).TargetPath
    if ($alvo -and ((Split-Path -Parent $alvo) -ieq (Split-Path -Parent $env:BRAIA_ALVO))) { Remove-Item -LiteralPath $f -Force; Write-Output $f }
  }
}
"""


def _powershell(roteiro: str, env: dict) -> list[str]:
    r = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", roteiro],
                       stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8", errors="replace",
                       timeout=120, env=env)
    if r.returncode != 0:
        raise ErroBraia(f"nao foi possivel criar o atalho: {(r.stderr or r.stdout or '').strip()[-400:]}")
    return [linha.strip() for linha in (r.stdout or "").splitlines() if linha.strip()]


def atalho_criar(amb: Ambiente) -> list[Path]:
    """Cria o atalho "Braia" (icone da Braia) que abre esta instalacao. Devolve os arquivos criados.

    Windows  .lnk na area de trabalho de verdade (respeita redirecionamento e OneDrive) e no menu
             Iniciar, mais "Braia - Parar" e "Braia - Estado" no menu.
    Linux    .desktop (XDG) no menu de aplicativos e na area de trabalho, com as acoes Parar e Estado.
    macOS    Braia.app em ~/Applications (abre a Braia) e um alias na Mesa.
    """
    exe = executavel_instalado(amb)
    if SISTEMA == "windows":
        if os.environ.get("BRAIA_BASE") and not os.environ.get("BRAIA_ATALHOS_EM"):
            return []
        env = {**os.environ, "BRAIA_ALVO": str(exe), "BRAIA_NOME": NOME_ATALHO}
        return [Path(p) for p in _powershell(_PS_ATALHOS, env)]
    mesa = _pasta_da_area_de_trabalho()
    forcada = os.environ.get("BRAIA_ATALHOS_EM")
    if os.environ.get("BRAIA_BASE") and not forcada:
        return []
    criados: list[Path] = []
    if SISTEMA == "linux":
        icone = amb.base / "recursos" / "braia.png"
        icone.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(recurso("braia.png"), icone)
        texto = texto_desktop(exe, icone)
        menu = (Path(forcada) / "menu") if forcada else Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share") / "applications"
        for pasta in (menu, mesa):
            if pasta is None:
                continue
            pasta.mkdir(parents=True, exist_ok=True)
            arq = pasta / f"{MARCA}.desktop"
            gravar_atomico(arq, texto, 0o755)
            criados.append(arq)
            if pasta == mesa and shutil.which("gio"):      # GNOME: permite abrir com dois cliques
                subprocess.run(["gio", "set", str(arq), "metadata::trusted", "true"], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15)
        if shutil.which("update-desktop-database") and not forcada:
            subprocess.run(["update-desktop-database", str(menu)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=30)
        return criados
    # macOS: um pacote .app minimo, sem binario proprio, cujo programa e uma linha de sh que chama o `braia abrir`.
    apps = (Path(forcada) / "Applications") if forcada else Path.home() / "Applications"
    pacote = apps / f"{NOME_ATALHO}.app"
    shutil.rmtree(pacote, ignore_errors=True)
    (pacote / "Contents" / "MacOS").mkdir(parents=True, exist_ok=True)
    (pacote / "Contents" / "Resources").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(recurso("braia.icns"), pacote / "Contents" / "Resources" / "braia.icns")
    gravar_atomico(pacote / "Contents" / "Info.plist", f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>{NOME_ATALHO}</string>
  <key>CFBundleDisplayName</key><string>{NOME_ATALHO}</string>
  <key>CFBundleIdentifier</key><string>br.com.superbrain.{MARCA}.atalho</string>
  <key>CFBundleExecutable</key><string>abrir</string>
  <key>CFBundleIconFile</key><string>braia</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>{VERSAO}</string>
  <key>CFBundleVersion</key><string>{VERSAO}</string>
  <key>LSUIElement</key><true/>
</dict></plist>
""")
    alvo = str(exe).replace("'", "'\\''")
    gravar_atomico(pacote / "Contents" / "MacOS" / "abrir", f"#!/bin/sh\n# {TITULO}: atalho que abre esta instalacao.\nexec '{alvo}' abrir --aviso\n", 0o755)
    criados.append(pacote)
    if mesa is not None:
        elo = mesa / NOME_ATALHO
        try:
            if elo.is_symlink() or elo.exists():
                elo.unlink()
            os.symlink(pacote, elo)
            criados.append(elo)
        except OSError as e:
            aviso(f"nao foi possivel criar o alias na Mesa ({e}); o aplicativo esta em {pacote}")
    return criados


def atalho_remover(amb: Ambiente) -> list[Path]:
    exe = executavel_instalado(amb)
    nossos = tuple(str(amb.bin_dir / nome) for nome in COMANDOS_PUBLICADOS)      # braia e braia-testes desta instalacao
    removidos: list[Path] = []
    try:
        if SISTEMA == "windows":
            env = {**os.environ, "BRAIA_ALVO": str(exe), "BRAIA_NOME": NOME_ATALHO}
            return [Path(p) for p in _powershell(_PS_REMOVER, env)]
        forcada = os.environ.get("BRAIA_ATALHOS_EM")
        mesa = _pasta_da_area_de_trabalho()
        if SISTEMA == "linux":
            menu = (Path(forcada) / "menu") if forcada else Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share") / "applications"
            for pasta in (menu, mesa):
                arq = pasta / f"{MARCA}.desktop" if pasta else None
                if arq and arq.is_file() and any(n in arq.read_text(encoding="utf-8", errors="replace") for n in nossos):
                    arq.unlink()
                    removidos.append(arq)
            return removidos
        apps = (Path(forcada) / "Applications") if forcada else Path.home() / "Applications"
        pacote = apps / f"{NOME_ATALHO}.app"
        programa = pacote / "Contents" / "MacOS" / "abrir"
        if programa.is_file() and any(n in programa.read_text(encoding="utf-8", errors="replace") for n in nossos):
            if mesa is not None and (mesa / NOME_ATALHO).is_symlink() and os.readlink(mesa / NOME_ATALHO) == str(pacote):
                (mesa / NOME_ATALHO).unlink()
                removidos.append(mesa / NOME_ATALHO)
            shutil.rmtree(pacote, ignore_errors=True)
            removidos.append(pacote)
    except (OSError, ErroBraia) as e:
        aviso(f"nao foi possivel remover o atalho: {e}")
    return removidos


# ------------------------------------------------------------------------------ abrir (o que o atalho faz)
def abrir(amb: Ambiente, mostrar: bool = True, so_motor: bool = False) -> int:
    """Garante o que a interface precisa (motor local, ou tunel ate a VPS) e abre o aplicativo."""
    from . import vps

    modo = modo_atual(amb)
    if modo == "vps":
        v = vps.config(amb)
        if mostrar:
            eco(f"{TITULO} {VERSAO}  |  modo VPS  |  servidor {v['destino']}")
            eco("  conectando ao servidor pelo tunel SSH ...")
        porta = vps.garantir_tunel(amb)
        url, token, rotulo = f"http://127.0.0.1:{porta}", vps.ler_token_vps(amb), rotulo_vps(v)
        if mostrar:
            eco(f"  servidor respondendo .... SIM (tunel 127.0.0.1:{porta} -> {v['destino']} porta {v['porta_remota']})")
    else:
        if mostrar:
            eco(f"{TITULO} {VERSAO}  |  modo LOCAL  |  tudo roda neste computador")
        rodando = em_execucao(amb)
        if mostrar and not rodando:
            eco("  iniciando o motor em segundo plano ...")
        porta = iniciar_em_segundo_plano(amb, mostrar=mostrar)
        url, token, rotulo = f"http://127.0.0.1:{porta}", ler_token(amb), ROTULO_LOCAL
        if mostrar:
            eco(f"  motor respondendo ....... SIM (http://127.0.0.1:{porta}, somente este computador)")
    if so_motor:
        return 0
    if app_executavel(amb) is None:
        if app_entrada() is None:
            eco(f"  interface ............... NAO DISPONIVEL: ainda nao ha aplicativo de mesa da Braia para {SISTEMA}-{ARQ}.")
            eco(f"                            O motor esta no ar; use por enquanto o terminal:  {COMANDO} conversar")
        else:
            eco(f"  interface ............... aplicativo de mesa nao instalado; instale com:  {COMANDO} app instalar")
        return SAIDA_REQUISITO
    mudou = gravar_conexao_do_app(url, token, rotulo)
    if mudou and app_em_execucao(amb):
        if app_fechar(amb):
            eco("  aplicativo de mesa ...... estava aberto com outra conexao: fechado para reabrir com a desta instalacao")
        else:
            eco("  ATENCAO ................. o aplicativo ja estava aberto com outra conexao: feche-o (inclusive na bandeja) e abra de novo.")
    ok, detalhe = app_abrir(amb, url)
    if mostrar or not ok:
        eco(f"  interface ............... {'ABERTA' if ok else 'NAO ABRIU'} ({detalhe}); conexao: {rotulo}")
    return 0 if ok else SAIDA_ERRO
