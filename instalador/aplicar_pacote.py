#!/usr/bin/env python3
"""Aplica o pacote de skills de um produto Braia numa pasta da Braia (HERMES_HOME).

Usado pelo instalador (modos local e servidor) e pela imagem Docker do produto (cont-init).
O pacote e o .tar.zst do braia-skills ja extraido: skills/<categoria>/<skill>/ e produto/.

  python aplicar_pacote.py --pacote PASTA --home HERMES_HOME [--plugin PASTA_DO_PLUGIN] [--perfil NOME]

O que faz (repetivel; nao apaga dado do cliente):
  1. skills/<categoria>: troca so as categorias de fabrica do pacote (skills criadas pelo cliente ficam);
  2. SOUL.md: grava o do produto se nao existe ou se o atual e um SOUL de fabrica (Braia Base/Hermes),
     ANTES da primeira abertura (corrige o "Braia Base" na primeira conversa, Fase 6 item 5);
  3. produto.json: em HOME/produto.json e em HOME/desktop-plugins/braia-especializacao/ (com o plugin.js);
  4. skin do terminal: HOME/skins/<skin_terminal>.yaml e display.skin no config.yaml;
  5. config.inicial.yaml: so preenche chaves que faltam no config.yaml (nunca sobrescreve escolha do cliente);
  6. grava HOME/.braia-produto.json com produto, versao e data (lido por `braia relatorio`).
"""
from __future__ import annotations

import argparse, hashlib, json, shutil, sys, time
from pathlib import Path

FABRICA = ("Sou a Braia, orquestradora", "You are Hermes Agent", "Sou a Braia")


def soul_de_fabrica(texto: str, fabricas: list[str]) -> bool:
    t = texto.strip()
    return not t or any(t == f.strip() for f in fabricas) or t.startswith(FABRICA[1])


def mesclar(base: dict, extra: dict) -> dict:
    for k, v in extra.items():
        if k not in base:
            base[k] = v
        elif isinstance(base[k], dict) and isinstance(v, dict):
            mesclar(base[k], v)
    return base



class _RuamelSafe:
    """PyYAML nao vem na imagem Docker do motor (so ruamel.yaml): mesma interface minima."""
    def __init__(self, ruamel_yaml):
        self._y = ruamel_yaml.YAML(typ="safe", pure=True)
        self._y.default_flow_style = False
        self._y.allow_unicode = True

    def safe_load(self, texto):
        return self._y.load(texto)

    def safe_dump(self, dados, allow_unicode=True, sort_keys=False):
        import io
        buf = io.StringIO()
        self._y.dump(dados, buf)
        return buf.getvalue()


def _yaml():
    try:
        import yaml
        return yaml
    except ImportError:
        pass
    try:
        import ruamel.yaml as ry
        return _RuamelSafe(ry)
    except ImportError:
        return None

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--pacote", required=True, type=Path)
    ap.add_argument("--home", required=True, type=Path)
    ap.add_argument("--plugin", type=Path, help="pasta com plugin.js do braia-especializacao")
    ap.add_argument("--versao", default="")
    a = ap.parse_args()
    pac, home = a.pacote, a.home
    prod_dir = pac / "produto"
    produto = json.loads((prod_dir / "produto.json").read_text(encoding="utf-8"))
    home.mkdir(parents=True, exist_ok=True)

    # 1. skills
    destino = home / "skills"; destino.mkdir(exist_ok=True)
    n = 0
    for cat in sorted((pac / "skills").iterdir()):
        if not cat.is_dir():
            continue
        alvo = destino / cat.name
        if alvo.exists():
            shutil.rmtree(alvo)
        shutil.copytree(cat, alvo)
        n += sum(1 for _ in alvo.rglob("SKILL.md"))

    # 2. SOUL
    soul_prod = prod_dir / "SOUL.md"
    if soul_prod.is_file():
        fabricas = [p.read_text(encoding="utf-8") for p in (prod_dir / "fabrica").glob("SOUL*.md")] if (prod_dir / "fabrica").is_dir() else []
        atual = home / "SOUL.md"
        if not atual.exists() or soul_de_fabrica(atual.read_text(encoding="utf-8", errors="replace"), fabricas):
            shutil.copyfile(soul_prod, atual)
        pe = prod_dir / "SOUL-primeira-execucao.md"
        if pe.is_file() and not (home / "SOUL-primeira-execucao.md").exists():
            shutil.copyfile(pe, home / "SOUL-primeira-execucao.md")

    # 3. produto.json + plugin
    shutil.copyfile(prod_dir / "produto.json", home / "produto.json")
    plug = home / "desktop-plugins" / "braia-especializacao"; plug.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(prod_dir / "produto.json", plug / "produto.json")
    if a.plugin and (a.plugin / "plugin.js").is_file():
        shutil.copyfile(a.plugin / "plugin.js", plug / "plugin.js")

    # 4/5. skin e config
    yaml = _yaml()
    cfg_p = home / "config.yaml"
    if yaml is not None:
        cfg = (yaml.safe_load(cfg_p.read_text(encoding="utf-8")) if cfg_p.exists() else None) or {}
        ini = prod_dir / "config.inicial.yaml"
        if ini.is_file():
            mesclar(cfg, yaml.safe_load(ini.read_text(encoding="utf-8")) or {})
        skin = prod_dir / "skin.yaml"
        if skin.is_file():
            nome = produto.get("skin_terminal") or f"braia-{produto['id']}"
            (home / "skins").mkdir(exist_ok=True)
            shutil.copyfile(skin, home / "skins" / f"{nome}.yaml")
            cfg.setdefault("display", {})["skin"] = nome
        cfg.setdefault("updates", {})["check"] = False
        cfg_p.write_text(yaml.safe_dump(cfg, allow_unicode=True, sort_keys=False), encoding="utf-8")
    else:
        print("aviso: PyYAML ausente; skin e config.inicial nao aplicados", file=sys.stderr)

    # 6. registro
    h = hashlib.sha256((prod_dir / "produto.json").read_bytes()).hexdigest()[:12]
    (home / ".braia-produto.json").write_text(json.dumps({
        "produto": produto["id"], "nome": produto.get("nome"), "versao_skills": a.versao, "skills": n,
        "produto_json_sha": h, "aplicado_em": time.strftime("%Y-%m-%dT%H:%M:%S%z")}, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Braia: pacote {produto['id']} aplicado em {home} ({n} skills)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
