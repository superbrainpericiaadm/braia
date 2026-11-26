#!/usr/bin/env python3
"""Monta os arquivos de uma release de testes a partir do que cada plataforma compilou.

Usado pelo GitHub Actions (.github/workflows/braia-release.yml), depois que cada executor nativo
guardou o seu executavel. Tambem roda numa maquina qualquer, para conferir uma pasta de saida.

  python build/montar-release.py --baixados DIR --resultados DIR --saida dist --notas notas.md
                                 [--exigir-testes true|false] [--repositorio org/repo] [--commit SHA]

  --baixados     uma subpasta por plataforma (braia-linux-x64, ...), cada uma com o executavel,
                 o SHA256SUMS.txt e o build-info.json gerados por build/compilar-*
  --resultados   arquivos resultado-<plataforma>.json com o desfecho de cada etapa de verificacao

Gera em --saida:  os executaveis, SHA256SUMS.txt (o que os instaladores conferem) e manifesto.json.
Gera em --notas:  o texto da release, com o que foi e o que nao foi verificado em cada plataforma.

Saida: 0 ok | 3 falta plataforma ou verificacao e --exigir-testes esta ligado | 4 SHA-256 nao confere
       | 5 nenhum executavel encontrado. Nenhuma credencial e lida ou escrita por este roteiro.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import shutil
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
ALVOS = [
    ("linux-x64", "Linux x64", ""), ("linux-arm64", "Linux ARM64", ""),
    ("macos-x64", "macOS Intel", ""), ("macos-arm64", "macOS Apple Silicon", ""),
    ("windows-x64", "Windows x64", ".exe"), ("windows-arm64", "Windows ARM64", ".exe"),
]
ETAPAS = [("compilacao", "compilacao"), ("unidade", "testes de unidade"),
          ("instalacao_local", "instalacao em uma linha (modos do computador do cliente)"), ("servico_vps", "servico do sistema (modo servidor)")]
TEXTO = {"success": "passou", "failure": "FALHOU", "skipped": "nao executado", "cancelled": "cancelado", "": "sem registro"}


def sha256(arquivo: Path) -> str:
    h = hashlib.sha256()
    with open(arquivo, "rb") as f:
        for bloco in iter(lambda: f.read(1 << 20), b""):
            h.update(bloco)
    return h.hexdigest()


def ler_json(arquivo: Path) -> dict:
    try:
        with open(arquivo, encoding="utf-8-sig") as f:
            dados = json.load(f)
        return dados if isinstance(dados, dict) else {}
    except (OSError, ValueError):
        return {}


def soma_declarada(pasta: Path, nome: str) -> str:
    try:
        for linha in (pasta / "SHA256SUMS.txt").read_text(encoding="utf-8-sig").splitlines():
            partes = linha.split()
            if len(partes) == 2 and partes[1].lstrip("*") == nome:
                return partes[0].lower()
    except OSError:
        pass
    return ""


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--baixados", required=True)
    p.add_argument("--resultados", default="")
    p.add_argument("--saida", required=True)
    p.add_argument("--notas", required=True)
    p.add_argument("--exigir-testes", default="true", choices=["true", "false"])
    p.add_argument("--repositorio", default="")
    p.add_argument("--commit", default="")
    a = p.parse_args()

    versao_json = {k: v for k, v in ler_json(RAIZ / "versao.json").items() if not k.startswith("_")}
    versao = versao_json["braia"]
    repositorio = a.repositorio or versao_json["repositorio"]
    baixados, saida = Path(a.baixados), Path(a.saida)
    if saida.exists():
        shutil.rmtree(saida)
    saida.mkdir(parents=True)

    arquivos, indisponiveis, pendencias, somas = [], [], [], []
    for alvo, titulo, sufixo in ALVOS:
        sistema, arquitetura = alvo.split("-")
        nome = f"braia-{versao}-{alvo}{sufixo}"
        resultado = ler_json(Path(a.resultados) / f"resultado-{alvo}.json") if a.resultados else {}
        verificacao = {chave: str(resultado.get(chave, "")) for chave, _ in ETAPAS}
        origem = next((c for c in (baixados / f"braia-{alvo}" / nome, baixados / alvo / nome) if c.is_file()), None)
        if origem is None:
            motivo = ("a compilacao falhou neste executor" if verificacao["compilacao"] == "failure"
                      else "nenhum executavel foi entregue por este executor")
            indisponiveis.append({"alvo": alvo, "titulo": titulo, "motivo": motivo, "verificacao": verificacao})
            pendencias.append(f"{titulo}: {motivo}")
            continue
        soma, declarada = sha256(origem), soma_declarada(origem.parent, nome)
        if declarada != soma:
            print(f"ERRO: SHA-256 de {nome} nao confere com o SHA256SUMS.txt do executor "
                  f"(declarado {declarada or 'ausente'}, calculado {soma})", file=sys.stderr)
            return 4
        shutil.copy2(origem, saida / nome)
        somas.append(f"{soma}  {nome}")
        for chave, descricao in ETAPAS[1:]:
            if verificacao[chave] != "success":
                pendencias.append(f"{titulo}: {descricao} - {TEXTO.get(verificacao[chave], verificacao[chave])}")
        arquivos.append({"arquivo": nome, "alvo": alvo, "titulo": titulo, "sistema": sistema, "arquitetura": arquitetura,
                         "sha256": soma, "tamanho": origem.stat().st_size,
                         "compilacao": ler_json(origem.parent / "build-info.json"), "verificacao": verificacao})
    if not arquivos:
        print("ERRO: nenhum executavel encontrado em " + str(baixados), file=sys.stderr)
        return 5

    (saida / "SHA256SUMS.txt").write_text("\n".join(sorted(somas, key=lambda s: s.split()[1])) + "\n",
                                          encoding="ascii", newline="\n")
    agora = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    manifesto = {"produto": versao_json["marca"], "canal": versao_json["canal"], "versao": versao, "tag": f"v{versao}",
                 "repositorio": repositorio, "commit": a.commit, "gerado_utc": agora, "motor": versao_json.get("motor", {}),
                 "aplicativo": versao_json.get("aplicativo", {}), "arquivos": arquivos, "indisponiveis": indisponiveis}
    (saida / "manifesto.json").write_text(json.dumps(manifesto, indent=2, ensure_ascii=True) + "\n",
                                          encoding="ascii", newline="\n")

    bruto = f"https://raw.githubusercontent.com/{repositorio}/main"
    app = versao_json.get("aplicativo") or {}
    com_app = ", ".join(f"`{alvo}`" for alvo in sorted(app.get("arquivos") or {})) or "nenhuma"
    ps = f"& ([scriptblock]::Create((irm {bruto}/install.ps1)))"
    linhas = [f"# Braia de testes {versao}", "",
              "Release de **testes** da Super Brain. Nao e a versao de producao.", "",
              "## Instalar em uma linha", "",
              "O comando principal pergunta onde a Braia vai rodar. **LOCAL**: motor, agendador, dados e interface no "
              "computador. **VPS**: motor, agendador e dados no servidor do cliente (Linux com systemd); o computador so "
              "abre a interface, por tunel SSH.", "",
              "| Sistema | Comando principal (terminal comum, sem administrador) |", "|---|---|",
              f"| Windows | `irm {bruto}/install.ps1 \\| iex` |",
              f"| Linux | `curl -fsSL {bruto}/install.sh \\| bash` |",
              f"| macOS | `curl -fsSL {bruto}/install.sh \\| bash` |", "",
              "| Sistema | Modo | Comando |", "|---|---|---|",
              f"| Windows | LOCAL | `{ps} -Modo local` |",
              f"| Windows | VPS | `{ps} -Modo vps -Vps usuario@endereco` |",
              f"| Linux e macOS | LOCAL | `curl -fsSL {bruto}/install.sh \\| bash -s -- --modo local` |",
              f"| Linux e macOS | VPS | `curl -fsSL {bruto}/install.sh \\| bash -s -- --modo vps --vps usuario@endereco` |",
              f"| Linux e macOS, no proprio servidor | servidor | `curl -fsSL {bruto}/install.sh \\| sudo bash -s -- --modo servidor` |",
              f"| Windows, no proprio servidor | servidor | PowerShell como Administrador: `{ps} -Modo servidor` |",
              "", "No modo VPS, o que roda no computador e a interface, o atalho e o tunel; o motor, o agendador e os dados "
              "ficam no servidor e continuam com o computador desligado. O modo `servidor` e o que ate a 0.3.x se chamava `vps`.",
              "", f"Para esta versao exata, acrescente `--versao {versao}` (ou `-Versao {versao}` no Windows). "
              "Com o repositorio privado, ou enquanto a release for rascunho, veja `docs/INSTALACAO.md`.", "",
              f"Interface com a identidade Braia (aplicativo de mesa {app.get('versao', '?')}, release `{app.get('tag', '?')}`): "
              f"disponivel para {com_app}. Nas demais plataformas o motor e instalado e a interface fica indisponivel "
              "(o instalador informa; nenhum painel generico e aberto no lugar).", "",
              "## Arquivos e verificacao", "",
              "| Plataforma | Arquivo | Unidade | Instalacao (cliente) | Servico (servidor) |", "|---|---|---|---|---|"]
    for item in arquivos:
        v = item["verificacao"]
        linhas.append(f"| {item['titulo']} | `{item['arquivo']}` | {TEXTO.get(v['unidade'], v['unidade'])} | "
                      f"{TEXTO.get(v['instalacao_local'], v['instalacao_local'])} | {TEXTO.get(v['servico_vps'], v['servico_vps'])} |")
    for item in indisponiveis:
        linhas.append(f"| {item['titulo']} | indisponivel: {item['motivo']} | - | - | - |")
    linhas += ["", "As colunas vem dos executores do GitHub Actions desta compilacao, com o motor e o aplicativo simulados. "
               "Elas nao substituem a homologacao na maquina de um cliente.", "",
               "Integridade: os instaladores conferem o SHA-256 de cada executavel contra o `SHA256SUMS.txt` desta release "
               "antes de instalar. Os executaveis nao tem assinatura de codigo.", "",
               f"Commit: `{a.commit or 'nao informado'}` | gerado em {agora}"]
    Path(a.notas).write_text("\n".join(linhas) + "\n", encoding="utf-8", newline="\n")

    print(f"release v{versao}: {len(arquivos)} de {len(ALVOS)} plataformas em {saida}")
    for item in pendencias:
        print("  pendencia: " + item)
    if pendencias and a.exigir_testes == "true":
        print("ERRO: ha plataforma ou verificacao pendente e --exigir-testes esta ligado; o rascunho nao deve ser criado.",
              file=sys.stderr)
        return 3
    return 0


if __name__ == "__main__":
    sys.exit(main())
