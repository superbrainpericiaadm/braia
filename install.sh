#!/usr/bin/env bash
# Braia (Super Brain) - instalador de uma linha para Linux e macOS.
#
#   Comando principal (pergunta LOCAL ou VPS; terminal comum, SEM sudo):
#     curl -fsSL https://raw.githubusercontent.com/<organizacao>/<repositorio>/main/install.sh | bash
#
#   LOCAL    motor, agendador, dados e interface NESTE computador:
#     curl -fsSL .../install.sh | bash -s -- --modo local
#   VPS      motor, agendador e dados no SEU servidor; este computador so abre a interface (tunel SSH):
#     curl -fsSL .../install.sh | bash -s -- --modo vps --vps usuario@endereco
#   SERVIDOR esta maquina E o servidor (colado nela, COM sudo; a Braia vira servico do sistema):
#     curl -fsSL .../install.sh | sudo bash -s -- --modo servidor
#
# O que faz: detecta o sistema e a arquitetura, baixa o executavel `braia` da release (HTTPS),
# confere o SHA-256, prova que o executavel roda nesta maquina, instala e conclui no modo pedido
# (interface, atalho, partida). Se algo falhar (download, integridade, artefato incompativel ou
# partida), a instalacao anterior continua valendo. Nenhuma credencial vai para a linha de comando
# ou para a tela. As perguntas sao lidas do terminal (/dev/tty), nunca da entrada que traz o roteiro.
#
# Opcoes (depois de `bash -s --`):
#   --modo local|vps|servidor  sem esta opcao o instalador pergunta; sem terminal, mantem o modo ja
#                           instalado ou termina com erro (codigo 2)
#   --vps usuario@endereco[:porta]  modo vps: o SEU servidor (Linux com systemd), acessado pelo seu SSH
#   --porta-remota N        modo vps: porta do servico no servidor (padrao 59230; so 127.0.0.1)
#   --sim                   modo vps: confirma a instalacao no servidor mostrado (sem perguntar)
#   --versao X.Y.Z          instala uma versao especifica (padrao: a fixada neste instalador)
#   --porta N               porta local do motor (padrao: 59240 no local, 59230 no servidor)
#   --nao-iniciar           instala e nao inicia (local/vps) / nao registra o servico (servidor)
#   --primeiro-plano        modo local: inicia neste terminal e fica nele (sem interface nem atalho)
#   --sem-app               nao instala o aplicativo de mesa   |   --sem-atalho  nao cria o atalho
#   --enxuto                motor sem navegador automatizado e sem controle do computador
#   --permitir-usuario U    servidor/Linux: usuario do sistema que tambem pode usar a porta (pode repetir)
#   --usuario U             servidor/macOS: conta que roda o servico (padrao: quem chamou o sudo)
#   --sha256 HEX            exige este SHA-256 para o executavel (valor recebido por outro canal)
#   --exigir-atestado       exige o atestado de procedencia do GitHub (precisa do `gh` autenticado)
#   --sem-path              nao mexe no PATH do terminal (modos local e vps)
#   --sem-pacotes           servidor: nao instala pacotes do sistema que faltarem (git, nftables)
#   --desinstalar           remove a Braia deste modo (dados preservados); com --apagar-dados, tudo
#   --ajuda
#
# Variaveis de ambiente: BRAIA_MODO, BRAIA_VPS, BRAIA_VERSAO, BRAIA_PORTA, BRAIA_SEM_PATH=1, BRAIA_SEM_APP=1,
#   BRAIA_NAO_INTERATIVO=1 (nunca pergunta), BRAIA_PRIMEIRO_PLANO=1 (o mesmo que --primeiro-plano, no modo local),
#   BRAIA_REPOSITORIO (organizacao/repositorio),
#   BRAIA_GITHUB_TOKEN ou GH_TOKEN (repositorio privado; so leitura), BRAIA_URL_BASE (espelho
#   HTTPS com a mesma estrutura das releases), BRAIA_API_BASE (API do GitHub; padrao api.github.com).
#
# Codigos de saida: 0 ok | 2 uso | 10 precisa de elevacao | 11 requisito ausente | 30 download
#   31 integridade | 32 artefato incompativel | 33 outra instalacao em andamento | demais: do `braia`.
set -u
# Sem `pipefail` de proposito: um leitor que para cedo (grep -q, awk com exit) derrubaria o comando
# anterior por SIGPIPE e transformaria um sucesso em falha. Cada etapa confere o proprio resultado.

# --- BEGIN GERADO por build/sincronizar-versao.py a partir do versao.json (nao editar a mao)
BRAIA_VERSAO_PADRAO="0.4.1"
BRAIA_REPOSITORIO_PADRAO="superbrainpericiaadm/braia"
BRAIA_MARCA="braia"
BRAIA_COMANDO="braia"
# --- END GERADO

S_USO=2; S_PRIVILEGIO=10; S_REQUISITO=11; S_DOWNLOAD=30; S_INTEGRIDADE=31; S_INCOMPATIVEL=32; S_OCUPADO=33
TMP=""; TRAVA=""; ETAPA="antes"; TINHA_ANTERIOR=0; VERSAO_ANTERIOR=""; BIN=""; TOKEN=""

diz()   { printf '%s\n' "$*"; }
aviso() { printf 'aviso: %s\n' "$*" >&2; }

limpar() {
  [ -n "$TMP" ] && [ -d "$TMP" ] && rm -rf "$TMP"
  [ -n "$TRAVA" ] && [ -d "$TRAVA" ] && rm -rf "$TRAVA"
  TMP=""; TRAVA=""
}

falhar() {  # falhar <codigo> <mensagem...>
  local codigo="$1"; shift
  printf '\nERRO: %s\n' "$*" >&2
  case "$ETAPA" in
    antes)
      if [ "$TINHA_ANTERIOR" = 1 ]; then
        printf '%s\n' "A instalacao anterior da Braia ($VERSAO_ANTERIOR) nao foi alterada e continua valendo." >&2
      else
        printf '%s\n' "Nada foi instalado nem alterado nesta maquina." >&2
      fi ;;
    restaurada)
      printf '%s\n' "O executavel anterior da Braia ($VERSAO_ANTERIOR) foi restaurado e continua valendo." >&2 ;;
  esac
  limpar
  exit "$codigo"
}

ajuda() {
  cat <<'AJUDA'
Braia (Super Brain) - instalador para Linux e macOS

  Comando principal (pergunta LOCAL ou VPS; terminal comum, sem sudo):
    curl -fsSL <endereco do install.sh> | bash
  LOCAL    (tudo neste computador):                    ... | bash -s -- --modo local
  VPS      (roda no SEU servidor; aqui so a interface): ... | bash -s -- --modo vps --vps usuario@endereco
  SERVIDOR (esta maquina e o servidor; com sudo):       ... | sudo bash -s -- --modo servidor

Opcoes (depois de `bash -s --`):
  --modo local|vps|servidor  sem ela o instalador pergunta (precisa de terminal)
  --vps usuario@endereco[:porta]   modo vps: o SEU servidor, acessado pelo seu SSH
  --porta-remota N        modo vps: porta do servico no servidor (padrao 59230; so 127.0.0.1)
  --sim                   modo vps: confirma a instalacao no servidor mostrado
  --versao X.Y.Z          instala uma versao especifica
  --porta N               porta local do motor (padrao: 59240 no local, 59230 no servidor)
  --nao-iniciar           instala e nao inicia (local/vps) / nao registra o servico (servidor)
  --primeiro-plano        modo local: inicia neste terminal e fica nele
  --sem-app  --sem-atalho nao instala o aplicativo de mesa / nao cria o atalho
  --enxuto                motor sem navegador automatizado e sem controle do computador
  --permitir-usuario U    servidor/Linux: usuario do sistema que tambem pode usar a porta (pode repetir)
  --usuario U             servidor/macOS: conta que roda o servico (padrao: quem chamou o sudo)
  --sha256 HEX            exige este SHA-256 para o executavel
  --exigir-atestado       exige o atestado de procedencia do GitHub (precisa do gh autenticado)
  --sem-path              nao mexe no PATH do terminal (modos local e vps)
  --sem-pacotes           servidor: nao instala pacotes do sistema que faltarem
  --desinstalar           remove a Braia deste modo (dados preservados); com --apagar-dados, tudo
Ambiente: BRAIA_MODO, BRAIA_VPS, BRAIA_VERSAO, BRAIA_PORTA, BRAIA_SEM_PATH=1, BRAIA_SEM_APP=1, BRAIA_NAO_INTERATIVO=1,
  BRAIA_REPOSITORIO, GH_TOKEN ou BRAIA_GITHUB_TOKEN (repositorio privado), BRAIA_URL_BASE (espelho HTTPS), BRAIA_API_BASE.
Saida: 0 ok | 2 uso | 10 precisa de elevacao | 11 requisito | 30 download | 31 integridade
  32 artefato incompativel | 33 outra instalacao em andamento | demais: codigo do proprio braia.
AJUDA
}

tem() { command -v "$1" >/dev/null 2>&1; }

sha256_de() {
  if tem sha256sum; then sha256sum "$1" | cut -d' ' -f1
  elif tem shasum; then shasum -a 256 "$1" | cut -d' ' -f1
  else openssl dgst -sha256 "$1" | sed 's/^.*= *//'
  fi
}

# ------------------------------------------------------------------------------ modo (LOCAL, VPS ou servidor)
ha_terminal() {  # ha uma pessoa num terminal? (a entrada padrao e o proprio roteiro quando vem por `curl | bash`)
  [ "${BRAIA_NAO_INTERATIVO:-}" = 1 ] && return 1
  { : </dev/tty; } 2>/dev/null && { : >/dev/tty; } 2>/dev/null
}

modo_ja_instalado() {  # imprime o modo da instalacao deste usuario (local ou vps), ou nada
  local base exe
  if [ -n "${BRAIA_BASE:-}" ]; then base="$BRAIA_BASE"
  elif [ "$(uname -s)" = Darwin ]; then base="$HOME/Library/Application Support/$BRAIA_MARCA"
  else base="${XDG_DATA_HOME:-$HOME/.local/share}/$BRAIA_MARCA"; fi
  exe="$base/bin/$BRAIA_COMANDO"
  [ -x "$exe" ] || return 0
  case "$("$exe" modo 2>/dev/null </dev/null | tr -d '\r' | head -1)" in vps) echo vps ;; *) echo local ;; esac
}

escolher_modo() {
  local atual resposta
  atual="$(modo_ja_instalado)"
  if ! ha_terminal; then
    if [ -n "$atual" ]; then MODO="$atual"; return 0; fi     # atualizacao sem terminal: o modo instalado e mantido
    falhar "$S_USO" "falta escolher onde a Braia vai rodar, e nao ha terminal interativo para perguntar. Repita com:
    --modo local                              (tudo neste computador)
    --modo vps --vps usuario@endereco         (roda no seu servidor; este computador so abre a interface)
    --modo servidor                           (esta maquina e o servidor; com sudo)
  Exemplo:  curl -fsSL <endereco do install.sh> | bash -s -- --modo local"
  fi
  {
    printf '\nBraia - onde a Braia vai rodar?\n\n'
    printf '  1) LOCAL  - neste computador. Motor, agendador, dados e interface ficam aqui.\n'
    printf '              Com o computador desligado ou suspenso, nada roda.\n'
    printf '  2) VPS    - no SEU servidor (Linux). Ele roda tudo, mesmo com este computador desligado;\n'
    printf '              este computador so abre a interface. Voce informa o endereco SSH do servidor.\n'
    printf '  3) SERVIDOR - esta maquina E o servidor: a Braia vira servico do sistema aqui (precisa de sudo).\n\n'
    if [ -n "$atual" ]; then printf 'Escolha [1/2/3] (Enter mantem o modo instalado: %s): ' "$atual"; else printf 'Escolha [1/2/3]: '; fi
  } >/dev/tty
  IFS= read -r resposta </dev/tty || resposta=""
  case "$(printf '%s' "$resposta" | tr 'A-Z' 'a-z' | tr -d ' ')" in
    1|local) MODO=local ;;
    2|vps) MODO=vps ;;
    3|servidor) MODO=servidor ;;
    "") if [ -n "$atual" ]; then MODO="$atual"; else falhar "$S_USO" "nenhum modo escolhido. Repita e responda 1, 2 ou 3 (ou use --modo)."; fi ;;
    *) falhar "$S_USO" "resposta nao reconhecida: '$resposta'. Repita e responda 1, 2 ou 3 (ou use --modo)." ;;
  esac
}

# ------------------------------------------------------------------------------ download (so HTTPS)
curl_base() {  # curl_base <destino> <url> [opcoes extras do curl...]
  local destino="$1" url="$2"; shift 2
  curl --proto '=https' --proto-redir '=https' --tlsv1.2 --fail --silent --show-error --location \
       --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 1800 "$@" -o "$destino" "$url"
}

curl_com_token() {  # curl_com_token <destino> <url> <aceita>   (a credencial vai pela entrada padrao, nunca pela linha de comando)
  printf 'header = "Authorization: Bearer %s"\nheader = "Accept: %s"\nheader = "X-GitHub-Api-Version: 2022-11-28"\n' "$TOKEN" "$3" \
    | curl_base "$1" "$2" --config -
}

url_do_ativo_na_api() {  # imprime a URL de API do arquivo <nome> da release v$VERSAO (inclui rascunho, se o token tiver acesso)
  local nome="$1" json="$TMP/release.json"
  if [ ! -s "$json" ]; then
    curl_com_token "$json" "$API/repos/$REPO/releases/tags/v$VERSAO" "application/vnd.github+json" 2>"$TMP/api.err" \
      || curl_com_token "$json" "$API/repos/$REPO/releases?per_page=100" "application/vnd.github+json" 2>>"$TMP/api.err" \
      || return 1
  fi
  tr ',' '\n' < "$json" | awk -v tag="\"v$VERSAO\"" -v alvo="\"$nome\"" '
    /"tag_name"[ ]*:/ { dentro = (index($0, tag) > 0) }
    /"url"[ ]*:[ ]*"[^"]*\/releases\/assets\/[0-9]+"/ { if (match($0, /https:[^"]*/)) u = substr($0, RSTART, RLENGTH) }
    /"name"[ ]*:/ { if (!achou && dentro && u != "" && index($0, alvo) > 0) { print u; achou = 1 } }'
}

baixar() {  # baixar <nome do arquivo na release> ; grava em $TMP/<nome>; devolve 0 ou 1 (motivo em $TMP/baixar.err)
  local nome="$1" destino="$TMP/$1" url
  : > "$TMP/baixar.err"
  if [ -n "${BRAIA_URL_BASE:-}" ]; then
    ORIGEM="$BRAIA_URL_BASE/v$VERSAO/$nome"
    curl_base "$destino" "$ORIGEM" 2>"$TMP/baixar.err"; return $?
  fi
  if [ -n "$TOKEN" ]; then
    ORIGEM="$API/repos/$REPO/releases (v$VERSAO, $nome; acesso com a credencial do ambiente)"
    url="$(url_do_ativo_na_api "$nome")" || { cat "$TMP/api.err" > "$TMP/baixar.err" 2>/dev/null; return 1; }
    [ -n "$url" ] || { echo "a release v$VERSAO nao tem o arquivo $nome (ou a credencial nao enxerga essa release)" > "$TMP/baixar.err"; return 1; }
    curl_com_token "$destino" "$url" "application/octet-stream" 2>"$TMP/baixar.err"; return $?
  fi
  ORIGEM="https://github.com/$REPO/releases/download/v$VERSAO/$nome"
  if curl_base "$destino" "$ORIGEM" 2>"$TMP/baixar.err"; then return 0; fi
  # Sem acesso publico (rascunho ou repositorio privado): tenta o GitHub CLI ja autenticado desta pessoa.
  if tem gh && gh auth status >/dev/null 2>&1 </dev/null; then
    ORIGEM="gh release download v$VERSAO --repo $REPO ($nome)"
    gh release download "v$VERSAO" --repo "$REPO" --pattern "$nome" --dir "$TMP" --clobber </dev/null 2>"$TMP/baixar.err"; return $?
  fi
  return 1
}

falha_de_download() {  # falha_de_download <nome>
  local motivo; motivo="$(tr -d '\r' < "$TMP/baixar.err" 2>/dev/null | tail -3 | tr '\n' ' ')"
  falhar "$S_DOWNLOAD" "nao foi possivel baixar $1 (versao $VERSAO).
  origem: $ORIGEM
  motivo: ${motivo:-sem detalhe}
  Confira: (1) a versao $VERSAO existe em https://github.com/$REPO/releases ; (2) a release esta publicada
  (rascunho so abre para quem tem acesso ao repositorio); (3) repositorio privado: defina GH_TOKEN com uma
  credencial de leitura no ambiente, ou rode 'gh auth login'; (4) ha internet e HTTPS liberado nesta maquina."
}

# ------------------------------------------------------------------------------ sistema
detectar() {
  case "$(uname -s)" in
    Linux)  SIS=linux ;;
    Darwin) SIS=macos ;;
    MINGW*|MSYS*|CYGWIN*) falhar "$S_INCOMPATIVEL" "este instalador e para Linux e macOS. No Windows, abra o PowerShell e use o install.ps1 (veja docs/INSTALACAO.md)." ;;
    *) falhar "$S_INCOMPATIVEL" "sistema sem executavel da Braia: $(uname -s). Disponiveis: Linux, macOS e Windows." ;;
  esac
  case "$(uname -m)" in
    x86_64|amd64)  ARQ=x64 ;;
    aarch64|arm64) ARQ=arm64 ;;
    *) falhar "$S_INCOMPATIVEL" "arquitetura sem executavel da Braia: $(uname -m). Disponiveis: x64 (Intel/AMD de 64 bits) e arm64." ;;
  esac
  if [ "$SIS" = macos ] && [ "$ARQ" = x64 ] && [ "$(sysctl -n sysctl.proc_translated 2>/dev/null || true)" = 1 ]; then
    ARQ=arm64       # terminal em Rosetta num Mac Apple Silicon: o executavel certo e o arm64
  fi
  if [ "$SIS" = macos ] && [ "$ARQ" = x64 ]; then
    falhar "$S_INCOMPATIVEL" "esta versao da Braia roda em Mac com chip Apple Silicon (M1 ou mais novo). Este Mac tem processador Intel, que nao e suportado."
  fi
  if [ "$SIS" = linux ]; then
    if [ "$(getconf LONG_BIT 2>/dev/null || echo 64)" != 64 ]; then
      falhar "$S_INCOMPATIVEL" "sistema de 32 bits: nao ha executavel da Braia para 32 bits."
    fi
    libc="$(ldd --version 2>&1 || true)"
    if printf '%s' "$libc" | tr 'A-Z' 'a-z' | grep -c musl >/dev/null; then
      falhar "$S_INCOMPATIVEL" "este Linux usa musl (Alpine): o executavel da Braia e o motor exigem glibc. Use Ubuntu, Debian, Fedora ou outro Linux com glibc."
    fi
  fi
}

pasta_no_path() { case ":$PATH:" in *":$1:"*) return 0 ;; *) return 1 ;; esac; }

caminhos() {
  if [ "$MODO" != servidor ]; then
    if [ -n "${BRAIA_BASE:-}" ]; then PROG="$BRAIA_BASE"
    elif [ "$SIS" = macos ]; then PROG="$HOME/Library/Application Support/$BRAIA_MARCA"
    else PROG="${XDG_DATA_HOME:-$HOME/.local/share}/$BRAIA_MARCA"; fi
    ATALHOS="${BRAIA_PASTA_DE_COMANDOS:-$HOME/.local/bin}"
  else
    if [ "$SIS" = macos ]; then PROG="/usr/local/$BRAIA_MARCA"; else PROG="/opt/$BRAIA_MARCA"; fi
    # O `sudo` de algumas distribuicoes (Fedora, RHEL) nao tem /usr/local/bin no PATH.
    if pasta_no_path /usr/local/bin || [ "$SIS" = macos ]; then ATALHOS=/usr/local/bin; else ATALHOS=/usr/bin; fi
  fi
  BIN="$PROG/bin/$BRAIA_COMANDO"
}

instalar_pacotes() {  # instalar_pacotes <programa>...   (so no modo servidor, ja com elevacao)
  local pacotes="" p
  for p in "$@"; do case "$p" in nft) pacotes="$pacotes nftables" ;; *) pacotes="$pacotes $p" ;; esac; done
  diz "  instalando pacotes do sistema que faltam:$pacotes"
  # shellcheck disable=SC2086
  if tem apt-get; then DEBIAN_FRONTEND=noninteractive apt-get update -qq </dev/null >/dev/null 2>&1; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $pacotes </dev/null >/dev/null
  elif tem dnf; then dnf install -y -q $pacotes </dev/null >/dev/null
  elif tem yum; then yum install -y -q $pacotes </dev/null >/dev/null
  elif tem zypper; then zypper --non-interactive --quiet install $pacotes </dev/null >/dev/null
  elif tem pacman; then pacman -S --noconfirm --needed $pacotes </dev/null >/dev/null
  else return 1; fi
}

requisitos() {
  local faltam="" p
  tem curl || falhar "$S_REQUISITO" "falta o programa 'curl'."
  tem sha256sum || tem shasum || tem openssl || falhar "$S_REQUISITO" "falta um programa para conferir o SHA-256 (sha256sum, shasum ou openssl)."
  if [ "$MODO" = servidor ]; then
    if [ "$(id -u)" != 0 ]; then
      falhar "$S_PRIVILEGIO" "o modo servidor registra um servico do sistema e precisa de elevacao. Repita o comando com sudo:
  curl -fsSL <endereco do install.sh> | sudo bash -s -- --modo servidor"
    fi
    if [ "$SIS" = linux ]; then
      [ -d /run/systemd/system ] && tem systemctl || falhar "$S_REQUISITO" "o modo servidor no Linux usa o systemd, que nao esta ativo nesta maquina (conteiner ou WSL sem systemd?). Use o modo local."
      for p in git nft; do tem "$p" || [ -x "/usr/sbin/$p" ] || [ -x "/sbin/$p" ] || faltam="$faltam $p"; done
    else
      tem git || faltam="$faltam git"
      if [ -z "$USUARIO_SERVICO" ]; then USUARIO_SERVICO="${SUDO_USER:-}"; fi
      if [ -z "$USUARIO_SERVICO" ] || [ "$USUARIO_SERVICO" = root ]; then
        falhar "$S_USO" "no macOS, informe a conta que vai rodar o servico (menor privilegio; nunca root): --usuario NOME"
      fi
    fi
    if [ -n "$faltam" ] && [ "$NAO_INICIAR" = 0 ]; then
      if [ "$SIS" = linux ] && [ "$SEM_PACOTES" = 0 ]; then
        # shellcheck disable=SC2086
        instalar_pacotes $faltam || falhar "$S_REQUISITO" "faltam programas ($faltam) e nao foi possivel instala-los automaticamente; instale-os e repita."
      else
        falhar "$S_REQUISITO" "faltam programas nesta maquina:$faltam. Instale-os e repita."
      fi
    fi
  else
    if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER:-}" != root ]; then
      falhar "$S_USO" "o modo $MODO instala para o seu usuario e NAO usa sudo (com sudo, a Braia ficaria na conta root). Repita o comando sem sudo."
    fi
    if [ "$MODO" = vps ]; then
      tem ssh || falhar "$S_REQUISITO" "falta o cliente SSH ('ssh') neste computador; o modo vps conecta ao seu servidor por ele. Instale o pacote openssh-client e repita."
    elif ! tem git && [ "$NAO_INICIAR" = 0 ]; then
      if [ "$SIS" = macos ]; then
        falhar "$S_REQUISITO" "falta o 'git' (o motor da Braia e instalado com ele). Instale com:  xcode-select --install   e repita."
      else
        falhar "$S_REQUISITO" "falta o 'git' (o motor da Braia e instalado com ele). Instale com:  sudo apt-get install -y git   (ou o equivalente da sua distribuicao) e repita."
      fi
    fi
  fi
}

# ------------------------------------------------------------------------------ comandos no PATH
publicar_comandos() {
  local curto="$ATALHOS/$BRAIA_COMANDO" longo="$ATALHOS/$BRAIA_MARCA" outro rc linha
  CMD="$BRAIA_COMANDO"; CMD_ABS="$BIN"; NO_PATH=0
  if [ "$BRAIA_MARCA" = "$BRAIA_COMANDO" ]; then
    # Marca e comando iguais ("braia"): nao ha nome alternativo para publicar. Se ja existe outro 'braia'
    # na maquina, ele e mantido e esta instalacao e chamada pelo caminho completo.
    outro="$(command -v "$BRAIA_COMANDO" 2>/dev/null || true)"
    if { { [ -e "$curto" ] || [ -L "$curto" ]; } && [ "$(readlink "$curto" 2>/dev/null)" != "$BIN" ]; }        || { [ -n "$outro" ] && [ "$outro" != "$curto" ]; }; then
      aviso "ja existe outro '$BRAIA_COMANDO' nesta maquina (${outro:-$curto}); ele foi mantido. Use o caminho completo: $BIN"
      CMD="$BIN"
      return 0
    fi
  fi
  if ! mkdir -p "$ATALHOS" 2>/dev/null || ! ln -sfn "$BIN" "$longo" 2>/dev/null; then
    aviso "nao foi possivel publicar o comando em $ATALHOS; use o caminho completo: $BIN"
    return 0
  fi
  CMD="$BRAIA_MARCA"
  if [ -L "$curto" ] && [ "$(readlink "$curto")" = "$BIN" ]; then
    CMD="$BRAIA_COMANDO"
  elif [ -e "$curto" ] || [ -L "$curto" ]; then
    aviso "ja existe outro '$BRAIA_COMANDO' em $curto; ele foi mantido. O comando desta instalacao e: $BRAIA_MARCA"
  else
    outro="$(command -v "$BRAIA_COMANDO" 2>/dev/null || true)"
    if [ -n "$outro" ] && [ "$outro" != "$curto" ]; then
      aviso "ja existe outro '$BRAIA_COMANDO' nesta maquina ($outro); ele foi mantido. O comando desta instalacao e: $BRAIA_MARCA"
    else
      ln -s "$BIN" "$curto" && CMD="$BRAIA_COMANDO"
    fi
  fi
  CMD_ABS="$ATALHOS/$CMD"
  NO_PATH=1
  if ! pasta_no_path "$ATALHOS"; then
    NO_PATH=0
    if [ "$MODO" != servidor ] && [ "$SEM_PATH" = 0 ] && [ "$ATALHOS" = "$HOME/.local/bin" ]; then
      case "$(basename "${SHELL:-}")" in zsh) rc="$HOME/.zshrc" ;; bash) rc="$HOME/.bashrc" ;; *) rc="$HOME/.profile" ;; esac
      # shellcheck disable=SC2016
      linha='export PATH="$HOME/.local/bin:$PATH"  # braia (instalador)'
      if ! grep -qF '# braia (instalador)' "$rc" 2>/dev/null; then
        printf '\n%s\n' "$linha" >> "$rc" && RC_ALTERADO="$rc"
      else
        RC_ALTERADO="$rc"
      fi
    fi
  fi
}

remover_comandos() {
  local nome rc
  for nome in "$BRAIA_COMANDO" "$BRAIA_MARCA"; do
    if [ -L "$ATALHOS/$nome" ] && [ "$(readlink "$ATALHOS/$nome")" = "$BIN" ]; then rm -f "$ATALHOS/$nome"; fi
  done
  if [ "$MODO" != servidor ]; then
    for rc in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile"; do
      if grep -qF '# braia (instalador)' "$rc" 2>/dev/null; then
        grep -vF '# braia (instalador)' "$rc" > "$rc.braia-tmp" && cat "$rc.braia-tmp" > "$rc"; rm -f "$rc.braia-tmp"
      fi
    done
  fi
}

# ------------------------------------------------------------------------------ desinstalar
desinstalar() {
  local extra=""
  [ "$APAGAR_DADOS" = 1 ] && extra="--apagar-dados"
  if [ "$MODO" = servidor ] && [ "$(id -u)" != 0 ]; then
    falhar "$S_PRIVILEGIO" "remover o servico do sistema precisa de elevacao: repita com sudo."
  fi
  if [ ! -x "$BIN" ]; then
    remover_comandos
    diz "A Braia nao esta instalada neste modo ($MODO) nesta maquina; nada a remover."
    return 0
  fi
  remover_comandos
  if [ "$MODO" = servidor ]; then
    # shellcheck disable=SC2086
    "$BIN" servico desinstalar --confirmo $extra </dev/null
  else
    # shellcheck disable=SC2086
    "$BIN" desinstalar --confirmo $extra </dev/null
  fi
}

# ------------------------------------------------------------------------------ principal
main() {
  MODO="${BRAIA_MODO:-}"; VPS_DESTINO="${BRAIA_VPS:-}"; PORTA_REMOTA=""; SIM=0; PRIMEIRO_PLANO=0; SEM_APP=0; SEM_ATALHO=0; TOKEN_DL=""
  VERSAO="${BRAIA_VERSAO:-$BRAIA_VERSAO_PADRAO}"; REPO="${BRAIA_REPOSITORIO:-$BRAIA_REPOSITORIO_PADRAO}"
  API="${BRAIA_API_BASE:-https://api.github.com}"
  PORTA="${BRAIA_PORTA:-}"; NAO_INICIAR=0; ENXUTO=0; PERMITIDOS=""; USUARIO_SERVICO=""; SHA_FIXADO=""; EXIGIR_ATESTADO=0
  SEM_PATH=0; [ "${BRAIA_SEM_PATH:-}" = 1 ] && SEM_PATH=1
  SEM_PACOTES=0; DESINSTALAR=0; APAGAR_DADOS=0; RC_ALTERADO=""; CMD="$BRAIA_MARCA"; CMD_ABS=""; NO_PATH=1; ORIGEM=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --modo) MODO="${2:-}"; shift ;;
      --modo=*) MODO="${1#*=}" ;;
      --vps) VPS_DESTINO="${2:-}"; shift ;;
      --vps=*) VPS_DESTINO="${1#*=}" ;;
      --porta-remota) PORTA_REMOTA="${2:-}"; shift ;;
      --porta-remota=*) PORTA_REMOTA="${1#*=}" ;;
      --sim) SIM=1 ;;
      --primeiro-plano) PRIMEIRO_PLANO=1 ;;
      --sem-app) SEM_APP=1 ;;
      --sem-atalho) SEM_ATALHO=1 ;;
      --versao|--version) VERSAO="${2:-}"; shift ;;
      --versao=*) VERSAO="${1#*=}" ;;
      --porta) PORTA="${2:-}"; shift ;;
      --porta=*) PORTA="${1#*=}" ;;
      --repositorio) REPO="${2:-}"; shift ;;
      --repositorio=*) REPO="${1#*=}" ;;
      --permitir-usuario) PERMITIDOS="$PERMITIDOS ${2:-}"; shift ;;
      --usuario) USUARIO_SERVICO="${2:-}"; shift ;;
      --sha256) SHA_FIXADO="$(printf '%s' "${2:-}" | tr 'A-F' 'a-f')"; shift ;;
      --exigir-atestado) EXIGIR_ATESTADO=1 ;;
      --nao-iniciar) NAO_INICIAR=1 ;;
      --enxuto) ENXUTO=1 ;;
      --sem-path) SEM_PATH=1 ;;
      --sem-pacotes) SEM_PACOTES=1 ;;
      --desinstalar) DESINSTALAR=1 ;;
      --apagar-dados) APAGAR_DADOS=1 ;;
      --ajuda|--help|-h) ajuda; exit 0 ;;
      *) falhar "$S_USO" "opcao desconhecida: $1 (veja --ajuda)" ;;
    esac
    shift
  done
  VERSAO="${VERSAO#v}"
  MODO="$(printf '%s' "$MODO" | tr 'A-Z' 'a-z')"
  if [ -z "$MODO" ] && [ -n "$VPS_DESTINO" ]; then MODO=vps; fi
  if [ -z "$MODO" ] && [ "$DESINSTALAR" = 1 ]; then MODO="$(modo_ja_instalado)"; MODO="${MODO:-local}"; fi
  if [ -z "$MODO" ]; then MODO="$(modo_ja_instalado)"; [ -n "$MODO" ] || MODO=local; fi     # sem pergunta: o padrao e LOCAL
  case "$MODO" in local|vps|servidor) ;; *) falhar "$S_USO" "modo invalido: '$MODO' (use: --modo local, --modo vps --vps usuario@endereco  ou  --modo servidor)" ;; esac
  if [ -n "$VPS_DESTINO" ]; then
    [ "$MODO" = vps ] || falhar "$S_USO" "--vps so vale com --modo vps (recebi --modo $MODO)."
    [[ "$VPS_DESTINO" =~ ^([A-Za-z0-9_][A-Za-z0-9._-]*@)?[A-Za-z0-9][A-Za-z0-9._-]*(:[0-9]{1,5})?$ ]] || falhar "$S_USO" "destino invalido em --vps: '$VPS_DESTINO' (use usuario@endereco, usuario@endereco:porta ou um apelido do seu ~/.ssh/config)"
  fi
  if [ "$MODO" = vps ] && [ -z "$VPS_DESTINO" ] && [ "$DESINSTALAR" = 0 ] && ! ha_terminal && [ "$(modo_ja_instalado)" != vps ]; then
    falhar "$S_USO" "o modo vps precisa do endereco SSH do SEU servidor, e nao ha terminal interativo para perguntar. Repita com:
    --modo vps --vps usuario@endereco[:porta]
  Se ESTA maquina e o servidor, o modo e outro:  curl -fsSL <endereco do install.sh> | sudo bash -s -- --modo servidor"
  fi
  if [ "$PRIMEIRO_PLANO" = 1 ] && [ "$MODO" != local ]; then falhar "$S_USO" "--primeiro-plano so vale no modo local."; fi
  if [ "${BRAIA_PRIMEIRO_PLANO:-}" = 1 ] && [ "$MODO" = local ]; then PRIMEIRO_PLANO=1; fi
  # Ate a 0.3.x o servico do sistema se chamava "modo vps". Quem repete aquele comando no servidor recebe o novo nome.
  if [ "$MODO" = vps ] && [ "$(id -u)" = 0 ] && [ -x "/opt/$BRAIA_MARCA/bin/$BRAIA_COMANDO" ]; then
    falhar "$S_USO" "nesta maquina a Braia esta instalada como SERVIDOR (servico do sistema; ate a versao 0.3.x esse modo se chamava 'vps').
  Para atualizar ou reinstalar o servidor, use:  curl -fsSL <endereco do install.sh> | sudo bash -s -- --modo servidor
  O modo vps de agora e para o SEU computador: ele instala a interface e conecta a este servidor por SSH."
  fi
  if [ -n "$PORTA_REMOTA" ]; then
    { [[ "$PORTA_REMOTA" =~ ^[0-9]+$ ]] && [ "$PORTA_REMOTA" -ge 1024 ] && [ "$PORTA_REMOTA" -le 65535 ]; } || falhar "$S_USO" "porta invalida em --porta-remota: '$PORTA_REMOTA' (use um numero de 1024 a 65535)"
  fi
  [[ "$VERSAO" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.]+)?$ ]] || falhar "$S_USO" "versao invalida: '$VERSAO' (exemplo: --versao 0.3.0)"
  [[ "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || falhar "$S_USO" "repositorio invalido: '$REPO' (formato: organizacao/repositorio)"
  if [ -n "$PORTA" ]; then
    { [[ "$PORTA" =~ ^[0-9]+$ ]] && [ "$PORTA" -ge 1024 ] && [ "$PORTA" -le 65535 ]; } || falhar "$S_USO" "porta invalida: '$PORTA' (use um numero de 1024 a 65535)"
  fi
  [ -z "$SHA_FIXADO" ] || [[ "$SHA_FIXADO" =~ ^[0-9a-f]{64}$ ]] || falhar "$S_USO" "--sha256 espera 64 digitos hexadecimais"
  for u in "${BRAIA_URL_BASE:-}" "$API"; do
    case "$u" in ""|https://*) ;; *) falhar "$S_USO" "endereco recusado (so HTTPS): $u" ;; esac
  done
  BRAIA_URL_BASE="${BRAIA_URL_BASE:-}"; BRAIA_URL_BASE="${BRAIA_URL_BASE%/}"; API="${API%/}"
  TOKEN="${BRAIA_GITHUB_TOKEN:-${GH_TOKEN:-${GITHUB_TOKEN:-}}}"
  umask 022

  detectar
  caminhos
  ARQUIVO="braia-$VERSAO-$SIS-$ARQ"

  if [ "$DESINSTALAR" = 1 ]; then desinstalar; exit $?; fi

  diz "Braia - instalador (Super Brain)"
  diz "  sistema ................. $SIS $ARQ"
  case "$MODO" in
    local) if [ "$PRIMEIRO_PLANO" = 1 ]; then diz "  modo .................... local (primeiro plano neste terminal; sem inicio automatico)"
           else diz "  modo .................... LOCAL (motor, agendador, dados e interface neste computador)"; fi ;;
    vps) diz "  modo .................... VPS (roda no seu servidor${VPS_DESTINO:+ $VPS_DESTINO}; este computador so abre a interface)" ;;
    *) diz "  modo .................... servidor (servico do sistema; inicia com a maquina e reinicia em caso de falha)" ;;
  esac
  diz "  versao .................. $VERSAO (release v$VERSAO de $REPO)"

  if [ -x "$BIN" ]; then
    TINHA_ANTERIOR=1
    VERSAO_ANTERIOR="$("$BIN" versao 2>/dev/null </dev/null | sed -n '1{s/ (.*//;s/.* //;p;}')"
    VERSAO_ANTERIOR="versao ${VERSAO_ANTERIOR:-desconhecida}"
    diz "  instalacao existente .... $VERSAO_ANTERIOR (configuracao e dados serao preservados)"
  fi
  requisitos

  # Uma instalacao por vez nesta pasta.
  mkdir -p "$PROG/bin" || falhar "$S_REQUISITO" "nao foi possivel criar $PROG"
  TRAVA="$PROG/.instalando"
  if ! mkdir "$TRAVA" 2>/dev/null; then
    outro="$(cat "$TRAVA/pid" 2>/dev/null || true)"
    if [ -n "$outro" ] && kill -0 "$outro" 2>/dev/null; then
      TRAVA=""; falhar "$S_OCUPADO" "ja ha outra instalacao da Braia em andamento nesta maquina (PID $outro). Aguarde ela terminar."
    fi
    rm -rf "$TRAVA"; mkdir "$TRAVA" || { TRAVA=""; falhar "$S_OCUPADO" "nao foi possivel reservar $PROG para a instalacao."; }
  fi
  echo $$ > "$TRAVA/pid"
  trap 'limpar' EXIT
  trap 'limpar; exit 130' INT
  trap 'limpar; exit 143' TERM HUP
  TMP="$(mktemp -d "$PROG/.baixando.XXXXXX")" || falhar "$S_REQUISITO" "nao foi possivel criar a pasta temporaria em $PROG"

  # 1) soma de verificacao publicada na release; 2) executavel; 3) conferencia.
  baixar SHA256SUMS.txt || falha_de_download SHA256SUMS.txt
  ESPERADO="$(awk -v n="$ARQUIVO" '{ f = $2; sub(/^\*/, "", f); if (f == n) { print tolower($1); exit } }' "$TMP/SHA256SUMS.txt" | tr -d '\r')"
  if [ -z "$ESPERADO" ]; then
    disponiveis="$(awk '{ f = $2; sub(/^\*/, "", f); if (f ~ /^braia-/) printf "%s ", f }' "$TMP/SHA256SUMS.txt" | tr -d '\r')"
    falhar "$S_INCOMPATIVEL" "a release v$VERSAO nao tem executavel para $SIS-$ARQ ($ARQUIVO).
  Executaveis desta release: ${disponiveis:-nenhum}"
  fi
  [[ "$ESPERADO" =~ ^[0-9a-f]{64}$ ]] || falhar "$S_INTEGRIDADE" "o arquivo SHA256SUMS.txt da release esta malformado para $ARQUIVO."
  diz "  baixando ................ $ARQUIVO"
  baixar "$ARQUIVO" || falha_de_download "$ARQUIVO"
  OBTIDO="$(sha256_de "$TMP/$ARQUIVO")"
  if [ "$OBTIDO" != "$ESPERADO" ]; then
    falhar "$S_INTEGRIDADE" "o executavel baixado NAO confere com o SHA-256 publicado na release (arquivo corrompido ou adulterado).
  esperado: $ESPERADO
  obtido:   $OBTIDO
  O arquivo baixado foi descartado."
  fi
  if [ -n "$SHA_FIXADO" ] && [ "$OBTIDO" != "$SHA_FIXADO" ]; then
    falhar "$S_INTEGRIDADE" "o executavel baixado NAO confere com o SHA-256 informado em --sha256.
  informado: $SHA_FIXADO
  obtido:    $OBTIDO
  O arquivo baixado foi descartado."
  fi
  diz "  integridade ............. SHA-256 confere (${OBTIDO:0:16}...)"
  if [ "$EXIGIR_ATESTADO" = 1 ]; then
    tem gh || falhar "$S_INTEGRIDADE" "--exigir-atestado precisa do GitHub CLI (gh) instalado e autenticado."
    gh attestation verify "$TMP/$ARQUIVO" --repo "$REPO" </dev/null >"$TMP/atestado.txt" 2>&1 \
      || falhar "$S_INTEGRIDADE" "o atestado de procedencia do GitHub nao confirmou este executavel: $(tail -2 "$TMP/atestado.txt" | tr '\n' ' ')"
    diz "  procedencia ............. atestado do GitHub confere (compilado pelo fluxo de $REPO)"
  fi

  # A credencial de download serve so a este instalador: daqui em diante o `braia` (e, por ele, o
  # motor) nao a recebe pelo ambiente. Vale so para este processo; o terminal de quem colou nao muda.
  # A excecao e a etapa `braia concluir`, que baixa o aplicativo de mesa da mesma origem: ela recebe a
  # credencial numa variavel propria, tira-a do ambiente ao iniciar e nao a repassa a nenhum programa.
  TOKEN_DL="$TOKEN"
  unset BRAIA_GITHUB_TOKEN GH_TOKEN GITHUB_TOKEN TOKEN

  # Prova de que o artefato serve para ESTA maquina, antes de tocar na instalacao.
  chmod 755 "$TMP/$ARQUIVO"
  INFO="$("$TMP/$ARQUIVO" versao --json 2>"$TMP/exec.err" </dev/null)" || INFO=""
  serve=1
  case "$INFO" in *"\"versao\": \"$VERSAO\""*) ;; *) serve=0 ;; esac
  case "$INFO" in *"\"sistema\": \"$SIS\""*) ;; *) serve=0 ;; esac
  case "$INFO" in *"\"arquitetura\": \"$ARQ\""*) ;; *) serve=0 ;; esac
  if [ "$serve" = 0 ]; then
    glibc=""; [ "$SIS" = linux ] && glibc=" | glibc desta maquina: $(getconf GNU_LIBC_VERSION 2>/dev/null || echo desconhecida)"
    falhar "$S_INCOMPATIVEL" "o executavel baixado nao roda nesta maquina ou nao e o esperado ($SIS-$ARQ, versao $VERSAO)$glibc.
  resposta: ${INFO:-nenhuma} $(tr -d '\r' < "$TMP/exec.err" 2>/dev/null | tail -2 | tr '\n' ' ')"
  fi
  diz "  executavel .............. roda nesta maquina e se identifica como $VERSAO ($SIS-$ARQ)"

  # A Braia local em execucao continua com o executavel antigo ate ser encerrada; nao abrimos uma segunda.
  JA_RODANDO=0
  if [ "$MODO" != servidor ] && [ "$TINHA_ANTERIOR" = 1 ]; then
    ESTADO_ATUAL="$("$BIN" estado --json 2>/dev/null </dev/null || true)"
    case "$ESTADO_ATUAL" in
      *'"motorLocalEmExecucao": true'*) JA_RODANDO=1 ;;
      *'"motorLocalEmExecucao": false'*) ;;
      *'"emExecucao": true'*) JA_RODANDO=1 ;;      # executavel de versao anterior a 0.4.0
    esac
  fi

  # Troca atomica; a versao anterior fica guardada ao lado ate a nova provar que inicia.
  if [ "$TINHA_ANTERIOR" = 1 ]; then
    if cmp -s "$BIN" "$TMP/$ARQUIVO"; then
      diz "  instalado ............... $BIN (ja era este mesmo executavel)"
    else
      cp -p "$BIN" "$BIN.anterior" || falhar "$S_REQUISITO" "nao foi possivel guardar a versao anterior em $BIN.anterior"
      mv -f "$TMP/$ARQUIVO" "$BIN" || falhar "$S_REQUISITO" "nao foi possivel gravar $BIN"
      ETAPA="trocada"
      diz "  instalado ............... $BIN (versao anterior guardada em $BIN.anterior)"
    fi
  else
    mv -f "$TMP/$ARQUIVO" "$BIN" || falhar "$S_REQUISITO" "nao foi possivel gravar $BIN"
    ETAPA="trocada"
    diz "  instalado ............... $BIN"
  fi
  publicar_comandos
  if [ "$CMD" = "$BRAIA_COMANDO" ]; then diz "  comando ................. $BRAIA_COMANDO   (tambem: $BRAIA_MARCA)"; else diz "  comando ................. $BRAIA_MARCA"; fi
  if [ "$NO_PATH" = 0 ]; then
    if [ -n "$RC_ALTERADO" ]; then diz "  PATH .................... $ATALHOS acrescentado em $RC_ALTERADO (vale a partir do proximo terminal)"
    else diz "  PATH .................... $ATALHOS nao esta no PATH deste terminal; use o caminho completo: $CMD_ABS"; fi
  fi
  chamar="$CMD"; { [ "$NO_PATH" = 1 ] && [ "$(command -v "$CMD" 2>/dev/null || true)" = "$CMD_ABS" ]; } || chamar="$CMD_ABS"
  limpar; trap - EXIT

  restaurar_anterior() {
    if [ -f "$BIN.anterior" ] && [ "$ETAPA" = trocada ]; then mv -f "$BIN.anterior" "$BIN" && ETAPA="restaurada"; fi
  }

  if [ "$MODO" = servidor ]; then
    if [ "$NAO_INICIAR" = 1 ]; then
      diz ""; diz "Braia $VERSAO instalada | modo servidor | servico NAO registrado (pedido: --nao-iniciar)"
      diz "Para registrar e iniciar o servico:  sudo $chamar servico instalar"
      exit 0
    fi
    set -- servico instalar
    [ -n "$PORTA" ] && set -- "$@" --porta "$PORTA"
    [ "$ENXUTO" = 1 ] && set -- "$@" --enxuto
    [ -n "$USUARIO_SERVICO" ] && [ "$SIS" = macos ] && set -- "$@" --usuario "$USUARIO_SERVICO"
    for u in $PERMITIDOS; do set -- "$@" --permitir-usuario "$u"; done
    diz ""
    "$CMD_ABS" "$@" </dev/null
    rc=$?
    if [ "$rc" != 0 ]; then
      if [ "$TINHA_ANTERIOR" = 1 ] && [ -f "$BIN.anterior" ] && [ "$ETAPA" = trocada ]; then
        restaurar_anterior
        "$BIN" servico iniciar </dev/null >/dev/null 2>&1 || aviso "a versao anterior foi restaurada, mas o servico nao voltou a iniciar; veja: sudo $chamar servico registros"
      fi
      falhar "$rc" "Braia $VERSAO | modo servidor | iniciou com sucesso: NAO (codigo $rc; detalhes acima)."
    fi
    rm -f "$BIN.anterior"
    exit 0
  fi

  # ---- modos local e vps (computador do cliente): interface, atalho, partida e abertura
  concluir() {  # concluir [opcoes extras...] ; devolve o codigo do `braia concluir`
    set -- concluir --modo "$MODO" "$@"
    [ -n "$VPS_DESTINO" ] && set -- "$@" --vps "$VPS_DESTINO"
    [ -n "$PORTA" ] && [ "$MODO" = local ] && set -- "$@" --porta "$PORTA"
    [ -n "$PORTA_REMOTA" ] && set -- "$@" --porta-remota "$PORTA_REMOTA"
    [ "$ENXUTO" = 1 ] && set -- "$@" --enxuto
    [ "$SIM" = 1 ] && set -- "$@" --sim
    [ "$SEM_APP" = 1 ] && set -- "$@" --sem-app
    [ "$SEM_ATALHO" = 1 ] && set -- "$@" --sem-atalho
    BRAIA_DOWNLOAD_TOKEN="$TOKEN_DL" "$CMD_ABS" "$@" </dev/null
  }
  if [ "$PRIMEIRO_PLANO" = 0 ]; then
    if [ "$NAO_INICIAR" = 1 ]; then concluir --nao-iniciar; else concluir; fi
    rc=$?; TOKEN_DL=""
    case "$rc" in
      0) rm -f "$BIN.anterior"
         if [ "$JA_RODANDO" = 1 ]; then
           diz "O motor que JA ESTAVA em execucao neste computador nao foi reiniciado (nada foi interrompido): ele segue com o executavel que ja estava carregado."
           diz "Para passar a usar a versao instalada agora:  $chamar parar   e depois   $chamar abrir"
         fi
         exit 0 ;;
      2|10|11|22|23|30|31|32) ETAPA="pronta"
         falhar "$rc" "Braia $VERSAO instalada | modo $MODO | a configuracao do modo NAO terminou (codigo $rc; detalhes acima).
  O executavel esta instalado em $BIN. Depois de corrigir a causa, repita o comando de instalacao." ;;
    esac
    if [ "$TINHA_ANTERIOR" = 1 ] && [ "$ETAPA" = trocada ]; then
      restaurar_anterior
      falhar "$rc" "Braia $VERSAO | modo $MODO | iniciou com sucesso: NAO (codigo $rc; detalhes acima)."
    fi
    [ "$ETAPA" = trocada ] && ETAPA="pronta"
    falhar "$rc" "Braia $VERSAO | modo $MODO | iniciou com sucesso: NAO (codigo $rc; detalhes acima).
  O executavel esta instalado em $BIN; depois de corrigir a causa, abra com:  $chamar abrir"
  fi

  # ---- modo local em primeiro plano (pedido: --primeiro-plano)
  TOKEN_DL=""
  if [ "$NAO_INICIAR" = 1 ] || [ "$JA_RODANDO" = 1 ]; then
    diz ""
    if [ "$JA_RODANDO" = 1 ]; then
      diz "Braia $VERSAO instalada | modo local | a Braia JA ESTA em execucao nesta maquina (nao foi aberta outra)."
      diz "Para passar a usar a versao instalada agora:  $chamar parar   e depois   $chamar"
    else
      diz "Braia $VERSAO instalada | modo local | NAO iniciada (pedido: --nao-iniciar)"
      diz "Para iniciar (tambem depois de religar a maquina):  $chamar"
    fi
    exit 0
  fi
  ESTADO_DIR="$PROG/estado"
  rm -f "$ESTADO_DIR/ultima-partida.json" 2>/dev/null
  set -- iniciar
  [ -n "$PORTA" ] && set -- "$@" --porta "$PORTA"
  [ "$ENXUTO" = 1 ] && set -- "$@" --enxuto
  diz ""
  diz "Iniciando a Braia em primeiro plano (modo local). Para encerrar: Ctrl+C ou feche este terminal."
  trap ':' INT        # o Ctrl+C e da Braia; depois que ela encerra, este instalador mostra o resumo
  "$CMD_ABS" "$@" </dev/null
  rc=$?
  trap - INT
  diz ""
  if [ -f "$ESTADO_DIR/ultima-partida.json" ]; then
    rm -f "$BIN.anterior"
    diz "Braia $VERSAO | modo local | iniciou com sucesso: SIM | sessao encerrada (codigo $rc)."
    diz "Inicio automatico desativado. Para iniciar de novo (tambem depois de religar a maquina):  $chamar"
    case "$rc" in 0|130) exit 0 ;; *) exit "$rc" ;; esac
  fi
  case "$rc" in
    0|129|130|143) ETAPA="pronta"
       diz "Braia $VERSAO instalada | modo local | iniciou com sucesso: NAO (interrompida antes de iniciar)."
       diz "Para iniciar:  $chamar"; exit 0 ;;
    22|23) ETAPA="pronta"
       falhar "$rc" "Braia $VERSAO instalada | modo local | iniciou com sucesso: NAO (codigo $rc: porta ocupada ou Braia ja em execucao; detalhes acima). A instalacao esta pronta; para iniciar:  $chamar" ;;
  esac
  if [ "$TINHA_ANTERIOR" = 1 ] && [ "$ETAPA" = trocada ]; then
    restaurar_anterior
    falhar "$rc" "Braia $VERSAO | modo local | iniciou com sucesso: NAO (codigo $rc; detalhes acima)."
  fi
  [ "$ETAPA" = trocada ] && ETAPA="pronta"
  falhar "$rc" "Braia $VERSAO | modo local | iniciou com sucesso: NAO (codigo $rc; detalhes acima).
  O executavel esta instalado em $BIN; depois de corrigir a causa, inicie com:  $chamar"
}

main "$@"
