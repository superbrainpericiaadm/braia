#!/usr/bin/env bash
# Braia - aplicativo de mesa: fecha os pacotes Linux (AppImage, .deb, .rpm).
#
#   bash app/linux/empacotar-linux.sh FONTE ARQUITETURA SAIDA INFO
#
# Roda depois de app/compilar.sh, na arquitetura da propria maquina (x64 ou arm64), DENTRO
# de uma base Ubuntu 22.04: os modulos nativos saem ligados a glibc 2.35 e o aplicativo abre
# do Ubuntu 22.04 em diante. A trava (app/trava-glibc.sh) reprova o pacote inteiro se algum
# binario exigir glibc acima do alvo.
#
# O Electron Builder nomeia a arquitetura de um jeito em cada formato (amd64 no .deb, x86_64
# no .rpm e no AppImage). Os arquivos entregues tem sempre o mesmo nome:
#   Braia-<versao>-linux-<x64|arm64>.<AppImage|deb|rpm>
set -euo pipefail

[ "$#" -eq 4 ] || { echo "uso: bash empacotar-linux.sh FONTE ARQUITETURA SAIDA INFO" >&2; exit 2; }
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FONTE="$(cd "$1" && pwd)"
ARCH="$2"
mkdir -p "$3" "$4"
SAIDA="$(cd "$3" && pwd)"
INFO="$(cd "$4" && pwd)"
GLIBC_ALVO="${GLIBC_ALVO:-2.39}"

case "$(uname -m)" in
  x86_64) maquina=x64 ;;
  aarch64 | arm64) maquina=arm64 ;;
  *) maquina="$(uname -m)" ;;
esac
[ "$maquina" = "$ARCH" ] || { echo "Esta maquina e $maquina; o pacote pedido e $ARCH (sem compilacao cruzada)" >&2; exit 2; }
VERSAO="$(cd "$AQUI/.." && node -p "require('./versao.json').braia")"

cd "$FONTE/apps/desktop"
echo "== empacotando (AppImage, deb, rpm) =="
pnpm run builder --linux AppImage deb rpm "-c.extraMetadata.version=$VERSAO" "-c.afterPack=$AQUI/../depois-de-empacotar.mjs"

echo "== trava de glibc sobre a pasta montada =="
montada="$(ls -d "$PWD"/release/linux*-unpacked 2>/dev/null | head -1)"
[ -n "$montada" ] && [ -d "$montada" ] || { echo "Pasta montada nao encontrada em release/" >&2; ls -la release >&2; exit 4; }
bash "$AQUI/../trava-glibc.sh" "$montada" "$GLIBC_ALVO" | tee "$INFO/trava-glibc.txt"

echo "== nomes finais =="
: > "$INFO/nomes.txt"
for ext in AppImage deb rpm; do
  achados=()
  for f in release/Braia-"$VERSAO"-linux-*."$ext"; do
    [ -f "$f" ] && achados+=("$f")
  done
  if [ "${#achados[@]}" -ne 1 ]; then
    echo "Esperava um pacote .$ext em release/; achei ${#achados[@]}" >&2
    ls -la release >&2
    exit 4
  fi
  # mv, nao cp: com o motor embutido cada pacote passa de 1 GB e o disco do executor e curto.
  mv "${achados[0]}" "$SAIDA/Braia-$VERSAO-linux-$ARCH.$ext"
  echo "${achados[0]##*/} -> Braia-$VERSAO-linux-$ARCH.$ext" | tee -a "$INFO/nomes.txt"
done

echo "== conteudo dos pacotes =="
deb="$SAIDA/Braia-$VERSAO-linux-$ARCH.deb"
rpm="$SAIDA/Braia-$VERSAO-linux-$ARCH.rpm"
dpkg-deb --info "$deb" > "$INFO/deb-controle.txt"
dpkg-deb --contents "$deb" > "$INFO/deb-conteudo.txt"
rpm -qip "$rpm" > "$INFO/rpm-info.txt" 2>&1
rpm -qlp "$rpm" > "$INFO/rpm-conteudo.txt" 2>&1
rpm -qp --requires "$rpm" > "$INFO/rpm-dependencias.txt" 2>&1
rpm -qp --scripts "$rpm" > "$INFO/rpm-roteiros.txt" 2>&1
sed -n '1,25p' "$INFO/deb-controle.txt"
echo "-- atalho e icones no .deb"
grep -E '\.desktop$|/icons/|/pixmaps/' "$INFO/deb-conteudo.txt" || true
echo "-- arquivo .desktop"
dpkg-deb --fsys-tarfile "$deb" | tar -xO --wildcards '*/usr/share/applications/*.desktop' | tee "$INFO/deb-atalho.desktop"
echo "-- rpm"
sed -n '1,20p' "$INFO/rpm-info.txt"
grep -E '\.desktop$|/icons/' "$INFO/rpm-conteudo.txt" || true

( cd "$SAIDA" && sha256sum Braia-"$VERSAO"-linux-"$ARCH".* | tee "$INFO/sha256.txt" )
