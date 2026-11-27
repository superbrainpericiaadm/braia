#!/usr/bin/env bash
# Prova do comando de uma linha em Linux e macOS com o MOTOR DE VERDADE e o aplicativo de mesa de
# verdade, a partir da release (publicada ou em rascunho). E para uma maquina LIMPA e descartavel (um
# executor do GitHub Actions): instala de verdade na pasta do usuario e, com --vps, tambem um servico
# do sistema NESTA maquina (ela faz os dois papeis: computador do cliente e servidor, pelo SSH local).
#
#   bash testes/provar-release.sh [--repositorio org/repo] [--ramo main] [--pasta DIR] [--privado] [--sem-app] [--vps]
#
#   1. modo LOCAL pelo comando documentado: instala, inicia em segundo plano, atalho, interface;
#   2. tarefa de verdade no agendador do motor (sem IA), queda forcada, reabertura pelo atalho, parada;
#   3. reinstalacao sem informar o modo;
#   4. (--vps, so Linux com systemd) troca para o modo VPS: instala o servico pelo SSH, tunel, tarefa
#      que continua com o cliente desconectado, recuperacao do servico apos queda, remocao do servidor;
#   5. desinstalacao e varredura de credenciais nas telas e nos registros.
# --privado le o instalador e a release com o GitHub CLI (GH_TOKEN no ambiente; nunca na linha de comando).
# Saida: 0 se tudo passou | 1 se algo falhou | 2 se nao pode comecar.
set -u

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
REPO="superbrainpericiaadm/braia-testes"; RAMO="main"; T=""; PRIVADO=0; COM_APP=1; COM_VPS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repositorio) REPO="$2"; shift 2 ;; --ramo) RAMO="$2"; shift 2 ;; --pasta) T="$2"; shift 2 ;;
    --privado) PRIVADO=1; shift ;; --sem-app) COM_APP=0; shift ;; --vps) COM_VPS=1; shift ;;
    *) echo "opcao desconhecida: $1"; exit 2 ;;
  esac
done
printf '%s' "$REPO" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' || { echo "repositorio invalido"; exit 2; }
printf '%s' "$RAMO" | grep -Eq '^[A-Za-z0-9_./-]+$' || { echo "ramo invalido"; exit 2; }
[ -n "$T" ] || T="$(mktemp -d)"; mkdir -p "$T/telas"; T="$(cd "$T" && pwd)"; TELAS="$T/telas"
SIS="$(uname -s)"
if [ "$SIS" = Darwin ]; then BASE="$HOME/Library/Application Support/braia-testes"; CONF="$BASE/config"; DADOS_APP="$HOME/Library/Application Support/BraiaTestes-braia-testes"
else BASE="$HOME/.local/share/braia-testes"; CONF="$HOME/.config/braia-testes"; DADOS_APP="${XDG_CONFIG_HOME:-$HOME/.config}/BraiaTestes-braia-testes"; fi
BIN="$BASE/bin/braia"; PORTA=59240; PORTA_SRV=59262
[ ! -e "$BASE" ] || { echo "esta maquina ja tem a Braia de testes em $BASE; esta prova e so para maquina limpa"; exit 2; }
[ "$COM_VPS" = 0 ] || [ ! -e /opt/braia-testes ] || { echo "ja existe /opt/braia-testes; esta prova e so para maquina limpa"; exit 2; }
[ "$COM_APP" = 1 ] || export BRAIA_SEM_APP=1
export BRAIA_NAO_INTERATIVO=1

PASSOU=0; FALHOU=0; FALHAS=""; SAIDA=""; RC=0; INICIO=$(date +%s)
ok()  { PASSOU=$((PASSOU + 1)); echo "PASSOU  $1"; }
nok() { FALHOU=$((FALHOU + 1)); FALHAS="$FALHAS
   falhou: $1"; echo "FALHOU  $1"; [ -z "${2:-}" ] || echo "        $2"; }
confere() { d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else nok "$d" "comando: $*"; fi; }
nega()    { d="$1"; shift; if "$@" >/dev/null 2>&1; then nok "$d" "nao deveria: $*"; else ok "$d"; fi; }
codigo()  { if [ "$RC" = "$2" ]; then ok "$1 (codigo $RC)"; else nok "$1" "codigo $RC, esperado $2; veja $SAIDA"; fi; }
tem_texto() { if grep -qF -- "$2" "$SAIDA"; then ok "$1"; else nok "$1" "nao achei '$2' em $SAIDA"; fi; }
sem_texto() { if grep -qF -- "$2" "$SAIDA"; then nok "$1" "achei '$2' em $SAIDA"; else ok "$1"; fi; }
esperar() { n="$1"; shift; i=0; while [ "$i" -lt "$n" ]; do "$@" >/dev/null 2>&1 && return 0; sleep 1; i=$((i + 1)); done; return 1; }
obter() {   # o texto do instalador, do ramo pedido
  if [ "$PRIVADO" = 1 ]; then gh api -H "Accept: application/vnd.github.raw" "repos/$REPO/contents/install.sh?ref=$RAMO"
  else curl -fsSL "https://raw.githubusercontent.com/$REPO/$RAMO/install.sh"; fi
}
instalar() {  # instalar <nome da tela> [opcoes...]: o comando de uma linha, sem terminal (automacao)
  SAIDA="$TELAS/$1.txt"; shift
  obter | bash -s -- "$@" > "$SAIDA" 2>&1; RC=$?
}
no_terminal() {  # no_terminal <nome da tela> "<opcoes do instalador>" [--resposta "pergunta=resposta"]...
  # O comando colado num terminal de verdade: o roteiro entra pela entrada padrao do bash, como em
  # `curl ... | bash`, e as respostas sao digitadas no terminal (pseudoterminal: testes/com_terminal.py).
  # Quando o comando termina, o terminal fecha: o que ficou em segundo plano tem de continuar.
  SAIDA="$TELAS/$1.txt"; _opcoes="$2"; shift 2
  ( unset BRAIA_NAO_INTERATIVO
    python3 "$RAIZ/testes/com_terminal.py" "$SAIDA" 1800 "$@" -- bash -c "cat '$T/install.sh' | bash -s -- $_opcoes" ); RC=$?
}
braia() { "$BIN" "$@"; }
estado_tem() { braia estado --json 2>/dev/null | grep -q "$1"; }
responde() { estado_tem '"http": 200'; }
porta_fechada() { ! (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
# Processos desta instalacao: os da pasta dela e, no Linux, os do aplicativo de mesa (o AppImage roda
# de uma montagem em /tmp/.mount_Braia*).
processos_da_braia() { { pgrep -u "$(id -u)" -f "$BASE/"; pgrep -u "$(id -u)" -f '^/tmp/\.mount_Braia'; } 2>/dev/null | sort -u | grep -v "^$$\$" || true; }
sem_processos() { [ -z "$(processos_da_braia)" ]; }
app_vivo() { braia app estado 2>/dev/null | grep -q "em execucao ............. sim"; }
fechar_app() {
  if [ -x "$BIN" ] && braia app fechar >/dev/null 2>&1; then return 0; fi
  # ja desinstalada (ou executavel anterior ao comando "app fechar"): encerra pelo caminho do aplicativo
  for sinal in TERM KILL; do
    pkill "-$sinal" -u "$(id -u)" -f "$BASE/app/" 2>/dev/null; pkill "-$sinal" -u "$(id -u)" -f '^/tmp/\.mount_Braia' 2>/dev/null; sleep 2
  done
  true
}
motor() { braia motor -- "$@"; }

# Tarefa de verdade no agendador do motor, sem IA: um roteiro que acrescenta uma linha com a hora a um arquivo.
# criar_tarefa <prefixo de comando para falar com o motor> <pasta HERMES_HOME> <arquivo de marcas> <dono, ou vazio>
criar_tarefa() {
  _motor="$1"; _hh="$2"; _marcas="$3"; _dono="$4"
  _rot="$_hh/scripts/prova-braia.py"
  _sudo=""; [ -z "$_dono" ] || _sudo="sudo"
  $_sudo mkdir -p "$_hh/scripts"
  $_sudo tee "$_rot" >/dev/null <<ROTEIRO
import time

with open("$_marcas", "a") as f:
    f.write(time.strftime("%Y-%m-%dT%H:%M:%S") + chr(10))
print("marca gravada")
ROTEIRO
  [ -z "$_dono" ] || sudo chown "$_dono" "$_hh/scripts" "$_rot"
  $_motor cron create "every 1m" --no-agent --script prova-braia.py --name prova-braia --deliver local
}
marcas() { if [ -r "$1" ]; then wc -l < "$1" | tr -d ' '; else sudo cat "$1" 2>/dev/null | wc -l | tr -d ' '; fi; }

encerrar_tudo() {
  [ -x "$BIN" ] && braia parar >/dev/null 2>&1
  fechar_app
  for p in $(processos_da_braia); do kill -KILL "$p" 2>/dev/null; done
  [ -d "$BASE/registros" ] && [ ! -d "$TELAS/registros" ] && cp -R "$BASE/registros" "$TELAS/registros" 2>/dev/null
  if [ "$COM_VPS" = 1 ] && [ -x /opt/braia-testes/bin/braia ]; then
    sudo journalctl -u braia-testes --no-pager -n 300 > "$TELAS/servidor-journal.txt" 2>/dev/null
    sudo /opt/braia-testes/bin/braia servico desinstalar --confirmo --apagar-dados >/dev/null 2>&1
  fi
  true
}
trap encerrar_tudo EXIT

obter > "$T/install.sh" 2> "$TELAS/00-obter.txt" || true
head -1 "$T/install.sh" 2>/dev/null | grep -q '^#!' || { echo "nao consegui ler o install.sh de $REPO ($RAMO); veja $TELAS/00-obter.txt"; exit 2; }

echo "== prova com o motor real | $REPO ($RAMO) | $SIS $(uname -m) | $([ "$PRIVADO" = 1 ] && echo 'acesso pelo GitHub CLI' || echo 'endereco publico') | pasta $T"

echo "-- 1. modo LOCAL: o comando principal, sem parametros, colado num terminal: pergunta, instala, inicia em segundo plano e termina sozinho"
no_terminal 01-local "" --resposta "Escolha [1/2/3]=1" --resposta "Conectar o provedor de IA agora?=n"
codigo "o instalador terminou sozinho" 0
tem_texto "a pergunta LOCAL ou VPS apareceu no terminal e a resposta foi lida dele (o roteiro veio pela entrada padrao)" "onde a Braia vai rodar?"
# O texto conferido e o da pergunta inteira, como o programa a escreve: o aviso que o terminal de prova
# acrescenta quando uma pergunta NAO aparece repete so o comeco dela, e nao pode passar por pergunta feita.
tem_texto "com o motor no ar, a conexao do provedor de IA foi oferecida no terminal como etapa a parte (recusada nesta prova)" "Conectar o provedor de IA agora? (fluxo do proprio motor) [S/n]"
sem_texto "nenhuma pergunta esperada ficou sem aparecer" "pergunta que NAO apareceu"
tem_texto "o instalador conferiu o SHA-256 do executavel" "SHA-256 confere"
tem_texto "o resumo informa o modo LOCAL e que iniciou com sucesso" "modo LOCAL | iniciou com sucesso: SIM"
tem_texto "a tela diz o que acontece com o computador desligado" "com ele desligado ou suspenso, nada roda"
tem_texto "a tela separa a instalacao do motor da conexao do provedor de IA" "provedor de IA: PENDENTE"
confere "a Braia continua em execucao depois de o instalador terminar e o terminal fechar, e responde" responde
confere "estado: modo local, motor instalado, sem inicio automatico" sh -c "'$BIN' estado --json | grep -q '\"modo\": \"local\"' && '$BIN' estado --json | grep -q '\"motorInstalado\": true' && '$BIN' estado --json | grep -q '\"inicioAutomatico\": false'"
confere "o modo gravado e LOCAL" sh -c "[ \"\$('$BIN' modo)\" = local ]"
confere "o motor instalado e o Hermes Agent 0.21.7" sh -c "'$BIN' motor -- --version 2>&1 | grep -q '0\\.21\\.7'"
if [ "$SIS" = Darwin ]; then
  confere "atalho: Braia.app em ~/Applications e alias na Mesa" sh -c "test -x '$HOME/Applications/Braia.app/Contents/MacOS/abrir' && test -L '$HOME/Desktop/Braia'"
  abrir_pelo_atalho() { "$HOME/Applications/Braia.app/Contents/MacOS/abrir"; }
else
  ATALHO="$HOME/.local/share/applications/braia-testes.desktop"
  confere "atalho: .desktop no menu de aplicativos, com o icone da Braia" sh -c "test -s '$ATALHO' && test -s \"\$(sed -n 's/^Icon=//p' '$ATALHO' | head -1)\""
  if command -v desktop-file-validate >/dev/null 2>&1; then confere "atalho: valido pelo desktop-file-validate" desktop-file-validate "$ATALHO"; fi
  abrir_pelo_atalho() { sh -c "$(sed -n 's/^Exec=//p' "$ATALHO" | head -1)"; }
fi
if [ "$COM_APP" = 1 ]; then
  tem_texto "a interface com a identidade Braia abriu e carregou a conexao desta instalacao" "interface: ABERTA"
  confere "o aplicativo de mesa esta em execucao" app_vivo
  confere "o registro do aplicativo aponta para esta instalacao" grep -q "127.0.0.1:$PORTA" "$DADOS_APP/connections.json"
  if command -v import >/dev/null 2>&1 && [ -n "${DISPLAY:-}" ]; then import -window root "$TELAS/01-tela-local.png" 2>/dev/null || true; fi
  if [ "$SIS" = Darwin ]; then screencapture -x "$TELAS/01-tela-local.png" 2>/dev/null || true; fi
fi

echo "-- 2. tarefa de verdade no agendador do motor (sem IA), queda forcada, atalho e parada"
MARCAS="$T/marcas-local.txt"
criar_tarefa motor "$BASE/hermes" "$MARCAS" "" > "$TELAS/02-tarefa-criar.txt" 2>&1; RC=$?; SAIDA="$TELAS/02-tarefa-criar.txt"
codigo "tarefa agendada criada no motor (a cada 1 minuto, sem IA)" 0
motor cron list > "$TELAS/02-tarefa-lista.txt" 2>&1
confere "a tarefa aparece na lista do agendador" grep -q "prova-braia" "$TELAS/02-tarefa-lista.txt"
if esperar 330 sh -c "[ \"\$(wc -l < '$MARCAS' 2>/dev/null || echo 0)\" -ge 1 ]"; then ok "o agendador do motor executou a tarefa neste computador ($(marcas "$MARCAS") execucao)"; else nok "o agendador do motor executou a tarefa neste computador" "sem marcas em $MARCAS"; fi
PID="$(braia estado --json 2>/dev/null | sed -n 's/.*"pid": \([0-9][0-9]*\).*/\1/p' | head -1)"
confere "achei o processo da Braia" kill -0 "$PID"
kill -KILL "$PID" 2>/dev/null
if esperar 60 porta_fechada "$PORTA"; then ok "a porta fechou depois da queda forcada"; else nok "a porta fechou depois da queda forcada"; fi
fechar_app
if esperar 60 sem_processos; then ok "nao ficou processo da Braia nem do motor"; else nok "nao ficou processo da Braia nem do motor" "$(processos_da_braia | tr '\n' ' ')"; fi
ANTES="$(marcas "$MARCAS")"; sleep 100
confere "com a Braia parada neste computador, a tarefa NAO roda em outro lugar (nenhuma execucao nova em 100 s)" sh -c "[ \"\$(wc -l < '$MARCAS' | tr -d ' ')\" = '$ANTES' ]"
SAIDA="$TELAS/02-atalho.txt"; abrir_pelo_atalho > "$SAIDA" 2>&1; RC=$?
if [ "$COM_APP" = 1 ]; then codigo "o atalho abre a Braia de novo (motor e interface)" 0; tem_texto "o atalho confirma a interface aberta" "interface ............... ABERTA"
else confere "o comando do atalho terminou (sem aplicativo: codigo 0 ou 11)" sh -c "[ $RC = 0 ] || [ $RC = 11 ]"; fi
confere "o motor voltou a responder pelo atalho" responde
confere "a queda anterior ficou anotada no estado" estado_tem '"ultimaQueda": {'
braia recuperacao > "$TELAS/02-recuperacao.txt" 2>&1
confere "'braia recuperacao' explica a politica de retomada" grep -q "NAO e repetida sozinha" "$TELAS/02-recuperacao.txt"
if esperar 330 sh -c "[ \"\$(wc -l < '$MARCAS' | tr -d ' ')\" -gt '$ANTES' ]"; then ok "depois de reabrir, a tarefa agendada persistiu e voltou a rodar ($(marcas "$MARCAS") execucoes)"; else nok "depois de reabrir, a tarefa agendada persistiu e voltou a rodar"; fi
motor cron list > "$TELAS/02-tarefa-lista-depois.txt" 2>&1
SAIDA="$TELAS/02-parar.txt"; braia parar > "$SAIDA" 2>&1; RC=$?
codigo "'braia parar' encerra o motor" 0
if [ "$COM_APP" = 1 ]; then
  confere "parar o motor nao fecha a interface sozinho (a janela fica, sem conexao)" app_vivo
  SAIDA="$TELAS/02-app-fechar.txt"; braia app fechar > "$SAIDA" 2>&1; RC=$?
  codigo "'braia app fechar' fecha a interface desta instalacao" 0
  if esperar 20 sh -c "! '$BIN' app estado | grep -q 'em execucao ............. sim'"; then ok "a interface saiu do ar"; else nok "a interface saiu do ar"; fi
fi
fechar_app
if esperar 60 sem_processos; then ok "nao ficou processo depois do braia parar"; else nok "nao ficou processo depois do braia parar" "$(processos_da_braia | tr '\n' ' ')"; fi

echo "-- 3. reinstalar sem iniciar e sem informar o modo"
H_ENV="$(shasum -a 256 "$CONF/servidor.env" 2>/dev/null || sha256sum "$CONF/servidor.env")"
instalar 03-reinstalar --nao-iniciar
codigo "a reinstalacao terminou" 0
tem_texto "manteve o modo LOCAL sem perguntar" "modo LOCAL | NAO iniciada"
confere "a credencial de acesso nao mudou" sh -c "[ \"\$(shasum -a 256 '$CONF/servidor.env' 2>/dev/null || sha256sum '$CONF/servidor.env')\" = '$H_ENV' ]"
nega "a Braia nao foi iniciada pela reinstalacao" responde
TOKEN_LOCAL="$(sed -n 's/^HERMES_DASHBOARD_SESSION_TOKEN=//p' "$CONF/servidor.env" | tr -d '"' | head -1)"
TOKEN_SRV=""

if [ "$COM_VPS" = 1 ]; then
  echo "-- 4. modo VPS: esta maquina como computador do cliente E como servidor, pelo SSH local"
  [ -f "$HOME/.ssh/id_ed25519" ] || { mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"; ssh-keygen -q -t ed25519 -N '' -f "$HOME/.ssh/id_ed25519"; }
  cat "$HOME/.ssh/id_ed25519.pub" >> "$HOME/.ssh/authorized_keys"; chmod 600 "$HOME/.ssh/authorized_keys"
  command -v sshd >/dev/null 2>&1 || [ -x /usr/sbin/sshd ] || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq openssh-server >/dev/null 2>&1
  sudo systemctl start ssh 2>/dev/null || sudo systemctl start sshd 2>/dev/null
  esperar 20 sh -c "ssh-keyscan -T 3 127.0.0.1 2>/dev/null | grep -q ." && ssh-keyscan -T 5 127.0.0.1 >> "$HOME/.ssh/known_hosts" 2>/dev/null
  DESTINO="$(id -un)@127.0.0.1"
  confere "o SSH local entra sem perguntar (preparo da prova)" ssh -o BatchMode=yes "$DESTINO" true
  # Num terminal, sem --vps e sem --sim: o endereco do servidor e a confirmacao sao pedidos ali.
  no_terminal 04-vps "--modo vps --porta-remota $PORTA_SRV" --resposta "Endereco SSH da sua VPS=$DESTINO" \
    --resposta "Instalar a Braia em=s" --resposta "Conectar o provedor de IA agora?=n"
  codigo "o comando de uma linha do modo VPS terminou" 0
  tem_texto "o endereco SSH do servidor foi perguntado no terminal (so o que faltava)" "Endereco SSH da sua VPS (usuario@endereco[:porta]):"
  tem_texto "pediu confirmacao no terminal antes de alterar o servidor" "? [s/N]"
  sem_texto "nenhuma pergunta esperada ficou sem aparecer (modo VPS)" "pergunta que NAO apareceu"
  tem_texto "mostrou o servidor e o usuario antes de alterar" "servidor (VPS) .........."
  tem_texto "mostrou o que seria feito no servidor" "O QUE SERA FEITO NO SERVIDOR"
  tem_texto "conferiu o executavel no servidor" "executavel conferido la (mesmo SHA-256)"
  tem_texto "o resumo informa o modo VPS e que iniciou com sucesso" "modo VPS | iniciou com sucesso: SIM"
  [ "$COM_APP" = 0 ] || tem_texto "a interface abriu pelo tunel e carregou a conexao" "interface: ABERTA"
  confere "o servico do sistema esta ativo e habilitado no servidor" sh -c "systemctl is-active -q braia-testes && systemctl is-enabled -q braia-testes"
  confere "o servico escuta so em 127.0.0.1" sh -c "ss -ltnH | awk '{print \$4}' | grep -E ':$PORTA_SRV\$' | grep -qv '^127\\.0\\.0\\.1:' && exit 1; ss -ltnH | grep -q '127.0.0.1:$PORTA_SRV'"
  confere "o modo gravado no computador e VPS" sh -c "[ \"\$('$BIN' modo)\" = vps ]"
  braia estado > "$TELAS/04-estado.txt" 2>&1
  confere "'braia estado' mostra o modo, o destino e o tunel" sh -c "grep -q 'VPS' '$TELAS/04-estado.txt' && grep -q '127.0.0.1' '$TELAS/04-estado.txt'"
  nega "nenhum motor local em execucao no modo VPS" estado_tem '"motorLocalEmExecucao": true'
  SRV="sudo /opt/braia-testes/bin/braia servico configurar --"
  MARCAS_SRV="/var/lib/braia-testes/marcas-prova.txt"
  criar_tarefa "$SRV" /var/lib/braia-testes/hermes "$MARCAS_SRV" braia-testes > "$TELAS/04-tarefa-criar.txt" 2>&1; RC=$?; SAIDA="$TELAS/04-tarefa-criar.txt"
  codigo "tarefa agendada criada no motor do servidor" 0
  $SRV cron list > "$TELAS/04-tarefa-lista.txt" 2>&1
  braia motor -- cron list > "$TELAS/04-tarefa-lista-pelo-cliente.txt" 2>&1
  confere "do computador do cliente, 'braia motor -- cron list' mostra a tarefa do servidor" grep -q "prova-braia" "$TELAS/04-tarefa-lista-pelo-cliente.txt"
  if esperar 330 sh -c "[ \"\$(sudo cat '$MARCAS_SRV' 2>/dev/null | wc -l)\" -ge 1 ]"; then ok "o agendador do servidor executou a tarefa"; else nok "o agendador do servidor executou a tarefa"; fi
  SAIDA="$TELAS/04-parar.txt"; braia parar > "$SAIDA" 2>&1; RC=$?
  codigo "'braia parar' no computador fecha o tunel" 0
  fechar_app
  if esperar 30 sem_processos; then ok "no computador do cliente nao ficou processo da Braia (tunel e interface fechados)"; else nok "no computador do cliente nao ficou processo da Braia" "$(processos_da_braia | tr '\n' ' ')"; fi
  ANTES="$(marcas "$MARCAS_SRV")"; PID_SRV="$(systemctl show braia-testes -p MainPID --value)"
  if esperar 330 sh -c "[ \"\$(ssh -o BatchMode=yes '$DESTINO' sudo cat '$MARCAS_SRV' | wc -l)\" -ge $((ANTES + 2)) ]"; then ok "com o cliente desconectado, a tarefa continuou no servidor (conferido por outra conexao SSH: de $ANTES para $(marcas "$MARCAS_SRV") execucoes)"; else nok "com o cliente desconectado, a tarefa continuou no servidor"; fi
  confere "o servico seguiu com o mesmo processo enquanto o cliente esteve fora" sh -c "[ \"\$(systemctl show braia-testes -p MainPID --value)\" = '$PID_SRV' ]"
  sudo kill -KILL "$PID_SRV"
  if esperar 120 sh -c "systemctl is-active -q braia-testes && [ \"\$(systemctl show braia-testes -p MainPID --value)\" != '$PID_SRV' ] && sudo /opt/braia-testes/bin/braia servico estado --json | grep -q '\"http\": 200'"; then ok "o servico se recuperou sozinho depois de uma queda forcada (reinicios: $(systemctl show braia-testes -p NRestarts --value))"; else nok "o servico se recuperou sozinho depois de uma queda forcada"; fi
  ANTES="$(marcas "$MARCAS_SRV")"
  if esperar 330 sh -c "[ \"\$(sudo cat '$MARCAS_SRV' | wc -l)\" -gt '$ANTES' ]"; then ok "depois da recuperacao, a tarefa agendada voltou a rodar no servidor"; else nok "depois da recuperacao, a tarefa agendada voltou a rodar no servidor"; fi
  SAIDA="$TELAS/04-abrir.txt"; braia abrir > "$SAIDA" 2>&1; RC=$?
  if [ "$COM_APP" = 1 ]; then codigo "reconectar: 'braia abrir' refaz o tunel e abre a interface" 0; else confere "reconectar: 'braia abrir' refez o tunel" grep -q "servidor respondendo .... SIM" "$SAIDA"; fi
  braia vps estado > "$TELAS/04-vps-estado.txt" 2>&1
  TOKEN_SRV="$(sed -n 's/^HERMES_DASHBOARD_SESSION_TOKEN=//p' "$CONF/vps.env" 2>/dev/null | tr -d '"' | head -1)"
  SAIDA="$TELAS/04-remover-servidor.txt"; braia vps remover-servidor --confirmo --apagar-dados > "$SAIDA" 2>&1; RC=$?
  codigo "'braia vps remover-servidor' desinstala o servico pelo SSH" 0
  nega "o servico e os dados sairam do servidor" sh -c "systemctl is-active -q braia-testes || test -e /opt/braia-testes || test -e /var/lib/braia-testes"
fi

echo "-- 5. desinstalar apagando os dados, com a Braia aberta"
if [ "$COM_VPS" = 0 ]; then
  braia abrir > "$TELAS/05-abrir-antes.txt" 2>&1
  confere "preparo: a Braia esta aberta antes de desinstalar" responde
fi
[ -d "$BASE/registros" ] && cp -R "$BASE/registros" "$TELAS/registros" 2>/dev/null
instalar 05-desinstalar --desinstalar --apagar-dados
codigo "a desinstalacao terminou" 0
nega "a pasta da Braia foi removida" test -e "$BASE"
nega "os atalhos sairam" sh -c "test -e '$HOME/.local/share/applications/braia-testes.desktop' || test -e '$HOME/Desktop/braia-testes.desktop' || test -e '$HOME/Applications/Braia.app' || test -L '$HOME/Desktop/Braia'"
if esperar 20 sem_processos; then ok "nao ficou processo depois de desinstalar"; else nok "nao ficou processo depois de desinstalar" "$(processos_da_braia | tr '\n' ' ')"; fi

echo "-- 6. credenciais fora das telas e dos registros"
VAZOU=0
for seg in "$TOKEN_LOCAL" "$TOKEN_SRV" "${GH_TOKEN:-}" "${GITHUB_TOKEN:-}"; do
  [ "${#seg}" -ge 20 ] || continue
  for f in $(grep -rlF -- "$seg" "$TELAS" 2>/dev/null); do rm -f "$f"; VAZOU=$((VAZOU + 1)); done
done
if [ "${#TOKEN_LOCAL}" -lt 20 ]; then nok "havia credencial para procurar nas telas"
elif [ "$VAZOU" = 0 ]; then ok "nenhuma credencial em $(find "$TELAS" -type f | wc -l | tr -d ' ') arquivos de tela e de registro"
else nok "nenhuma credencial nas telas e nos registros" "$VAZOU arquivo(s) apagado(s) do artefato"; fi

echo
echo "== resultado: $PASSOU passaram, $FALHOU falharam ($SIS $(uname -m), motor real, $(( $(date +%s) - INICIO )) s)$FALHAS"
echo "   telas e registros: $TELAS"
[ "$FALHOU" = 0 ]
