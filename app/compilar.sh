#!/usr/bin/env bash
# Braia - aplicativo de mesa: compila o "dist" a partir da fonte do Hermes Agent.
#
#   bash app/compilar.sh FONTE INFO
#
#   FONTE  checkout limpo do Hermes Agent no commit fixado em app/versao.json
#   INFO   pasta (criada se faltar) que recebe os registros desta etapa
#
# As mesmas etapas em Linux, macOS e Windows (Git Bash):
#   npm ci (dependencias travadas no package-lock do Hermes)  ->  sobreposicao da Braia
#   ->  npm run build (variante Light: cliente somente remoto)  ->  melhorias sobre o dist.
#
# HERMES_DESKTOP_VARIANT, BRAIA_DESKTOP_BRAND, BRAIA_REMOTE_URL e HERMES_BUNDLE_ENV_JSON vem
# do fluxo (lidas de app/versao.json) e valem tambem para o empacotamento, que roda depois.
# Nenhuma credencial entra aqui: o endereco padrao do servidor e 127.0.0.1, sem token.
set -euo pipefail

[ "$#" -eq 2 ] || { echo "uso: bash compilar.sh FONTE INFO" >&2; exit 2; }
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FONTE="$(cd "$1" && pwd)"
mkdir -p "$2"
INFO="$(cd "$2" && pwd)"

for v in HERMES_DESKTOP_VARIANT BRAIA_DESKTOP_BRAND HERMES_BUNDLE_ENV_JSON; do
  [ -n "${!v:-}" ] || { echo "Falta a variavel de ambiente $v" >&2; exit 2; }
done

valor() { ( cd "$AQUI" && node -p "require('./versao.json').$1" ); }

esperado="$(valor hermes.commit)"
atual="$(git -C "$FONTE" rev-parse HEAD)"
[ "$atual" = "$esperado" ] || { echo "A fonte esta em $atual; app/versao.json pede $esperado" >&2; exit 3; }
[ "$(node -v)" = "v$(valor node)" ] || { echo "Node $(node -v); app/versao.json pede v$(valor node)" >&2; exit 3; }

{
  echo "braia: $(valor braia)"
  echo "hermes: $atual"
  echo "node: $(node -v)"
  echo "pnpm: $(pnpm -v)"
  echo "sistema: $(uname -srm)"
} | tee "$INFO/ambiente.txt"

echo "== dependencias (pnpm, lock do Hermes) =="
( cd "$FONTE" && pnpm install --frozen-lockfile --filter "{./apps/desktop}..." )

# Desde o 1.0.5 o Electron nao e baixado sozinho: o empacotamento recusa sem este preparo.
node "$FONTE/scripts/build/electron-runtime.mjs" --source "$FONTE"

echo "== sobreposicao da Braia =="
node "$AQUI/sobreposicao/aplicar-sobreposicao.mjs" --fonte "$FONTE"
node "$AQUI/sobreposicao/portar-fonte.mjs" --fonte "$FONTE"
git -C "$FONTE" status --porcelain > "$INFO/arquivos-alterados-na-fonte.txt"

if [ "$HERMES_DESKTOP_VARIANT" != "light" ]; then
  echo "== motor embutido (payload: Python + Hermes) =="
  ( cd "$FONTE/apps/desktop" && pnpm run payload )
fi

echo "== compilacao (npm run build) =="
( cd "$FONTE/apps/desktop" && rm -rf dist release build/packager && pnpm run build )

echo "== melhorias da Braia sobre o dist =="
node "$AQUI/sobreposicao/melhorias/aplicar-melhorias.mjs" --dist "$FONTE/apps/desktop/dist" --relatorio "$INFO/melhorias.txt"
cp "$FONTE/apps/desktop/build/install-stamp.json" "$INFO/install-stamp.json"
echo "dist pronto em $FONTE/apps/desktop/dist"
