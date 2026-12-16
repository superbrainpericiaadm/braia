#!/usr/bin/env bash
# Braia - aplicativo de mesa: fecha o Braia.app e a distribuicao do macOS (.zip e .dmg).
#
#   bash app/macos/empacotar-macos.sh FONTE ARQUITETURA SAIDA INFO
#
# Roda depois de app/compilar.sh, na arquitetura da propria maquina (x64 = Intel,
# arm64 = Apple Silicon). Intel e Apple Silicon saem em pacotes separados.
#
# ASSINATURA: nao ha certificado "Developer ID Application" nem credencial de notarizacao da
# Apple nesta entrega. O aplicativo sai com assinatura LOCAL ("ad-hoc"), que e o minimo que o
# macOS exige para executar codigo em Apple Silicon, e NAO e notarizado. O Gatekeeper trata o
# aplicativo como de desenvolvedor nao identificado; isso so muda com certificado e
# notarizacao da propria Super Brain. O gancho de notarizacao do Hermes (scripts/notarize.mjs)
# continua no lugar e se encerra sozinho quando as credenciais nao existem.
#
# Com certificado: definir CSC_LINK/CSC_KEY_PASSWORD e APPLE_API_KEY/APPLE_API_KEY_ID/
# APPLE_API_ISSUER no fluxo e trocar este roteiro por "pnpm run builder --mac dmg zip".
set -euo pipefail

[ "$#" -eq 4 ] || { echo "uso: bash empacotar-macos.sh FONTE ARQUITETURA SAIDA INFO" >&2; exit 2; }
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FONTE="$(cd "$1" && pwd)"
ARCH="$2"
mkdir -p "$3" "$4"
SAIDA="$(cd "$3" && pwd)"
INFO="$(cd "$4" && pwd)"

case "$(uname -m)" in
  x86_64) maquina=x64; mach=x86_64 ;;
  arm64) maquina=arm64; mach=arm64 ;;
  *) maquina="$(uname -m)"; mach="$(uname -m)" ;;
esac
[ "$maquina" = "$ARCH" ] || { echo "Esta maquina e $maquina; o pacote pedido e $ARCH (sem compilacao cruzada)" >&2; exit 2; }
VERSAO="$(cd "$AQUI/.." && node -p "require('./versao.json').braia")"

cd "$FONTE/apps/desktop"
echo "== montando o Braia.app =="
# Sem certificado: o Electron Builder nao procura identidade no chaveiro.
export CSC_IDENTITY_AUTO_DISCOVERY=false
pnpm run builder --mac --dir "-c.extraMetadata.version=$VERSAO" "-c.afterPack=$AQUI/../depois-de-empacotar.mjs"

APP="$(find "$PWD/release" -maxdepth 2 -type d -name 'Braia.app' | head -1)"
[ -n "$APP" ] && [ -d "$APP" ] || { echo "Braia.app nao encontrado em release/" >&2; ls -la release >&2; exit 4; }
echo "aplicativo: $APP"

PLIST="$APP/Contents/Info.plist"
campo() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null || true; }
{
  echo "CFBundleIdentifier: $(campo CFBundleIdentifier)"
  echo "CFBundleName: $(campo CFBundleName)"
  echo "CFBundleDisplayName: $(campo CFBundleDisplayName)"
  echo "CFBundleExecutable: $(campo CFBundleExecutable)"
  echo "CFBundleShortVersionString: $(campo CFBundleShortVersionString)"
  echo "CFBundleVersion: $(campo CFBundleVersion)"
  echo "LSMinimumSystemVersion: $(campo LSMinimumSystemVersion)"
  echo "CFBundleURLSchemes: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleURLTypes:0:CFBundleURLSchemes:0' "$PLIST" 2>/dev/null || true)"
  echo "arquiteturas: $(lipo -archs "$APP/Contents/MacOS/$(campo CFBundleExecutable)")"
} | tee "$INFO/info-plist.txt"
[ "$(campo CFBundleShortVersionString)" = "$VERSAO" ] || { echo "Versao do aplicativo difere de $VERSAO" >&2; exit 4; }
[ "$(campo CFBundleName)" = "Braia" ] || { echo "Nome do aplicativo difere de Braia" >&2; exit 4; }
lipo -archs "$APP/Contents/MacOS/$(campo CFBundleExecutable)" | grep -qw "$mach" || { echo "O executavel nao e $mach" >&2; exit 4; }
[ -f "$APP/Contents/Resources/LICENSE.hermes-agent.txt" ] || [ -f "$APP/Contents/LICENSE.hermes-agent.txt" ] \
  || echo "AVISO: LICENSE.hermes-agent.txt nao esta em Contents/ nem em Contents/Resources/"
find "$APP/Contents" -maxdepth 2 -iname 'LICENSE*' | sed "s|$APP/||" | tee "$INFO/licencas.txt"

echo "== assinatura local (ad-hoc), sem certificado =="
# Primeiro os binarios soltos em Resources (modulos nativos e auxiliares), que a assinatura
# do pacote so registra como recurso; depois o pacote inteiro, de dentro para fora.
# Atributos estendidos (dados do Finder) impedem a assinatura; a copia montada nao precisa deles.
xattr -cr "$APP"
soltos=0
while IFS= read -r -d '' f; do
  if file -b "$f" | grep -q 'Mach-O'; then
    codesign --force --sign - "$f"
    soltos=$((soltos + 1))
  fi
done < <(find "$APP/Contents/Resources" -type f \( -name '*.node' -o -name '*.dylib' -o -perm -u+x \) -print0)
echo "binarios soltos assinados: $soltos"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dv --verbose=4 "$APP" > "$INFO/assinatura.txt" 2>&1
grep -E '^(Identifier|Format|CodeDirectory|Signature|TeamIdentifier)' "$INFO/assinatura.txt" || true
grep -q '^Signature=adhoc' "$INFO/assinatura.txt" || { echo "A assinatura esperada era ad-hoc" >&2; exit 4; }

echo "== distribuicao (.zip e .dmg) =="
ZIP="$SAIDA/Braia-$VERSAO-macos-$ARCH.zip"
DMG="$SAIDA/Braia-$VERSAO-macos-$ARCH.dmg"
rm -f "$ZIP" "$DMG"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

palco="$(mktemp -d)"
ditto "$APP" "$palco/Braia.app"
ln -s /Applications "$palco/Applications"
feito=0
for tentativa in 1 2 3 4 5; do
  if hdiutil create -volname "Braia $VERSAO" -srcfolder "$palco" -fs HFS+ -format UDZO -ov "$DMG"; then
    feito=1
    break
  fi
  echo "hdiutil falhou (tentativa $tentativa); aguardando para repetir"
  sleep 15
done
rm -rf "$palco"
[ "$feito" -eq 1 ] || { echo "Nao foi possivel criar o .dmg" >&2; exit 4; }
hdiutil verify "$DMG"

( cd "$SAIDA" && shasum -a 256 Braia-"$VERSAO"-macos-"$ARCH".* | tee "$INFO/sha256.txt" )
