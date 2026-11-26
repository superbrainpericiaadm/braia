#!/usr/bin/env bash
# Braia de testes - compila o `braia` (Linux x64 ou ARM64 NATIVO) com o PyInstaller oficial.
#
# O executavel do PyInstaller leva junto a libpython do interpretador usado na compilacao. Para
# rodar em distribuicoes antigas (e nao repetir o defeito B-01), o interpretador e o
# "python-build-standalone" (astral-sh), compilado para glibc 2.17 e conferido pelo SHA-256. O
# resultado passa pela trava de glibc (build/trava-glibc.sh, alvo 2.35 = Ubuntu 22.04).
#
#   bash build/compilar-linux.sh [pasta-de-trabalho]      (padrao ~/.cache/braia-build)
#
# Sem root, sem sudo. Saida: saida/linux-<arq>/braia-<versao>-linux-<arq>
set -euo pipefail

PBS_TAG=20261124
PY_VER=3.12.16
case "$(uname -m)" in
  x86_64)  ARQ=x64;   PBS_ARQ=x86_64-unknown-linux-gnu;  PBS_SHA=6774c7f49ee21c1723f7ac91961a5bf9f3ee3ae6e4d82ff58bd358958b546461 ;;
  aarch64) ARQ=arm64; PBS_ARQ=aarch64-unknown-linux-gnu; PBS_SHA=2e6b3576f96d5b8861e4c265ea6db3d19eb24027bbd6c22f044544989444b20b ;;
  *) echo "arquitetura nao suportada: $(uname -m)"; exit 2 ;;
esac
GLIBC_ALVO="${GLIBC_ALVO:-2.35}"

AQUI="$(cd "$(dirname "$0")" && pwd)"
RAIZ="$(dirname "$AQUI")"
T="${1:-$HOME/.cache/braia-build}"
LOCK="$AQUI/requirements-build-linux-$ARQ.lock"
[ -f "$LOCK" ] || { echo "Falta $LOCK."; exit 2; }
mkdir -p "$T/cache" "$T/wheels"

PBS="cpython-$PY_VER+$PBS_TAG-$PBS_ARQ-install_only.tar.gz"
if [ ! -f "$T/cache/$PBS" ]; then
  curl --proto '=https' --tlsv1.2 -fsSL -o "$T/cache/$PBS.parcial" \
    "https://github.com/astral-sh/python-build-standalone/releases/download/$PBS_TAG/${PBS//+/%2B}"
  mv "$T/cache/$PBS.parcial" "$T/cache/$PBS"
fi
echo "$PBS_SHA  $T/cache/$PBS" | sha256sum -c - || { echo "TRAVA: SHA-256 do interpretador nao confere"; rm -f "$T/cache/$PBS"; exit 3; }
rm -rf "$T/python"; mkdir -p "$T/python"; tar -xzf "$T/cache/$PBS" -C "$T/python" --strip-components=1

rm -rf "$T/venv"; "$T/python/bin/python3" -m venv "$T/venv"; V="$T/venv/bin/python"
"$V" -m pip download --disable-pip-version-check -q --require-hashes -d "$T/wheels" -r "$LOCK"
"$V" -m pip install --disable-pip-version-check -q --require-hashes --no-index --find-links "$T/wheels" -r "$LOCK"

"$V" "$AQUI/sincronizar-versao.py"
VERSAO="$("$V" -c 'import json,sys;print(json.load(open(sys.argv[1]))["braia"])' "$RAIZ/versao.json")"
SAIDA="$RAIZ/saida/linux-$ARQ"
# Bancada de testes: BRAIA_VERSAO_DE_TESTE compila o mesmo codigo com outro numero, em pasta separada.
if [ -n "${BRAIA_VERSAO_DE_TESTE:-}" ]; then VERSAO="$BRAIA_VERSAO_DE_TESTE"; SAIDA="$RAIZ/saida/teste-$VERSAO-linux-$ARQ"; fi
NOME="braia-$VERSAO-linux-$ARQ"
rm -rf "$T/trabalho" "$SAIDA"
"$V" -m PyInstaller --clean --noconfirm --log-level WARN --distpath "$SAIDA" --workpath "$T/trabalho" "$AQUI/braia.spec"
mv "$SAIDA/braia" "$SAIDA/$NOME"
EXE="$SAIDA/$NOME"
"$EXE" versao --json | tee "$T/versao.json"; echo
grep -q "\"versao\": \"$VERSAO\"" "$T/versao.json" && grep -q '"sistema": "linux"' "$T/versao.json" \
  && grep -q "\"arquitetura\": \"$ARQ\"" "$T/versao.json" && grep -q '"congelado": true' "$T/versao.json" \
  || { echo "o executavel gerado nao se identificou como esperado"; exit 4; }

# Trava de glibc: o onefile se descompacta em tempo de execucao; confere o executavel e o conteudo dele.
X="$T/extraido"; rm -rf "$X"; mkdir -p "$X"
( cd "$X" && "$V" - "$EXE" <<'PY'
import os
import sys
from PyInstaller.archive.readers import CArchiveReader
arquivo = CArchiveReader(sys.argv[1])
for nome in arquivo.toc:
    dados = arquivo.extract(nome)
    if dados and dados[:4] == b'\x7fELF':
        os.makedirs(os.path.dirname(nome) or '.', exist_ok=True)
        open(nome, 'wb').write(dados)
PY
)
cp "$EXE" "$X/braia"
bash "$AQUI/trava-glibc.sh" "$X" "$GLIBC_ALVO" | tee "$SAIDA/trava-glibc.txt"
rm -rf "$X"

H="$(sha256sum "$EXE" | cut -d' ' -f1)"
echo "$H  $NOME" > "$SAIDA/SHA256SUMS.txt"
cat > "$SAIDA/build-info.json" <<EOF
{"componente":"braia","versao":"$VERSAO","sistema":"linux","arquitetura":"$ARQ","arquivo":"$NOME",
 "python":"$PY_VER (python-build-standalone $PBS_TAG, sha256 $PBS_SHA)","pyinstaller":"$("$V" -m PyInstaller --version)",
 "modo":"onefile","upx":false,"glibc_alvo":"$GLIBC_ALVO","sha256":"$H","tamanho":$(stat -c %s "$EXE"),
 "compilado_utc":"$(date -u +%FT%TZ)","lock":"$(basename "$LOCK")","assinatura":"nao assinado"}
EOF
echo "pronto: $EXE ($H)"
