#!/usr/bin/env bash
# Bancada do modo servidor (servico do sistema) no Linux (systemd) e no macOS (LaunchDaemon), com o motor
# simulado no lugar do motor de verdade e um servidor HTTPS local no lugar do GitHub.
#
# ATENCAO: precisa de root e MEXE NA MAQUINA de verdade (cria e remove o servico braia-testes, o
# usuario do servico, a regra de porta). Feita para maquinas descartaveis (GitHub Actions) ou de
# testes. Recusa rodar se ja houver uma Braia de testes instalada em modo servidor.
#
#   sudo bash testes/testar-servico.sh <executavel da versao atual> <executavel da versao anterior> [pasta]
#
# Variaveis: PORTA_SRV (padrao 59443), PORTA_BRAIA (59262), PORTA_OCUPADA (59266).
# Saida: uma linha por verificacao (PASSOU/FALHOU) e o total. Codigo 0 so se todas passarem.
set -u

AQUI="$(cd "$(dirname "$0")" && pwd)"; RAIZ="$(dirname "$AQUI")"
ATUAL="${1:?informe o executavel da versao atual}"; ANTERIOR="${2:?informe o executavel da versao anterior}"
T="${3:-$(mktemp -d)}"; mkdir -p "$T"; T="$(cd "$T" && pwd)"
PORTA_SRV="${PORTA_SRV:-59443}"; PORTA_BRAIA="${PORTA_BRAIA:-59262}"; PORTA_OCUPADA="${PORTA_OCUPADA:-59266}"
PASSOU=0; FALHOU=0; FALHAS=""
[ "$(id -u)" = 0 ] || { echo "esta bancada precisa de root (sudo)"; exit 2; }

campo() { sed -n "s/.*\"$1\": \"\([^\"]*\)\".*/\1/p" | sed -n 1p; }
numero() { sed -n "s/.*\"$1\": \([0-9]*\).*/\1/p" | sed -n 1p; }
V_ATUAL="$("$ATUAL" versao --json | campo versao)"; V_ANT="$("$ANTERIOR" versao --json | campo versao)"
SIS="$("$ATUAL" versao --json | campo sistema)"; ARQ="$("$ATUAL" versao --json | campo arquitetura)"
[ -n "$V_ATUAL" ] && [ -n "$V_ANT" ] && [ "$V_ATUAL" != "$V_ANT" ] || { echo "os dois executaveis precisam ter versoes diferentes"; exit 2; }
sha() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

if [ "$SIS" = macos ]; then BASE=/usr/local/var/braia-testes; CONF=/usr/local/etc/braia-testes; PROG=/usr/local/braia-testes
else BASE=/var/lib/braia-testes; CONF=/etc/braia-testes; PROG=/opt/braia-testes; fi
BIN="$PROG/bin/braia"
for existente in "$BASE" "$CONF" "$PROG"; do
  [ -e "$existente" ] && { echo "ja existe uma Braia de testes em modo servidor nesta maquina ($existente); a bancada nao roda por cima dela"; exit 2; }
done

ok()  { PASSOU=$((PASSOU + 1)); printf 'PASSOU  %s\n' "$1"; }
nok() { FALHOU=$((FALHOU + 1)); FALHAS="$FALHAS\n  - $1"; printf 'FALHOU  %s\n' "$1"; [ -z "${2:-}" ] || printf '        %s\n' "$2"; }
confere() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else nok "$d" "comando: $*"; fi; }
nega()    { local d="$1"; shift; if "$@" >/dev/null 2>&1; then nok "$d" "nao deveria: $*"; else ok "$d"; fi; }
codigo()  { if [ "$RC" = "$2" ]; then ok "$1 (codigo $RC)"; else nok "$1" "codigo esperado $2, obtido $RC; saida em $SAIDA"; fi; }
tem_texto() { if grep -F -- "$2" "$SAIDA" >/dev/null; then ok "$1"; else nok "$1" "nao achei '$2' em $SAIDA"; fi; }
esperar() { local fim=$((SECONDS + $1)); shift; while [ "$SECONDS" -lt "$fim" ]; do "$@" >/dev/null 2>&1 && return 0; sleep 1; done; return 1; }

# ------------------------------------------------------------------ releases, certificado e servidor de teste
R="$T/releases"; rm -rf "$R"; mkdir -p "$R" "$T/saidas"
publicar() { mkdir -p "$R/$1"; cp "$2" "$R/$1/$3"; (cd "$R/$1" && for f in braia-*; do printf '%s  %s\n' "$(sha "$f")" "$f"; done > SHA256SUMS.txt); }
publicar "v$V_ATUAL" "$ATUAL" "braia-$V_ATUAL-$SIS-$ARQ"
publicar "v$V_ANT" "$ANTERIOR" "braia-$V_ANT-$SIS-$ARQ"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$T/chave.pem" -out "$T/cert.pem" -days 2 -subj "/CN=127.0.0.1" \
  -addext "subjectAltName=IP:127.0.0.1" >/dev/null 2>&1 || { echo "falha ao gerar o certificado de teste (openssl)"; exit 2; }
: > "$T/pedidos.log"
python3 "$AQUI/servidor-https-local.py" --raiz "$R" --cert "$T/cert.pem" --chave "$T/chave.pem" --porta "$PORTA_SRV" \
  --registro "$T/pedidos.log" --instaladores "$RAIZ" > "$T/servidor.out" 2>&1 &
PID_SRV=$!
python3 -m http.server "$PORTA_OCUPADA" --bind 127.0.0.1 > /dev/null 2>&1 &
PID_OCUPA=$!
# O usuario do servico nao enxerga /home (nem a pasta de quem roda a bancada): o motor simulado vai para /opt.
MOTOR_DIR=/opt/braia-motor-simulado
[ "$SIS" = macos ] && MOTOR_DIR=/usr/local/braia-motor-simulado
mkdir -p "$MOTOR_DIR"; cp "$AQUI/motor-simulado.py" "$MOTOR_DIR/"; chmod 755 "$MOTOR_DIR" "$MOTOR_DIR/motor-simulado.py"
limpar_tudo() {
  kill "$PID_SRV" "$PID_OCUPA" 2>/dev/null
  # rede de seguranca: se a bancada parar no meio, a maquina nao fica com o servico de teste
  if [ -e "$PROG" ] || [ -e "$BASE" ] || [ -e "$CONF" ]; then
    bash "$RAIZ/install.sh" --modo servidor --desinstalar --apagar-dados >/dev/null 2>&1
  fi
  rm -rf "$MOTOR_DIR"
}
trap limpar_tudo EXIT
export CURL_CA_BUNDLE="$T/cert.pem" BRAIA_URL_BASE="https://127.0.0.1:$PORTA_SRV/releases/download"
export BRAIA_MOTOR_BIN="$MOTOR_DIR/motor-simulado.py" BRAIA_ESPERA_INICIO=30
unset GH_TOKEN GITHUB_TOKEN BRAIA_GITHUB_TOKEN BRAIA_MODO BRAIA_VERSAO BRAIA_PORTA BRAIA_BASE
SRV="https://127.0.0.1:$PORTA_SRV"
esperar 15 curl -fsS -o /dev/null "$SRV/install.sh" || { echo "o servidor de testes nao subiu"; cat "$T/servidor.out"; exit 2; }

uma_linha() {  # uma_linha <nome da saida> [opcoes do instalador...]: o comando de uma linha de verdade
  SAIDA="$T/saidas/$1.txt"; shift
  curl -fsSL "$SRV/install.sh" | bash -s -- "$@" > "$SAIDA" 2>&1; RC=$?
}
estado()   { "$BIN" servico estado --json 2>/dev/null; }
responde() { [ "$(estado | numero http)" = 200 ]; }
pid_do_supervisor() { sed -n 's/.*"pid": \([0-9]*\).*/\1/p' "$BASE/estado/execucao.json" 2>/dev/null; }
pid_principal() { ps -o ppid= -p "$(pid_do_supervisor)" 2>/dev/null | tr -d ' '; }
servidores() { ps -A -o args= | grep -c "[m]otor-simulado.py serve --host 127.0.0.1 --port $PORTA_BRAIA"; }
um_servidor() { [ "$(servidores)" = 1 ]; }
sem_servidor() { [ "$(servidores)" = 0 ]; }
versao_do_servico() { estado | campo versao; }
roda_a_versao() { [ "$(versao_do_servico)" = "$1" ]; }
credencial_igual() { [ "$(marca_da_credencial)" = "$H_ENV" ]; }
mesmo_pid() { [ "$(pid_principal)" = "$1" ]; }
marca_da_credencial() { sha "$CONF/servidor.env"; }
if [ "$SIS" = macos ]; then
  registrado() { [ -f /Library/LaunchDaemons/br.com.superbrain.braia-testes.plist ] && launchctl print system/br.com.superbrain.braia-testes >/dev/null 2>&1; }
  outro_usuario() { sudo -u nobody "$@"; }
else
  registrado() { [ "$(systemctl is-enabled braia-testes.service 2>/dev/null)" = enabled ]; }
  outro_usuario() { runuser -u nobody -- "$@"; }
fi

echo "== bancada do modo servidor: $SIS-$ARQ | atual $V_ATUAL | anterior $V_ANT | porta $PORTA_BRAIA | pasta $T"

echo "-- A. porta ocupada por outro programa: recusa sem alterar nada"
uma_linha A-porta-ocupada --modo servidor --porta "$PORTA_OCUPADA"
codigo "porta de outro programa e recusada" 22
tem_texto "explica e manda escolher outra porta" "ja esta em uso por outro programa nesta maquina; nada foi alterado"
nega "nenhuma pasta de dados foi criada" test -e "$BASE"
nega "nenhum servico foi registrado" registrado
confere "o outro programa continua atendendo na porta dele" curl -s -o /dev/null --max-time 5 "http://127.0.0.1:$PORTA_OCUPADA/"
uma_linha A-limpar --modo servidor --desinstalar --apagar-dados
codigo "remover o executavel deixado pela tentativa" 0
nega "nada ficou na pasta de programas" test -e "$PROG"

echo "-- B. instalacao limpa pelo comando de uma linha"
uma_linha B-instalar --modo servidor --porta "$PORTA_BRAIA"
codigo "curl ... | bash -s -- --modo servidor instala e inicia o servico" 0
tem_texto "o resumo informa versao e modo" "Braia de testes $V_ATUAL  |  modo servidor (servico do sistema)"
tem_texto "o resumo informa que iniciou com sucesso" "iniciou com sucesso ..... SIM"
tem_texto "o resumo ensina a consultar o servico" "Como consultar e operar:"
tem_texto "o resumo avisa que o motor e de teste" "motor de TESTE"
confere "o servico responde (estado --json: http 200)" responde
confere "a porta pedida ficou na configuracao" grep -q "\"porta\": $PORTA_BRAIA" "$CONF/braia.json"
confere "o servico esta registrado para iniciar com a maquina" registrado
confere "ha um unico servidor em execucao" um_servidor
H_ENV="$(marca_da_credencial)"

echo "-- C. independe de sessao de login"
P1="$(pid_principal)"
confere "o processo do servico nao tem terminal" sh -c "[ \"\$(ps -o tty= -p $P1 | tr -d ' ')\" = '?' ] || [ \"\$(ps -o tty= -p $P1 | tr -d ' ')\" = '??' ]"
confere "o pai do processo e o gerente de servicos (PID 1)" sh -c "[ \"\$(ps -o ppid= -p $P1 | tr -d ' ')\" = 1 ]"
if [ "$SIS" = linux ]; then
  confere "o servico roda numa unidade do sistema (system.slice)" sh -c "systemctl show -p ControlGroup --value braia-testes.service | grep -q '^/system.slice/'"
  confere "o usuario do servico nao tem sessao de login" sh -c "[ \"\$(loginctl list-sessions --no-legend 2>/dev/null | grep -c braia-testes)\" = 0 ]"
  confere "reinicio em falha configurado (Restart=always)" sh -c "[ \"\$(systemctl show -p Restart --value braia-testes.service)\" = always ]"
  echo "-- D. porta restrita ao servico"
  confere "root alcanca o servidor" curl -fsS -o /dev/null --max-time 8 "http://127.0.0.1:$PORTA_BRAIA/api/status"
  nega "outro usuario da maquina nao alcanca a porta" outro_usuario curl -fsS -o /dev/null --max-time 8 "http://127.0.0.1:$PORTA_BRAIA/api/status"
  confere "a regra so cita a porta da Braia" sh -c "[ \"\$(nft list table inet braia_testes | grep -c dport)\" = 1 ] && nft list table inet braia_testes | grep -q 'dport $PORTA_BRAIA '"
else
  confere "reinicio em falha configurado (KeepAlive)" grep -q KeepAlive /Library/LaunchDaemons/br.com.superbrain.braia-testes.plist
fi

echo "-- E. reinicio em falha"
kill -9 "$P1"
esperar_outro() { local p; p="$(pid_principal)"; [ -n "$p" ] && [ "$p" != "$P1" ] && responde; }
if esperar 90 esperar_outro; then ok "depois de kill -9 o servico voltou sozinho e responde (PID novo)"; else nok "depois de kill -9 o servico voltou sozinho" "PID antes $P1, agora $(pid_principal)"; fi
confere "continua havendo um unico servidor" um_servidor

echo "-- F. operar o servico"
"$BIN" servico reiniciar > "$T/saidas/F-reiniciar.txt" 2>&1; RC=$?; SAIDA="$T/saidas/F-reiniciar.txt"; codigo "servico reiniciar" 0
"$BIN" servico parar > "$T/saidas/F-parar.txt" 2>&1; RC=$?; SAIDA="$T/saidas/F-parar.txt"; codigo "servico parar" 0
if esperar 20 sem_servidor; then ok "parado: nenhum servidor em execucao"; else nok "parado: nenhum servidor em execucao"; fi
nega "parado: estado nao declara resposta" responde
"$BIN" servico iniciar > "$T/saidas/F-iniciar.txt" 2>&1; RC=$?; SAIDA="$T/saidas/F-iniciar.txt"; codigo "servico iniciar" 0
confere "responde de novo" responde
"$BIN" servico registros 20 > "$T/saidas/F-registros.txt" 2>&1; RC=$?; SAIDA="$T/saidas/F-registros.txt"; codigo "servico registros" 0

echo "-- G. reinstalar sem repetir as opcoes preserva a configuracao"
uma_linha G-reinstalar --modo servidor
codigo "reinstalar a mesma versao" 0
tem_texto "reconhece a instalacao existente" "instalacao existente .... versao $V_ATUAL"
confere "a porta escolhida antes foi preservada" grep -q "\"porta\": $PORTA_BRAIA" "$CONF/braia.json"
confere "a credencial de acesso foi preservada" credencial_igual
confere "continua havendo um unico servidor" um_servidor
confere "responde" responde

echo "-- H. versao explicita e volta"
P_H="$(pid_principal)"
uma_linha H-anterior --modo servidor --versao "$V_ANT"
codigo "instalar a versao $V_ANT por cima" 0
nega "o servico foi reiniciado para a troca de versao (PID novo)" mesmo_pid "$P_H"
confere "o servico agora roda a $V_ANT" roda_a_versao "$V_ANT"
uma_linha H-atual --modo servidor
codigo "atualizar para a $V_ATUAL" 0
confere "o servico agora roda a $V_ATUAL" roda_a_versao "$V_ATUAL"
confere "a credencial de acesso foi preservada" credencial_igual
confere "um unico servidor depois das trocas" um_servidor

echo "-- I. falhas com o servico no ar preservam a instalacao"
P2="$(pid_principal)"
uma_linha I-download --modo servidor --versao 9.9.9
codigo "versao que nao existe: falha de download" 30
tem_texto "informa que a instalacao anterior continua valendo" "nao foi alterada e continua valendo"
uma_linha I-integridade --modo servidor --sha256 0000000000000000000000000000000000000000000000000000000000000000
codigo "--sha256 divergente: falha de integridade" 31
confere "o servico nem foi reiniciado (mesmo PID)" mesmo_pid "$P2"
confere "responde" responde

echo "-- J. credenciais fora das telas e dos registros"
sed -n 's/^HERMES_DASHBOARD_SESSION_TOKEN=//p' "$CONF/servidor.env" | tr -d '"' > "$T/token-servidor.txt"; chmod 600 "$T/token-servidor.txt"
confere "achei a credencial de acesso para a varredura" test -s "$T/token-servidor.txt"
nega "credencial ausente das telas" grep -rF -f "$T/token-servidor.txt" "$T/saidas"
nega "credencial ausente dos registros do servidor" grep -rF -f "$T/token-servidor.txt" "$BASE/registros"
if [ "$SIS" = linux ]; then
  journalctl -u braia-testes --no-pager > "$T/journal.txt" 2>/dev/null
  nega "credencial ausente do journal do servico" grep -F -f "$T/token-servidor.txt" "$T/journal.txt"
  confere "arquivo da credencial: root e o usuario do servico, mais ninguem" sh -c "[ \"\$(stat -c '%a %U %G' '$CONF/servidor.env')\" = '640 root braia-testes' ]"
fi
nega "segredo impresso pelo motor nao chega ao registro" grep -rF "SEGREDO-DE-TESTE" "$BASE/registros"
rm -f "$T/token-servidor.txt"

echo "-- K. desinstalar preservando dados, reinstalar e desinstalar apagando tudo"
uma_linha K-desinstalar --modo servidor --desinstalar
codigo "desinstalar preservando os dados" 0
nega "servico removido" registrado
nega "programa removido" test -e "$PROG"
if esperar 15 sem_servidor; then ok "nenhum processo em execucao"; else nok "nenhum processo em execucao"; fi
confere "configuracao e credencial preservadas" credencial_igual
uma_linha K-reinstalar --modo servidor
codigo "reinstalar depois de desinstalar" 0
confere "a reinstalacao aproveitou a porta" grep -q "\"porta\": $PORTA_BRAIA" "$CONF/braia.json"
confere "a reinstalacao aproveitou a credencial" credencial_igual
confere "responde" responde
uma_linha K-apagar --modo servidor --desinstalar --apagar-dados
codigo "desinstalar apagando os dados" 0
nega "pasta de dados removida" test -e "$BASE"
nega "pasta de configuracao removida" test -e "$CONF"
nega "programa removido" test -e "$PROG"
nega "servico removido" registrado
if [ "$SIS" = linux ]; then
  nega "usuario do servico removido" getent passwd braia-testes
  nega "regra de porta removida" nft list table inet braia_testes
  nega "comandos removidos" sh -c "test -e /usr/local/bin/braia-testes || test -e /usr/bin/braia-testes"
fi

echo
echo "== resultado: $PASSOU passaram, $FALHOU falharam (modo servidor, $SIS-$ARQ, atual $V_ATUAL, anterior $V_ANT)"
[ "$FALHOU" = 0 ] || { printf 'falhas:%b\n' "$FALHAS"; echo "saidas guardadas em $T/saidas"; exit 1; }
exit 0
