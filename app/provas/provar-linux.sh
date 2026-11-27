#!/usr/bin/env bash
# Braia - prova de ABERTURA do aplicativo de mesa no Linux.
#
#   bash app/provas/provar-linux.sh PACOTES VERSAO ARQUITETURA SAIDA
#
# Feita para o executor Ubuntu do GitHub Actions: usuario comum com sudo, sem tela. Abre o
# AppImage numa tela virtual (Xvfb) com pasta de dados separada, espera, confere que o
# processo continua vivo e que existe janela "Braia", e guarda a imagem da tela. Depois
# instala o .deb com o apt e repete a abertura pelo comando do atalho. O AppImage vem
# primeiro, com a maquina ainda sem o .deb, para que o perfil AppArmor que o .deb instala nao
# interfira no resultado dele. O .rpm nao e aberto aqui (nao ha executor com Fedora/RHEL); o
# conteudo dele e conferido na etapa de empacotamento.
#
# Em cada abertura fica registrada a linha de comando dos processos: se o proprio aplicativo
# se iniciou com --no-sandbox (sem o isolamento do Chromium), isso aparece no resultado.
#
# E prova de ABERTURA, nao de uso: nao ha servidor da Braia nesta maquina.
# Resultado em SAIDA/prova-linux-<arquitetura>.json. Termina com 1 se o .deb nao abrir.
set -uo pipefail

[ "$#" -eq 4 ] || { echo "uso: bash provar-linux.sh PACOTES VERSAO ARQUITETURA SAIDA" >&2; exit 2; }
PACOTES="$(cd "$1" && pwd)"
VERSAO="$2"
ARCH="$3"
mkdir -p "$4"
SAIDA="$(cd "$4" && pwd)"
ESPERA="${ESPERA:-25}"
BASE="Braia-$VERSAO-linux-$ARCH"
DEB="$PACOTES/$BASE.deb"
APPIMAGE="$PACOTES/$BASE.AppImage"
RPM="$PACOTES/$BASE.rpm"
TRABALHO="$(mktemp -d)"

for f in "$DEB" "$APPIMAGE" "$RPM"; do
  [ -f "$f" ] || { echo "Falta o pacote $f" >&2; exit 2; }
done

sistema="$(. /etc/os-release && echo "$PRETTY_NAME")"
glibc="$(ldd --version 2>/dev/null | head -1 | grep -o -E '[0-9]+\.[0-9]+$' || true)"
userns="$(sysctl -n kernel.apparmor_restrict_unprivileged_userns 2>/dev/null || echo indisponivel)"
echo "sistema: $sistema | glibc $glibc | usuario $(id -un) | apparmor_restrict_unprivileged_userns=$userns"

# ---- tela virtual ---------------------------------------------------------------------
export DISPLAY=:99
Xvfb :99 -screen 0 1440x900x24 -nolisten tcp > "$SAIDA/xvfb.log" 2>&1 &
XVFB=$!
for _ in $(seq 1 40); do xdpyinfo > /dev/null 2>&1 && break; sleep 0.5; done
xdpyinfo > /dev/null 2>&1 || { echo "A tela virtual nao subiu" >&2; cat "$SAIDA/xvfb.log" >&2; exit 2; }

# abrir NOME ESPERA COMANDO...  -> VIVO, JANELAS, DADOS, SEM_SANDBOX
abrir() {
  local nome="$1" espera="$2"
  shift 2
  local casa="$TRABALHO/$nome"
  mkdir -p "$casa/config" "$casa/cache" "$casa/dados"
  XDG_CONFIG_HOME="$casa/config" XDG_CACHE_HOME="$casa/cache" XDG_DATA_HOME="$casa/dados" \
    setsid "$@" > "$SAIDA/$nome.log" 2>&1 &
  local pid=$!
  sleep "$espera"
  VIVO=false
  kill -0 "$pid" 2> /dev/null && VIVO=true
  JANELAS=""
  local id
  for id in $(xdotool search --name 'Braia' 2> /dev/null); do
    JANELAS="$JANELAS$(xdotool getwindowname "$id" 2> /dev/null);"
  done
  import -display "$DISPLAY" -window root "$SAIDA/$nome.png" > /dev/null 2>&1 \
    || { xwd -root -silent 2> /dev/null | convert xwd:- "$SAIDA/$nome.png" 2> /dev/null; } || true
  DADOS="$(ls -1 "$casa/config" 2> /dev/null | tr '\n' ';')"
  ps -eo pid,ppid,args | grep -i 'braia' | grep -v -E 'grep|provar-linux|Xvfb' > "$SAIDA/$nome-processos.txt" 2> /dev/null || true
  SEM_SANDBOX=false
  grep -q -- '--no-sandbox' "$SAIDA/$nome-processos.txt" 2> /dev/null && SEM_SANDBOX=true
  { echo "== $casa/config"; ls -la "$casa/config"; for d in "$casa/config"/*/; do echo "== $d"; ls -la "$d"; done; } > "$SAIDA/$nome-pasta-de-dados.txt" 2>&1
  # Nucleo da Braia (registro, nao reprova): o SOUL.md de fabrica e os agentes em skills/braia-base.
  { echo "== $HOME/.hermes-braia"; ls -1 "$HOME/.hermes-braia"; echo "== SOUL.md (inicio)"; head -n 3 "$HOME/.hermes-braia/SOUL.md"; echo "== skills/braia-base"; ls -1 "$HOME/.hermes-braia/skills/braia-base"; } > "$SAIDA/$nome-nucleo-braia.txt" 2>&1 || true
  kill -TERM -- "-$pid" 2> /dev/null || kill -TERM "$pid" 2> /dev/null || true
  sleep 3
  kill -KILL -- "-$pid" 2> /dev/null || true
  echo "[$nome] vivo apos ${espera}s: $VIVO | janelas: ${JANELAS:-nenhuma} | pasta de dados: ${DADOS:-nenhuma} | processos com --no-sandbox: $SEM_SANDBOX"
  echo "--- fim do registro de $nome"; tail -n 15 "$SAIDA/$nome.log" 2> /dev/null || true
}

# ---- AppImage -------------------------------------------------------------------------
echo "== AppImage =="
chmod +x "$APPIMAGE"
fuse_antes=false
ldconfig -p 2> /dev/null | grep -q 'libfuse\.so\.2' && fuse_antes=true
fusermount="$(command -v fusermount3 2> /dev/null || command -v fusermount 2> /dev/null || true)"
echo "libfuse2 instalada: $fuse_antes | fusermount: ${fusermount:-ausente}"
appimage_sem_fuse=""
fuse_instalada_na_prova=false
if [ "$fuse_antes" != true ]; then
  echo "libfuse2 nao vem instalada neste sistema; tentativa curta sem ela"
  abrir appimage-sem-libfuse2 8 "$APPIMAGE"
  appimage_sem_fuse="$VIVO"
  if [ "$VIVO" != true ]; then
    # So instala a biblioteca se o AppImage de fato nao abriu sem ela.
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y libfuse2t64 > "$SAIDA/libfuse2-instalacao.log" 2>&1 \
      || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y libfuse2 >> "$SAIDA/libfuse2-instalacao.log" 2>&1 || true
    fuse_instalada_na_prova=true
  fi
fi
abrir appimage "$ESPERA" "$APPIMAGE"
appimage_vivo="$VIVO"; appimage_janelas="$JANELAS"; appimage_dados="$DADOS"; appimage_proc_sem_sandbox="$SEM_SANDBOX"
appimage_sem_sandbox=""
if [ "$appimage_vivo" != true ]; then
  echo "== AppImage: diagnostico com --no-sandbox (nao conta como aprovacao) =="
  abrir appimage-no-sandbox "$ESPERA" "$APPIMAGE" --no-sandbox
  appimage_sem_sandbox="$VIVO"
fi

# ---- .deb -----------------------------------------------------------------------------
echo "== .deb: instalacao com o apt =="
deb_instalado=false
if sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$DEB" > "$SAIDA/deb-instalacao.log" 2>&1; then
  deb_instalado=true
else
  tail -n 40 "$SAIDA/deb-instalacao.log"
fi
pacote="$(dpkg-deb -f "$DEB" Package)"
dpkg -L "$pacote" > "$SAIDA/deb-arquivos-instalados.txt" 2> /dev/null || true
atalho="$(grep -E '^/usr/share/applications/.*\.desktop$' "$SAIDA/deb-arquivos-instalados.txt" | head -1)"
exec_linha=""; icone=""; binario=""; icone_arquivos=""
if [ -n "$atalho" ] && [ -f "$atalho" ]; then
  cp "$atalho" "$SAIDA/deb-atalho-instalado.desktop"
  exec_linha="$(grep -m1 '^Exec=' "$atalho" | sed 's/^Exec=//')"
  icone="$(grep -m1 '^Icon=' "$atalho" | sed 's/^Icon=//')"
  case "$exec_linha" in
    \"*) binario="$(printf '%s' "$exec_linha" | sed -E 's/^"([^"]+)".*$/\1/')" ;;
    *) binario="${exec_linha%% *}" ;;
  esac
  icone_arquivos="$(grep -E "/icons/.*/$icone\.(png|svg)$" "$SAIDA/deb-arquivos-instalados.txt" | tr '\n' ';')"
fi
no_path="$(command -v braia 2> /dev/null || true)"
sandbox_modo=""
if [ -n "$binario" ] && [ -f "$(dirname "$binario")/chrome-sandbox" ]; then
  sandbox_modo="$(stat -c '%a %U' "$(dirname "$binario")/chrome-sandbox")"
fi
perfil_apparmor="$(ls /etc/apparmor.d/ 2> /dev/null | grep -i -E 'braia' | tr '\n' ';' || true)"
if [ -n "$binario" ] && [ -f "$binario" ] && file -b "$binario" | grep -qi 'text'; then cp "$binario" "$SAIDA/deb-lancador.txt"; fi
for perfil in /etc/apparmor.d/*; do
  case "$(basename "$perfil")" in *[Bb]raia*) sudo cat "$perfil" > "$SAIDA/deb-perfil-apparmor.txt" 2> /dev/null || true ;; esac
done
echo "pacote: $pacote | atalho: $atalho | Exec=$exec_linha | Icon=$icone | no PATH: ${no_path:-nao}"
echo "chrome-sandbox: ${sandbox_modo:-ausente} | perfil AppArmor: ${perfil_apparmor:-nenhum}"

deb_vivo=false; deb_janelas=""; deb_dados=""; deb_sem_sandbox=""; deb_proc_sem_sandbox=""
if [ "$deb_instalado" = true ] && [ -n "$binario" ] && [ -x "$binario" ]; then
  echo "== .deb: abertura sem parametros =="
  abrir deb "$ESPERA" "$binario"
  deb_vivo="$VIVO"; deb_janelas="$JANELAS"; deb_dados="$DADOS"; deb_proc_sem_sandbox="$SEM_SANDBOX"
  if [ "$deb_vivo" != true ]; then
    echo "== .deb: diagnostico com --no-sandbox (nao conta como aprovacao) =="
    abrir deb-no-sandbox "$ESPERA" "$binario" --no-sandbox
    deb_sem_sandbox="$VIVO"
  fi
fi

kill "$XVFB" 2> /dev/null || true

# ---- resultado ------------------------------------------------------------------------
res() { [ "$1" = true ] && echo aprovado || echo falhou; }
deb_ok=false
[ "$deb_instalado" = true ] && [ "$deb_vivo" = true ] && deb_ok=true
deb_texto="instalado com apt no $sistema; aberto pelo comando do atalho, sem parametros, numa tela virtual (Xvfb) por usuario comum; processo vivo apos ${ESPERA}s: $deb_vivo; janelas com Braia no titulo: ${deb_janelas:-nenhuma}; processos iniciados com --no-sandbox: ${deb_proc_sem_sandbox:-nao verificado}"
appimage_texto="executado direto no $sistema, antes de instalar o .deb (libfuse2 ja instalada no sistema: $fuse_antes; instalada durante a prova: $fuse_instalada_na_prova; fusermount: ${fusermount:-ausente}); aberto sem parametros numa tela virtual (Xvfb); processo vivo apos ${ESPERA}s: $appimage_vivo; janelas com Braia no titulo: ${appimage_janelas:-nenhuma}; processos iniciados com --no-sandbox: $appimage_proc_sem_sandbox"

jq -n \
  --arg sistema linux --arg arquitetura "$ARCH" --arg executor "$sistema" --arg glibc "$glibc" --arg userns "$userns" \
  --arg deb "$BASE.deb" --arg appimage "$BASE.AppImage" --arg rpm "$BASE.rpm" \
  --arg deb_res "$(res "$deb_ok")" --arg deb_texto "$deb_texto" \
  --arg pacote "$pacote" --arg atalho "$atalho" --arg exec_linha "$exec_linha" --arg binario "$binario" \
  --arg icone "$icone" --arg icone_arquivos "$icone_arquivos" --arg no_path "$no_path" \
  --arg sandbox_modo "$sandbox_modo" --arg perfil_apparmor "$perfil_apparmor" \
  --arg deb_dados "$deb_dados" --arg deb_janelas "$deb_janelas" --arg deb_sem_sandbox "$deb_sem_sandbox" \
  --arg deb_proc_sem_sandbox "$deb_proc_sem_sandbox" --arg appimage_proc_sem_sandbox "$appimage_proc_sem_sandbox" --arg fusermount "$fusermount" \
  --arg appimage_res "$(res "$appimage_vivo")" --arg appimage_texto "$appimage_texto" \
  --arg fuse_antes "$fuse_antes" --arg appimage_sem_fuse "$appimage_sem_fuse" \
  --arg appimage_dados "$appimage_dados" --arg appimage_janelas "$appimage_janelas" --arg appimage_sem_sandbox "$appimage_sem_sandbox" \
  '{
    sistema: $sistema, arquitetura: $arquitetura, executor: $executor,
    ambiente: { glibc: $glibc, apparmor_restrict_unprivileged_userns: $userns },
    provas: [
      { arquivo: $deb, resultado: $deb_res, conferido: $deb_texto,
        detalhes: { pacote: $pacote, atalho: $atalho, exec: $exec_linha, executavel: $binario, icone: $icone,
                    arquivos_do_icone: $icone_arquivos, comando_no_path: $no_path, chrome_sandbox: $sandbox_modo,
                    perfil_apparmor: $perfil_apparmor, pasta_de_dados_em_xdg_config_home: $deb_dados,
                    janelas: $deb_janelas, processos_com_no_sandbox: $deb_proc_sem_sandbox,
                    abriu_so_com_no_sandbox: $deb_sem_sandbox } },
      { arquivo: $appimage, resultado: $appimage_res, conferido: $appimage_texto,
        detalhes: { libfuse2_ja_instalada: $fuse_antes, abriu_sem_libfuse2: $appimage_sem_fuse, fusermount: $fusermount,
                    processos_com_no_sandbox: $appimage_proc_sem_sandbox,
                    pasta_de_dados_em_xdg_config_home: $appimage_dados, janelas: $appimage_janelas,
                    abriu_so_com_no_sandbox: $appimage_sem_sandbox } },
      { arquivo: $rpm, resultado: "nao_executado",
        conferido: "nao foi instalado nem aberto (sem executor Fedora/RHEL); metadados e lista de arquivos conferidos no empacotamento" }
    ]
  }' > "$SAIDA/prova-linux-$ARCH.json"
cat "$SAIDA/prova-linux-$ARCH.json"

[ "$deb_ok" = true ] || { echo "REPROVADO: o .deb nao abriu" >&2; exit 1; }
echo "APROVADO (abertura): .deb"
