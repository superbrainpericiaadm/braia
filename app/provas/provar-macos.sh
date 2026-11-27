#!/usr/bin/env bash
# Braia - prova de ABERTURA do aplicativo de mesa no macOS.
#
#   bash app/provas/provar-macos.sh PACOTES VERSAO ARQUITETURA SAIDA
#
# Feita para o executor macOS do GitHub Actions. Parte dos arquivos que serao ENTREGUES:
# extrai o .zip, confere a assinatura e a arquitetura do Braia.app, monta o .dmg e confere o
# que ha dentro, abre o aplicativo extraido, espera, confere que o processo continua vivo e
# guarda a imagem da tela. Registra tambem a avaliacao do Gatekeeper, sem alterar nada no
# sistema: sem certificado e notarizacao da Apple, a avaliacao esperada e de rejeicao.
#
# E prova de ABERTURA, nao de uso: nao ha servidor da Braia nesta maquina. O aplicativo foi
# gerado nesta mesma maquina (sem marca de quarentena de download).
# Resultado em SAIDA/prova-macos-<arquitetura>.json. Termina com 1 se o aplicativo nao abrir.
set -uo pipefail

[ "$#" -eq 4 ] || { echo "uso: bash provar-macos.sh PACOTES VERSAO ARQUITETURA SAIDA" >&2; exit 2; }
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACOTES="$(cd "$1" && pwd)"
VERSAO="$2"
ARCH="$3"
mkdir -p "$4"
SAIDA="$(cd "$4" && pwd)"
ESPERA="${ESPERA:-25}"
BASE="Braia-$VERSAO-macos-$ARCH"
ZIP="$PACOTES/$BASE.zip"
DMG="$PACOTES/$BASE.dmg"
TRABALHO="$(mktemp -d)"
case "$ARCH" in x64) mach=x86_64 ;; *) mach="$ARCH" ;; esac

for f in "$ZIP" "$DMG"; do
  [ -f "$f" ] || { echo "Falta o pacote $f" >&2; exit 2; }
done
sistema="macOS $(sw_vers -productVersion) ($(uname -m))"
echo "sistema: $sistema"

# ---- .zip -----------------------------------------------------------------------------
echo "== .zip: extracao e conferencias =="
mkdir -p "$TRABALHO/zip"
ditto -x -k "$ZIP" "$TRABALHO/zip"
APP="$TRABALHO/zip/Braia.app"
zip_tem_app=false
[ -d "$APP" ] && zip_tem_app=true
PLIST="$APP/Contents/Info.plist"
campo() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2> /dev/null || true; }
bundle_id="$(campo CFBundleIdentifier)"
nome="$(campo CFBundleName)"
executavel="$(campo CFBundleExecutable)"
versao_app="$(campo CFBundleShortVersionString)"
minimo="$(campo LSMinimumSystemVersion)"
arquiteturas="$(lipo -archs "$APP/Contents/MacOS/$executavel" 2> /dev/null || true)"
arch_ok=false
printf '%s' "$arquiteturas" | grep -qw "$mach" && arch_ok=true
assinatura_ok=false
codesign --verify --deep --strict --verbose=2 "$APP" > "$SAIDA/zip-codesign-verify.txt" 2>&1 && assinatura_ok=true
codesign -dv --verbose=4 "$APP" > "$SAIDA/zip-codesign-detalhe.txt" 2>&1 || true
assinatura_tipo="$(grep -m1 '^Signature=' "$SAIDA/zip-codesign-detalhe.txt" | sed 's/^Signature=//')"
gatekeeper="$(spctl --assess --type execute -vv "$APP" 2>&1 | tr '\n' ' ' || true)"
quarentena="$(xattr -p com.apple.quarantine "$APP" 2> /dev/null || echo ausente)"
echo "id: $bundle_id | nome: $nome | executavel: $executavel | versao: $versao_app | macOS minimo: $minimo | arquiteturas: $arquiteturas"
echo "assinatura valida: $assinatura_ok ($assinatura_tipo) | Gatekeeper: $gatekeeper | quarentena: $quarentena"

# ---- .dmg -----------------------------------------------------------------------------
echo "== .dmg: montagem e conferencias =="
dmg_tem_app=false; dmg_tem_atalho=false; dmg_assinatura_ok=false
mkdir -p "$TRABALHO/dmg"
if hdiutil attach -nobrowse -readonly -mountpoint "$TRABALHO/dmg" "$DMG" > "$SAIDA/dmg-montagem.txt" 2>&1; then
  ls -la "$TRABALHO/dmg" > "$SAIDA/dmg-conteudo.txt" 2>&1
  [ -d "$TRABALHO/dmg/Braia.app" ] && dmg_tem_app=true
  [ -L "$TRABALHO/dmg/Applications" ] && dmg_tem_atalho=true
  codesign --verify --deep --strict "$TRABALHO/dmg/Braia.app" > "$SAIDA/dmg-codesign-verify.txt" 2>&1 && dmg_assinatura_ok=true
  hdiutil detach "$TRABALHO/dmg" > /dev/null 2>&1 || hdiutil detach -force "$TRABALHO/dmg" > /dev/null 2>&1 || true
else
  cat "$SAIDA/dmg-montagem.txt"
fi
echo "dmg com Braia.app: $dmg_tem_app | atalho para Applications: $dmg_tem_atalho | assinatura valida: $dmg_assinatura_ok"

# ---- abertura -------------------------------------------------------------------------
echo "== abertura do Braia.app extraido do .zip =="
SUPORTE="$HOME/Library/Application Support"
mkdir -p "$SUPORTE"
ls -1 "$SUPORTE" | sort > "$TRABALHO/suporte-antes.txt"
open -n "$APP" > "$SAIDA/open.log" 2>&1
abriu_comando=$?
sleep "$ESPERA"
vivo=false
pgrep -f "$APP/Contents/MacOS/" > "$SAIDA/processos.txt" 2>&1 && vivo=true
ps -axo pid,etime,command | grep -F "$APP/Contents/" | grep -v grep >> "$SAIDA/processos.txt" 2>&1 || true
perl -e 'alarm shift; exec @ARGV' 180 swift "$AQUI/janelas-macos.swift" > "$SAIDA/janelas.txt" 2> "$SAIDA/janelas-erro.txt" || true
janelas="$(awk -F '\t' '$1 == "Braia" { printf "%s [%s] camada %s %s; ", $1, $2, $3, $4 }' "$SAIDA/janelas.txt" 2> /dev/null || true)"
screencapture -x "$SAIDA/tela.png" > /dev/null 2>&1 || true
ls -1 "$SUPORTE" | sort > "$TRABALHO/suporte-depois.txt"
dados="$(comm -13 "$TRABALHO/suporte-antes.txt" "$TRABALHO/suporte-depois.txt" | tr '\n' ';')"
{
  echo "== novas pastas em ~/Library/Application Support: ${dados:-nenhuma}"
  comm -13 "$TRABALHO/suporte-antes.txt" "$TRABALHO/suporte-depois.txt" | while IFS= read -r d; do
    echo "== $d"; ls -la "$SUPORTE/$d"
  done
} > "$SAIDA/pasta-de-dados.txt" 2>&1
# Nucleo da Braia (registro, nao reprova): o SOUL.md de fabrica e os agentes em skills/braia-base.
{ echo "== $HOME/.hermes-braia"; ls -1 "$HOME/.hermes-braia"; echo "== SOUL.md (inicio)"; head -n 3 "$HOME/.hermes-braia/SOUL.md"; echo "== skills/braia-base"; ls -1 "$HOME/.hermes-braia/skills/braia-base"; } > "$SAIDA/nucleo-braia.txt" 2>&1 || true
pkill -f "$APP/Contents/MacOS/" > /dev/null 2>&1 || true
sleep 3
pkill -9 -f "$APP/Contents/" > /dev/null 2>&1 || true
log show --last 3m --predicate 'process == "Braia" OR eventMessage CONTAINS[c] "Braia.app"' --style compact 2> /dev/null | tail -n 60 > "$SAIDA/registro-do-sistema.txt" || true
echo "open retornou $abriu_comando | processo vivo apos ${ESPERA}s: $vivo | janelas do Braia: ${janelas:-nenhuma listada} | pasta de dados nova: ${dados:-nenhuma}"

# ---- resultado ------------------------------------------------------------------------
ok=false
[ "$zip_tem_app" = true ] && [ "$assinatura_ok" = true ] && [ "$arch_ok" = true ] && [ "$vivo" = true ] && ok=true
dmg_ok=false
[ "$dmg_tem_app" = true ] && [ "$dmg_assinatura_ok" = true ] && dmg_ok=true
res() { [ "$1" = true ] && echo aprovado || echo falhou; }
zip_texto="extraido no $sistema; assinatura local (ad-hoc) valida: $assinatura_ok; arquiteturas: $arquiteturas; aberto com open; processo vivo apos ${ESPERA}s: $vivo; janelas do Braia na tela: ${janelas:-nenhuma listada}"
dmg_texto="montado no $sistema; contem Braia.app: $dmg_tem_app; atalho para Applications: $dmg_tem_atalho; assinatura local (ad-hoc) valida: $dmg_assinatura_ok; o aplicativo aberto na prova foi o do .zip (mesma origem)"

jq -n \
  --arg sistema macos --arg arquitetura "$ARCH" --arg executor "$sistema" \
  --arg zip "$BASE.zip" --arg dmg "$BASE.dmg" \
  --arg zip_res "$(res "$ok")" --arg zip_texto "$zip_texto" --arg dmg_res "$(res "$dmg_ok")" --arg dmg_texto "$dmg_texto" \
  --arg bundle_id "$bundle_id" --arg nome "$nome" --arg executavel "$executavel" --arg versao_app "$versao_app" \
  --arg minimo "$minimo" --arg arquiteturas "$arquiteturas" --arg assinatura_tipo "$assinatura_tipo" \
  --arg gatekeeper "$gatekeeper" --arg quarentena "$quarentena" --arg dados "$dados" --arg janelas "$janelas" \
  '{
    sistema: $sistema, arquitetura: $arquitetura, executor: $executor,
    provas: [
      { arquivo: $zip, resultado: $zip_res, conferido: $zip_texto,
        detalhes: { pacote: "Braia.app", identificador: $bundle_id, nome: $nome, executavel: ("Contents/MacOS/" + $executavel),
                    versao: $versao_app, macos_minimo: $minimo, arquiteturas: $arquiteturas, assinatura: $assinatura_tipo,
                    avaliacao_do_gatekeeper: $gatekeeper, quarentena: $quarentena,
                    pasta_de_dados_em_application_support: $dados, janelas: $janelas } },
      { arquivo: $dmg, resultado: $dmg_res, conferido: $dmg_texto }
    ]
  }' > "$SAIDA/prova-macos-$ARCH.json"
cat "$SAIDA/prova-macos-$ARCH.json"

[ "$ok" = true ] && [ "$dmg_ok" = true ] || { echo "REPROVADO: o aplicativo nao passou na prova de abertura" >&2; exit 1; }
echo "APROVADO (abertura): .zip e .dmg"
