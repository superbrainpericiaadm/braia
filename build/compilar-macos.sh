#!/usr/bin/env bash
# Braia de testes - compila o `braia` no macOS (Intel ou Apple Silicon NATIVO) com o PyInstaller oficial.
# A Super Brain nao tem Mac em 26/11/2026: este roteiro e para os executores macOS do GitHub Actions.
# Compilar no executor NAO equivale a homologar no Mac de um cliente.
#
#   bash build/compilar-macos.sh <python3.12> [pasta-de-trabalho]
#
# Assinatura: se BRAIA_MAC_IDENTIDADE estiver definida (Developer ID autorizado), o SPEC assina com ela.
# Sem ela, o PyInstaller aplica a assinatura ad-hoc, exigida para executar em Apple Silicon.
set -euo pipefail
PY="${1:?informe o python 3.12 (ex.: o do actions/setup-python)}"
AQUI="$(cd "$(dirname "$0")" && pwd)"
RAIZ="$(dirname "$AQUI")"
T="${2:-$RAIZ/.trabalho}"
case "$(uname -m)" in x86_64) ARQ=x64 ;; arm64) ARQ=arm64 ;; *) echo "arquitetura nao suportada: $(uname -m)"; exit 2 ;; esac
LOCK="$AQUI/requirements-build-macos.lock"
[ -f "$LOCK" ] || { echo "Falta $LOCK."; exit 2; }
rm -rf "$T"; mkdir -p "$T/wheels"
"$PY" -m venv "$T/venv"; V="$T/venv/bin/python"
"$V" -m pip download --disable-pip-version-check -q --require-hashes -d "$T/wheels" -r "$LOCK"
"$V" -m pip install --disable-pip-version-check -q --require-hashes --no-index --find-links "$T/wheels" -r "$LOCK"

"$V" "$AQUI/sincronizar-versao.py"
VERSAO="$("$V" -c 'import json,sys;print(json.load(open(sys.argv[1]))["braia"])' "$RAIZ/versao.json")"
SAIDA="$RAIZ/saida/macos-$ARQ"
# Bancada de testes: BRAIA_VERSAO_DE_TESTE compila o mesmo codigo com outro numero, em pasta separada.
if [ -n "${BRAIA_VERSAO_DE_TESTE:-}" ]; then VERSAO="$BRAIA_VERSAO_DE_TESTE"; SAIDA="$RAIZ/saida/teste-$VERSAO-macos-$ARQ"; fi
NOME="braia-$VERSAO-macos-$ARQ"
rm -rf "$SAIDA"
"$V" -m PyInstaller --clean --noconfirm --log-level WARN --distpath "$SAIDA" --workpath "$T/trabalho" "$AQUI/braia.spec"
mv "$SAIDA/braia" "$SAIDA/$NOME"
EXE="$SAIDA/$NOME"
"$EXE" versao --json | tee "$T/versao.json"; echo
grep -q "\"versao\": \"$VERSAO\"" "$T/versao.json" && grep -q '"sistema": "macos"' "$T/versao.json" \
  && grep -q "\"arquitetura\": \"$ARQ\"" "$T/versao.json" && grep -q '"congelado": true' "$T/versao.json" \
  || { echo "o executavel gerado nao se identificou como esperado"; exit 4; }
file "$EXE" | tee "$SAIDA/arquitetura.txt"
if [ -n "${BRAIA_MAC_IDENTIDADE:-}" ]; then codesign --verify --strict --verbose=2 "$EXE"; ASS="assinado (Developer ID)"; else ASS="assinatura ad-hoc (sem Developer ID autorizado; nao notarizado)"; fi
H="$(shasum -a 256 "$EXE" | cut -d' ' -f1)"; echo "$H  $NOME" > "$SAIDA/SHA256SUMS.txt"
printf '{"componente":"braia","versao":"%s","sistema":"macos","arquitetura":"%s","arquivo":"%s","pyinstaller":"%s","modo":"onefile","upx":false,"sha256":"%s","tamanho":%s,"compilado_utc":"%s","lock":"%s","assinatura":"%s"}\n' \
  "$VERSAO" "$ARQ" "$NOME" "$("$V" -m PyInstaller --version)" "$H" "$(stat -f %z "$EXE")" "$(date -u +%FT%TZ)" "$(basename "$LOCK")" "$ASS" > "$SAIDA/build-info.json"
echo "pronto: $EXE ($H)"
