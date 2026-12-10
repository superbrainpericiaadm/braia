#!/usr/bin/env bash
# Braia - transporte de arquivos entre os trabalhos do fluxo do aplicativo SEM artefatos do Actions
# (a cota de armazenamento de artefatos da conta pode estar cheia). Os arquivos vao como anexos
# "ci.<nome>.<n>" da release em RASCUNHO app-<VERSAO> (nunca publica), com um indice
# "ci.<nome>.indice.txt" (n<TAB>caminho relativo). Anexos de release nao contam na cota de artefatos.
#   transporte.sh enviar NOME CAMINHO...   (um diretorio so: a raiz e ele; varios: a raiz e o atual)
#   transporte.sh receber NOME DESTINO
#   transporte.sh receber-todos PREFIXO DESTINO   (como download-artifact com pattern e merge-multiple)
#   transporte.sh limpar PREFIXO...                (apaga os anexos ci.<PREFIXO>* do rascunho)
# Requer GH_TOKEN com contents:write, GITHUB_REPOSITORY e VERSAO.
set -euo pipefail
tag="app-$VERSAO"; repo="$GITHUB_REPOSITORY"
rascunho() { gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft 2>/dev/null || echo ausente; }
garantir() {
  case "$(rascunho)" in
    true) ;;
    ausente) gh release create "$tag" --repo "$repo" --draft --prerelease --title "Braia - aplicativo de mesa $VERSAO" --notes "Em compilacao." >/dev/null 2>&1 || [ "$(rascunho)" = true ] ;;
    *) echo "::error::$tag ja esta publicada; o transporte nao mexe nela" >&2; exit 1 ;;
  esac
}
cmd="$1"; shift
case "$cmd" in
  enviar)
    nome="$1"; shift; garantir
    if [ "$#" -eq 1 ] && [ -d "$1" ]; then base="$1"; set -- .; else base=.; fi
    tmp="$(mktemp -d)"; i=0; : > "$tmp/ci.$nome.indice.txt"
    ( cd "$base" && for p in "$@"; do [ -e "$p" ] && find "$p" -type f; done ) | sed "s#^\./##" | sort > "$tmp/lista"
    [ -s "$tmp/lista" ] || { echo "::warning::nada para enviar em $nome"; exit 0; }
    while IFS= read -r rel; do
      i=$((i+1)); tam=$(wc -c < "$base/$rel" | tr -d " ")
      if [ "$tam" -eq 0 ]; then   # o GitHub recusa anexo vazio (HTTP 400 Bad Content-Length): so no indice
        printf "%s\t%s\tvazio\n" "$i" "$rel" >> "$tmp/ci.$nome.indice.txt"
      elif [ "$tam" -ge 1900000000 ]; then   # anexo de release tem limite de 2 GiB: vai em partes
        split -b 1800m "$base/$rel" "$tmp/ci.$nome.$i.parte-"; printf "%s\t%s\tpartes\n" "$i" "$rel" >> "$tmp/ci.$nome.indice.txt"
      else
        cp "$base/$rel" "$tmp/ci.$nome.$i"; printf "%s\t%s\n" "$i" "$rel" >> "$tmp/ci.$nome.indice.txt"
      fi
    done < "$tmp/lista"
    for f in "$tmp"/ci."$nome".*; do
      for t in 1 2 3; do gh release upload "$tag" --repo "$repo" --clobber "$f" && break; [ "$t" = 3 ] && exit 1; sleep 10; done
    done
    echo "enviado $nome: $i arquivo(s)"; rm -rf "$tmp" ;;
  receber)
    nome="$1"; dest="$2"; mkdir -p "$dest"; tmp="$(mktemp -d)"
    gh release download "$tag" --repo "$repo" --pattern "ci.$nome.*" --dir "$tmp" --clobber
    while IFS=$'\t' read -r n rel partes; do
      mkdir -p "$dest/$(dirname "$rel")"
      if [ "$partes" = vazio ]; then : > "$dest/$rel"
      elif [ "$partes" = partes ]; then cat "$tmp/ci.$nome.$n.parte-"* > "$dest/$rel"; rm -f "$tmp/ci.$nome.$n.parte-"*
      else mv "$tmp/ci.$nome.$n" "$dest/$rel"; fi
    done < "$tmp/ci.$nome.indice.txt"
    echo "recebido $nome em $dest"; rm -rf "$tmp" ;;
  receber-todos)
    pref="$1"; dest="$2"
    for idx in $(gh release view "$tag" --repo "$repo" --json assets --jq ".assets[].name" | grep -E "^ci\.$pref.*\.indice\.txt$"); do
      n="${idx#ci.}"; n="${n%.indice.txt}"; bash "$0" receber "$n" "$dest"
    done ;;
  limpar)
    for pref in "$@"; do
      for a in $(gh release view "$tag" --repo "$repo" --json assets --jq ".assets[].name" | grep -E "^ci\.$pref" || true); do
        gh release delete-asset "$tag" "$a" --repo "$repo" -y >/dev/null; done
    done ;;
  *) echo "uso: transporte.sh enviar|receber|receber-todos|limpar ..." >&2; exit 2 ;;
esac
