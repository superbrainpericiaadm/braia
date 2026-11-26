"""Modo VPS visto do computador do cliente: SSH, provisionamento do servidor e tunel.

O servidor e a VPS do proprio cliente (Linux com systemd). Aqui nada e fixo: endereco, usuario e
porta sao informados por quem instala, mostrados antes de qualquer alteracao e gravados so neste
computador. A autenticacao e a do SSH do cliente (chave ou agente); nenhuma senha passa por este
programa: quando o SSH ou o sudo precisam de senha, quem pergunta sao eles, no terminal.

No servidor, o que roda e o mesmo executavel `braia` em modo servico (servico.py), com a porta
aberta so em 127.0.0.1 e restrita por regra do sistema. O acesso deste computador e um tunel SSH:
nenhuma porta publica e aberta. Fechar o tunel nao para nada no servidor.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

from .nucleo import (ARQ, COMANDO, CONGELADO, DADOS, MARCA, PORTA_TUNEL, PORTA_VPS, SAIDA_ERRO, SAIDA_FALHA_INICIO,
                     SAIDA_JA_EM_EXECUCAO, SAIDA_PRIVILEGIO, SAIDA_REQUISITO, SAIDA_USO, SISTEMA, TITULO, VERSAO, Ambiente,
                     ErroBraia, Trava, aviso, eco, gravar_atomico, limpar_env_filho, linha_de_comando, mascarar,
                     porta_em_uso, sha256_arquivo, sonda, validar_porta)

EXE_REMOTO = f"/opt/{MARCA}/bin/{DADOS['comando']}"          # onde o servico instala o executavel no servidor Linux
ENVIO = f"$HOME/.cache/{MARCA}-envio"                         # pasta temporaria no servidor (do usuario do SSH)
_RE_DESTINO = re.compile(r"^(?:([A-Za-z0-9_][A-Za-z0-9._-]*)@)?([A-Za-z0-9][A-Za-z0-9._-]*)(?::(\d{1,5}))?$")
_RE_TOKEN = re.compile(r"^[A-Za-z0-9_\-]{20,200}$")


# ------------------------------------------------------------------------------ configuracao
def analisar_destino(texto: str) -> dict:
    """'usuario@host', 'usuario@host:porta' ou um apelido do ~/.ssh/config. Nada que comece com '-'."""
    m = _RE_DESTINO.match((texto or "").strip())
    if not m:
        raise ErroBraia(f"destino invalido: '{texto}'. Use usuario@endereco (exemplo: root@203.0.113.10), "
                        "usuario@endereco:porta ou um apelido do seu ~/.ssh/config.", SAIDA_USO)
    usuario, host, porta = m.group(1), m.group(2), m.group(3)
    v = {"destino": f"{usuario}@{host}" if usuario else host}
    if porta:
        v["porta_ssh"] = validar_porta(porta) if int(porta) >= 1024 else int(porta)
        if not 1 <= v["porta_ssh"] <= 65535:
            raise ErroBraia(f"porta SSH invalida: {porta}", SAIDA_USO)
    return v


def config(amb: Ambiente) -> dict:
    from .cliente import ler_cliente

    v = ler_cliente(amb).get("vps")
    if not isinstance(v, dict) or not v.get("destino"):
        raise ErroBraia(f"este computador nao esta configurado no modo VPS; configure com:  {COMANDO} vps conectar --destino usuario@endereco",
                        SAIDA_USO)
    return v


def arquivo_token(amb: Ambiente) -> Path:
    return amb.conf / "vps.env"


def ler_token_vps(amb: Ambiente) -> str:
    try:
        for linha in arquivo_token(amb).read_text(encoding="utf-8").splitlines():
            if linha.startswith("HERMES_DASHBOARD_SESSION_TOKEN="):
                return linha.split("=", 1)[1].strip()
    except OSError:
        pass
    return ""


def gravar_token_vps(amb: Ambiente, token: str) -> None:
    """Credencial de acesso ao servidor: arquivo so do dono, nunca exibida nem em linha de comando."""
    gravar_atomico(arquivo_token(amb), f"HERMES_DASHBOARD_SESSION_TOKEN={token}\n", 0o600)
    if SISTEMA == "windows" and os.environ.get("USERNAME"):
        subprocess.run(["icacls.exe", str(arquivo_token(amb)), "/inheritance:r", "/grant:r", f"{os.environ['USERNAME']}:(R,W)"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


# ------------------------------------------------------------------------------ ssh
def ssh_exe() -> str:
    alvo = os.environ.get("BRAIA_SSH") or shutil.which("ssh")
    if not alvo and SISTEMA == "windows":
        candidato = Path(os.environ.get("SystemRoot", r"C:\Windows")) / "System32" / "OpenSSH" / "ssh.exe"
        alvo = str(candidato) if candidato.is_file() else None
    if not alvo:
        como = ("Configuracoes > Sistema > Recursos opcionais > Cliente OpenSSH" if SISTEMA == "windows"
                else "instale o pacote openssh-client (Linux) ou use o ssh do sistema (macOS)")
        raise ErroBraia(f"falta o cliente SSH neste computador ({como}).", SAIDA_REQUISITO)
    return alvo


def _base_ssh(v: dict, lote: bool = True) -> list[str]:
    args = [ssh_exe(), "-o", "ConnectTimeout=20", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=3"]
    if lote:
        args += ["-o", "BatchMode=yes"]         # nunca pergunta: sem chave ou agente, falha na hora
    if os.environ.get("BRAIA_SSH_OPCOES"):      # bancada de testes (por exemplo um known_hosts proprio)
        args += os.environ["BRAIA_SSH_OPCOES"].split()
    if v.get("porta_ssh"):
        args += ["-p", str(int(v["porta_ssh"]))]
    if v.get("chave"):
        args += ["-i", str(v["chave"]), "-o", "IdentitiesOnly=yes"]
    return args


def _env_ssh() -> dict:
    env = limpar_env_filho(dict(os.environ))
    for chave in ("HERMES_DASHBOARD_SESSION_TOKEN", "BRAIA_DOWNLOAD_TOKEN"):
        env.pop(chave, None)
    return env


def rodar_remoto(v: dict, roteiro: str, lote: bool = True, limite: int = 120) -> tuple[int, str, str]:
    """Roda um roteiro de sh no servidor, enviado pela entrada do ssh (sem problemas de aspas)."""
    try:
        r = subprocess.run([*_base_ssh(v, lote), v["destino"], "sh", "-s"], input=roteiro.replace("\r\n", "\n").encode("utf-8"),
                           capture_output=True, timeout=limite, env=_env_ssh())
    except subprocess.TimeoutExpired:
        return 124, "", f"tempo esgotado ({limite} s) falando com {v['destino']}"
    return r.returncode, r.stdout.decode("utf-8", "replace"), r.stderr.decode("utf-8", "replace")


def resolver(v: dict) -> dict:
    """Host, usuario e porta que o SSH vai usar de verdade (considera o ~/.ssh/config)."""
    dados = {"host": "", "usuario": "", "porta": 22}
    try:
        r = subprocess.run([*_base_ssh(v), "-G", v["destino"]], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                           timeout=30, env=_env_ssh())
        for linha in (r.stdout or "").splitlines():
            chave, _, valor = linha.partition(" ")
            if chave == "hostname":
                dados["host"] = valor.strip()
            elif chave == "user":
                dados["usuario"] = valor.strip()
            elif chave == "port" and valor.strip().isdigit():
                dados["porta"] = int(valor)
    except (OSError, subprocess.SubprocessError):
        pass
    if not dados["host"]:
        dados["host"] = v["destino"].split("@")[-1]
    if not dados["usuario"] and "@" in v["destino"]:
        dados["usuario"] = v["destino"].split("@")[0]
    return dados


_SONDA = f"""
echo "SIS=$(uname -s)"; echo "ARQ=$(uname -m)"; echo "USUARIO=$(id -un)"; echo "HOST=$(hostname)"
[ -d /run/systemd/system ] && echo SYSTEMD=1
if [ "$(id -u)" = 0 ]; then echo ELEVA=root
elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then echo ELEVA=sudo
elif command -v sudo >/dev/null 2>&1; then echo ELEVA=senha
else echo ELEVA=nao; fi
echo "GLIBC=$(getconf GNU_LIBC_VERSION 2>/dev/null | sed 's/.* //')"
echo "LIVRE_MB=$(df -Pm /var/lib 2>/dev/null | awk 'NR==2 {{print $4}}')"
if [ -x {EXE_REMOTO} ]; then
  echo "INSTALADA=$({EXE_REMOTO} versao --json 2>/dev/null)"
  # O estado completo (porta, PID) so e legivel com elevacao: a configuracao do servico nao abre para outros usuarios.
  if [ "$(id -u)" != 0 ] && command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    echo "ESTADO=$(sudo -n {EXE_REMOTO} servico estado --json 2>/dev/null)"
  else
    echo "ESTADO=$({EXE_REMOTO} servico estado --json 2>/dev/null)"
  fi
fi
if [ -d /run/systemd/system ]; then
  echo "ATIVO=$(systemctl is-active {MARCA} 2>/dev/null)"; echo "HABILITADO=$(systemctl is-enabled {MARCA} 2>/dev/null)"
fi
echo FIM=1
"""


def estado_do_servico(s: dict) -> dict:
    """Estado do servico no servidor, a partir da sonda: o completo quando deu para ler; senao, o que o
    systemctl informa sem elevacao (ativo e habilitado), para nao tratar um servico no ar como parado."""
    estado = dict(s.get("ESTADO") or {})
    if not estado.get("servico") and s.get("ATIVO"):
        estado["servico"] = s["ATIVO"]
        estado.setdefault("inicioAutomatico", s.get("HABILITADO") == "enabled")
    return estado


def sondar(v: dict) -> dict:
    """O que ha no servidor. Primeiro sem perguntar nada; se a autenticacao falhar e houver terminal,
    repete deixando o SSH perguntar (senha ou confirmacao da chave do servidor)."""
    from .cliente import interativo

    codigo, saida, erro = rodar_remoto(v, _SONDA, lote=True)
    if "FIM=1" not in saida and interativo():
        eco("  o SSH precisa da sua confirmacao ou senha (quem pergunta e o proprio SSH):")
        r = subprocess.run([*_base_ssh(v, lote=False), v["destino"], "true"], env=_env_ssh())
        if r.returncode == 0:
            codigo, saida, erro = rodar_remoto(v, _SONDA, lote=True)
            if "FIM=1" not in saida:
                raise ErroBraia(
                    f"o SSH para {v['destino']} funciona com senha, mas a Braia precisa entrar sem perguntar (o atalho abre o tunel "
                    "sozinho). Configure uma chave SSH para este servidor (ssh-keygen e ssh-copy-id, ou o painel da sua VPS) e repita.",
                    SAIDA_REQUISITO)
    if "FIM=1" not in saida:
        raise ErroBraia(f"nao consegui entrar em {v['destino']} por SSH (codigo {codigo}): {mascarar(erro.strip())[-300:] or 'sem detalhe'}.\n"
                        "  Confira o endereco, o usuario, a porta e se a sua chave SSH esta autorizada no servidor.", SAIDA_REQUISITO)
    dados: dict = {}
    for linha in saida.splitlines():
        chave, sep, valor = linha.partition("=")
        if sep:
            dados[chave.strip()] = valor.strip()
    for chave in ("INSTALADA", "ESTADO"):
        try:
            dados[chave] = json.loads(dados[chave]) if dados.get(chave) else None
        except ValueError:
            dados[chave] = None
    dados["arq"] = {"x86_64": "x64", "amd64": "x64", "aarch64": "arm64", "arm64": "arm64"}.get(dados.get("ARQ", "").lower(), "")
    return dados


def _prefixo(s: dict) -> str:
    return "" if s.get("ELEVA") == "root" else "sudo -n " if s.get("ELEVA") == "sudo" else "sudo "


def _com_terminal(v: dict, comando: str, s: dict) -> int:
    """Roda no servidor um comando ligado a este terminal (saida ao vivo; o sudo pode pedir a senha)."""
    from .cliente import _entrada_do_terminal, interativo

    precisa_tty = s.get("ELEVA") == "senha"
    if precisa_tty and not interativo():
        raise ErroBraia(f"o usuario {s.get('USUARIO')} precisa digitar a senha do sudo no servidor, e nao ha terminal interativo. "
                        "Rode este comando num terminal.", SAIDA_PRIVILEGIO)
    args = _base_ssh(v, lote=not precisa_tty)
    entrada = subprocess.DEVNULL
    if precisa_tty:
        args.append("-t")
        entrada = _entrada_do_terminal()
    try:
        return subprocess.run([*args, v["destino"], comando], stdin=entrada, env=_env_ssh()).returncode
    finally:
        if entrada not in (None, subprocess.DEVNULL):
            entrada.close()         # type: ignore[union-attr]


# ------------------------------------------------------------------------------ provisionamento
_ROTEIRO_SERVIDOR = f"""#!/bin/sh
# {TITULO} {VERSAO} - instala ou atualiza o servico no servidor. Enviado pelo `braia` do computador
# do cliente e executado com elevacao; e apagado ao final.
set -u
ORIGEM="$1"; PORTA="$2"; USUARIO_SSH="$3"; ENXUTO="${{4:-0}}"
chmod 755 "$ORIGEM"
faltam=""
for p in git nft curl; do
  command -v "$p" >/dev/null 2>&1 || [ -x "/usr/sbin/$p" ] || [ -x "/sbin/$p" ] || faltam="$faltam $p"
done
# O Node que o motor traz precisa da biblioteca libatomic, ausente em imagens minimas de servidor:
# sem ela o servico nao sobe, e a conta do servico nao tem como instala-la.
( /sbin/ldconfig -p 2>/dev/null || ldconfig -p 2>/dev/null ) | grep -q 'libatomic[.]so[.]1' || faltam="$faltam libatomic"
if [ -n "$faltam" ]; then
  atomic=libatomic1; command -v apt-get >/dev/null 2>&1 || command -v zypper >/dev/null 2>&1 || atomic=libatomic
  pacotes="$(echo "$faltam" | sed "s/ nft/ nftables/; s/ libatomic/ $atomic/")"
  echo "  instalando pacotes do sistema que faltam:$pacotes"
  if command -v apt-get >/dev/null 2>&1; then DEBIAN_FRONTEND=noninteractive apt-get update -qq </dev/null >/dev/null 2>&1; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $pacotes </dev/null >/dev/null
  elif command -v dnf >/dev/null 2>&1; then dnf install -y -q $pacotes </dev/null >/dev/null
  elif command -v yum >/dev/null 2>&1; then yum install -y -q $pacotes </dev/null >/dev/null
  elif command -v zypper >/dev/null 2>&1; then zypper --non-interactive --quiet install $pacotes </dev/null >/dev/null
  else echo "ERRO: faltam programas no servidor ($faltam) e nao sei instala-los nesta distribuicao." >&2; exit {SAIDA_REQUISITO}; fi
fi
set -- servico instalar
[ "$PORTA" != 0 ] && set -- "$@" --porta "$PORTA"
[ "$ENXUTO" = 1 ] && set -- "$@" --enxuto
[ -n "$USUARIO_SSH" ] && [ "$USUARIO_SSH" != root ] && set -- "$@" --permitir-usuario "$USUARIO_SSH"
BRAIA_NOME_DO_COMANDO={MARCA} "$ORIGEM" "$@" </dev/null
rc=$?
[ "$rc" = 0 ] || exit "$rc"
# comando no PATH do servidor: so o nome da marca. O nome curto nao e publicado por aqui, para nunca
# passar na frente de um comando de mesmo nome que outro usuario do servidor tenha.
for d in /usr/local/bin /usr/bin; do
  case ":$PATH:" in *":$d:"*) ;; *) continue ;; esac
  ln -sfn {EXE_REMOTO} "$d/{MARCA}"
  break
done
exit 0
"""


def _executavel_para_o_servidor(arq: str, pasta: Path) -> tuple[Path, str]:
    """O `braia` de Linux na arquitetura do servidor, com o SHA-256 conferido. Devolve (arquivo, sha256)."""
    from . import baixar

    forcado = os.environ.get("BRAIA_EXE_SERVIDOR")
    if forcado:
        return Path(forcado), sha256_arquivo(Path(forcado))
    if CONGELADO and SISTEMA == "linux" and ARQ == arq:
        return Path(sys.executable), sha256_arquivo(Path(sys.executable))      # o mesmo executavel ja conferido na instalacao
    nome = f"braia-{VERSAO}-linux-{arq}"
    tag = f"v{VERSAO}"
    baixar.da_release(tag, "SHA256SUMS.txt", pasta / "SHA256SUMS.txt")
    esperado = ""
    for linha in (pasta / "SHA256SUMS.txt").read_text(encoding="utf-8", errors="replace").splitlines():
        partes = linha.split()
        if len(partes) >= 2 and partes[1].lstrip("*") == nome:
            esperado = partes[0].lower()
    if not re.fullmatch(r"[0-9a-f]{64}", esperado):
        raise ErroBraia(f"a release {tag} nao tem executavel para o servidor (linux-{arq}).", 32)
    eco(f"  baixando ................ {nome} (para enviar ao servidor)")
    baixar.da_release(tag, nome, pasta / nome)
    obtido = sha256_arquivo(pasta / nome)
    if obtido != esperado:
        raise ErroBraia(f"o executavel do servidor NAO confere com o SHA-256 da release (esperado {esperado[:16]}..., obtido {obtido[:16]}...).", 31)
    eco(f"  integridade ............. SHA-256 confere ({obtido[:16]}...)")
    return pasta / nome, obtido


def provisionar(v: dict, s: dict, porta_remota: int, enxuto: bool = False) -> None:
    """Instala ou atualiza o servico da Braia no servidor: envia o executavel conferido e o roteiro,
    confere o SHA-256 la, executa com elevacao e apaga o que enviou."""
    if s.get("SIS") != "Linux" or not s.get("SYSTEMD"):
        raise ErroBraia(f"o servidor {v['destino']} nao e um Linux com systemd ({s.get('SIS', '?')}). A instalacao a partir deste "
                        "computador so existe para Linux com systemd; em outro sistema, instale no proprio servidor com --modo servidor "
                        f"e depois conecte:  {COMANDO} vps conectar --destino {v['destino']}", SAIDA_REQUISITO)
    if not s.get("arq"):
        raise ErroBraia(f"arquitetura do servidor sem executavel da Braia: {s.get('ARQ', '?')} (ha x64 e arm64).", 32)
    if s.get("ELEVA") == "nao":
        raise ErroBraia(f"o usuario {s.get('USUARIO')} nao e root nem tem sudo no servidor; a instalacao do servico precisa de elevacao.",
                        SAIDA_PRIVILEGIO)
    with tempfile.TemporaryDirectory(prefix="braia-envio-") as tmp:
        exe, sha = _executavel_para_o_servidor(s["arq"], Path(tmp))
        eco(f"  enviando ................ executavel e roteiro para {v['destino']} (pasta temporaria do seu usuario)")
        destino = f"umask 077; d={ENVIO}; rm -rf $d; mkdir -p $d && cat > $d/braia"
        with open(exe, "rb") as f:
            r = subprocess.run([*_base_ssh(v), v["destino"], destino], stdin=f, capture_output=True, timeout=900, env=_env_ssh())
        if r.returncode != 0:
            raise ErroBraia(f"nao consegui enviar o executavel ao servidor: {mascarar(r.stderr.decode('utf-8', 'replace').strip())[-300:]}")
        r = subprocess.run([*_base_ssh(v), v["destino"], f"cat > {ENVIO}/provisionar.sh"], input=_ROTEIRO_SERVIDOR.encode("utf-8"),
                           capture_output=True, timeout=120, env=_env_ssh())
        if r.returncode != 0:
            raise ErroBraia(f"nao consegui enviar o roteiro ao servidor: {mascarar(r.stderr.decode('utf-8', 'replace').strip())[-300:]}")
    codigo, saida, erro = rodar_remoto(v, f'f="{ENVIO}/braia"\n(sha256sum "$f" 2>/dev/null || shasum -a 256 "$f" 2>/dev/null) | cut -d" " -f1\n')
    if saida.strip().lower() != sha:
        rodar_remoto(v, f'rm -rf "{ENVIO}"\n')
        raise ErroBraia(f"o executavel chegou diferente ao servidor (SHA-256 de la: {saida.strip()[:16] or '?'}...); nada foi instalado. {mascarar(erro.strip())[-200:]}", 31)
    eco("  servidor ................ executavel conferido la (mesmo SHA-256); instalando o servico")
    eco("")
    try:
        usuario = s.get("USUARIO", "")
        rc = _com_terminal(v, f"{_prefixo(s)}sh {ENVIO}/provisionar.sh {ENVIO}/braia {int(porta_remota)} {usuario} {1 if enxuto else 0}", s)
    finally:
        rodar_remoto(v, f'rm -rf "{ENVIO}"\n')
    eco("")
    if rc != 0:
        dica = "  A porta esta em uso no servidor: escolha outra com --porta-remota N." if rc == 22 else ""
        raise ErroBraia(f"a instalacao do servico no servidor terminou com codigo {rc} (detalhes acima).{dica}", rc if rc > 0 else SAIDA_ERRO)


def buscar_token(v: dict, s: dict) -> str:
    """Le a credencial de acesso do servico no servidor, pelo proprio SSH. Nunca vai para a tela."""
    from .cliente import interativo, perguntar

    if s.get("ELEVA") in ("root", "sudo"):
        codigo, saida, erro = rodar_remoto(v, f"{_prefixo(s)}{EXE_REMOTO} servico token\n")
        token = saida.strip().splitlines()[-1].strip() if saida.strip() else ""
        if codigo == 0 and _RE_TOKEN.match(token):
            return token
        raise ErroBraia(f"nao consegui ler a credencial de acesso no servidor (codigo {codigo}): {mascarar(erro.strip())[-200:] or 'resposta inesperada'}")
    if not interativo():
        raise ErroBraia("o servidor pede a senha do sudo para liberar a credencial de acesso, e nao ha terminal interativo.", SAIDA_PRIVILEGIO)
    eco("  O sudo do servidor pede senha, entao a credencial de acesso nao pode ser lida automaticamente.")
    eco(f"  No servidor, rode:  sudo {DADOS['comando']} servico token   e cole o resultado aqui (nao aparece na tela).")
    token = perguntar("  credencial de acesso: ", oculto=True)
    if not _RE_TOKEN.match(token):
        raise ErroBraia("a credencial informada nao tem o formato esperado.", SAIDA_USO)
    return token


def provedor_remoto(v: dict, s: dict) -> bool | None:
    """Ha provedor de IA conectado no servidor? None quando nao deu para saber."""
    if s.get("ELEVA") not in ("root", "sudo"):
        return None
    codigo, saida, _ = rodar_remoto(v, f"{_prefixo(s)}{EXE_REMOTO} servico configurar auth list 2>/dev/null\n", limite=150)
    return bool(saida.strip()) if codigo == 0 else None


# ------------------------------------------------------------------------------ tunel
def _arq_tunel(amb: Ambiente) -> Path:
    return amb.estado / "tunel.json"


def ler_tunel(amb: Ambiente) -> dict:
    try:
        dados = json.loads(_arq_tunel(amb).read_text(encoding="utf-8"))
        return dados if isinstance(dados, dict) else {}
    except (OSError, ValueError):
        return {}


def tunel_vivo(amb: Ambiente) -> bool:
    arq = amb.estado / "tunel.trava"
    if not arq.exists():
        return False
    trava = Trava(arq)
    try:
        livre = trava.adquirir()
    except OSError:
        return True
    if livre:
        trava.soltar()
    return not livre


def _porta_do_tunel(amb: Ambiente, v: dict) -> int:
    """Porta local do tunel: a gravada, ou a proxima livre quando outro programa a ocupou."""
    from .cliente import gravar_cliente, ler_cliente

    preferida = int(v.get("porta_tunel") or PORTA_TUNEL)
    for porta in [preferida, *range(PORTA_TUNEL, PORTA_TUNEL + 40)]:
        if not porta_em_uso(porta):
            if porta != v.get("porta_tunel"):
                dados = ler_cliente(amb)
                dados.setdefault("vps", {})["porta_tunel"] = porta
                gravar_cliente(amb, dados)
            return porta
    raise ErroBraia(f"nao ha porta local livre para o tunel entre {PORTA_TUNEL} e {PORTA_TUNEL + 39}.", 22)


def garantir_tunel(amb: Ambiente, limite: float = 60.0) -> int:
    """Deixa o tunel no ar e devolve a porta local. So conta como pronto quando o servidor da VPS
    respondeu por dentro dele com a credencial desta instalacao."""
    from .cliente import lancar_solto, proprio

    v = config(amb)
    token = ler_token_vps(amb)
    if not token:
        raise ErroBraia(f"falta a credencial de acesso ao servidor; refaca a conexao:  {COMANDO} vps conectar --destino {v['destino']}")
    if tunel_vivo(amb):
        porta = int(ler_tunel(amb).get("porta") or v.get("porta_tunel") or PORTA_TUNEL)
    else:
        porta = _porta_do_tunel(amb, v)
        try:
            (amb.estado / "tunel.parar").unlink()
        except OSError:
            pass
        lancar_solto(proprio("vps", "tunel"), amb.registros / "tunel.log")
    fim = time.monotonic() + limite
    codigo = 0
    while time.monotonic() < fim:
        codigo = sonda(porta, token, limite=5)[0]
        if codigo == 200:
            return porta
        if codigo in (401, 403):
            break
        porta = int(ler_tunel(amb).get("porta") or porta)
        time.sleep(1.0)
    t = ler_tunel(amb)
    if codigo in (401, 403):
        raise ErroBraia(f"o servidor recusou a credencial de acesso (codigo {codigo}); refaca a conexao:  {COMANDO} vps conectar --destino {v['destino']}")
    falha = t.get("ultima_falha") or "sem detalhe (veja o registro do tunel)"
    raise ErroBraia(f"o servidor {v['destino']} nao respondeu pelo tunel em {int(limite)} s. Ultima falha do SSH: {falha}\n"
                    f"  Confira a internet, o servidor ({COMANDO} vps estado) e o registro: {amb.registros / 'tunel.log'}\n"
                    "  O que roda no servidor NAO depende deste tunel: as tarefas de la continuam.", SAIDA_FALHA_INICIO)


def parar_tunel(amb: Ambiente) -> bool:
    """Fecha o tunel deste computador. Nada no servidor e parado. True se havia tunel."""
    if not tunel_vivo(amb):
        return False
    amb.estado.mkdir(parents=True, exist_ok=True)
    (amb.estado / "tunel.parar").write_text("parar\n", encoding="utf-8")
    pid = int(ler_tunel(amb).get("pid") or 0)
    if pid and SISTEMA != "windows" and "braia" in linha_de_comando(pid).casefold():
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
    fim = time.monotonic() + 20
    while time.monotonic() < fim:
        if not tunel_vivo(amb):
            return True
        time.sleep(0.4)
    raise ErroBraia(f"o tunel (PID {pid or '?'}) nao encerrou em 20 s")


def executar_tunel(amb: Ambiente) -> int:
    """Processo do tunel (iniciado solto por `garantir_tunel`): mantem `ssh -N -L` no ar e reconecta
    com espera crescente quando a rede ou o servidor caem. Encerra por `braia parar` ou sinal."""
    v = config(amb)
    for pasta in (amb.estado, amb.registros):
        pasta.mkdir(parents=True, exist_ok=True)
    trava = Trava(amb.estado / "tunel.trava")
    if not trava.adquirir():
        return SAIDA_JA_EM_EXECUCAO
    parar = threading.Event()
    pedido = amb.estado / "tunel.parar"
    registro = amb.registros / "tunel.log"
    job = None
    proc: subprocess.Popen | None = None

    def anotar(texto: str) -> None:
        try:
            if registro.exists() and registro.stat().st_size > 1024 * 1024:
                os.replace(registro, registro.with_name(registro.name + ".1"))
            with open(registro, "a", encoding="utf-8", errors="replace") as f:
                f.write(time.strftime("%Y-%m-%dT%H:%M:%SZ ", time.gmtime()) + mascarar(texto) + "\n")
        except OSError:
            pass

    def estado(situacao: str, **extra) -> None:
        dados = {"pid": os.getpid(), "ssh": proc.pid if proc and proc.poll() is None else 0, "porta": porta, "destino": v["destino"],
                 "porta_remota": v["porta_remota"], "estado": situacao, "quando": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                 **extra}
        try:
            gravar_atomico(_arq_tunel(amb), json.dumps(dados) + "\n")
        except OSError:
            pass

    try:
        for nome in ("SIGINT", "SIGTERM", "SIGHUP", "SIGBREAK"):
            numero = getattr(signal, nome, None)
            if numero is not None:
                try:
                    signal.signal(numero, lambda *_: parar.set())
                except (ValueError, OSError):
                    pass
        if SISTEMA == "windows":
            from .supervisor import _job_matar_ao_fechar

            job = _job_matar_ao_fechar()        # o ssh nao fica orfao se este processo for encerrado a forca
        porta = int(v.get("porta_tunel") or PORTA_TUNEL)
        espera = 2.0
        ultima = ""
        anotar(f"tunel iniciado (versao {VERSAO}): 127.0.0.1:{porta} -> {v['destino']} 127.0.0.1:{v['porta_remota']}")
        while not parar.is_set() and not pedido.exists():
            cmd = [*_base_ssh(v), "-N", "-o", "ExitOnForwardFailure=yes", "-L",
                   f"127.0.0.1:{porta}:127.0.0.1:{int(v['porta_remota'])}", v["destino"]]
            saida = tempfile.TemporaryFile()
            try:
                proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=saida, stderr=subprocess.STDOUT, env=_env_ssh(),
                                        **({"creationflags": 0x08000000} if SISTEMA == "windows" else {}))
            except OSError as e:
                anotar(f"nao foi possivel executar o ssh: {e}")
                estado("falhou", ultima_falha=str(e))
                return SAIDA_REQUISITO
            estado("conectando", ultima_falha=ultima)
            t0 = time.monotonic()
            conectado = False
            while proc.poll() is None and not parar.is_set() and not pedido.exists():
                if not conectado and porta_em_uso(porta):
                    conectado = True
                    espera = 2.0
                    estado("conectado", desde=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
                    anotar("conectado")
                parar.wait(1.0)
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(10)
                except subprocess.TimeoutExpired:
                    proc.kill()
                break
            saida.seek(0)
            texto = saida.read().decode("utf-8", "replace").strip()
            saida.close()
            ultima = mascarar(texto.splitlines()[-1].strip())[:200] if texto else f"o ssh encerrou com codigo {proc.returncode}"
            anotar(f"tunel caiu apos {int(time.monotonic() - t0)} s (codigo {proc.returncode}): {ultima}; nova tentativa em {int(espera)} s")
            estado("reconectando", ultima_falha=ultima)
            parar.wait(espera)
            espera = min(espera * 2, 60.0)
        anotar("tunel encerrado (o servidor continua em execucao)")
        return 0
    finally:
        _ = job
        for arquivo in (_arq_tunel(amb), pedido):
            try:
                arquivo.unlink()
            except OSError:
                pass
        trava.soltar()


# ------------------------------------------------------------------------------ comandos
def conectar(amb: Ambiente, destino: str, porta_remota: int | None = None, enxuto: bool = False, sim: bool = False,
             so_conectar: bool = False) -> dict:
    """Configura este computador como ponto de acesso de uma VPS: mostra o destino, instala ou
    aproveita o servico de la, traz a credencial de acesso e grava o modo. Devolve a configuracao."""
    from .cliente import confirmar, gravar_cliente, interativo, ler_cliente

    v = analisar_destino(destino)
    anterior = ler_cliente(amb).get("vps") or {}
    if anterior.get("destino") == v["destino"]:
        v = {**anterior, **v}
    real = resolver(v)
    v["host"], v["usuario"] = real["host"], real["usuario"]
    eco(f"  servidor (VPS) .......... {real['host']}  |  usuario {real['usuario'] or '(padrao do SSH)'}  |  porta SSH {real['porta']}")
    s = sondar(v)
    v["usuario"] = v["usuario"] or s.get("USUARIO", "")
    instalada = s.get("INSTALADA") or {}
    estado = estado_do_servico(s)
    eco(f"  o que ha la ............. {s.get('HOST', '?')}: {s.get('SIS', '?')} {s.get('ARQ', '?')}, glibc {s.get('GLIBC') or '?'}, "
        f"usuario {s.get('USUARIO', '?')} ({'root' if s.get('ELEVA') == 'root' else 'sudo sem senha' if s.get('ELEVA') == 'sudo' else 'sudo com senha' if s.get('ELEVA') == 'senha' else 'SEM elevacao'})")
    if instalada.get("versao"):
        porta_atual = int(estado.get("porta") or 0)
        eco(f"  Braia no servidor ....... ja instalada: versao {instalada['versao']}, servico {estado.get('servico', '?')}, porta {porta_atual or '?'}")
        porta = int(porta_remota or porta_atual or PORTA_VPS)
        precisa = instalada["versao"] != VERSAO or (porta_remota and porta_atual and int(porta_remota) != porta_atual) or estado.get("servico") != "active"
    else:
        porta = int(porta_remota or PORTA_VPS)
        eco("  Braia no servidor ....... ainda nao instalada")
        precisa = True
    v["porta_remota"] = validar_porta(porta)
    if precisa and so_conectar:
        raise ErroBraia("o servico da Braia nao esta instalado, ativo ou na mesma versao no servidor; instale ou atualize sem --so-conectar.", SAIDA_REQUISITO)
    if precisa:
        eco("")
        eco("  O QUE SERA FEITO NO SERVIDOR (e so nele):")
        eco(f"    - instalar o executavel da Braia {VERSAO} em /opt/{MARCA} e os dados em /var/lib/{MARCA} e /etc/{MARCA}")
        eco(f"    - criar o usuario de sistema '{MARCA}' (sem login) e o servico systemd '{MARCA}' (inicia com o servidor, reinicia em falha)")
        eco(f"    - abrir a porta {v['porta_remota']} SO em 127.0.0.1, restrita por regra do sistema; nenhuma porta publica e aberta")
        eco("    - nada mais e alterado: outros servicos, usuarios, firewall e configuracao do SSH ficam como estao")
        eco("  NESTE COMPUTADOR: so a interface, o atalho e o tunel SSH. O motor e as tarefas rodam no servidor.")
        if not sim:
            if not interativo():
                raise ErroBraia("a instalacao no servidor precisa de confirmacao: repita num terminal, ou acrescente --sim "
                                "(instalador: --sim / -Sim) depois de conferir o destino acima.", SAIDA_USO)
            if not confirmar(f"  Instalar a Braia em {real['host']} como {s.get('USUARIO', '?')}?", padrao=False):
                raise ErroBraia("cancelado; nada foi alterado no servidor.", SAIDA_USO)
        provisionar(v, s, v["porta_remota"], enxuto)
        s = sondar(v)
        estado = estado_do_servico(s)
        if estado.get("servico") != "active":
            raise ErroBraia(f"o servico nao ficou ativo no servidor (situacao: {estado.get('servico', '?')}); veja:  {COMANDO} vps registros")
        v["porta_remota"] = int(estado.get("porta") or v["porta_remota"])
    token = buscar_token(v, s)
    gravar_token_vps(amb, token)
    dados = ler_cliente(amb)
    dados["modo"] = "vps"
    v.setdefault("porta_tunel", PORTA_TUNEL)
    dados["vps"] = {k: v[k] for k in ("destino", "host", "usuario", "porta_ssh", "chave", "porta_remota", "porta_tunel") if v.get(k)}
    gravar_cliente(amb, dados)
    eco(f"  credencial de acesso .... recebida pelo SSH e guardada neste computador (arquivo so do dono; nao exibida)")
    eco(f"  servico no servidor ..... {estado.get('servico', '?')}, PID {estado.get('pid', '?')}, porta {v['porta_remota']} (so 127.0.0.1), "
        f"inicia com o servidor: {'sim' if estado.get('inicioAutomatico') else 'NAO'}")
    v["_sonda"] = s
    return v


def estado_remoto(amb: Ambiente, json_: bool = False) -> int:
    v = config(amb)
    s = sondar(v)
    codigo, saida, erro = rodar_remoto(v, f"{_prefixo(s) if s.get('ELEVA') in ('root', 'sudo') else ''}{EXE_REMOTO} servico estado{' --json' if json_ else ''}\n")
    eco(saida.rstrip() or mascarar(erro.strip()))
    return codigo


def comando_remoto(amb: Ambiente, argumentos: list[str]) -> int:
    """`braia servico <...>` no servidor, ligado a este terminal (configurar provedor, registros, reiniciar...)."""
    v = config(amb)
    for a in argumentos:        # vao para a linha de comando do servidor: so letras, numeros e pontuacao sem efeito no shell
        if not re.fullmatch(r"[A-Za-z0-9_.:=/@+-]+", a):
            raise ErroBraia(f"argumento recusado para o comando remoto: '{a}'", SAIDA_USO)
    s = sondar(v)
    interativo_remoto = argumentos == ["configurar"] or argumentos[:2] == ["configurar", "model"]
    if argumentos[:1] == ["configurar"] and any(x.startswith("-") for x in argumentos[1:]):
        argumentos = ["configurar", "--", *argumentos[1:]]      # opcoes do motor nao sao opcoes do `braia servico`
    args = _base_ssh(v, lote=s.get("ELEVA") != "senha" and not interativo_remoto)
    if interativo_remoto or s.get("ELEVA") == "senha":
        args.append("-t")
    from .cliente import _entrada_do_terminal

    entrada = _entrada_do_terminal() if (interativo_remoto or s.get("ELEVA") == "senha") else subprocess.DEVNULL
    prefixo = "" if s.get("ELEVA") == "root" else "sudo -n " if s.get("ELEVA") == "sudo" else "sudo "
    try:
        return subprocess.run([*args, v["destino"], f"{prefixo}{EXE_REMOTO} servico {' '.join(argumentos)}"], stdin=entrada,
                              env=_env_ssh()).returncode
    finally:
        if entrada not in (None, subprocess.DEVNULL):
            entrada.close()         # type: ignore[union-attr]


def remover_servidor(amb: Ambiente, apagar_dados: bool = False) -> int:
    """Desinstala o servico no servidor e tira do PATH de la os comandos que apontavam para ele."""
    v = config(amb)
    s = sondar(v)
    rc = comando_remoto(amb, ["desinstalar", "--confirmo", *(["--apagar-dados"] if apagar_dados else [])])
    if rc != 0:
        return rc
    if s.get("ELEVA") in ("root", "sudo"):
        # So saem os elos criados na instalacao pelo SSH, e so se ainda apontarem para o executavel removido.
        limpar = (f'for d in /usr/local/bin /usr/bin; do for n in {MARCA} {DADOS["comando"]}; do\n'
                  f'  if [ -L "$d/$n" ] && [ "$(readlink "$d/$n")" = "{EXE_REMOTO}" ]; then rm -f "$d/$n"; fi\n'
                  "done; done\n")
        try:
            subprocess.run([*_base_ssh(v), v["destino"], f"{_prefixo(s)}sh -s"], input=limpar.encode("utf-8"),
                           capture_output=True, timeout=60, env=_env_ssh())
        except (OSError, subprocess.SubprocessError):
            pass
    from .cliente import modo_atual

    if modo_atual(amb) == "vps":
        eco(f"  este computador continua no modo VPS apontando para {v['destino']}; para voltar a usar a Braia, repita a instalacao "
            "(--modo local, ou --modo vps com um servidor).")
    else:
        eco(f"  este computador esta no modo LOCAL e nada mudou nele; a conexao guardada com {v['destino']} so volta a valer "
            "depois de uma nova instalacao com --modo vps.")
    return 0
