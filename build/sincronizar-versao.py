#!/usr/bin/env python3
"""Propaga o versao.json para os arquivos que precisam do valor embutido.

  python build/sincronizar-versao.py              gera/atualiza tudo
  python build/sincronizar-versao.py --conferir   so confere os instaladores (usado no GitHub Actions);
                                                  sai com 1 se install.sh/install.ps1 estiverem defasados

Gera (nao versionados):   src/braia_cli/_build.py   build/versao-windows.txt
Atualiza (versionados):   o bloco "GERADO" de install.sh e de install.ps1, e o endereco do repositorio
                          nos comandos de uma linha escritos no README.md e em docs/*.md
"""
from __future__ import annotations

import datetime
import json
import os
import re
import subprocess
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]


def _commit() -> str:
    if os.environ.get("GITHUB_SHA"):
        return os.environ["GITHUB_SHA"]
    try:
        r = subprocess.run(["git", "-C", str(RAIZ), "rev-parse", "HEAD"], capture_output=True, text=True, timeout=20)
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def _bloco(texto: str, novo: str, arquivo: str) -> str:
    padrao = re.compile(r"(# --- BEGIN GERADO[^\n]*\n).*?(# --- END GERADO[^\n]*\n)", re.S)
    if not padrao.search(texto):
        sys.exit(f"{arquivo}: bloco GERADO nao encontrado")
    return padrao.sub(lambda m: m.group(1) + novo + m.group(2), texto, count=1)


# Os comandos de uma linha da documentacao citam o repositorio por extenso. Estes sao os dois formatos.
_NA_DOCUMENTACAO = re.compile(r"(raw\.githubusercontent\.com/|\brepos/)"
                              r"([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)(/main/install\.|/contents/install\.)")


def _documentos() -> list[Path]:
    return [d for d in [RAIZ / "README.md", *sorted((RAIZ / "docs").glob("*.md"))] if d.is_file()]


def main() -> int:
    conferir = "--conferir" in sys.argv
    with open(RAIZ / "versao.json", encoding="utf-8") as f:
        bruto = json.load(f)
    dados = {k: v for k, v in bruto.items() if not k.startswith("_")}
    # So para a bancada de testes (atualizacao e volta de versao): compila o MESMO codigo com outro
    # numero de versao. Nao toca nos instaladores e nunca e usado pelo fluxo de release.
    de_teste = os.environ.get("BRAIA_VERSAO_DE_TESTE", "").strip()
    if de_teste:
        dados["braia"] = de_teste
    versao, repo, marca, comando = dados["braia"], dados["repositorio"], dados["marca"], dados["comando"]
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.]+)?", versao):
        sys.exit(f"versao invalida no versao.json: {versao}")

    # Os instaladores de uma linha so chamam o instalador original do Hermes na nossa copia do
    # motor (braia-motor), travada num commit. E isso que vai embutido neles.
    motor = dados["motor"]
    motor_git = motor["repositorio"] if motor["repositorio"].endswith(".git") else motor["repositorio"] + ".git"
    if not re.fullmatch(r"[0-9a-f]{40}", motor["commit"]):
        sys.exit(f"commit do motor invalido no versao.json: {motor['commit']}")
    blocos = {
        "install.sh": (f'BRAIA_MOTOR="{motor_git}"\nBRAIA_RAMO="{motor["ramo"]}"\n'
                       f'BRAIA_COMMIT="{motor["commit"]}"\n'),
        "install.ps1": (f"$BraiaMotor = '{motor_git}'\n$BraiaRamo = '{motor['ramo']}'\n"
                        f"$BraiaCommit = '{motor['commit']}'\n"),
    }
    defasados = []
    for nome, novo in ({} if de_teste else blocos).items():
        caminho = RAIZ / nome
        atual = caminho.read_text(encoding="utf-8")
        esperado = _bloco(atual, novo, nome)
        if esperado != atual:
            defasados.append(nome)
            if not conferir:
                caminho.write_text(esperado, encoding="utf-8", newline="\n")
    for doc in ([] if de_teste else _documentos()):
        atual = doc.read_text(encoding="utf-8")
        esperado = _NA_DOCUMENTACAO.sub(lambda m: m.group(1) + repo + m.group(3), atual)
        if esperado != atual:
            defasados.append(str(doc.relative_to(RAIZ)).replace(os.sep, "/"))
            if not conferir:
                doc.write_text(esperado, encoding="utf-8", newline="\n")
    if conferir:
        if defasados:
            print("defasados em relacao ao versao.json: " + ", ".join(defasados) + " (rode build/sincronizar-versao.py)")
            return 1
        print(f"instaladores e documentacao em dia com o versao.json ({versao}, {repo})")
        return 0

    dados["build"] = {"origem": "teste" if de_teste else "compilado", "commit": _commit(),
                      "data": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")}
    (RAIZ / "src" / "braia_cli" / "_build.py").write_text(
        "# Gerado por build/sincronizar-versao.py a partir do versao.json. Nao editar; nao versionar.\n"
        f"DADOS = {json.dumps(dados, indent=4, ensure_ascii=True)}\n", encoding="utf-8", newline="\n")

    numeros = [int(x) for x in re.match(r"(\d+)\.(\d+)\.(\d+)", versao).groups()] + [0]
    (RAIZ / "build" / "versao-windows.txt").write_text(f"""# Gerado por build/sincronizar-versao.py. Recurso de versao do executavel Windows (PyInstaller).
VSVersionInfo(
  ffi=FixedFileInfo(filevers={tuple(numeros)}, prodvers={tuple(numeros)}, mask=0x3f, flags=0x0, OS=0x40004,
                    fileType=0x1, subtype=0x0, date=(0, 0)),
  kids=[
    StringFileInfo([StringTable('041604B0', [
      StringStruct('CompanyName', 'Super Brain'),
      StringStruct('FileDescription', 'Braia - terminal e servico'),
      StringStruct('FileVersion', '{versao}'),
      StringStruct('InternalName', '{comando}'),
      StringStruct('LegalCopyright', 'Super Brain'),
      StringStruct('OriginalFilename', '{comando}.exe'),
      StringStruct('ProductName', 'Braia'),
      StringStruct('ProductVersion', '{versao}')])]),
    VarFileInfo([VarStruct('Translation', [1046, 1200])])
  ]
)
""", encoding="utf-8", newline="\n")
    print(f"versao {versao} | repositorio {repo} | commit {dados['build']['commit'][:12] or '(sem git)'}"
          + (f" | atualizados: {', '.join(defasados)}" if defasados else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
