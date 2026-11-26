"""O motor da Braia: Hermes Agent na versao fixada, instalado pelo instalador oficial.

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

from .nucleo import (MOTOR, SAIDA_FALHA_MOTOR, SAIDA_INTERROMPIDO, SAIDA_REQUISITO, SISTEMA, Ambiente, ErroBraia,
                     aviso, baixar_https, eco, ler_token, limpar_env_filho, mascarar, sha256_arquivo)

_NOME_INSTALADOR = "install.ps1" if SISTEMA == "windows" else "install.sh"
URL_INSTALADOR = f"https://raw.githubusercontent.com/NousResearch/hermes-agent/{MOTOR['commit']}/scripts/{_NOME_INSTALADOR}"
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


def requisitos(amb: Ambiente) -> None:
    """Confere o que o instalador do motor precisa. Nao altera nada."""
    faltas = []
    if SISTEMA != "windows":
        for prog, pacote in (("bash", "bash"), ("curl", "curl"), ("git", "git")):
            if not shutil.which(prog):
                faltas.append(f"falta o programa '{prog}' (instale o pacote {pacote})")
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


def _conter_path_usuario(antes: str | None, pasta_bin: Path) -> None:
    """Windows: o instalador oficial poe a pasta do comando `hermes` do motor no INICIO do PATH do
    usuario. Na Braia isso tomaria o lugar do `hermes` que a pessoa ja tenha. A entrada sai."""
    try:
        import winreg

        depois = _ler_path_usuario()
        if depois is None or depois == antes:
            return
        alvo = str(pasta_bin).rstrip("\\").lower()
        mantidos = [p for p in depois.split(";") if p.strip() and p.strip().rstrip("\\").lower() != alvo]
        novo = ";".join(mantidos)
        if novo == depois:
            return
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment", 0, winreg.KEY_SET_VALUE | winreg.KEY_QUERY_VALUE) as k:
            try:
                tipo = winreg.QueryValueEx(k, "Path")[1]
            except OSError:
                tipo = winreg.REG_EXPAND_SZ
            winreg.SetValueEx(k, "Path", 0, tipo, novo)
        eco("  PATH do usuario preservado (a pasta do motor nao fica no PATH)")
    except Exception as e:      # nunca derruba a instalacao por causa disto
        aviso(f"nao foi possivel conferir o PATH do usuario apos instalar o motor: {e}")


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
    if SISTEMA == "windows":
        cmd = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(instalador), "-Commit", c,
               "-HermesHome", str(amb.hh), "-InstallDir", str(amb.rt), "-NonInteractive"]
        if enxuto:
            cmd += ["-SkipBrowser", "-SkipComputerUse"]
    else:
        cmd = ["bash", str(instalador), "--commit", c, "--hermes-home", str(amb.hh), "--dir", str(amb.rt),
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
                eco(f"  ... {int(decorrido)} s  {ultima['linha'][:90]}")
                proximo += 30.0
            time.sleep(0.5)
        leitor.join(10)
    if SISTEMA == "windows":
        _conter_path_usuario(path_antes, amb.hh / "bin")
    segundos = int(time.monotonic() - t0)
    if proc.returncode != 0 or not instalado(amb):
        cauda = _cauda(registro, 15)
        raise ErroBraia(f"a instalacao do motor falhou (codigo {proc.returncode}); ultimas linhas de {registro}:\n{cauda}",
                        SAIDA_FALHA_MOTOR)
    eco(f"  motor instalado em {segundos} s")
    return segundos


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
