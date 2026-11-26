"""Constantes, caminhos, configuracao e utilitarios comuns a todos os comandos."""
from __future__ import annotations

import hashlib
import json
import os
import platform
import re
import secrets
import shutil
import socket
import stat
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

CONGELADO = bool(getattr(sys, "frozen", False))


def _dados_de_versao() -> dict:
    """Versao e fixacoes: do modulo gerado na compilacao ou, rodando da fonte, do versao.json."""
    try:
        from . import _build  # type: ignore  (gerado por build/sincronizar-versao.py)

        return dict(_build.DADOS)
    except Exception:
        raiz = Path(__file__).resolve().parents[2]
        with open(raiz / "versao.json", encoding="utf-8") as f:
            dados = json.load(f)
        dados["build"] = {"origem": "fonte", "commit": "", "data": ""}
        return dados


DADOS = _dados_de_versao()
VERSAO: str = DADOS["braia"]
CANAL: str = DADOS["canal"]
MARCA: str = DADOS["marca"]            # nome de pastas, usuario de servico e unidades
# O instalador publica sempre o comando com o nome da marca (braia-testes) e, se o nome estiver
# livre na maquina, tambem o curto (braia). As mensagens mostram o nome pelo qual fomos chamados.
COMANDOS_PUBLICADOS: tuple = (DADOS["comando"], MARCA)


def _comando_chamado() -> str:
    # Quem instala pelo SSH (modo VPS) roda o executavel por um caminho temporario e so publica no
    # servidor o nome da marca: ele informa aqui o nome que as mensagens devem mostrar.
    informado = os.environ.get("BRAIA_NOME_DO_COMANDO", "").strip().lower()
    if informado in COMANDOS_PUBLICADOS:
        return informado
    nome = os.path.basename(sys.argv[0] or "").lower() if sys.argv else ""
    if nome.endswith(".exe"):
        nome = nome[:-4]
    return nome if nome in COMANDOS_PUBLICADOS else DADOS["comando"]


COMANDO: str = _comando_chamado()
MOTOR: dict = DADOS["motor"]
PORTA_LOCAL = int(DADOS["portas"]["local"])
PORTA_VPS = int(DADOS["portas"]["vps"])
PORTA_TUNEL = int(DADOS["portas"].get("tunel", 59250))     # modo VPS: ponta local do tunel SSH
APLICATIVO: dict = DADOS.get("aplicativo") or {}            # aplicativo de mesa (interface com a identidade Braia)
TITULO = "Braia de testes" if CANAL == "testes" else "Braia"

if sys.platform.startswith("win"):
    SISTEMA = "windows"
elif sys.platform == "darwin":
    SISTEMA = "macos"
elif sys.platform.startswith("linux"):
    SISTEMA = "linux"
else:
    SISTEMA = sys.platform

_maquina = platform.machine().lower()
ARQ = "x64" if _maquina in ("x86_64", "amd64") else "arm64" if _maquina in ("arm64", "aarch64") else _maquina

# Codigos de saida (documentados em docs/INSTALACAO.md; os instaladores dependem deles).
SAIDA_OK = 0
SAIDA_ERRO = 1
SAIDA_USO = 2
SAIDA_PRIVILEGIO = 10        # a acao precisa de elevacao (sudo / Administrador)
SAIDA_REQUISITO = 11         # falta requisito no sistema
SAIDA_FALHA_INICIO = 20      # o servidor nao respondeu no prazo
SAIDA_FALHA_MOTOR = 21       # a instalacao do motor falhou
SAIDA_PORTA_OCUPADA = 22
SAIDA_JA_EM_EXECUCAO = 23
SAIDA_SERVIDOR_CAIU = 25     # o servidor encerrou sozinho
SAIDA_SEM_RESPOSTA = 26      # o servidor parou de responder (vigia)
SAIDA_INTERROMPIDO = 130     # Ctrl+C

SERVICO_USUARIO = MARCA                               # Linux: usuario de sistema do servico
SERVICO_UNIDADE = f"{MARCA}.service"                  # Linux: systemd
SERVICO_ISOLAMENTO = f"{MARCA}-isolamento.service"    # Linux: regra nftables da porta
SERVICO_ROTULO = f"br.com.superbrain.{MARCA}"         # macOS: LaunchDaemon
SERVICO_WINDOWS = "".join(p.capitalize() for p in MARCA.split("-"))   # Windows: BraiaTestes


class ErroBraia(Exception):
    """Erro com mensagem para a pessoa e codigo de saida."""

    def __init__(self, mensagem: str, codigo: int = SAIDA_ERRO):
        super().__init__(mensagem)
        self.codigo = codigo


def eco(texto: str = "") -> None:
    print(texto, flush=True)


def aviso(texto: str) -> None:
    print(f"aviso: {texto}", file=sys.stderr, flush=True)


_RE_SEGREDO = re.compile(
    r"((?:token|ticket|authorization|cookie|password|senha|secret|api[_-]?key)[\"'=: ]+(?:(?:bearer|basic)\s+)?)"
    r"[A-Za-z0-9_/+.=~-]{8,}", re.I
)
_RE_PORTADOR = re.compile(r"\b((?:bearer|basic)\s+)[A-Za-z0-9_/+.=~-]{8,}", re.I)
_RE_CHAVES = re.compile(r"\b(?:sk-[A-Za-z0-9_-]{12,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})")


def mascarar(texto: str) -> str:
    """Tira credenciais de um texto antes de ele ir para a tela ou para um registro."""
    texto = _RE_SEGREDO.sub(r"\1<oculto>", texto)
    texto = _RE_PORTADOR.sub(r"\1<oculto>", texto)
    return _RE_CHAVES.sub("<oculto>", texto)


class Ambiente:
    """Todos os caminhos de uma instalacao, conforme o modo (local ou vps)."""

    def __init__(self, modo: str):
        if modo not in ("local", "vps"):
            raise ErroBraia(f"modo desconhecido: {modo}", SAIDA_USO)
        self.modo = modo
        casa = Path.home()
        if modo == "local":
            alternativa = os.environ.get("BRAIA_BASE")      # pasta alternativa (instalacao portatil, testes)
            if alternativa:
                base = Path(alternativa); conf = base / "config"
            elif SISTEMA == "windows":
                base = Path(os.environ.get("LOCALAPPDATA") or casa / "AppData" / "Local") / MARCA
                conf = base / "config"
            elif SISTEMA == "macos":
                base = casa / "Library" / "Application Support" / MARCA
                conf = base / "config"
            else:
                base = Path(os.environ.get("XDG_DATA_HOME") or casa / ".local" / "share") / MARCA
                conf = Path(os.environ.get("XDG_CONFIG_HOME") or casa / ".config") / MARCA
            prog = base
        elif SISTEMA == "windows":
            base = Path(os.environ.get("ProgramData") or r"C:\ProgramData") / MARCA
            conf = base / "config"
            prog = Path(os.environ.get("ProgramFiles") or r"C:\Program Files") / MARCA
        elif SISTEMA == "macos":
            base = Path("/usr/local/var") / MARCA
            conf = Path("/usr/local/etc") / MARCA
            prog = Path("/usr/local") / MARCA
        else:
            base = Path("/var/lib") / MARCA
            conf = Path("/etc") / MARCA
            prog = Path("/opt") / MARCA
        self.base = base                      # dados, motor, registros
        self.conf = conf                      # configuracao e credencial de acesso
        self.prog = prog                      # executavel instalado (bin/) e versoes guardadas
        self.bin_dir = prog / "bin"
        self.hh = base / "hermes"             # HERMES_HOME proprio (nunca o ~/.hermes da pessoa)
        self.rt = self.hh / "hermes-agent"    # programa do motor
        self.registros = base / "registros"
        self.estado = base / "estado"
        self.travas = self.estado / "gateway-locks"
        self.casa_inst = base / "instalador"
        self.env_arq = conf / "servidor.env"
        self.conf_arq = conf / "braia.json"
        self.exec_arq = self.estado / "execucao.json"
        self.trava_arq = self.estado / "execucao.trava"
        self.parar_arq = self.estado / "parar.pedido"
        self.marca_padrao = self.hh / ".braia-padrao"

    @property
    def executavel(self) -> Path:
        # O arquivo instalado tem sempre o nome canonico (o mesmo que os instaladores e o modo VPS
        # usam), seja qual for o nome pelo qual o programa foi chamado ou o nome mostrado nas mensagens.
        return self.bin_dir / (DADOS["comando"] + (".exe" if SISTEMA == "windows" else ""))

    @property
    def porta_padrao(self) -> int:
        return PORTA_LOCAL if self.modo == "local" else PORTA_VPS

    def ler_config(self) -> dict:
        try:
            with open(self.conf_arq, encoding="utf-8") as f:
                dados = json.load(f)
            return dados if isinstance(dados, dict) else {}
        except (OSError, ValueError):
            return {}

    def gravar_config(self, dados: dict) -> None:
        self.conf.mkdir(parents=True, exist_ok=True)
        gravar_atomico(self.conf_arq, json.dumps(dados, indent=2, ensure_ascii=False) + "\n")

    def porta(self, pedida: int | None = None) -> int:
        porta = pedida or self.ler_config().get("porta") or self.porta_padrao
        return validar_porta(porta)


def validar_porta(valor) -> int:
    try:
        porta = int(valor)
    except (TypeError, ValueError):
        raise ErroBraia(f"a porta deve ser um numero de 1024 a 65535 (recebi: '{valor}')", SAIDA_USO)
    if not 1024 <= porta <= 65535:
        raise ErroBraia(f"a porta deve ser um numero de 1024 a 65535 (recebi: '{valor}')", SAIDA_USO)
    return porta


def gravar_atomico(caminho: Path, texto: str, modo: int | None = None) -> None:
    """Grava num arquivo ao lado e troca de uma vez: nunca deixa o arquivo pela metade."""
    caminho.parent.mkdir(parents=True, exist_ok=True)
    tmp = caminho.with_name(caminho.name + ".novo")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, modo if modo is not None else 0o644)
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
        f.write(texto)
    if modo is not None and os.name != "nt":
        os.chmod(tmp, modo)
    os.replace(tmp, caminho)


def ler_token(amb: Ambiente) -> str:
    try:
        with open(amb.env_arq, encoding="utf-8") as f:
            for linha in f:
                if linha.startswith("HERMES_DASHBOARD_SESSION_TOKEN="):
                    return linha.split("=", 1)[1].strip()
    except OSError:
        pass
    return ""


def garantir_token(amb: Ambiente) -> bool:
    """Gera a credencial de acesso nesta maquina, uma vez. Devolve True se gerou agora.

    A credencial nunca e exibida nem passa por linha de comando; fica em arquivo so do dono.
    """
    if ler_token(amb):
        return False
    amb.conf.mkdir(parents=True, exist_ok=True)
    gravar_atomico(amb.env_arq, f"HERMES_DASHBOARD_SESSION_TOKEN={secrets.token_urlsafe(32)}\n", 0o600)
    if SISTEMA == "windows" and amb.modo == "local":
        usuario = os.environ.get("USERNAME", "")
        if usuario:
            subprocess.run(["icacls.exe", str(amb.env_arq), "/inheritance:r", "/grant:r", f"{usuario}:(R,W)"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    return True


_SEM_PROXY = urllib.request.build_opener(urllib.request.ProxyHandler({}))


ROTA_COM_CREDENCIAL = "/api/sessions?limit=1"      # /api/status e publica no motor; esta exige a credencial


def sonda(porta: int, token: str = "", limite: float = 8.0, caminho: str = "/api/status") -> tuple[int, int, bytes]:
    """Pergunta o estado ao servidor desta maquina. Devolve (codigo HTTP ou 0, ms, corpo)."""
    pedido = urllib.request.Request(f"http://127.0.0.1:{porta}{caminho}")
    if token:
        pedido.add_header("X-Hermes-Session-Token", token)
    t0 = time.monotonic()
    try:
        with _SEM_PROXY.open(pedido, timeout=limite) as r:
            corpo = r.read(262144)
            return int(r.status), int((time.monotonic() - t0) * 1000), corpo
    except urllib.error.HTTPError as e:
        return int(e.code), int((time.monotonic() - t0) * 1000), b""
    except Exception:
        return 0, int((time.monotonic() - t0) * 1000), b""


def apagar_arvore(pasta: Path) -> bool:
    """Apaga a pasta inteira e devolve se ela sumiu de fato.

    O Git grava os pacotes do repositorio do motor como somente leitura; no Windows um arquivo assim
    nao e apagado sem antes tirar o atributo, e um `rmtree` que ignora erros o deixava para tras sem
    avisar (277 MB na versao 0.3.1). Aqui o atributo e retirado e a remocao e repetida."""
    pasta = Path(pasta)
    if not pasta.exists() and not pasta.is_symlink():
        return True

    def liberar(funcao, caminho, _erro):
        try:
            os.chmod(caminho, stat.S_IREAD | stat.S_IWRITE)
            funcao(caminho)
        except OSError:
            pass

    try:
        if sys.version_info >= (3, 12):
            shutil.rmtree(pasta, onexc=liberar)
        else:
            shutil.rmtree(pasta, onerror=liberar)
    except OSError:
        pass
    return not pasta.exists()


def porta_em_uso(porta: int) -> bool:
    """Ha alguem escutando nesta porta local? Duas provas: alguem atende, ou a porta nao pode ser
    aberta por nos. So a primeira falharia com a fila de quem escuta cheia ou com a porta
    restrita por regra de firewall a outro usuario."""
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.settimeout(1.5)
        if s.connect_ex(("127.0.0.1", porta)) == 0:
            return True
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        try:
            if os.name == "nt":
                s.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
            else:
                s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)     # como os servidores fazem
            s.bind(("127.0.0.1", porta))
        except OSError:
            return True
    return False


def sha256_arquivo(caminho: Path) -> str:
    h = hashlib.sha256()
    with open(caminho, "rb") as f:
        for bloco in iter(lambda: f.read(1 << 20), b""):
            h.update(bloco)
    return h.hexdigest()


def baixar_https(url: str, destino: Path, limite: int = 120) -> None:
    """Baixa um arquivo so por HTTPS com certificado conferido."""
    if not url.lower().startswith("https://"):
        raise ErroBraia(f"recusei baixar de um endereco que nao e HTTPS: {url}")
    destino.parent.mkdir(parents=True, exist_ok=True)
    parcial = destino.with_name(destino.name + ".parcial")
    try:
        curl = shutil.which("curl") if SISTEMA != "windows" else None
        if curl:
            r = subprocess.run([curl, "--proto", "=https", "--tlsv1.2", "-fsSL", "--retry", "3", "-m", str(limite),
                                "-o", str(parcial), url], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                               env=limpar_env_filho(dict(os.environ)))
            if r.returncode != 0:
                raise ErroBraia(f"falha ao baixar {url}: {mascarar((r.stderr or '').strip()) or 'curl codigo ' + str(r.returncode)}")
        else:
            with urllib.request.urlopen(url, timeout=limite) as resp, open(parcial, "wb") as f:
                if not resp.geturl().lower().startswith("https://"):
                    raise ErroBraia(f"o endereco {url} redirecionou para fora do HTTPS")
                shutil.copyfileobj(resp, f)
        os.replace(parcial, destino)
    except ErroBraia:
        raise
    except Exception as e:
        raise ErroBraia(f"falha ao baixar {url}: {mascarar(str(e))}")
    finally:
        try:
            parcial.unlink()
        except OSError:
            pass


def limpar_env_filho(env: dict) -> dict:
    """Ambiente para programas externos: sem o que o executavel congelado injeta para si mesmo."""
    if CONGELADO and SISTEMA != "windows":
        for var in ("LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH"):
            original = env.get(var + "_ORIG")
            if original is not None:
                env[var] = original
            else:
                env.pop(var, None)
            env.pop(var + "_ORIG", None)
    for chave in [k for k in env if k.startswith("_PYI_") or k == "_MEIPASS2"]:
        env.pop(chave, None)
    return env


def preparar_processo() -> None:
    """Ajustes do proprio processo, uma vez, no inicio."""
    for fluxo in (sys.stdout, sys.stderr):
        try:
            fluxo.reconfigure(errors="replace")   # type: ignore[union-attr]
        except Exception:
            pass
    if CONGELADO and SISTEMA == "windows":
        try:
            import ctypes

            # O executavel congelado poe a pasta temporaria dele na busca de DLLs, e isso e herdado
            # pelos programas que ele lanca. Volta ao padrao do Windows.
            ctypes.windll.kernel32.SetDllDirectoryW(None)
        except Exception:
            pass


def e_admin() -> bool:
    if SISTEMA == "windows":
        try:
            import ctypes

            return bool(ctypes.windll.shell32.IsUserAnAdmin())
        except Exception:
            return False
    return os.geteuid() == 0


def pid_vivo(pid: int) -> bool:
    if pid <= 0:
        return False
    if SISTEMA == "windows":
        import ctypes

        k32 = ctypes.windll.kernel32
        h = k32.OpenProcess(0x1000, False, int(pid))       # PROCESS_QUERY_LIMITED_INFORMATION
        if not h:
            return False
        try:
            codigo = ctypes.c_ulong()
            return bool(k32.GetExitCodeProcess(h, ctypes.byref(codigo))) and codigo.value == 259
        finally:
            k32.CloseHandle(h)
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


def linha_de_comando(pid: int) -> str:
    """Linha de comando de um processo (Linux e macOS); vazio se nao der para ler."""
    try:
        if SISTEMA == "linux":
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                return f.read().replace(b"\0", b" ").decode("utf-8", "replace")
        if SISTEMA == "macos":
            r = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True, text=True)
            return r.stdout.strip()
    except OSError:
        pass
    return ""


class Trava:
    """Trava de arquivo mantida enquanto o processo vive: impede duas Braias no mesmo modo.

    O sistema operacional solta a trava quando o processo morre, mesmo se morrer de repente,
    entao nao existe trava velha para limpar.
    """

    def __init__(self, caminho: Path):
        self.caminho = caminho
        self._f = None

    def adquirir(self) -> bool:
        self.caminho.parent.mkdir(parents=True, exist_ok=True)
        f = open(self.caminho, "a+b")
        try:
            if os.name == "nt":
                import msvcrt

                f.seek(0)
                msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl

                fcntl.flock(f.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            f.close()
            return False
        self._f = f
        return True

    def soltar(self) -> None:
        if self._f is None:
            return
        try:
            if os.name == "nt":
                import msvcrt

                self._f.seek(0)
                msvcrt.locking(self._f.fileno(), msvcrt.LK_UNLCK, 1)
        except OSError:
            pass
        self._f.close()
        self._f = None


def em_execucao(amb: Ambiente) -> bool:
    """Ha uma Braia rodando neste modo? (a trava esta ocupada)"""
    if not amb.trava_arq.exists():
        return False
    trava = Trava(amb.trava_arq)
    try:
        livre = trava.adquirir()
    except OSError:
        return True      # sem permissao para abrir a trava de outro usuario: quem a criou a segura
    if livre:
        trava.soltar()
    return not livre


def ler_execucao(amb: Ambiente) -> dict:
    try:
        with open(amb.exec_arq, encoding="utf-8") as f:
            dados = json.load(f)
        return dados if isinstance(dados, dict) else {}
    except (OSError, ValueError):
        return {}


def recurso(nome: str) -> Path:
    """Arquivo que acompanha o executavel (icones da marca usados nos atalhos)."""
    if CONGELADO:
        return Path(getattr(sys, "_MEIPASS", "")) / "recursos" / nome
    return Path(__file__).resolve().parents[2] / "build" / "recursos" / nome


def informacoes_de_versao() -> dict:
    b = DADOS.get("build", {})
    return {
        "produto": TITULO, "versao": VERSAO, "canal": CANAL, "sistema": SISTEMA, "arquitetura": ARQ,
        "motor": MOTOR["nome"], "motorVersao": MOTOR["versao"], "motorCommit": MOTOR["commit"],
        "compilacao": {"origem": b.get("origem", ""), "commit": b.get("commit", ""), "data": b.get("data", "")},
        "congelado": CONGELADO,
        # Chaves planas e sem repetir "versao": os instaladores leem este JSON com sed e pegam a ULTIMA ocorrencia de cada nome.
        "aplicativoDeMesa": APLICATIVO.get("versao", ""),
        "aplicativoDisponivelAqui": f"{SISTEMA}-{ARQ}" in (APLICATIVO.get("arquivos") or {}),
    }
