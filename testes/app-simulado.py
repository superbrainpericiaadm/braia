#!/usr/bin/env python3
"""Aplicativo de mesa simulado para os testes do `braia` (usado por BRAIA_APP_EXE).

Faz o que o aplicativo de verdade faz ao abrir, no que interessa ao `braia`: le o connection.json da
pasta de dados (BRAIA_APP_DADOS), regrava o registro connections.json com essa conexao como principal
e fica em execucao. Nao abre janela.

  APP_SIMULADO_FALHA=nao-carrega   fica em execucao sem adotar a conexao
  APP_SIMULADO_FALHA=cai           encerra com codigo 3 logo ao abrir
  APP_SIMULADO_SEGUNDOS=N          tempo em execucao (padrao 120)
"""
import json
import os
import re
import sys
import time
from pathlib import Path

falha = os.environ.get("APP_SIMULADO_FALHA", "")
if falha == "cai":
    sys.exit(3)
pasta = Path(os.environ["BRAIA_APP_DADOS"])
pasta.mkdir(parents=True, exist_ok=True)
(pasta / "app-simulado.pid").write_text(str(os.getpid()), encoding="utf-8")
if falha != "nao-carrega":
    try:
        conexao = json.loads((pasta / "connection.json").read_text(encoding="utf-8"))
        remota = conexao.get("remote") or {}
        ident = re.sub(r"[^a-z0-9]+", "-", str(remota.get("label", "remota")).lower()).strip("-") or "remota"
        registro = {"version": 2, "primary": ident, "launchMode": "primary", "lastUsed": ident,
                    "connections": [{"id": "local", "kind": "local", "label": "This device"},
                                    {"id": ident, "kind": "remote", **remota}]}
        (pasta / "connections.json").write_text(json.dumps(registro, indent=2), encoding="utf-8")
    except (OSError, ValueError):
        pass
fim = time.time() + float(os.environ.get("APP_SIMULADO_SEGUNDOS", "120"))
while time.time() < fim and not (pasta / "app-simulado.fechar").exists():
    time.sleep(0.5)
