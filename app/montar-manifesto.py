#!/usr/bin/env python3
"""Braia de testes - aplicativo de mesa: monta a pasta da release em rascunho.

    python3 app/montar-manifesto.py --recebido PASTA --saida PASTA --notas ARQUIVO

Le os artefatos baixados dos jobs (instaladores e arquivos prova-*.json), copia os
instaladores para a pasta de saida e escreve SHA256SUMS.txt e manifesto-app.json.

Recusa montar a release (codigo 1) se faltar algum arquivo das quatro plataformas
obrigatorias (Linux x64, macOS x64, macOS arm64, Windows x64) ou se a prova de abertura
de alguma delas nao estiver aprovada. Arquivos de plataformas opcionais (ARM64 de Linux e
de Windows) entram quando existem, com o resultado da prova que tiverem.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import sys
from pathlib import Path

AQUI = Path(__file__).resolve().parent

# (sistema, arquitetura, sufixo do nome, formato, obrigatorio, prova exigida)
ARQUIVOS = [
    ("linux", "x64", "linux-x64.AppImage", "AppImage", True, False),
    ("linux", "x64", "linux-x64.deb", "deb", True, True),
    ("linux", "x64", "linux-x64.rpm", "rpm", True, False),
    ("macos", "x64", "macos-x64.zip", "zip (Braia.app)", True, True),
    ("macos", "x64", "macos-x64.dmg", "dmg", True, True),
    ("macos", "arm64", "macos-arm64.zip", "zip (Braia.app)", True, True),
    ("macos", "arm64", "macos-arm64.dmg", "dmg", True, True),
    ("windows", "x64", "windows-x64-instalador.exe", "instalador NSIS", True, True),
    ("linux", "arm64", "linux-arm64.AppImage", "AppImage", False, False),
    ("linux", "arm64", "linux-arm64.deb", "deb", False, False),
    ("linux", "arm64", "linux-arm64.rpm", "rpm", False, False),
    ("windows", "arm64", "windows-arm64-instalador.exe", "instalador NSIS", False, False),
]


def sha256(caminho: Path) -> str:
    h = hashlib.sha256()
    with caminho.open("rb") as f:
        for bloco in iter(lambda: f.read(1 << 20), b""):
            h.update(bloco)
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--recebido", required=True)
    ap.add_argument("--saida", required=True)
    ap.add_argument("--notas", required=True)
    a = ap.parse_args()

    versao_json = json.loads((AQUI / "versao.json").read_text(encoding="utf-8"))
    versao = versao_json["braia"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", versao):
        print(f"versao invalida em app/versao.json: {versao}", file=sys.stderr)
        return 1
    recebido = Path(a.recebido)
    saida = Path(a.saida)
    saida.mkdir(parents=True, exist_ok=True)

    provas = {}
    executores = {}
    for arq in sorted(recebido.rglob("prova-*.json")):
        dados = json.loads(arq.read_text(encoding="utf-8-sig"))
        executores[(dados.get("sistema"), dados.get("arquitetura"))] = dados.get("executor")
        for p in dados.get("provas", []):
            provas[p["arquivo"]] = p

    erros = []
    itens = []
    for sistema, arquitetura, sufixo, formato, obrigatorio, prova_exigida in ARQUIVOS:
        nome = f"Braia-Testes-{versao}-{sufixo}"
        origem = recebido / nome
        if not origem.is_file():
            if obrigatorio:
                erros.append(f"falta o arquivo obrigatorio {nome}")
            continue
        prova = provas.get(nome, {})
        resultado = prova.get("resultado", "nao_executado")
        if prova_exigida and resultado != "aprovado":
            erros.append(f"{nome}: prova de abertura '{resultado}' (exigido: aprovado)")
        destino = saida / nome
        shutil.copy2(origem, destino)
        itens.append({
            "arquivo": nome,
            "sistema": sistema,
            "arquitetura": arquitetura,
            "formato": formato,
            "obrigatorio": obrigatorio,
            "sha256": sha256(destino),
            "bytes": destino.stat().st_size,
            "prova_de_abertura": {
                "resultado": resultado,
                "executor": executores.get((sistema, arquitetura)),
                "conferido": prova.get("conferido", "sem prova de abertura nesta execucao"),
                "detalhes": prova.get("detalhes", {}),
            },
        })

    if erros:
        for e in erros:
            print(f"::error::{e}")
        return 1

    env = os.environ
    servidor = env.get("GITHUB_SERVER_URL", "https://github.com")
    repositorio = env.get("GITHUB_REPOSITORY", "")
    execucao = env.get("GITHUB_RUN_ID", "")
    manifesto = {
        "produto": "Braia - aplicativo de mesa (ambiente de testes)",
        "versao": versao,
        "tag": f"app-{versao}",
        "situacao": "rascunho; nao publicado",
        "repositorio": repositorio,
        "commit": env.get("GITHUB_SHA", ""),
        "ramo": env.get("GITHUB_REF_NAME", ""),
        "execucao": {
            "id": execucao,
            "tentativa": env.get("GITHUB_RUN_ATTEMPT", ""),
            "evento": env.get("GITHUB_EVENT_NAME", ""),
            "endereco": f"{servidor}/{repositorio}/actions/runs/{execucao}" if repositorio and execucao else "",
        },
        "origem": {
            "hermes_agent": versao_json["hermes"],
            "variante": versao_json["variante"],
            "node": versao_json["node"],
            "electron": versao_json["electron"],
            "electron_builder": versao_json["electronBuilder"],
            "servidor_padrao": versao_json["servidorPadrao"],
        },
        "assinatura": {
            "windows": "sem assinatura Authenticode (nao ha certificado de assinatura de codigo)",
            "macos": "assinatura local (ad-hoc); sem Developer ID e sem notarizacao da Apple",
            "linux": "pacotes sem assinatura GPG",
        },
        "prova_de_abertura": "aprovacao de ABERTURA (instalar ou extrair, abrir, processo vivo, imagem da tela), nao de uso",
        "arquivos": itens,
    }
    (saida / "manifesto-app.json").write_text(json.dumps(manifesto, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    somas = "".join(f"{i['sha256']}  {i['arquivo']}\n" for i in sorted(itens, key=lambda i: i["arquivo"]))
    (saida / "SHA256SUMS.txt").write_text(somas, encoding="utf-8", newline="\n")

    rotulo = {"aprovado": "aprovado", "falhou": "FALHOU", "nao_executado": "nao executado"}
    linhas = [
        f"Aplicativo de mesa da Braia de testes, versao {versao}. **Rascunho: nao publicado.**",
        "",
        f"Compilado no GitHub Actions a partir do commit `{manifesto['commit'][:12]}` deste repositorio "
        f"e do Hermes Agent `{versao_json['hermes']['commit'][:12]}` (variante Light, cliente somente remoto). "
        f"Execucao: {manifesto['execucao']['endereco']}",
        "",
        "| Arquivo | Sistema | Prova de abertura |",
        "|---|---|---|",
    ]
    for i in itens:
        linhas.append(f"| `{i['arquivo']}` | {i['sistema']} {i['arquitetura']} | {rotulo.get(i['prova_de_abertura']['resultado'], i['prova_de_abertura']['resultado'])} |")
    linhas += [
        "",
        "A prova e de **abertura** (instalar ou extrair, abrir, processo vivo, imagem da tela), nao de uso.",
        "",
        "Limites conhecidos: o instalador do Windows nao tem assinatura Authenticode; o aplicativo do macOS tem "
        "assinatura local (ad-hoc), sem Developer ID e sem notarizacao da Apple; os pacotes Linux nao tem assinatura GPG.",
        "",
    ]

    # Limites que saem das proprias provas: quem abriu sem o isolamento do Chromium e quem nao foi aberto.
    def marca(item, chave):
        return str(item["prova_de_abertura"]["detalhes"].get(chave, "")).lower()

    sem_isolamento = [i for i in itens if marca(i, "processos_com_no_sandbox") == "true"]
    com_isolamento = [i for i in itens if marca(i, "processos_com_no_sandbox") == "false"]
    if sem_isolamento:
        executores_ditos = sorted({i["prova_de_abertura"]["executor"] or "executor nao informado" for i in sem_isolamento})
        texto = (
            "Isolamento do Chromium no Linux: na prova (" + "; ".join(executores_ditos) + "), "
            + ", ".join(f"`{i['arquivo']}`" for i in sem_isolamento)
            + (" abriram" if len(sem_isolamento) > 1 else " abriu")
            + " com os processos em `--no-sandbox`, isto e, sem o isolamento do Chromium. Esse parametro e "
            "acrescentado pelo proprio lancador do pacote quando o sistema nao permite user namespaces sem privilegio."
        )
        if com_isolamento:
            texto += " Sem esse parametro na prova: " + ", ".join(f"`{i['arquivo']}`" for i in com_isolamento) + "."
        linhas += [texto, ""]
    sem_prova = [i for i in itens if i["prova_de_abertura"]["resultado"] == "nao_executado"]
    if sem_prova:
        linhas += [
            "Sem prova de abertura nesta execucao (nao foi instalado nem aberto): "
            + ", ".join(f"`{i['arquivo']}`" for i in sem_prova) + ".",
            "",
        ]
    linhas += [
        "Integridade: `SHA256SUMS.txt`. Origem e resultado de cada arquivo: `manifesto-app.json`.",
        "",
    ]
    Path(a.notas).write_text("\n".join(linhas), encoding="utf-8", newline="\n")

    print(somas, end="")
    print(f"{len(itens)} arquivo(s) em {saida}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
