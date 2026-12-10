#!/usr/bin/env bash
# Prova do verificador (B1): pacote limpo passa; pacote com app-update.yml, latest.yml ou URL de feed reprova.
set -u
aqui="$(cd "$(dirname "$0")" && pwd)"; t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
v() { node "$aqui/verificar-sem-atualizador.mjs" "$@" >/dev/null; echo $?; }
mkdir -p "$t/limpo/win-unpacked/resources"; echo '{"name":"braia"}' > "$t/limpo/win-unpacked/resources/package.json"
printf 'publish: null\n' > "$t/limpo/builder-effective-config.yaml"
falhas=0
[ "$(v "$t/limpo")" = 0 ] && echo "OK   pacote limpo passa" || { echo "ERRO pacote limpo reprovado"; falhas=1; }
cp -r "$t/limpo" "$t/a"; printf 'provider: github\n' > "$t/a/win-unpacked/resources/app-update.yml"
[ "$(v "$t/a")" = 1 ] && echo "OK   app-update.yml reprova" || { echo "ERRO app-update.yml passou"; falhas=1; }
cp -r "$t/limpo" "$t/b"; echo x > "$t/b/latest-linux.yml"
[ "$(v "$t/b")" = 1 ] && echo "OK   latest-linux.yml reprova" || { echo "ERRO latest.yml passou"; falhas=1; }
cp -r "$t/limpo" "$t/c"; echo '{"feed":"https://github.com/NousResearch/hermes-agent/releases/latest"}' > "$t/c/win-unpacked/resources/x.json"
[ "$(v "$t/c")" = 1 ] && echo "OK   URL de feed do Hermes reprova" || { echo "ERRO URL de feed passou"; falhas=1; }
cp -r "$t/limpo" "$t/d"; printf 'publish:\n  provider: github\n' > "$t/d/builder-effective-config.yaml"; printf 'publish: [github]\n' >> "$t/d/builder-effective-config.yaml"
[ "$(v "$t/d")" = 1 ] && echo "OK   publish ligado reprova" || { echo "ERRO publish ligado passou"; falhas=1; }
cp -r "$t/limpo" "$t/e"; echo x > "$t/e/Braia.appinstaller"
[ "$(v "$t/e")" = 1 ] && echo "OK   .appinstaller reprova" || { echo "ERRO .appinstaller passou"; falhas=1; }
exit $falhas
