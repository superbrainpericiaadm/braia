#!/usr/bin/env python3
"""BRAIA de testes - gera os icones do aplicativo a partir da logo oficial da Super Brain.

Nao cria arte nova: reutiliza o gerador ja aprovado (gerar_icone_braia.py, o mesmo que
produziu desktop/braia.ico usado hoje na barra de tarefas) e apenas grava os formatos
que cada sistema pede, com os nomes que o Hermes Desktop espera em apps/desktop/assets:

  icon.ico / icon-dark.ico     Windows (16 a 256 px)  -> copia byte a byte do braia.ico aprovado
  icon.png / icon-dark.png     Linux e janela (1024 px)
  icon.icns / icon-dark.icns   macOS (pacote)
  icon-mac.png                 macOS (Dock): mesma arte, com a margem padrao do macOS

Uso: python gerar-icones.py LOGO_OFICIAL.png GERADOR_APROVADO.py ICO_APROVADO.ico PASTA_DE_SAIDA
"""
import importlib.util
import shutil
import sys
from pathlib import Path

from PIL import Image

logo_path, gerador_path, ico_aprovado, saida = sys.argv[1], sys.argv[2], Path(sys.argv[3]), Path(sys.argv[4])
spec = importlib.util.spec_from_file_location("gerador", gerador_path)
gerador = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gerador)

saida.mkdir(parents=True, exist_ok=True)
logo = Image.open(logo_path).convert("RGB")
base, mascara, caixa = gerador.mestre(logo)

# Windows: exatamente o arquivo ja aprovado.
for nome in ("icon.ico", "icon-dark.ico"):
    shutil.copyfile(ico_aprovado, saida / nome)

# Linux / janela: 1024 px, mesma funcao de desenho do .ico.
grande = gerador.quadro(base, mascara, 1024)
for nome in ("icon.png", "icon-dark.png"):
    grande.save(saida / nome, "PNG", optimize=True)

# macOS: o pacote .icns traz de 16 a 1024 px.
for nome in ("icon.icns", "icon-dark.icns"):
    grande.save(saida / nome, "ICNS", sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])

# Dock do macOS: a grade da Apple deixa margem em volta (arte em 824 de 1024 px).
dock = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
arte = gerador.quadro(base, mascara, 824)
dock.paste(arte, (100, 100), arte)
dock.save(saida / "icon-mac.png", "PNG", optimize=True)

for arquivo in sorted(saida.iterdir()):
    print(f"{arquivo.name:16} {arquivo.stat().st_size:>8} bytes")
print(f"palavra-marca na logo: x {caixa[0]}-{caixa[2]}, y {caixa[1]}-{caixa[3]} | quadrado mestre de {base.width} px")
