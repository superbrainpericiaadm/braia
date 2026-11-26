# -*- mode: python ; coding: utf-8 -*-
# Braia de testes (Super Brain) - executavel `braia`. Arquivo SPEC versionado (PyInstaller 6.x).
#
#   pyinstaller --clean --noconfirm --distpath <saida> --workpath <trabalho> build/braia.spec
#   (antes: python build/sincronizar-versao.py, que gera src/braia_cli/_build.py e build/versao-windows.txt)
#
# Modo ONEFILE: um unico arquivo por sistema e arquitetura, com um SHA-256 para conferir.
# O programa so usa a biblioteca padrao e todo o codigo Python fica dentro do proprio executavel;
# o que vai para a pasta temporaria sao as bibliotecas nativas, carregadas na partida. O servico
# do Linux roda com /tmp proprio (PrivateTmp), entao a limpeza periodica do /tmp nao o afeta.
# Sem UPX (evita falso positivo de antivirus). Nenhum caminho absoluto da maquina de compilacao
# e nenhum arquivo de dados ou segredo incluido.
import os
import sys

AQUI = os.path.abspath(SPECPATH)
RAIZ = os.path.dirname(AQUI)
FONTE = os.path.join(RAIZ, 'src')
ICONE_WIN = os.path.join(AQUI, 'recursos', 'braia.ico')
icone = ICONE_WIN if sys.platform == 'win32' and os.path.exists(ICONE_WIN) else None
versao_win = os.path.join(AQUI, 'versao-windows.txt') if sys.platform == 'win32' else None

a = Analysis(
    [os.path.join(FONTE, 'braia.py')],
    pathex=[FONTE],
    binaries=[],
    datas=[],
    hiddenimports=['braia_cli._build'],
    hookspath=[],
    runtime_hooks=[],
    # Modulos da biblioteca padrao que o programa nao usa: menos tamanho e menos superficie.
    excludes=['tkinter', 'unittest', 'pydoc', 'doctest', 'lib2to3', 'idlelib', 'test', 'sqlite3',
              'xmlrpc', 'pdb', 'turtle', 'curses'],
    noarchive=False,
    optimize=1,
)
pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    a.binaries,
    a.datas,
    [],
    name='braia',
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,
    runtime_tmpdir=None,
    console=True,
    disable_windowed_traceback=False,
    argv_emulation=False,
    target_arch=None,
    codesign_identity=os.environ.get('BRAIA_MAC_IDENTIDADE') or None,
    entitlements_file=None,
    icon=icone,
    version=versao_win,
)
