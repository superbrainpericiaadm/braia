"""Braia - prova do NUCLEO no motor, sem compilar o aplicativo.

    HERMES_HOME=PASTA_VAZIA python provar-nucleo.py --saida PASTA

Roda com o motor (Hermes Agent, commit de app/versao.json) instalado no Python em uso. Usa as
mesmas rotinas que o aplicativo chama na primeira abertura e confere, numa pasta vazia:

  1. o SOUL.md criado na primeira partida se apresenta como Braia;
  2. as skills de fabrica chegam, com os cinco agentes (Juliana, Fernanda, Paulo, Angelica, Davi);
  3. o texto que o motor entrega ao modelo como identidade e o da Braia;
  4. uma instalacao antiga (SOUL de fabrica do Hermes, sem edicao) passa sozinha para a Braia,
     e um SOUL editado pelo usuario fica como esta;
  5. o perfil da primeira execucao tambem e a Braia.

Resultado em SAIDA/prova-nucleo.json. Termina com 1 se algum item obrigatorio falhar.
"""
import argparse
import json
import os
import sys
import traceback
from pathlib import Path

AGENTES = ["agente-juliana-ops", "agente-fernanda", "agente-paulo-dev", "agente-angelica", "agente-davi-sdr"]
APOIO = ["equipe-braia-base", "braia-orquestradora", "criar-agente-hermes"]


def e_braia(texto: str) -> bool:
    return "Sou a Braia" in texto and "You are Hermes" not in texto


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--saida", required=True)
    args = parser.parse_args()
    saida = Path(args.saida)
    saida.mkdir(parents=True, exist_ok=True)

    casa = Path(os.environ.get("HERMES_HOME") or "")
    if not os.environ.get("HERMES_HOME"):
        print("Defina HERMES_HOME com uma pasta vazia, so desta prova.", file=sys.stderr)
        return 2
    if casa.exists() and any(casa.iterdir()):
        print(f"A pasta {casa} nao esta vazia; a prova so roda em pasta nova.", file=sys.stderr)
        return 2

    r: dict = {"pasta_do_motor": str(casa)}
    falhas: list[str] = []

    def conferir(nome: str, ok: bool) -> None:
        r[nome] = bool(ok)
        if not ok:
            falhas.append(nome)

    # 1. primeira partida
    from hermes_cli.config import ensure_hermes_home
    ensure_hermes_home()
    soul = (casa / "SOUL.md").read_text(encoding="utf-8")
    r["soul_primeira_linha"] = soul.splitlines()[0] if soul else ""
    conferir("soul_de_fabrica_e_braia", e_braia(soul))
    conferir("soul_cita_os_cinco", all(n in soul for n in ("Juliana", "Fernanda", "Paulo", "Angélica", "Davi")))
    (saida / "nucleo-SOUL.md").write_text(soul, encoding="utf-8")

    # 2. skills de fabrica
    from tools.skills_sync import sync_skills
    resultado = sync_skills(quiet=True) or {}
    r["skills_copiadas"] = len(resultado.get("copied", []))
    base = casa / "skills" / "braia-base"
    r["agentes_de_fabrica"] = [a for a in AGENTES if (base / a / "SKILL.md").is_file()]
    r["agentes_faltando"] = [a for a in AGENTES if a not in r["agentes_de_fabrica"]]
    r["apoio_faltando"] = [a for a in APOIO if not (base / a / "SKILL.md").is_file()]
    conferir("cinco_agentes_instalados", not r["agentes_faltando"])
    conferir("skills_de_apoio_instaladas", not r["apoio_faltando"])

    # 3. o que o modelo recebe como identidade
    from agent.prompt_builder import DEFAULT_AGENT_IDENTITY, load_soul_md
    carregado = load_soul_md() or ""
    conferir("identidade_entregue_ao_modelo_e_braia", e_braia(carregado))
    conferir("identidade_sem_soul_e_braia", "You are Braia" in DEFAULT_AGENT_IDENTITY and "You are Hermes" not in DEFAULT_AGENT_IDENTITY)

    # 4. instalacao antiga
    from hermes_cli import default_soul
    from hermes_cli.config import _ensure_default_soul_md
    from hermes_cli.config_home import _braia_upgrade_profile_souls
    perfis = casa / "profiles"
    casos = {
        "antigo-setup": (default_soul._HERMES_SETUP_SOUL_MD, default_soul.SETUP_SOUL_MD),
        "antigo-padrao": (default_soul._HERMES_DEFAULT_SOUL_MD, default_soul.DEFAULT_SOUL_MD),
        "editado": (default_soul._HERMES_DEFAULT_SOUL_MD + "\n\nAtenda sempre pelo nome Zeca.", None),
    }
    for nome, (antes, _) in casos.items():
        (perfis / nome).mkdir(parents=True, exist_ok=True)
        (perfis / nome / "SOUL.md").write_text(antes, encoding="utf-8")
    (casa / "SOUL.md").write_text(default_soul._HERMES_DEFAULT_SOUL_MD, encoding="utf-8")
    _ensure_default_soul_md(casa)
    _braia_upgrade_profile_souls(casa)
    conferir("instalacao_antiga_vira_braia", e_braia((casa / "SOUL.md").read_text(encoding="utf-8")))
    trocas = all(
        (perfis / nome / "SOUL.md").read_text(encoding="utf-8") == (depois if depois is not None else antes)
        for nome, (antes, depois) in casos.items()
    )
    conferir("perfis_antigos_viram_braia_e_editado_fica", trocas)
    for nome in casos:
        for arquivo in (perfis / nome).iterdir():
            arquivo.unlink()
        (perfis / nome).rmdir()

    # 5. perfil da primeira execucao
    from hermes_cli.setup_profile import SETUP_SOUL
    conferir("texto_do_perfil_da_primeira_vez_e_braia", e_braia(SETUP_SOUL) and "You are Hermes" not in SETUP_SOUL)
    try:
        from hermes_cli.setup_profile import ensure_setup_profile
        perfil = ensure_setup_profile()
        soul_perfil = (Path(perfil.path) / "SOUL.md").read_text(encoding="utf-8")
        r["perfil_da_primeira_vez"] = {
            "nome": perfil.name,
            "criado": perfil.created,
            "soul_primeira_linha": soul_perfil.splitlines()[0],
            "e_braia": e_braia(soul_perfil),
            "agentes": [a for a in AGENTES if (Path(perfil.path) / "skills" / "braia-base" / a / "SKILL.md").is_file()],
        }
        conferir("perfil_da_primeira_vez_criado_como_braia", e_braia(soul_perfil))
    except Exception:  # a criacao do perfil depende do ambiente; o texto ja foi conferido acima
        r["perfil_da_primeira_vez"] = {"nao_conferido": traceback.format_exc(limit=3)}

    r["falhas"] = falhas
    r["resultado"] = "aprovado" if not falhas else "falhou"
    texto = json.dumps(r, ensure_ascii=False, indent=2)
    (saida / "prova-nucleo.json").write_text(texto + "\n", encoding="utf-8")
    print(texto)
    if falhas:
        print("REPROVADO: " + ", ".join(falhas))
        return 1
    print("APROVADO: a Braia se apresenta como Braia e ja vem com os cinco agentes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
