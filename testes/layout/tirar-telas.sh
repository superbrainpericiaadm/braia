#!/usr/bin/env bash
# Braia - telas dos 8 layouts (Fase 6): 4 produtos x 2 temas, no aplicativo instalado de verdade (.deb).
#   bash testes/layout/tirar-telas.sh PACOTE.deb|PACOTE.AppImage SAIDA
# Para cada produto grava plugin.js + produto.json em ~/.hermes-braia/desktop-plugins/braia-especializacao/
# (como o ativador faz antes da 1a abertura), abre o aplicativo numa tela virtual no tema claro e no
# escuro, confere o titulo da janela e guarda a imagem da tela.
set -uo pipefail
DEB="$(realpath "$1")"; mkdir -p "$2"; SAIDA="$(realpath "$2")"; AQUI="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$AQUI/../.." && pwd)"
ESPERA="${ESPERA:-45}"
case "$DEB" in
  *.AppImage)   # modo so-telas: executa o AppImage do rascunho (mesmo aplicativo do .deb)
    chmod +x "$DEB"; bin="$DEB --no-sandbox"; echo "AppImage: $DEB" ;;
  *)
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$DEB" > "$SAIDA/instalacao-deb.log" 2>&1 || { echo "falha ao instalar o .deb"; tail -20 "$SAIDA/instalacao-deb.log"; exit 1; }
    desk="$(dpkg -L "$(dpkg-deb -f "$DEB" Package)" | grep -E "/usr/share/applications/.*\.desktop$" | head -1)"
    bin="$(grep -m1 "^Exec=" "$desk" | sed -E "s/^Exec=//; s/ %[UuFf]//g; s/\"//g")"
    echo "instalado: $(dpkg-deb -f "$DEB" Package) $(dpkg-deb -f "$DEB" Version) | atalho: $desk | comando: $bin" ;;
esac
export DISPLAY=:99
Xvfb :99 -screen 0 1440x900x24 -nolisten tcp > "$SAIDA/xvfb.log" 2>&1 & sleep 2
falhas=0; : > "$SAIDA/resultado.txt"
for p in contadora engenheira pericial advogada; do
  esperado="$(jq -r .titulo_janela "$AQUI/$p/produto.json")"
  for tema in claro escuro; do
    export HOME="$(mktemp -d)"; d="$HOME/.hermes-braia/desktop-plugins/braia-especializacao"; mkdir -p "$d"
    cp "$REPO/app/sobreposicao/desktop-plugins/braia-especializacao/plugin.js" "$AQUI/$p/produto.json" "$d/"
    if [ "$tema" = escuro ]; then extra=(--force-dark-mode --blink-settings=preferredColorScheme=0); else extra=(--blink-settings=preferredColorScheme=1); fi
    XDG_CONFIG_HOME="$HOME/.config" setsid $bin "${extra[@]}" > "$SAIDA/$p-$tema.log" 2>&1 & pid=$!
    sleep "$ESPERA"
    titulos="$(for id in $(xdotool search --onlyvisible --name . 2>/dev/null); do xdotool getwindowname "$id" 2>/dev/null; done | sort -u | tr "\n" ";")"
    import -display :99 -window root "$SAIDA/layout-$p-$tema-abertura.png" >/dev/null 2>&1
    # 1a abertura sem provedor de IA: o assistente de provedor cobre a tela. So no teste: clica em
    # "I'll choose a provider later" (posicao relativa da janela) para mostrar a tela do produto; o aplicativo nao muda.
    win="$(xdotool search --onlyvisible --name "$esperado" 2>/dev/null | head -1)"
    if [ -n "$win" ]; then
      eval "$(xdotool getwindowgeometry --shell "$win" 2>/dev/null)"
      xdotool windowactivate --sync "$win" 2>/dev/null
      xdotool mousemove --window "$win" $((WIDTH*308/1000)) $((HEIGHT*670/1000)) click 1 2>/dev/null; sleep 2
      xdotool mousemove --window "$win" $((WIDTH*308/1000)) $((HEIGHT*636/1000)) click 1 2>/dev/null
      echo "clique no assistente de provedor: janela ${WIDTH}x${HEIGHT}" >> "$SAIDA/$p-$tema.log"
    fi
    sleep 5
    if [ "$tema" = claro ] && [ -n "$win" ]; then
      # modo CLARO escolhido pelo proprio aplicativo: Configuracoes (engrenagem) > Appearance > Theme > Light (posicoes relativas da janela)
      cl() { xdotool mousemove --window "$win" $((WIDTH*$1/1000)) $((HEIGHT*$2/1000)) click 1 2>/dev/null; sleep 3; }
      cl 842 18; cl 130 283; cl 130 216; cl 777 137
      import -display :99 -window root "$SAIDA/layout-$p-$tema-configuracao-tema.png" >/dev/null 2>&1
      xdotool key --window "$win" Escape 2>/dev/null; sleep 4
    fi
    import -display :99 -window root "$SAIDA/layout-$p-$tema.png" >/dev/null 2>&1
    if grep -q "$esperado" <<<"$titulos"; then r=OK; else r=ERRO; falhas=$((falhas+1)); fi
    echo "$r   $p $tema: titulo esperado \"$esperado\"; janelas: $titulos" | tee -a "$SAIDA/resultado.txt"
    kill -TERM -- "-$pid" 2>/dev/null; sleep 3; kill -KILL -- "-$pid" 2>/dev/null; pkill -f "$bin" 2>/dev/null; sleep 1
  done
done
echo "falhas: $falhas" | tee -a "$SAIDA/resultado.txt"; exit $falhas
