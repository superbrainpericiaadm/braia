#!/usr/bin/env bash
# Braia - instalador unico (macOS e Linux) e comando de manutencao `braia` (Fase 9 do plano unico).
#
#   curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/instalar.sh | bash -s -- \
#        --produto contadora --modo servidor|cliente|local --licenca CHAVE --cliente escritorio-x [--vps usuario@ip]
#
# Modos:
#   local     a Braia roda neste computador (motor + aplicativo + pacote do produto). Conta 1 vaga.
#   cliente   so o aplicativo neste computador, ligado por tunel SSH a uma Braia que JA existe na VPS. Conta 1 vaga.
#   servidor  na VPS (root, Docker): um conteiner por cliente, imagem do produto fixada por digest. Nao conta vaga.
# Depois de instalado, o mesmo arquivo vira o comando `braia`:
#   braia conectar --vps usuario@ip --licenca CHAVE   (mais um computador numa VPS existente; = modo cliente)
#   braia licenca status | liberar
#   braia atualizar        (so o que o canal da SuperBrain liberou; nunca hermes update)
#   braia relatorio        (diagnostico sem segredos)
#   braia google           (grava o cliente do app Google da Braia para a skill braia-google-login)
#   braia remover          (com copia dos dados antes)
#
# Regras: nada de credencial em arquivo versionado; a chave de licenca e o token ficam em ~/.braia (600);
# nunca roda `hermes update`; tudo que e baixado e conferido por SHA-256.
set -euo pipefail

BRAIA_REF="${BRAIA_REF:-main}"                       # ramo/etiqueta do repositorio braia (canal e roteiros)
BRAIA_CANAL="${BRAIA_CANAL:-producao}"               # producao | rc
RAW="${BRAIA_RAW:-https://raw.githubusercontent.com/superbrainpericiaadm/braia/$BRAIA_REF}"   # BRAIA_RAW: so para teste
PREFIXO="${BRAIA_PREFIXO:-braia}"                    # nome do conteiner/servico; testes usam teste
DIR="${BRAIA_DIR:-$HOME/.braia}"
CASA_MOTOR="${HERMES_HOME:-$HOME/.hermes-braia}"
CACHE="$DIR/cache"; LOG="$DIR/logs/instalar-$(date +%Y%m%d-%H%M%S).log"
PRODUTO=""; MODO=""; LICENCA=""; CLIENTE=""; VPS=""; NOME="$(hostname 2>/dev/null || echo computador)"; PORTA=""; PEDIR_LICENCA=0
T0=$(date +%s)

# ----------------------------------------------------------------------------------------- utilidades
say()  { printf '\033[1;31mBraia\033[0m %s\n' "$*"; printf '%s %s\n' "$(date +%T)" "$*" >> "$LOG" 2>/dev/null || true; }
fail() { printf '\033[1;31mBraia: ERRO\033[0m %s\n' "$*" >&2; printf '%s ERRO %s\n' "$(date +%T)" "$*" >> "$LOG" 2>/dev/null || true; exit 1; }
etapa(){ say "[$(( $(date +%s) - T0 ))s] $*"; }
SO="$(uname -s)"; ARQ="$(uname -m)"
case "$SO" in Darwin) SO=macos ;; Linux) SO=linux ;; *) fail "sistema nao suportado: $SO" ;; esac
case "$ARQ" in x86_64|amd64) ARQ=x64 ;; arm64|aarch64) ARQ=arm64 ;; esac

jget() { # jget ARQUIVO caminho.com.pontos
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import json' 2>/dev/null; then
    python3 - "$1" "$2" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
for k in sys.argv[2].split('.'): d=d[k] if isinstance(d,dict) else d[int(k)]
print(d if not isinstance(d,(dict,list)) else json.dumps(d))
PY
  elif [ "$SO" = macos ]; then
    osascript -l JavaScript -e "function run(a){var d=JSON.parse($.NSString.stringWithContentsOfFileEncodingError(a[0],4,null).js);a[1].split('.').forEach(function(k){d=d[k]});return typeof d==='object'?JSON.stringify(d):String(d)}" "$1" "$2"
  else fail "preciso do python3 para ler o canal"; fi
}
jcampo() { printf '%s' "$1" | sed -n "s/.*\"$2\" *: *\"\\([^\"]*\\)\".*/\\1/p" | head -1; }   # campo texto de uma resposta curta
sha() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
id_maquina() {
  local bruto=""
  if [ "$SO" = macos ]; then bruto="$(ioreg -rd1 -c IOPlatformExpertDevice | awk -F'"' '/IOPlatformUUID/{print $4}')"
  else bruto="$(cat /etc/machine-id 2>/dev/null || cat /var/lib/dbus/machine-id 2>/dev/null || hostname)"; fi
  printf 'braia:%s' "$bruto" | { command -v sha256sum >/dev/null && sha256sum || shasum -a 256; } | cut -c1-64
}

# baixar URL DESTINO SHA256 : cache por SHA, retomada (-C -) e partes paralelas para arquivo grande
baixar() {
  local url="$1" dest="$2" esperado="$3" tam partes=8 i ini fim
  mkdir -p "$CACHE"
  if [ -f "$CACHE/$esperado" ] && [ "$(sha "$CACHE/$esperado")" = "$esperado" ]; then cp "$CACHE/$esperado" "$dest"; say "  (cache) $(basename "$dest")"; return 0; fi
  tam="$(curl -fsSLI "$url" | tr -d '\r' | awk 'tolower($1)=="content-length:"{v=$2} END{print v+0}')"
  if [ "${tam:-0}" -gt $((128*1024*1024)) ] && curl -fsSLI -H 'Range: bytes=0-0' "$url" | grep -qi '^HTTP/[0-9.]* 206'; then
    local passo=$(( (tam + partes - 1) / partes )); local pids=()
    for i in $(seq 0 $((partes-1))); do
      ini=$((i*passo)); fim=$(( ini + passo - 1 )); [ $fim -ge $tam ] && fim=$((tam-1))
      ( for t in 1 2 3; do curl -fsSL --retry 3 -r "$ini-$fim" -o "$dest.parte$i" "$url" && break; sleep 2; done ) & pids+=($!)
    done
    for p in "${pids[@]}"; do wait "$p" || fail "falha ao baixar $(basename "$dest")"; done
    cat $(for i in $(seq 0 $((partes-1))); do printf '%s.parte%s ' "$dest" "$i"; done) > "$dest"; rm -f "$dest".parte*
  else
    curl -fL --retry 5 --retry-delay 2 -C - -o "$dest" "$url" 2>>"$LOG" || curl -fL --retry 5 -o "$dest" "$url" 2>>"$LOG" || return 1
  fi
  [ "$(sha "$dest")" = "$esperado" ] || { rm -f "$dest"; fail "SHA-256 diferente em $(basename "$dest"): download corrompido ou adulterado"; }
  cp "$dest" "$CACHE/$esperado"
}

# arquivo da release: tenta o servidor rapido (R2) e cai no espelho do GitHub
baixar_release() { # NOME_ARQUIVO SHA DESTINO
  local nome="$1" esperado="$2" dest="$3" tag rapido espelho
  tag="$(jget "$DIR/canal.json" aplicativo.tag)"; rapido="$(jget "$DIR/canal.json" downloads_url)/app/$tag/$nome"; espelho="$(jget "$DIR/canal.json" github_espelho)/$tag/$nome"
  if curl -fsSI --max-time 8 "$rapido" >/dev/null 2>&1; then baixar "$rapido" "$dest" "$esperado" && return 0; fi
  say "  servidor rapido indisponivel; usando o espelho do GitHub"
  baixar "$espelho" "$dest" "$esperado"
}

canal() {
  mkdir -p "$DIR/logs" "$CACHE"; chmod 700 "$DIR"
  curl -fsSL "$RAW/canal/$BRAIA_CANAL.json" -o "$DIR/canal.json" || fail "nao consegui ler o canal $BRAIA_CANAL ($RAW/canal/$BRAIA_CANAL.json)"
}

api() { # api ROTA JSON
  curl -sS --max-time 30 -H 'content-type: application/json' -d "$2" "$(jget "$DIR/canal.json" licencas_url)$1"
}

ativar() { # ativar TIPO
  local r msg
  r="$(api /v1/ativar "{\"chave\":\"$LICENCA\",\"maquina_id\":\"$(id_maquina)\",\"nome\":\"$NOME\",\"produto\":\"$PRODUTO\",\"tipo\":\"$1\"}")" || fail "servico de licencas fora do ar; tente de novo em instantes"
  if ! printf '%s' "$r" | grep -q '"ok": *true'; then msg="$(jcampo "$r" mensagem)"; fail "${msg:-ativacao recusada: $r}"; fi
  umask 077; printf '%s\n' "$r" > "$DIR/licenca.json"; printf '%s\n' "$LICENCA" > "$DIR/chave"
  say "licenca ok: $(printf '%s' "$r" | sed -n 's/.*"usadas":\([0-9]*\).*/\1/p') de $(printf '%s' "$r" | sed -n 's/.*"limite":\([0-9a-z]*\).*/\1/p') computadores em uso"
}
token() { jcampo "$(cat "$DIR/licenca.json")" token; }

instalar_comando() {
  mkdir -p "$DIR/bin"; cp "$0" "$DIR/bin/braia" 2>/dev/null || curl -fsSL "$RAW/instalar.sh" -o "$DIR/bin/braia"; chmod 755 "$DIR/bin/braia"
  for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
    [ -f "$rc" ] || [ "$rc" = "$HOME/.zshrc" -a "$SO" = macos ] || continue
    grep -q '.braia/bin' "$rc" 2>/dev/null || printf '\n# Braia\nexport PATH="$HOME/.braia/bin:$PATH"\n' >> "$rc"
  done
  printf 'produto=%s\nmodo=%s\ncliente=%s\nvps=%s\ncanal=%s\nref=%s\n' "$PRODUTO" "$MODO" "$CLIENTE" "$VPS" "$BRAIA_CANAL" "$BRAIA_REF" > "$DIR/instalacao.conf"
}

# ----------------------------------------------------------------------------------------- aplicativo
pasta_dados_app() {
  if [ "$SO" = macos ]; then
    printf '%s\n' "$HOME/Library/Application Support/Braia-braia"
  else
    printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/Braia-braia"
  fi
}
pasta_apps() { [ "$SO" = macos ] && echo /Applications || echo "$HOME/Applications"; }
instalar_app() {
  local chave="$SO-$ARQ" nome esperado dest
  nome="$(jget "$DIR/canal.json" "aplicativo.arquivos.$chave.arquivo")" || fail "sem aplicativo para $chave neste canal"
  esperado="$(jget "$DIR/canal.json" "aplicativo.arquivos.$chave.sha256")"
  dest="$CACHE/$nome"; etapa "baixando o aplicativo ($nome)"
  baixar_release "$nome" "$esperado" "$dest"
  if [ "$SO" = macos ]; then
    rm -rf "/Applications/Braia.app"; ditto -x -k "$dest" /Applications 2>>"$LOG" || { mkdir -p "$HOME/Applications"; ditto -x -k "$dest" "$HOME/Applications"; }
    local app; app="$( [ -d /Applications/Braia.app ] && echo /Applications/Braia.app || echo "$HOME/Applications/Braia.app")"
    # Sem assinatura Apple (decisao 6): tira a quarentena SO deste aplicativo; o Gatekeeper continua ligado.
    xattr -dr com.apple.quarantine "$app" 2>/dev/null || true
    say "aplicativo em $app (sem assinatura Apple: se o macOS bloquear, Ajustes > Privacidade e Seguranca > Abrir mesmo assim; capitulo 1 do manual)"
  else
    mkdir -p "$(pasta_apps)"; cp "$dest" "$(pasta_apps)/Braia.AppImage"; chmod +x "$(pasta_apps)/Braia.AppImage"
    mkdir -p "$HOME/.local/share/applications"
    printf '[Desktop Entry]\nName=%s\nExec=%s\nType=Application\nCategories=Office;\n' "$(nome_produto)" "$(pasta_apps)/Braia.AppImage" > "$HOME/.local/share/applications/braia.desktop"
  fi
}
nome_produto() { [ -f "$DIR/produto.json" ] && jget "$DIR/produto.json" atalho || echo "BRAIA"; }

# marca do produto no aplicativo (plugin unico + produto.json) - Fase 6
marca_no_app() { # HERMES_HOME_LOCAL
  local h="$1" p="$1/desktop-plugins/braia-especializacao"
  mkdir -p "$p"; curl -fsSL "$RAW/app/sobreposicao/desktop-plugins/braia-especializacao/plugin.js" -o "$p/plugin.js"
  cp "$DIR/produto.json" "$p/produto.json"
}

pacote_produto() { # baixa o pacote de skills do produto pelo link temporario da ativacao
  local url; url="$(printf '%s' "$(cat "$DIR/licenca.json")" | sed -n 's/.*"download":{"url":"\([^"]*\)".*/\1/p')"
  [ -n "$url" ] || fail "a ativacao nao trouxe o link do pacote"
  etapa "baixando o pacote do produto $PRODUTO"
  curl -fL --retry 5 -o "$CACHE/pacote-$PRODUTO.tar.zst" "$url" 2>>"$LOG" || fail "falha ao baixar o pacote do produto"
  rm -rf "$CACHE/pacote-$PRODUTO"; mkdir -p "$CACHE/pacote-$PRODUTO"
  if tar --help 2>&1 | grep -q zstd; then tar --zstd -xf "$CACHE/pacote-$PRODUTO.tar.zst" -C "$CACHE/pacote-$PRODUTO"
  elif command -v zstd >/dev/null; then zstd -dc "$CACHE/pacote-$PRODUTO.tar.zst" | tar -xf - -C "$CACHE/pacote-$PRODUTO"
  else fail "preciso do zstd para abrir o pacote (macOS: o tar do sistema ja abre; Linux: apt install zstd)"; fi
  cp "$CACHE/pacote-$PRODUTO/produto/produto.json" "$DIR/produto.json"
}

google_cliente() { # grava o cliente OAuth do app Google da Braia (skill braia-google-login), 600
  local h="$1" r
  r="$(api /v1/google-cliente "{\"token\":\"$(token)\"}")" || return 1
  printf '%s' "$r" | grep -q '"web"\|"installed"' || { say "AVISO: cliente Google indisponivel ($(jcampo "$r" mensagem)); rode 'braia google' depois"; return 0; }
  ( umask 077; printf '%s\n' "$r" > "$h/google_client_secret.json" ); say "cliente do app Google gravado (braia-google-login pronta)"
}

# ----------------------------------------------------------------------------------------- modos
python_motor() {
  local home="$1" motor="$2" entrada ambiente candidato projeto
  projeto="$(cd "$motor" && pwd -P)" || return 1
  for entrada in "$home"/installs/*/inputs/.project-root; do
    [ -f "$entrada" ] && [ "$(cat "$entrada")" = "$projeto" ] || continue
    ambiente="$(jget "${entrada%/inputs/.project-root}/facts.json" packages.venv.environment)" || return 1
    [ -x "$ambiente/bin/python" ] || return 1
    printf '%s\n' "$ambiente/bin/python"
    return 0
  done
  for candidato in "$motor/venv/bin/python" "$motor/.venv/bin/python"; do
    [ -x "$candidato" ] || continue
    printf '%s\n' "$candidato"
    return 0
  done
  return 1
}
modo_local() {
  ativar computador; pacote_produto
  etapa "instalando o motor (instalador original do Hermes, copia da SuperBrain, com a trava de atualizacao)"
  curl -fsSL "$RAW/install.sh" | bash -s -- --non-interactive --hermes-home "$CASA_MOTOR" >>"$LOG" 2>&1 || fail "o instalador do motor falhou; veja $LOG"
  local home="$CASA_MOTOR" motor="$CASA_MOTOR/hermes-agent" py
  py="$(python_motor "$home" "$motor")" || fail "Python do motor nao encontrado em $home; veja $LOG"
  "$py" "$motor/scripts/braia_travar_instalacao.py" "$motor" "$home" "$(jget "$DIR/canal.json" motor.ramo)" "$(jget "$DIR/canal.json" motor.commit)" >>"$LOG" 2>&1 || fail "falha ao aplicar a trava de atualizacao"
  etapa "aplicando o pacote $PRODUTO (skills, SOUL antes da 1a abertura, skin, produto.json)"
  curl -fsSL "$RAW/instalador/aplicar_pacote.py" -o "$CACHE/aplicar_pacote.py"
  "$py" "$CACHE/aplicar_pacote.py" --pacote "$CACHE/pacote-$PRODUTO" --home "$home" --versao "$(jget "$DIR/canal.json" skills.versao)" | tee -a "$LOG"
  marca_no_app "$home"; google_cliente "$home"; instalar_app
}

modo_cliente() {
  [ -n "$VPS" ] || fail "modo cliente precisa de --vps usuario@ip (a Braia da VPS ja tem que existir)"
  ativar computador
  local home="$CASA_MOTOR" porta_local=59250 porta_remota
  mkdir -p "$home"; printf '%s' "$(cat "$DIR/licenca.json")" >/dev/null
  # produto.json vem do proprio servidor (a Braia da VPS e a fonte); a marca e aplicada no app local
  etapa "lendo a Braia que ja existe na VPS $VPS"
  mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
  [ -f "$HOME/.ssh/braia_ed25519" ] || ssh-keygen -q -t ed25519 -N '' -C "braia-$NOME" -f "$HOME/.ssh/braia_ed25519"
  chmod 600 "$HOME/.ssh/braia_ed25519"
  # o usuario de tunel nao tem shell: o unico comando que ele aceita e "braia-info" (porta, produto, token do app)
  local SSHK=(ssh -i "$HOME/.ssh/braia_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new)
  ( umask 077; "${SSHK[@]}" "$VPS" braia-info > "$DIR/vps-info.json" 2>>"$LOG" ) && grep -q '"porta"' "$DIR/vps-info.json" || {
    rm -f "$DIR/vps-info.json"
    say "ACAO DO TECNICO: autorize este computador na VPS (uma vez), como root la:"
    say "  braia servidor autorizar --cliente $CLIENTE --chave '$(cat "$HOME/.ssh/braia_ed25519.pub")'"
    fail "sem acesso ao tunel ainda; rode de novo depois de autorizar"; }
  porta_remota="$(jget "$DIR/vps-info.json" porta)"
  jget "$DIR/vps-info.json" produto > "$DIR/produto.json"
  marca_no_app "$home"
  etapa "criando o tunel SSH (127.0.0.1:$porta_local -> VPS 127.0.0.1:$porta_remota) como servico do usuario"
  tunel_servico "$porta_local" "$porta_remota"
  # conexao do aplicativo: gateway remoto pelo tunel
  local dados; dados="$(pasta_dados_app)"
  local tok; tok="$(jget "$DIR/vps-info.json" token)"; rm -f "$DIR/vps-info.json"
  mkdir -p "$dados"; ( umask 077; printf '{"mode":"remote","remote":{"url":"http://127.0.0.1:%s","label":"%s","authMode":"token","token":{"encoding":"plain","value":"%s"}},"profiles":{}}\n' "$porta_local" "$(nome_produto)" "$tok" > "$dados/connection.json" )
  instalar_app
}

tunel_servico() { # PORTA_LOCAL PORTA_REMOTA
  local cmd="ssh -N -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o ExitOnForwardFailure=yes -o BatchMode=yes -o IdentitiesOnly=yes -i $HOME/.ssh/braia_ed25519 -L 127.0.0.1:$1:127.0.0.1:$2 $VPS"
  if [ "$SO" = macos ]; then
    local pl="$HOME/Library/LaunchAgents/br.com.superbrain.braia.tunel.plist"; mkdir -p "$(dirname "$pl")"
    cat > "$pl" <<PL
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>br.com.superbrain.braia.tunel</string>
<key>ProgramArguments</key><array>$(for a in $cmd; do printf '<string>%s</string>' "$a"; done)</array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/><key>StandardErrorPath</key><string>$DIR/logs/tunel.log</string></dict></plist>
PL
    launchctl unload "$pl" 2>/dev/null || true; launchctl load "$pl"
  else
    mkdir -p "$HOME/.config/systemd/user"
    printf '[Unit]\nDescription=Braia - tunel SSH para a VPS\nAfter=network-online.target\n[Service]\nExecStart=%s\nRestart=always\nRestartSec=5\n[Install]\nWantedBy=default.target\n' "$cmd" > "$HOME/.config/systemd/user/braia-tunel.service"
    systemctl --user daemon-reload; systemctl --user enable --now braia-tunel.service
  fi
}

modo_servidor() {
  [ "$(id -u)" = 0 ] || fail "modo servidor roda como root na VPS"
  command -v docker >/dev/null || { etapa "instalando o Docker"; curl -fsSL https://get.docker.com | sh >>"$LOG" 2>&1; }
  docker compose version >/dev/null 2>&1 || { etapa "instalando o docker compose"
    if command -v apt-get >/dev/null; then DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker-compose-v2 >>"$LOG" 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker-compose-plugin >>"$LOG" 2>&1
    elif command -v dnf >/dev/null; then dnf install -y -q docker-compose-plugin >>"$LOG" 2>&1; fi
    docker compose version >/dev/null 2>&1 || fail "nao consegui instalar o docker compose"; }
  [ -n "$CLIENTE" ] || fail "--cliente codigo-do-cliente e obrigatorio no modo servidor"
  local r; r="$(api /v1/servidor "{\"chave\":\"$LICENCA\",\"produto\":\"$PRODUTO\",\"cliente\":\"$CLIENTE\"}")"
  printf '%s' "$r" | grep -q '"ok": *true' || fail "$(jcampo "$r" mensagem)"
  local base="/srv/braia/$CLIENTE" img porta
  img="$(jget "$DIR/canal.json" "imagens.$PRODUTO")"; case "$img" in *@sha256:*PREENCHER*|"") fail "o canal $BRAIA_CANAL ainda nao tem imagem liberada para $PRODUTO";; *@sha256:*) ;; *) fail "imagem sem digest no canal: $img";; esac
  mkdir -p "$base"; chmod 700 "$base"
  porta="${PORTA:-$(cat "$base/porta" 2>/dev/null || true)}"
  if [ -z "$porta" ]; then porta=59300; while ss -ltn 2>/dev/null | grep -q "[:.]$porta " || grep -qx "$porta" /srv/braia/*/porta 2>/dev/null; do porta=$((porta+1)); done; fi
  printf '%s\n' "$porta" > "$base/porta"
  # token do aplicativo = HERMES_DASHBOARD_SESSION_TOKEN (o app em modo "token" manda X-Hermes-Session-Token;
  # aceito so com painel em loopback + HERMES_DESKTOP=1, ver docker-compose.modelo.yml). So nesta pasta (700).
  [ -f "$base/token-app" ] || ( umask 077; head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 40 > "$base/token-app" )
  [ -f "$base/segredos.env" ] || ( umask 077; printf 'HERMES_DASHBOARD_SESSION_TOKEN=%s\n' "$(cat "$base/token-app")" > "$base/segredos.env" )
  # rede bridge propria do cliente, com nome de interface fixo (ate 15 letras) para o firewall reconhecer
  local rede; rede="brb-$(printf '%s' "$CLIENTE" | { command -v sha256sum >/dev/null && sha256sum || shasum -a 256; } | cut -c1-10)"
  printf '%s\n' "$rede" > "$base/rede"
  isolamento
  curl -fsSL "$RAW/servidor/docker-compose.modelo.yml" | sed "s|<rede-do-cliente>|$rede|g; s|braia-<cliente>|$PREFIXO-$CLIENTE|g; s|<cliente>|$CLIENTE|g; s|ghcr.io/superbrainpericiaadm/braia-<produto>@sha256:<digest-liberado-pela-superbrain>|$img|; s|<porta-do-cliente>|$porta|g" > "$base/docker-compose.yml"
  if [ -n "${BRAIA_GHCR_TOKEN:-}" ]; then printf '%s' "$BRAIA_GHCR_TOKEN" | docker login ghcr.io -u "${BRAIA_GHCR_USUARIO:-superbrainpericiaadm}" --password-stdin >/dev/null; fi
  etapa "subindo a Braia $PRODUTO do cliente $CLIENTE (imagem por digest)"
  (
    cd "$base" || exit 1
    if ! docker image inspect "$img" >/dev/null 2>&1; then
      docker compose pull -q || exit 1
    fi
    docker compose up -d --pull never
  ) >>"$LOG" 2>&1 || fail "docker compose falhou; veja $LOG"
  for i in $(seq 1 60); do docker exec "$PREFIXO-$CLIENTE" test -f /opt/data/.braia-produto.json 2>/dev/null && break; sleep 3; done
  docker exec "$PREFIXO-$CLIENTE" cat /opt/data/produto.json > "$base/produto.json"
  id "braia-tunel-$CLIENTE" >/dev/null 2>&1 || useradd -m -s /bin/sh "braia-tunel-$CLIENTE"   # shell valido so para o ForceCommand rodar; sem TTY e sem outro comando
  usermod -s /bin/sh "braia-tunel-$CLIENTE"
  install -d -m 700 -o "braia-tunel-$CLIENTE" "/home/braia-tunel-$CLIENTE/.ssh"
  # info para o computador (so quem tem a chave autorizada le): dono = usuario do tunel, 400
  ( umask 077; printf '{"porta":%s,"token":"%s","produto":%s}\n' "$porta" "$(cat "$base/token-app")" "$(cat "$base/produto.json")" > "/home/braia-tunel-$CLIENTE/braia-info.json" )
  chown "braia-tunel-$CLIENTE" "/home/braia-tunel-$CLIENTE/braia-info.json"; chmod 400 "/home/braia-tunel-$CLIENTE/braia-info.json"
  install -d -m 755 /usr/local/lib/braia
  cat > /usr/local/lib/braia/tunel-comando <<'TC'
#!/bin/sh
# ForceCommand do usuario de tunel da Braia: sem shell; so "braia-info" (dados de conexao do aplicativo).
if [ "${SSH_ORIGINAL_COMMAND:-}" = braia-info ]; then exec cat "$HOME/braia-info.json"; fi
echo "This account is currently not available."; exit 1
TC
  chmod 755 /usr/local/lib/braia/tunel-comando
  printf 'Match User braia-tunel-%s\n    ForceCommand /usr/local/lib/braia/tunel-comando\n    PermitTTY no\n    X11Forwarding no\n    AllowAgentForwarding no\n    AllowTcpForwarding local\n    PermitOpen 127.0.0.1:%s\n' "$CLIENTE" "$porta" > "/etc/ssh/sshd_config.d/braia-$CLIENTE.conf"
  sshd -t && (systemctl reload ssh 2>/dev/null || systemctl reload sshd)
  { crontab -l 2>/dev/null | grep -v "braia-backup-$CLIENTE" || true; echo "30 3 * * * mkdir -p /srv/braia/backup && docker run --rm -v $PREFIXO-$CLIENTE-dados:/d -v /srv/braia/backup:/b alpine tar czf /b/$CLIENTE-\$(date +\\%F).tgz -C /d . # braia-backup-$CLIENTE"; } | crontab -
  say "pronto na VPS. Para cada computador: braia conectar --vps braia-tunel-$CLIENTE@<ip> --licenca CHAVE --cliente $CLIENTE"
}

# isolamento: conexoes NOVAS que saem da rede de um cliente para o proprio servidor (sshd, bancos, paineis,
# portas de outros clientes em 127.0.0.1 via gateway) sao recusadas; respostas e a internet continuam.
# Redes de clientes diferentes ja nao se enxergam (isolamento padrao do Docker entre redes bridge).
isolamento() {
  command -v iptables >/dev/null || fail "iptables ausente: o Docker precisa dele; instale o pacote iptables"
  install -d -m 755 /usr/local/lib/braia
  cat > /usr/local/lib/braia/isolar-redes <<'IR'
#!/bin/sh
# Braia: cada rede de cliente (/srv/braia/*/rede) nao abre conexao nova para o host. Repetivel.
for f in /srv/braia/*/rede; do
  [ -f "$f" ] || continue
  r="$(cat "$f")"
  while iptables -D INPUT -i "$r" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null; do :; done
  while iptables -D INPUT -i "$r" -j DROP 2>/dev/null; do :; done
  iptables -I INPUT 1 -i "$r" -j DROP
  iptables -I INPUT 1 -i "$r" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
done
IR
  chmod 755 /usr/local/lib/braia/isolar-redes
  if command -v systemctl >/dev/null && [ -d /etc/systemd/system ]; then
    printf '[Unit]\nDescription=Braia - isolamento das redes dos clientes\nAfter=docker.service network-online.target\nWants=docker.service\n[Service]\nType=oneshot\nRemainAfterExit=yes\nExecStart=/usr/local/lib/braia/isolar-redes\n[Install]\nWantedBy=multi-user.target\n' > /etc/systemd/system/braia-isolamento.service
    systemctl daemon-reload; systemctl enable braia-isolamento.service >/dev/null 2>&1 || true
  fi
  /usr/local/lib/braia/isolar-redes
}

# servidor autorizar: grava a chave publica de um computador no usuario do tunel (so encaminhamento)
servidor_autorizar() {
  local porta; porta="$(cat "/srv/braia/$CLIENTE/porta")"
  printf 'restrict,port-forwarding,permitopen="127.0.0.1:%s" %s\n' "$porta" "$CHAVE_PUB" >> "/home/braia-tunel-$CLIENTE/.ssh/authorized_keys"
  chown "braia-tunel-$CLIENTE" "/home/braia-tunel-$CLIENTE/.ssh/authorized_keys"; chmod 600 "/home/braia-tunel-$CLIENTE/.ssh/authorized_keys"
  say "computador autorizado no tunel do cliente $CLIENTE"
}

# ----------------------------------------------------------------------------------------- manutencao
relatorio() {
  [ -f "$DIR/instalacao.conf" ] && . "$DIR/instalacao.conf"
  echo "== Braia - relatorio ($(date '+%d/%m/%Y %H:%M')) =="
  echo "produto: ${produto:-?}  modo: ${modo:-?}  canal: ${canal:-?}  sistema: $SO-$ARQ"
  [ -f "$DIR/canal.json" ] && echo "versao do canal: $(jget "$DIR/canal.json" versao)  motor: $(jget "$DIR/canal.json" motor.commit | cut -c1-12)"
  local h="$CASA_MOTOR"
  [ -f "$h/.braia-produto.json" ] && echo "pacote aplicado: $(cat "$h/.braia-produto.json")"
  [ -f "$h/hermes-agent/install-stamp.json" ] && echo "install-stamp: $(sed 's/"commit": *"\([0-9a-f]\{12\}\)[0-9a-f]*"/"commit": "\1"/' "$h/hermes-agent/install-stamp.json")"
  if [ "${modo:-}" = servidor ]; then
    local c="${PREFIXO}-${cliente:-}"
    echo "servico $c: $(docker ps --filter "name=^$c\$" --format '{{.Status}}' 2>/dev/null || echo '?')  porta: $(cat "/srv/braia/${cliente:-x}/porta" 2>/dev/null)"
    echo "pacote aplicado: $(docker exec "$c" cat /opt/data/.braia-produto.json 2>/dev/null)"
    echo "skills carregadas: $(docker exec "$c" sh -c 'find /opt/data/skills -name SKILL.md | wc -l' 2>/dev/null)"
    echo "imagem: $(docker inspect "$c" --format '{{.Config.Image}}' 2>/dev/null | sed 's/@sha256:\(.\{12\}\).*/@sha256:\1…/')"
  elif [ -d "$h/skills" ]; then echo "skills carregadas: $(find "$h/skills" -name SKILL.md | wc -l | tr -d ' ')"; fi
  [ -f "$DIR/licenca.json" ] && { local r; r="$(api /v1/status "{\"token\":\"$(token)\"}" 2>/dev/null || true)"; echo "licenca: plano $(jcampo "$r" plano), $(printf '%s' "$r" | sed -n 's/.*"usadas":\([0-9]*\).*/\1/p') de $(printf '%s' "$r" | sed -n 's/.*"limite":\([0-9a-z]*\).*/\1/p') vagas"; }
  [ "${modo:-}" = cliente ] && { nc -z 127.0.0.1 59250 2>/dev/null && echo "tunel SSH: respondendo" || echo "tunel SSH: NAO responde (ver $DIR/logs/tunel.log)"; }
  echo "(sem segredos: chave, token, senhas e .env nunca aparecem aqui)"
}

remover() {
  local h="$CASA_MOTOR" copia="$HOME/braia-copia-$(date +%Y%m%d-%H%M%S).tgz"
  [ -d "$h" ] && { say "copia dos dados em $copia"; tar czf "$copia" -C "$(dirname "$h")" "$(basename "$h")"; }
  [ -f "$DIR/licenca.json" ] && api /v1/liberar "{\"token\":\"$(token)\"}" >/dev/null || true
  launchctl unload "$HOME/Library/LaunchAgents/br.com.superbrain.braia.tunel.plist" 2>/dev/null || true; rm -f "$HOME/Library/LaunchAgents/br.com.superbrain.braia.tunel.plist"
  systemctl --user disable --now braia-tunel.service 2>/dev/null || true; rm -f "$HOME/.config/systemd/user/braia-tunel.service"
  rm -f "$(pasta_dados_app)/connection.json"
  rm -rf "/Applications/Braia.app" "$HOME/Applications/Braia.app" "$HOME/Applications/Braia.AppImage" "$HOME/.local/share/applications/braia.desktop" "$h" "$DIR"
  for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do [ -f "$rc" ] && sed -i.bak '/# Braia$/d;/\.braia\/bin/d' "$rc" && rm -f "$rc.bak"; done
  say "Braia removida. Vaga da licenca liberada. Copia: $copia"
}

atualizar() {
  [ -f "$DIR/instalacao.conf" ] && . "$DIR/instalacao.conf"; BRAIA_CANAL="${canal:-producao}"; BRAIA_REF="${ref:-main}"; RAW="${BRAIA_RAW:-https://raw.githubusercontent.com/superbrainpericiaadm/braia/$BRAIA_REF}"
  local antes="$(jget "$DIR/canal.json" versao 2>/dev/null || echo ?)"; canal
  local depois="$(jget "$DIR/canal.json" versao)"
  [ "$antes" = "$depois" ] && { say "ja esta na versao liberada pela SuperBrain ($depois)"; return 0; }
  say "versao liberada pela SuperBrain: $antes -> $depois"; PRODUTO="${produto}"; MODO="${modo}"; LICENCA="$(cat "$DIR/chave")"; CLIENTE="${cliente:-}"; VPS="${vps:-}"
  case "$MODO" in local) modo_local ;; cliente) instalar_app ;; servidor) modo_servidor ;; esac
}

solicitar_licenca() {
  if [ -z "$LICENCA" ] && [ "$PEDIR_LICENCA" = 1 ]; then
    if [ -r /dev/tty ]; then
      IFS= read -r -s -p 'Chave de licenca: ' LICENCA </dev/tty || fail "nao consegui ler a chave no terminal"
      printf '\n' >&2
    else
      fail "abra um terminal interativo para usar --pedir-licenca"
    fi
  fi
  [ -n "$LICENCA" ] || fail "--licenca CHAVE ou --pedir-licenca e obrigatoria"
}

# ----------------------------------------------------------------------------------------- entrada
mkdir -p "$DIR/logs"; touch "$LOG"; chmod 600 "$LOG"
SUB="instalar"
case "${1:-}" in conectar|licenca|atualizar|relatorio|remover|google|servidor) SUB="$1"; shift ;; esac
while [ $# -gt 0 ]; do
  case "$1" in
    --produto) PRODUTO="$2"; shift ;; --modo) MODO="$2"; shift ;; --licenca) LICENCA="$2"; shift ;;
    --cliente) CLIENTE="$2"; shift ;; --vps) VPS="$2"; shift ;; --nome) NOME="$2"; shift ;; --porta) PORTA="$2"; shift ;;
    --pedir-licenca) PEDIR_LICENCA=1 ;;
    --canal) BRAIA_CANAL="$2"; shift ;;
    --ref) BRAIA_REF="$2"; RAW="${BRAIA_RAW:-https://raw.githubusercontent.com/superbrainpericiaadm/braia/$BRAIA_REF}"; shift ;;
    --chave) CHAVE_PUB="$2"; shift ;;
    status|liberar|autorizar) ACAO="$1" ;;
    -h|--help) sed -n '2,22p' "$0" 2>/dev/null || true; exit 0 ;;
    *) fail "opcao desconhecida: $1" ;;
  esac; shift
done
case "$SUB" in
  instalar)
    case "$PRODUTO" in contadora|engenheira|pericial) ;; advogada) fail "Advogada nao e produto (so teste de layout)";; *) fail "--produto contadora|engenheira|pericial";; esac
    solicitar_licenca
    canal; etapa "Braia $PRODUTO, modo $MODO, canal $BRAIA_CANAL ($(jget "$DIR/canal.json" versao))"
    case "$MODO" in local) modo_local ;; cliente) modo_cliente ;; servidor) modo_servidor ;; *) fail "--modo local|cliente|servidor";; esac
    instalar_comando; etapa "concluido em $(( $(date +%s) - T0 ))s"; relatorio ;;
  conectar) [ -f "$DIR/instalacao.conf" ] && . "$DIR/instalacao.conf"; PRODUTO="${PRODUTO:-${produto:-}}"; MODO=cliente; solicitar_licenca; canal; modo_cliente; instalar_comando ;;
  licenca) case "${ACAO:-status}" in
             status) api /v1/status "{\"token\":\"$(token)\"}"; echo ;;
             liberar) api /v1/liberar "{\"token\":\"$(token)\"}"; echo; rm -f "$DIR/licenca.json" ;;
           esac ;;
  relatorio) relatorio ;;
  remover) remover ;;
  atualizar) atualizar ;;
  google) google_cliente "$CASA_MOTOR" ;;
  servidor) [ "${ACAO:-}" = autorizar ] && servidor_autorizar || fail "uso: braia servidor autorizar --cliente C --chave 'ssh-ed25519 ...'" ;;
esac
