#!/usr/bin/env python3
"""Braia de testes (Super Brain) - prova da PERGUNTA do instalador num console de verdade (Windows).

O instalador do Windows pergunta "LOCAL, VPS ou servidor" com Read-Host, e o `braia` pergunta o
endereco do servidor, quando ha uma pessoa numa janela de console. Esta prova abre um PowerShell num
console proprio (com janela, que fica oculta), cola nele o comando de uma linha SEM -Modo e digita as
respostas na entrada desse console, como um teclado faria (WriteConsoleInput). Le a tela do proprio
console para saber quando a pergunta apareceu e o que foi mostrado.

Confere:
  1. a pergunta aparece e a resposta "1" instala no modo LOCAL;
  2. uma resposta que nao existe termina com erro de uso (codigo 2) e nada muda;
  3. numa reinstalacao, Enter mantem o modo instalado;
  4. a resposta "2" (VPS) leva a pergunta do endereco SSH; um endereco invalido e recusado (codigo 2)
     antes de qualquer conexao, e o modo instalado nao muda.

Nao instala o motor nem inicia nada (-NaoIniciar) e usa uma pasta propria (BRAIA_BASE): nao toca outra
instalacao, o PATH do usuario, a area de trabalho nem o aplicativo de mesa.

Uso:  python testes/provar-pergunta-windows.py --pasta DIR [--ramo v0.4.0] [--repositorio dono/nome] [--privado]
  --privado   a release e rascunho: a credencial de leitura vem de GH_TOKEN ou do `gh auth token`
              (vai so pelo ambiente do processo; nunca e mostrada nem gravada).
  --completo  em vez das quatro conferencias acima, cola o comando PRINCIPAL, sem parametros, na
              instalacao de verdade deste usuario: responde 1 (LOCAL), recusa a conexao do provedor de
              IA quando ela e oferecida e confere que a Braia iniciou, que a interface abriu e que
              tudo continua em execucao depois de o console fechar. Instala e inicia de verdade
              (motor, atalho, interface): e para uma maquina de prova ou para quem quer isso mesmo.
"""
import argparse
import ctypes
import os
import re
import subprocess
import sys
import time
from ctypes import wintypes
from pathlib import Path

if os.name != "nt":
    sys.exit("esta prova e so para o Windows (Linux e macOS: testes/provar-pergunta.sh)")

k = ctypes.WinDLL("kernel32", use_last_error=True)
CREATE_NEW_CONSOLE, CREATE_NO_WINDOW = 0x00000010, 0x08000000
GENERIC_RW, COMPARTILHAR, ABRIR_EXISTENTE = 0xC0000000, 0x3, 3
INVALIDO = wintypes.HANDLE(-1).value


class COORD(ctypes.Structure):
    _fields_ = [("X", wintypes.SHORT), ("Y", wintypes.SHORT)]


class SMALL_RECT(ctypes.Structure):
    _fields_ = [("Left", wintypes.SHORT), ("Top", wintypes.SHORT), ("Right", wintypes.SHORT), ("Bottom", wintypes.SHORT)]


class INFO_DA_TELA(ctypes.Structure):
    _fields_ = [("dwSize", COORD), ("dwCursorPosition", COORD), ("wAttributes", wintypes.WORD),
                ("srWindow", SMALL_RECT), ("dwMaximumWindowSize", COORD)]


class TECLA(ctypes.Structure):
    _fields_ = [("bKeyDown", wintypes.BOOL), ("wRepeatCount", wintypes.WORD), ("wVirtualKeyCode", wintypes.WORD),
                ("wVirtualScanCode", wintypes.WORD), ("uChar", wintypes.WCHAR), ("dwControlKeyState", wintypes.DWORD)]


class _EVENTO(ctypes.Union):
    _fields_ = [("KeyEvent", TECLA), ("preenchimento", ctypes.c_byte * 16)]


class REGISTRO(ctypes.Structure):
    _fields_ = [("EventType", wintypes.WORD), ("Event", _EVENTO)]


k.CreateFileW.restype = wintypes.HANDLE
k.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
k.GetConsoleScreenBufferInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(INFO_DA_TELA)]
k.ReadConsoleOutputCharacterW.argtypes = [wintypes.HANDLE, wintypes.LPWSTR, wintypes.DWORD, COORD, ctypes.POINTER(wintypes.DWORD)]
k.WriteConsoleInputW.argtypes = [wintypes.HANDLE, ctypes.POINTER(REGISTRO), wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
k.CloseHandle.argtypes = [wintypes.HANDLE]
k.AttachConsole.argtypes = [wintypes.DWORD]
k.GetConsoleWindow.restype = ctypes.c_void_p


def _abrir(nome: str):
    h = k.CreateFileW(nome, GENERIC_RW, COMPARTILHAR, None, ABRIR_EXISTENTE, 0, None)
    return None if h in (None, INVALIDO) else h


def tela() -> str:
    """O texto do console a que este processo esta ligado, do inicio ate o cursor."""
    h = _abrir("CONOUT$")
    if h is None:
        return ""
    try:
        info = INFO_DA_TELA()
        if not k.GetConsoleScreenBufferInfo(h, ctypes.byref(info)):
            return ""
        largura = info.dwSize.X
        linhas, lido, buf = [], wintypes.DWORD(), ctypes.create_unicode_buffer(largura + 1)
        for y in range(info.dwCursorPosition.Y + 1):
            if not k.ReadConsoleOutputCharacterW(h, buf, largura, COORD(0, y), ctypes.byref(lido)):
                break
            linha = buf.value[:lido.value]
            linhas.append(linha if len(linha.rstrip()) == largura else linha.rstrip() + "\n")   # linha cheia: continua na seguinte
        return "".join(linhas)
    finally:
        k.CloseHandle(h)


def digitar(texto: str) -> bool:
    """Poe as teclas na entrada do console, como um teclado; termina com Enter."""
    h = _abrir("CONIN$")
    if h is None:
        return False
    try:
        feitos = wintypes.DWORD()
        for letra in texto + "\r":
            for apertada in (True, False):
                r = REGISTRO()
                r.EventType = 1                                  # KEY_EVENT
                r.Event.KeyEvent.bKeyDown = apertada
                r.Event.KeyEvent.wRepeatCount = 1
                r.Event.KeyEvent.wVirtualKeyCode = 0x0D if letra == "\r" else 0
                r.Event.KeyEvent.uChar = letra
                if not k.WriteConsoleInputW(h, ctypes.byref(r), 1, ctypes.byref(feitos)):
                    return False
        return True
    finally:
        k.CloseHandle(h)


def main() -> int:
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--pasta", required=True)
    ap.add_argument("--ramo", default="main")
    ap.add_argument("--repositorio", default="superbrainpericiaadm/braia-testes")
    ap.add_argument("--privado", action="store_true")
    ap.add_argument("--completo", action="store_true")
    ap.add_argument("--opcoes", default="", help="com --completo: opcoes do instalador (ex.: \"-Modo vps -PortaRemota 59262\")")
    ap.add_argument("--resposta", action="append", default=[], metavar="PERGUNTA=RESPOSTA",
                    help="com --completo e --opcoes: o que digitar quando cada pergunta aparecer, na ordem")
    a = ap.parse_args()
    if (a.opcoes or a.resposta) and not a.completo:
        print("--opcoes e --resposta so valem com --completo")
        return 2
    if a.opcoes and not re.fullmatch(r"[A-Za-z0-9 @:._-]+", a.opcoes):
        print("opcoes invalidas")
        return 2
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", a.repositorio) or not re.fullmatch(r"[A-Za-z0-9_./-]+", a.ramo):
        print("repositorio ou ramo invalido")
        return 2
    pasta = Path(a.pasta).resolve()
    telas = pasta / "telas"
    telas.mkdir(parents=True, exist_ok=True)
    base = pasta / "base"
    exe = base / "bin" / "braia.exe"
    powershell = os.path.expandvars(r"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe")

    amb = {n: v for n, v in os.environ.items() if n.upper() not in ("BRAIA_NAO_INTERATIVO", "BRAIA_MODO", "BRAIA_VPS", "BRAIA_BASE")}
    if a.completo:
        base = Path(os.environ["LOCALAPPDATA"]) / "braia-testes"       # a instalacao de verdade deste usuario
        exe = base / "bin" / "braia.exe"
    else:
        amb["BRAIA_BASE"] = str(base)
    segredo = ""
    if a.privado:
        segredo = amb.get("GH_TOKEN") or amb.get("BRAIA_GITHUB_TOKEN") or ""
        if not segredo:
            try:
                segredo = subprocess.run(["gh", "auth", "token"], capture_output=True, text=True, timeout=30,
                                         creationflags=CREATE_NO_WINDOW).stdout.strip()
            except (OSError, subprocess.SubprocessError):
                segredo = ""
        if not segredo:
            print("--privado precisa de GH_TOKEN no ambiente ou do gh autenticado")
            return 2
        amb["GH_TOKEN"] = segredo
    else:
        amb.pop("GH_TOKEN", None)
        amb.pop("BRAIA_GITHUB_TOKEN", None)

    url = f"https://raw.githubusercontent.com/{a.repositorio}/{a.ramo}/install.ps1"
    opcoes = (" " + a.opcoes if a.opcoes else "") if a.completo else " -NaoIniciar -SemApp -SemAtalho -SemPath"
    colado = (f"& ([scriptblock]::Create((Invoke-RestMethod '{url}'))){opcoes}; "
              "Write-Host ('FIM-DA-PROVA codigo=' + [string]$global:LASTEXITCODE); [void][Console]::ReadLine()")

    passou = falhou = 0

    def ok(texto: str) -> None:
        nonlocal passou
        passou += 1
        print(f"PASSOU  {texto}")

    def nok(texto: str, detalhe: str = "") -> None:
        nonlocal falhou
        falhou += 1
        print(f"FALHOU  {texto}" + (f"\n        {detalhe}" if detalhe else ""))

    def confere(texto: str, condicao: bool, detalhe: str = "") -> None:
        ok(texto) if condicao else nok(texto, detalhe)

    def modo() -> str:
        try:
            r = subprocess.run([str(exe), "modo"], capture_output=True, text=True, timeout=60, env=amb,
                               stdin=subprocess.DEVNULL, creationflags=CREATE_NO_WINDOW)
            return (r.stdout or "").strip().splitlines()[0] if r.stdout.strip() else f"(sem saida; codigo {r.returncode})"
        except (OSError, subprocess.SubprocessError) as e:
            return f"(erro: {e})"

    def rodar(nome: str, respostas: list, limite: float = 420.0):
        """Abre o console, cola o comando, digita cada resposta quando a pergunta aparece. Devolve (codigo, tela, janela)."""
        si = subprocess.STARTUPINFO()
        si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        si.wShowWindow = 0                                       # a janela existe, mas fica oculta
        p = subprocess.Popen([powershell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", colado],
                             creationflags=CREATE_NEW_CONSOLE, startupinfo=si, env=amb)
        k.FreeConsole()
        ligado, inicio = False, time.time()
        while time.time() - inicio < 20 and not ligado:
            ligado = bool(k.AttachConsole(p.pid))
            ligado or time.sleep(0.2)
        texto, codigo, janela, pendentes, desde = "", None, False, list(respostas), 0
        if ligado:
            janela = bool(k.GetConsoleWindow())
            while time.time() - inicio < limite:
                texto = tela()
                m = re.search(r"FIM-DA-PROVA codigo=(-?\d*)", texto)
                if m:
                    codigo = int(m.group(1)) if m.group(1) not in ("", "-") else 0
                    break
                # Qualquer das perguntas esperadas, nao so a primeira: o instalador so pergunta o que
                # falta (um endereco de servidor ja guardado, por exemplo, nao e pedido de novo).
                for i, (pergunta, resposta) in enumerate(pendentes):
                    if pergunta in texto[desde:]:
                        desde = len(texto)
                        time.sleep(0.5)
                        digitar(resposta)
                        pendentes.pop(i)
                        break
                if p.poll() is not None:
                    break
                time.sleep(0.4)
            digitar("")                                          # Enter: libera o ReadLine do fim
            k.FreeConsole()
        try:
            p.wait(timeout=30)
        except subprocess.TimeoutExpired:
            p.kill()
        if pendentes:
            texto += "\n[pergunta que NAO apareceu: " + " | ".join(x[0] for x in pendentes) + "]\n"
        if segredo and segredo in texto:
            texto = "[tela apagada: continha a credencial]"
        limpo = texto.replace(os.path.expanduser("~"), r"C:\Users\<usuario>")
        (telas / f"{nome}.txt").write_text(limpo, encoding="utf-8")
        return codigo, texto, janela

    print(f"== prova da pergunta do instalador | {a.repositorio} ({a.ramo}) | Windows | pasta {str(pasta).replace(os.path.expanduser('~'), '~')}")

    if a.completo:
        def estado() -> dict:
            try:
                r = subprocess.run([str(exe), "estado", "--json"], capture_output=True, text=True, timeout=120, env=amb,
                                   stdin=subprocess.DEVNULL, creationflags=CREATE_NO_WINDOW)
                import json

                return json.loads((r.stdout or "").strip().splitlines()[-1])
            except (OSError, subprocess.SubprocessError, ValueError, IndexError):
                return {}

        if a.opcoes or a.resposta:
            # Roteiro livre: quem chama diz as opcoes e o que digitar; aqui so se confere o que vale para qualquer modo.
            respostas = [tuple(r.partition("=")[::2]) for r in a.resposta]
            print(f"-- comando colado num console com as opcoes informadas ({len(respostas)} resposta(s) a digitar)")
            c, t, j = rodar("completo", respostas, limite=2400.0)
            confere("o console da prova tem janela (e o caso de uma pessoa no PowerShell)", j)
            confere("nenhuma pergunta ficou esperando: o instalador terminou sozinho (codigo 0)", c == 0, f"codigo {c}")
            nao_feitas = re.search(r"\[pergunta que NAO apareceu: ([^\]]*)\]", t)
            if nao_feitas:
                print(f"        observacao: nao foi perguntado (o instalador ja tinha o valor): {nao_feitas.group(1)}")
            confere("o instalador conferiu o SHA-256 do executavel", "SHA-256 confere" in t)
            confere("o resumo informa que iniciou com sucesso", "iniciou com sucesso: SIM" in t)
            confere("a credencial do GitHub nao aparece na tela", not (segredo and segredo in t))
            print(f"== resultado: {passou} passaram, {falhou} falharam (Windows, comando colado num console de verdade)")
            return 0 if falhou == 0 else 1

        print("-- comando principal, sem parametros, colado num console: pergunta, instala, inicia e abre a interface")
        c, t, j = rodar("completo", [("Escolha [1/2/3]", "1"), ("Conectar o provedor de IA agora?", "n")], limite=2400.0)
        confere("o console da prova tem janela (e o caso de uma pessoa no PowerShell)", j)
        confere("a pergunta LOCAL ou VPS apareceu no console", "onde a Braia vai rodar?" in t)
        confere("o instalador terminou sozinho (codigo 0)", c == 0, f"codigo {c}")
        confere("o instalador conferiu o SHA-256 do executavel", "SHA-256 confere" in t)
        confere("com o motor no ar, a conexao do provedor de IA foi oferecida no console (recusada nesta prova)",
                "Conectar o provedor de IA agora? (fluxo do proprio motor)" in t)
        confere("nenhuma pergunta esperada ficou sem aparecer", "pergunta que NAO apareceu" not in t)
        confere("o resumo informa o modo LOCAL e que iniciou com sucesso", "modo LOCAL | iniciou com sucesso: SIM" in t)
        confere("o resumo informa a interface aberta e o provedor de IA pendente",
                "interface: ABERTA" in t and "provedor de IA: PENDENTE" in t)
        time.sleep(5)
        e = estado()
        confere("o console fechou e a Braia continua em execucao e responde",
                e.get("http") == 200 and e.get("modo") == "local", f"estado: http={e.get('http')} modo={e.get('modo')}")
        confere("o modo gravado e LOCAL", modo() == "local", modo())
        confere("a credencial do GitHub nao aparece na tela", not (segredo and segredo in t))
        print(f"== resultado: {passou} passaram, {falhou} falharam (Windows, comando principal num console de verdade)")
        return 0 if falhou == 0 else 1

    print("-- 1. console com janela e sem -Modo: a pergunta aparece e a resposta 1 instala no modo LOCAL")
    c, t, j = rodar("01-resposta-1", [("Escolha [1/2/3]", "1")])
    confere("o console da prova tem janela (e o caso de uma pessoa no PowerShell)", j)
    confere("a pergunta apareceu no console", "onde a Braia vai rodar?" in t)
    confere("as tres opcoes foram mostradas", "2) VPS" in t)
    confere("o instalador terminou depois da resposta (codigo 0)", c == 0, f"codigo {c}")
    confere("o resumo informa o modo LOCAL, sem iniciar", "modo LOCAL | NAO iniciada" in t)
    confere("o modo gravado e LOCAL", modo() == "local", modo())

    print("-- 2. resposta que nao existe: erro de uso, nada muda")
    c, t, _ = rodar("02-resposta-invalida", [("Escolha [1/2/3]", "x")])
    confere("resposta nao reconhecida termina com erro de uso (codigo 2)", c == 2, f"codigo {c}")
    confere("o erro diz o que responder", "responda 1, 2 ou 3" in t)
    confere("o modo instalado continua LOCAL", modo() == "local", modo())

    print("-- 3. reinstalacao: Enter mantem o modo instalado")
    c, t, _ = rodar("03-enter", [("Escolha [1/2/3]", "")])
    confere("a pergunta oferece manter o modo instalado", "Enter mantem o modo instalado: local" in t)
    confere("a reinstalacao terminou (codigo 0)", c == 0, f"codigo {c}")
    confere("o modo instalado continua LOCAL", modo() == "local", modo())

    print("-- 4. resposta 2 (VPS): o endereco do servidor tambem e perguntado no console")
    c, t, _ = rodar("04-resposta-2", [("Escolha [1/2/3]", "2"), ("Endereco SSH da sua VPS", "-oProxyCommand=x")])
    confere("a pergunta do endereco SSH apareceu no console", "Endereco SSH da sua VPS" in t)
    confere("endereco que parece opcao do ssh e recusado (codigo 2)", c == 2, f"codigo {c}")
    confere("o erro explica o formato do endereco", "destino invalido" in t)
    confere("o modo instalado continua LOCAL (nenhuma conexao foi tentada)", modo() == "local", modo())

    achou = bool(segredo) and any(segredo in f.read_text(encoding="utf-8", errors="ignore") for f in telas.glob("*.txt"))
    confere("a credencial do GitHub nao aparece nas telas", not achou)
    print(f"== resultado: {passou} passaram, {falhou} falharam (Windows, pergunta pelo console)")
    return 0 if falhou == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
