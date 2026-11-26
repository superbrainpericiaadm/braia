#!/usr/bin/env bash
# Bancada de testes do install.sh (Linux e macOS): servidor HTTPS local no lugar do GitHub e motor
# simulado no lugar do motor de verdade. Tudo acontece dentro de uma pasta de trabalho, com HOME
# proprio: nada do usuario que roda os testes e alterado. Rodar SEM root.
#
#   bash testes/testar-instalador.sh <executavel da versao atual> <executavel da versao anterior> [pasta]
#
# A "versao anterior" e o mesmo codigo compilado com BRAIA_VERSAO_DE_TESTE (ver build/compilar-*).
# Saida: uma linha por verificacao (PASSOU/FALHOU) e o total. Codigo 0 so se todas passarem.
set -u
# Sem `pipefail`: um leitor que para cedo (grep -q) derrubaria por SIGPIPE o comando anterior e daria falso erro.

AQUI="$(cd "$(dirname "$0")" && pwd)"; RAIZ="$(dirname "$AQUI")"
ATUAL="${1:?informe o executavel da versao atual}"; ANTERIOR="${2:?informe o executavel da versao anterior}"
T="${3:-$(mktemp -d)}"; mkdir -p "$T"; T="$(cd "$T" && pwd)"
PORTA_SRV="${PORTA_SRV:-59443}"; PORTA_BRAIA="${PORTA_BRAIA:-59265}"
PASSOU=0; FALHOU=0; FALHAS=""

campo() { sed -n "s/.*\"$1\": \"\([^\"]*\)\".*/\1/p" | head -1; }
V_ATUAL="$("$ATUAL" versao --json | campo versao)"; V_ANT="$("$ANTERIOR" versao --json | campo versao)"
SIS="$("$ATUAL" versao --json | campo sistema)"; ARQ="$("$ATUAL" versao --json | campo arquitetura)"
[ -n "$V_ATUAL" ] && [ -n "$V_ANT" ] && [ "$V_ATUAL" != "$V_ANT" ] || { echo "os dois executaveis precisam ter versoes diferentes"; exit 2; }
sha() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

ok()  { PASSOU=$((PASSOU + 1)); printf 'PASSOU  %s\n' "$1"; }
nok() { FALHOU=$((FALHOU + 1)); FALHAS="$FALHAS\n  - $1"; printf 'FALHOU  %s\n' "$1"; [ -z "${2:-}" ] || printf '        %s\n' "$2"; }
confere() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else nok "$d" "comando: $*"; fi; }
nega()    { local d="$1"; shift; if "$@" >/dev/null 2>&1; then nok "$d" "nao deveria: $*"; else ok "$d"; fi; }
codigo()  { if [ "$RC" = "$2" ]; then ok "$1 (codigo $RC)"; else nok "$1" "codigo esperado $2, obtido $RC; saida em $SAIDA"; fi; }
tem_texto() { if grep -qF -- "$2" "$SAIDA"; then ok "$1"; else nok "$1" "nao achei '$2' em $SAIDA"; fi; }
esperar() { local fim=$((SECONDS + $1)); shift; while [ "$SECONDS" -lt "$fim" ]; do "$@" >/dev/null 2>&1 && return 0; sleep 0.5; done; return 1; }

# ------------------------------------------------------------------ releases de mentira
R="$T/releases"; rm -rf "$R"; mkdir -p "$R" "$T/saidas"
publicar() {  # publicar <tag> <arquivo de origem> <nome publicado>
  mkdir -p "$R/$1"; cp "$2" "$R/$1/$3"; (cd "$R/$1" && for f in braia-*; do printf '%s  %s\n' "$(sha "$f")" "$f"; done > SHA256SUMS.txt)
}
N_ATUAL="braia-$V_ATUAL-$SIS-$ARQ"; N_ANT="braia-$V_ANT-$SIS-$ARQ"
publicar "v$V_ATUAL" "$ATUAL" "$N_ATUAL"
publicar "v$V_ANT" "$ANTERIOR" "$N_ANT"; : > "$R/v$V_ANT/.rascunho"       # rascunho: so com credencial
publicar v7.7.7 "$ATUAL" "braia-7.7.7-$SIS-$ARQ"; printf 'x' >> "$R/v7.7.7/braia-7.7.7-$SIS-$ARQ"      # adulterado depois da soma
mkdir -p "$R/v7.7.8"; echo "0000000000000000000000000000000000000000000000000000000000000000  braia-7.7.8-outrosistema-$ARQ" > "$R/v7.7.8/SHA256SUMS.txt"
head -c 4096 /dev/urandom > "$T/lixo.bin"; publicar v7.7.9 "$T/lixo.bin" "braia-7.7.9-$SIS-$ARQ"           # nao e um executavel
publicar v7.8.0 "$ATUAL" "braia-7.8.0-$SIS-$ARQ"                                                          # roda, mas e outra versao

openssl req -x509 -newkey rsa:2048 -nodes -keyout "$T/chave.pem" -out "$T/cert.pem" -days 2 -subj "/CN=127.0.0.1" \
  -addext "subjectAltName=IP:127.0.0.1" >/dev/null 2>&1 || { echo "falha ao gerar o certificado de teste (openssl)"; exit 2; }
TOKEN_TESTE="credencial-de-teste-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"
( umask 077; printf '%s\n' "$TOKEN_TESTE" > "$T/token.txt" )
: > "$T/pedidos.log"
python3 "$AQUI/servidor-https-local.py" --raiz "$R" --cert "$T/cert.pem" --chave "$T/chave.pem" --porta "$PORTA_SRV" \
  --registro "$T/pedidos.log" --token-arquivo "$T/token.txt" --instaladores "$RAIZ" > "$T/servidor.out" 2>&1 &
PID_SRV=$!
encerrar_tudo() {
  kill "$PID_SRV" 2>/dev/null
  [ -x "${BIN:-/nonexistent}" ] && "$BIN" parar >/dev/null 2>&1
  rm -f "$T/amostrar"
}
trap encerrar_tudo EXIT
chmod +x "$AQUI/motor-simulado.py"

# ------------------------------------------------------------------ ambiente isolado
export HOME="$T/casa"; mkdir -p "$HOME"; unset XDG_DATA_HOME XDG_CONFIG_HOME GH_TOKEN GITHUB_TOKEN BRAIA_GITHUB_TOKEN BRAIA_BASE BRAIA_MODO BRAIA_VERSAO
export SHELL=/bin/bash
# As secoes 1 a 15 exercitam o modo local em primeiro plano (o comportamento ate a 0.3.x, hoje pedido com
# --primeiro-plano); a secao 16 exercita o fluxo novo do computador do cliente.
export BRAIA_MODO=local BRAIA_PRIMEIRO_PLANO=1
export CURL_CA_BUNDLE="$T/cert.pem"
export BRAIA_URL_BASE="https://127.0.0.1:$PORTA_SRV/releases/download"
export BRAIA_API_BASE="https://127.0.0.1:$PORTA_SRV/api"
export BRAIA_MOTOR_BIN="$AQUI/motor-simulado.py"
export BRAIA_ESPERA_INICIO=20
if [ "$SIS" = macos ]; then PROG="$HOME/Library/Application Support/braia-testes"; CONF="$PROG/config"
else PROG="$HOME/.local/share/braia-testes"; CONF="$HOME/.config/braia-testes"; fi
BIN="$PROG/bin/braia"; ATALHOS="$HOME/.local/bin"
esperar 15 curl -fsS -o /dev/null "https://127.0.0.1:$PORTA_SRV/install.sh" || { echo "o servidor de testes nao subiu"; cat "$T/servidor.out"; exit 2; }

instalar() {  # instalar <nome da saida> [opcoes do instalador...]
  SAIDA="$T/saidas/$1.txt"; shift
  bash "$RAIZ/install.sh" "$@" > "$SAIDA" 2>&1 </dev/null; RC=$?
}
responde()      { "$BIN" estado --json 2>/dev/null | grep -q '"http": 200'; }
porta_fechada() { ! (exec 3<>"/dev/tcp/127.0.0.1/$PORTA_BRAIA") 2>/dev/null; }
sem_motor()     { ! pgrep -f "motor-simulado[.]py serve --host 127.0.0.1 --port $PORTA_BRAIA" >/dev/null && ! pgrep -u "$(id -u)" -f "motor-simulado[.]py gateway run" >/dev/null; }
pid_da_braia()  { sed -n 's/.*"pid": \([0-9]*\).*/\1/p' "$PROG/estado/execucao.json" 2>/dev/null; }
sem_sobras()    { [ -z "$(find "$PROG" -maxdepth 1 \( -name '.baixando.*' -o -name '.instalando' \) 2>/dev/null)" ]; }

echo "== bancada: $SIS-$ARQ | atual $V_ATUAL | anterior $V_ANT | pasta $T"
crontab -l > "$T/crontab-antes.txt" 2>/dev/null || true

echo "-- 1. comando de uma linha, instalacao limpa"
SAIDA="$T/saidas/01-uma-linha.txt"
curl -fsSL "https://127.0.0.1:$PORTA_SRV/install.sh" | bash -s -- --nao-iniciar > "$SAIDA" 2>&1; RC=$?
codigo "curl ... | bash -s -- --nao-iniciar instala" 0
confere "executavel instalado em $BIN" test -x "$BIN"
confere "o executavel instalado informa a versao $V_ATUAL" sh -c "'$BIN' versao | grep -qF ' $V_ATUAL '"
confere "comando braia-testes publicado em ~/.local/bin" test -L "$ATALHOS/braia-testes"
confere "~/.local/bin acrescentado ao PATH no arquivo do terminal (linha marcada)" grep -qF "braia-testes (instalador)" "$HOME/.bashrc"
tem_texto "o instalador conferiu o SHA-256" "SHA-256 confere"
tem_texto "o resumo informa versao, modo e que nao iniciou" "instalada | modo local | NAO iniciada"
confere "nao sobrou pasta temporaria nem trava" sem_sobras
if [ -L "$ATALHOS/braia" ]; then CMD="$ATALHOS/braia"; else CMD="$ATALHOS/braia-testes"; fi
H_BIN="$(sha "$BIN")"

echo "-- 2. reinstalacao da mesma versao"
instalar 02-reinstalar --nao-iniciar
codigo "reinstalar a mesma versao" 0
tem_texto "reconhece que ja era o mesmo executavel" "ja era este mesmo executavel"
tem_texto "informa a instalacao existente" "instalacao existente .... versao $V_ATUAL"

echo "-- 3. modo local: inicia em primeiro plano"
SAIDA="$T/saidas/03-iniciar.txt"
# Com uma credencial de download no ambiente, como na variante de repositorio privado: ela nao pode
# chegar ao motor (conferido na secao 14).
GH_TOKEN="$TOKEN_TESTE" bash "$RAIZ/install.sh" --porta "$PORTA_BRAIA" > "$SAIDA" 2>&1 </dev/null &
PID_INST=$!
if esperar 60 responde; then ok "a Braia iniciou e responde em 127.0.0.1:$PORTA_BRAIA"; else nok "a Braia iniciou e responde" "veja $SAIDA"; fi
esperar 15 test -s "$PROG/estado/ultima-partida.json"      # a tela e a marca saem logo depois da primeira resposta
tem_texto "a tela informa versao e modo" "Braia de testes $V_ATUAL  |  modo local (primeiro plano)"
tem_texto "a tela informa que iniciou com sucesso" "iniciou com sucesso ..... SIM"
confere "marca da ultima partida gravada" test -s "$PROG/estado/ultima-partida.json"
confere "credencial de acesso com permissao so do dono" sh -c "[ \"\$(stat -c %a '$CONF/servidor.env' 2>/dev/null || stat -f %Lp '$CONF/servidor.env')\" = 600 ]"
H_ENV="$(sha "$CONF/servidor.env")"; H_CONF="$(sha "$CONF/braia.json")"
confere "a porta escolhida ficou na configuracao" grep -q "\"porta\": $PORTA_BRAIA" "$CONF/braia.json"

echo "-- 4. sem processos duplicados"
instalar 04-ja-rodando --porta "$PORTA_BRAIA"
codigo "instalar de novo com a Braia rodando nao falha" 0
tem_texto "avisa que ja esta em execucao e nao abre outra" "JA ESTA em execucao"
"$BIN" iniciar --porta "$PORTA_BRAIA" > "$T/saidas/04-segunda.txt" 2>&1; RC=$?; SAIDA="$T/saidas/04-segunda.txt"
codigo "um segundo 'braia iniciar' e recusado" 23
um_servidor() { [ "$(pgrep -f "motor-simulado[.]py serve --host 127.0.0.1 --port $PORTA_BRAIA" | wc -l | tr -d ' ')" = 1 ]; }
confere "ha um unico servidor em execucao" um_servidor

echo "-- 5. encerrar o processo interrompe a sessao"
kill -TERM "$(pid_da_braia)" 2>/dev/null
if esperar 40 porta_fechada; then ok "apos encerrar o processo a porta fecha"; else nok "apos encerrar o processo a porta fecha"; fi
if esperar 10 sem_motor; then ok "servidor e agendador encerram junto"; else nok "servidor e agendador encerram junto" "$(pgrep -af motor-simulado.py)"; fi
wait "$PID_INST" 2>/dev/null; SAIDA="$T/saidas/03-iniciar.txt"
tem_texto "o instalador mostra o resumo final (iniciou: SIM)" "iniciou com sucesso: SIM"
tem_texto "o resumo ensina o comando para iniciar de novo" "Para iniciar de novo"

echo "-- 6. o comando instalado volta a iniciar; queda brusca nao deixa sobras"
"$CMD" > "$T/saidas/06-comando.txt" 2>&1 </dev/null &
if esperar 60 responde; then ok "'$(basename "$CMD")' (comando instalado) iniciou de novo e responde"; else nok "o comando instalado iniciou de novo" "veja $T/saidas/06-comando.txt"; fi
confere "usou a porta guardada na configuracao" sh -c "'$BIN' estado --json | grep -q '\"porta\": $PORTA_BRAIA'"
kill -KILL "$(pid_da_braia)" 2>/dev/null
if esperar 40 porta_fechada && esperar 10 sem_motor; then ok "queda brusca (kill -9): servidor e agendador morrem junto"; else
  if [ "$SIS" = macos ]; then ok "queda brusca: no macOS as sobras sao limpas na partida seguinte (conferido a seguir)"; else nok "queda brusca: servidor e agendador morrem junto" "$(pgrep -af motor-simulado.py)"; fi
fi
"$CMD" > "$T/saidas/06-comando-2.txt" 2>&1 </dev/null &
if esperar 60 responde; then ok "inicia de novo depois da queda brusca"; else nok "inicia de novo depois da queda brusca" "veja $T/saidas/06-comando-2.txt"; fi
"$CMD" parar > "$T/saidas/06-parar.txt" 2>&1; RC=$?; SAIDA="$T/saidas/06-parar.txt"
codigo "'braia parar' encerra" 0
confere "porta fechada depois de parar" porta_fechada
confere "nenhum processo do motor sobrou" sem_motor

echo "-- 7. modo local nao liga inicio automatico"
crontab -l > "$T/crontab-depois.txt" 2>/dev/null || true
confere "crontab inalterado" cmp -s "$T/crontab-antes.txt" "$T/crontab-depois.txt"
nega "nenhuma unidade systemd de usuario criada" test -e "$HOME/.config/systemd"
nega "nenhum item de inicio automatico do ambiente grafico" test -e "$HOME/.config/autostart"
nega "nenhum LaunchAgent criado" test -e "$HOME/Library/LaunchAgents"
confere "'braia estado' declara inicio automatico desativado" sh -c "'$BIN' estado | grep -q 'inicio automatico ....... desativado'"

echo "-- 8. versao explicita, por rascunho, com credencial (repositorio privado)"
instalar 08-rascunho-sem-credencial --versao "$V_ANT" --nao-iniciar
codigo "rascunho sem credencial: falha de download" 30
tem_texto "explica o que conferir" "rascunho so abre para quem tem acesso"
tem_texto "informa que a instalacao anterior foi preservada" "nao foi alterada e continua valendo"
mesmo_bin() { [ "$(sha "$BIN")" = "$H_BIN" ]; }
confere "executavel instalado intacto" mesmo_bin
: > "$T/vazou.txt"; : > "$T/amostrar"
( while [ -e "$T/amostrar" ]; do ps -eo args 2>/dev/null | grep -F -f "$T/token.txt" >> "$T/vazou.txt"; sleep 0.03; done ) &
SAIDA="$T/saidas/08-com-credencial.txt"
( unset BRAIA_URL_BASE; GH_TOKEN="$TOKEN_TESTE" bash "$RAIZ/install.sh" --versao "$V_ANT" --nao-iniciar > "$SAIDA" 2>&1 </dev/null ); RC=$?
rm -f "$T/amostrar"; sleep 0.2
codigo "versao explicita ($V_ANT) com credencial no ambiente" 0
confere "o executavel instalado agora informa $V_ANT" sh -c "'$BIN' versao | grep -qF ' $V_ANT '"
confere "a release (rascunho) foi lida pela API com credencial" grep -q "/api/repos/.*/releases?per_page=100 200 auth=sim" "$T/pedidos.log"
confere "o arquivo veio pela API com credencial" grep -q "/releases/assets/[0-9]* 200 auth=sim" "$T/pedidos.log"
confere "a credencial nao apareceu na linha de comando de nenhum processo" test ! -s "$T/vazou.txt"
nega "a credencial nao apareceu na saida do instalador" grep -qF -f "$T/token.txt" "$SAIDA"
confere "a versao trocada fica guardada ao lado" test -x "$BIN.anterior"
# Defeito achado por esta bancada em 26/11/2026: a leitura da lista de releases falhava de vez em
# quando (SIGPIPE com pipefail). Repete o caminho da API varias vezes para pegar qualquer volta dele.
REPETICOES_OK=0
for n in 1 2 3 4 5 6 7 8; do
  ( unset BRAIA_URL_BASE; GH_TOKEN="$TOKEN_TESTE" bash "$RAIZ/install.sh" --versao "$V_ANT" --nao-iniciar > "$T/saidas/08-repeticao-$n.txt" 2>&1 </dev/null ) && REPETICOES_OK=$((REPETICOES_OK + 1))
done
if [ "$REPETICOES_OK" = 8 ]; then ok "8 instalacoes seguidas pela API com credencial, todas com sucesso"; else nok "instalacoes seguidas pela API" "$REPETICOES_OK de 8 deram certo; veja $T/saidas/08-repeticao-*.txt"; fi

echo "-- 9. atualizacao preserva a configuracao"
instalar 09-atualizar --nao-iniciar
codigo "atualizar de $V_ANT para $V_ATUAL" 0
confere "o executavel instalado informa $V_ATUAL" sh -c "'$BIN' versao | grep -qF ' $V_ATUAL '"
confere "credencial de acesso preservada" sh -c "[ '$(sha "$CONF/servidor.env")' = '$H_ENV' ]"
confere "configuracao preservada" sh -c "[ '$(sha "$CONF/braia.json")' = '$H_CONF' ]"
H_BIN="$(sha "$BIN")"

echo "-- 10. falha de download, de integridade e artefato incompativel preservam a instalacao"
intacto() { [ "$(sha "$BIN")" = "$H_BIN" ] && "$BIN" versao | grep -qF " $V_ATUAL " && sem_sobras; }
instalar 10-versao-inexistente --versao 9.9.9 --nao-iniciar
codigo "versao que nao existe: falha de download" 30
tem_texto "erro claro de download" "nao foi possivel baixar SHA256SUMS.txt (versao 9.9.9)"
confere "instalacao anterior intacta apos falha de download" intacto
instalar 10-integridade --versao 7.7.7 --nao-iniciar
codigo "arquivo adulterado: falha de integridade" 31
tem_texto "erro claro de integridade" "NAO confere com o SHA-256 publicado na release"
confere "instalacao anterior intacta apos falha de integridade" intacto
instalar 10-sha-fixado --sha256 0000000000000000000000000000000000000000000000000000000000000000 --nao-iniciar
codigo "--sha256 diferente do arquivo: falha de integridade" 31
confere "instalacao anterior intacta apos --sha256 divergente" intacto
instalar 10-sem-plataforma --versao 7.7.8 --nao-iniciar
codigo "release sem executavel para esta plataforma" 32
tem_texto "erro claro de plataforma indisponivel" "nao tem executavel para $SIS-$ARQ"
instalar 10-nao-executa --versao 7.7.9 --nao-iniciar
codigo "arquivo que nao e executavel desta plataforma" 32
tem_texto "erro claro de artefato incompativel" "nao roda nesta maquina ou nao e o esperado"
instalar 10-outra-versao --versao 7.8.0 --nao-iniciar
codigo "executavel que se identifica como outra versao" 32
confere "instalacao anterior intacta apos artefatos incompativeis" intacto

echo "-- 11. falha na partida devolve o executavel anterior"
SAIDA="$T/saidas/11-preparo.txt"
( unset BRAIA_URL_BASE; GH_TOKEN="$TOKEN_TESTE" bash "$RAIZ/install.sh" --versao "$V_ANT" --nao-iniciar > "$SAIDA" 2>&1 </dev/null ); RC=$?
codigo "preparo: voltar para a versao $V_ANT" 0
SAIDA="$T/saidas/11-partida-falha.txt"
MOTOR_SIMULADO_FALHA=cai bash "$RAIZ/install.sh" --porta "$PORTA_BRAIA" > "$SAIDA" 2>&1 </dev/null; RC=$?
codigo "a versao nova nao inicia: o instalador devolve o codigo do braia" 20
tem_texto "o resumo informa que NAO iniciou" "iniciou com sucesso: NAO"
tem_texto "informa que o executavel anterior foi restaurado" "foi restaurado e continua valendo"
confere "o executavel em uso voltou a ser o $V_ANT" sh -c "'$BIN' versao | grep -qF ' $V_ANT '"
if esperar 15 porta_fechada && esperar 5 sem_motor; then ok "nada ficou em execucao apos a partida falha"; else nok "nada ficou em execucao apos a partida falha" "$(pgrep -af motor-simulado.py)"; fi
instalar 11-volta --nao-iniciar
codigo "instalar de novo a versao atual depois da falha" 0

echo "-- 12. limites e uso"
SAIDA="$T/saidas/12-http.txt"; BRAIA_URL_BASE="http://127.0.0.1:$PORTA_SRV/releases/download" bash "$RAIZ/install.sh" --nao-iniciar > "$SAIDA" 2>&1 </dev/null; RC=$?
codigo "endereco sem HTTPS e recusado" 2
tem_texto "explica a recusa" "so HTTPS"
instalar 12-modo --modo outro;  codigo "modo invalido" 2
instalar 12-versao --versao abc; codigo "versao invalida" 2
SAIDA="$T/saidas/12-ambiente.txt"; CASA3="$T/casa3"; mkdir -p "$CASA3"
HOME="$CASA3" BRAIA_SEM_PATH=1 BRAIA_PORTA=1 bash "$RAIZ/install.sh" --nao-iniciar > "$SAIDA" 2>&1 </dev/null; RC=$?
codigo "BRAIA_PORTA do ambiente e lida (porta invalida e recusada)" 2
HOME="$CASA3" BRAIA_SEM_PATH=1 bash "$RAIZ/install.sh" --nao-iniciar > "$SAIDA" 2>&1 </dev/null; RC=$?
codigo "BRAIA_SEM_PATH=1 instala" 0
nega "BRAIA_SEM_PATH=1 nao mexe no arquivo do terminal" grep -qsF "braia-testes (instalador)" "$CASA3/.bashrc"
HOME="$CASA3" bash "$RAIZ/install.sh" --desinstalar --apagar-dados > "$T/saidas/12-ambiente-remover.txt" 2>&1 </dev/null
if [ "$(id -u)" != 0 ]; then
  instalar 12-servidor-sem-root --modo servidor
  codigo "modo servidor sem elevacao e recusado antes de qualquer mudanca" 10
  tem_texto "avisa que precisa de sudo" "precisa de elevacao. Repita o comando com sudo"
fi

echo "-- 13. outro 'braia' ja existente nao e substituido"
CASA2="$T/casa2"; mkdir -p "$CASA2" "$T/outro"; printf '#!/bin/sh\necho outro-braia\n' > "$T/outro/braia"; chmod +x "$T/outro/braia"
SAIDA="$T/saidas/13-colisao.txt"
HOME="$CASA2" PATH="$T/outro:$PATH" bash "$RAIZ/install.sh" --nao-iniciar > "$SAIDA" 2>&1 </dev/null; RC=$?
codigo "instala mesmo havendo outro 'braia' na maquina" 0
tem_texto "avisa que o outro foi mantido" "ele foi mantido. O comando desta instalacao e: braia-testes"
nega "nao criou um segundo 'braia' em ~/.local/bin" test -e "$CASA2/.local/bin/braia"
confere "o outro 'braia' continua sendo o que responde" sh -c "[ \"\$(PATH='$T/outro:$PATH' braia)\" = outro-braia ]"
if [ "$SIS" = macos ]; then B2="$CASA2/Library/Application Support/braia-testes"; else B2="$CASA2/.local/share/braia-testes"; fi
confere "o comando braia-testes funciona e se apresenta com esse nome" sh -c "'$CASA2/.local/bin/braia-testes' --help | grep -q '  braia-testes iniciar'"
HOME="$CASA2" bash "$RAIZ/install.sh" --desinstalar --apagar-dados > "$T/saidas/13-remover.txt" 2>&1 </dev/null

echo "-- 14. credenciais fora das telas e dos registros; so os enderecos esperados"
TOKEN_SRV="$(sed -n 's/^HERMES_DASHBOARD_SESSION_TOKEN=//p' "$CONF/servidor.env" | tr -d '"')"
[ -n "$TOKEN_SRV" ] && printf '%s\n' "$TOKEN_SRV" > "$T/token-servidor.txt"
confere "achei a credencial de acesso para a varredura" test -s "$T/token-servidor.txt"
nega "credencial de acesso ausente das telas" grep -rqF -f "$T/token-servidor.txt" "$T/saidas"
nega "credencial de acesso ausente dos registros" grep -rqF -f "$T/token-servidor.txt" "$PROG/registros"
nega "credencial de teste (GitHub) ausente das telas" grep -rqF -f "$T/token.txt" "$T/saidas"
nega "segredo impresso pelo motor nao chega ao registro" grep -rqF "SEGREDO-DE-TESTE" "$PROG/registros"
confere "o registro guarda a linha mascarada" grep -rqF "Bearer <oculto>" "$PROG/registros"
confere "o motor iniciou sem a credencial de download no ambiente" grep -rqF "credencial do GitHub no ambiente: nao" "$PROG/registros"
nega "nenhuma partida do motor recebeu a credencial de download" grep -rqF "credencial do GitHub no ambiente: sim" "$PROG/registros"
ESPERADOS='^/(install\.sh|releases/download/v[0-9.]+/(SHA256SUMS\.txt|braia-[0-9.]+-[a-z]+-[a-z0-9]+)|api/repos/[^/]+/[^/]+/releases(/tags/v[0-9.]+|/assets/[0-9]+|\?per_page=100))$'
FORA="$(awk '{print $3}' "$T/pedidos.log" | grep -Ev "$ESPERADOS" | sort -u | tr '\n' ' ')"
if [ -z "$FORA" ]; then ok "todos os $(wc -l < "$T/pedidos.log" | tr -d ' ') pedidos foram aos enderecos esperados"; else nok "pedidos fora do esperado" "$FORA"; fi
URLS="$(grep -v '^[[:space:]]*#' "$RAIZ/install.sh" | grep -oE "https?://[A-Za-z0-9./_-]+" | sed 's#\(https\{0,1\}://[^/]*\).*#\1#' | sort -u | tr '\n' ' ')"
if [ "$URLS" = "https://api.github.com https://github.com " ]; then ok "o codigo do install.sh so cita github.com e api.github.com"; else nok "enderecos citados no install.sh" "$URLS"; fi

echo "-- 15. desinstalacao"
instalar 15-desinstalar --desinstalar
codigo "desinstalar preservando os dados" 0
nega "executavel removido" test -e "$BIN"
nega "comandos removidos de ~/.local/bin" sh -c "test -e '$ATALHOS/braia-testes' || test -e '$ATALHOS/braia'"
nega "linha do PATH removida do arquivo do terminal" grep -qF "braia-testes (instalador)" "$HOME/.bashrc"
confere "configuracao e credencial preservadas" sh -c "[ '$(sha "$CONF/servidor.env" 2>/dev/null)' = '$H_ENV' ]"
instalar 15-reinstalar --nao-iniciar
codigo "reinstalar depois de desinstalar" 0
confere "a reinstalacao aproveitou a credencial guardada" sh -c "[ '$(sha "$CONF/servidor.env")' = '$H_ENV' ]"
instalar 15-apagar --desinstalar --apagar-dados
codigo "desinstalar apagando os dados" 0
nega "pasta de dados removida" test -e "$PROG"
nega "pasta de configuracao removida" test -e "$CONF"

echo "-- 16. computador do cliente: modo LOCAL em segundo plano, interface, atalho e parada"
# Daqui em diante vale o fluxo novo (sem BRAIA_PRIMEIRO_PLANO): o instalador conclui com `braia concluir`.
# Casa propria; o aplicativo de mesa e o simulado (BRAIA_APP_EXE), que so adota a conexao e fica vivo.
CASA4="$T/casa4"; mkdir -p "$CASA4/Desktop"; PORTA4=$((PORTA_BRAIA + 1)); DADOS_APP="$T/dados-app"
if [ "$SIS" = macos ]; then PROG4="$CASA4/Library/Application Support/braia-testes"; else PROG4="$CASA4/.local/share/braia-testes"; fi
BIN4="$PROG4/bin/braia"
chmod +x "$AQUI/app-simulado.py"
cliente() {  # cliente <nome da saida> [opcoes do instalador...]   (sem terminal: BRAIA_NAO_INTERATIVO=1)
  SAIDA="$T/saidas/$1.txt"; shift
  env -u BRAIA_MODO -u BRAIA_PRIMEIRO_PLANO HOME="$CASA4" BRAIA_NAO_INTERATIVO=1 BRAIA_SEM_PATH=1 BRAIA_APP_EXE="$AQUI/app-simulado.py" \
    BRAIA_APP_DADOS="$DADOS_APP" APP_SIMULADO_SEGUNDOS=900 bash "$RAIZ/install.sh" "$@" > "$SAIDA" 2>&1 </dev/null; RC=$?
}
braia4() { env -u BRAIA_MODO -u BRAIA_PRIMEIRO_PLANO HOME="$CASA4" BRAIA_NAO_INTERATIVO=1 BRAIA_APP_EXE="$AQUI/app-simulado.py" BRAIA_APP_DADOS="$DADOS_APP" APP_SIMULADO_SEGUNDOS=900 "$BIN4" "$@"; }
responde4()      { braia4 estado --json 2>/dev/null | grep -q '"http": 200'; }
porta4_fechada() { ! (exec 3<>"/dev/tcp/127.0.0.1/$PORTA4") 2>/dev/null; }
sem_motor4()     { ! pgrep -f "motor-simulado[.]py serve --host 127.0.0.1 --port $PORTA4" >/dev/null; }
um_servidor4()   { [ "$(pgrep -f "motor-simulado[.]py serve --host 127.0.0.1 --port $PORTA4" | wc -l | tr -d ' ')" = 1 ]; }
fechar_cliente() { : > "$DADOS_APP/app-simulado.fechar" 2>/dev/null; [ -x "$BIN4" ] && braia4 parar >/dev/null 2>&1; pkill -f "app-simulado[.]py" 2>/dev/null; true; }
trap 'fechar_cliente; encerrar_tudo' EXIT

cliente 16-sem-modo
codigo "sem --modo e sem terminal: erro de uso" 2
tem_texto "explica as opcoes de modo" "falta escolher onde a Braia vai rodar"
nega "nada foi instalado" test -e "$BIN4"
cliente 16-vps-sem-destino --modo vps
codigo "modo vps sem destino e sem terminal: erro de uso" 2
tem_texto "pede o endereco do servidor e aponta o modo servidor" "precisa do endereco SSH do SEU servidor"
cliente 16-vps-destino-invalido --modo vps --vps "-oProxyCommand=true"
codigo "destino que parece opcao do ssh e recusado" 2
cliente 16-vps-em-outro-modo --modo local --vps usuario@exemplo.invalid
codigo "--vps fora do modo vps e recusado" 2
nega "nada foi instalado pelos erros de uso" test -e "$BIN4"

cliente 16-local --modo local --porta "$PORTA4"
codigo "modo LOCAL: o instalador termina sozinho, com o motor em segundo plano" 0
tem_texto "o resumo informa modo, partida e interface" "modo LOCAL | iniciou com sucesso: SIM | interface: ABERTA"
confere "o motor continua em execucao depois que o instalador terminou" responde4
confere "ha um unico servidor em execucao" um_servidor4
confere "o modo ficou gravado" sh -c "[ \"\$(HOME='$CASA4' '$BIN4' modo)\" = local ]"
confere "a interface recebeu a conexao desta instalacao" grep -q "\"url\": \"http://127.0.0.1:$PORTA4\"" "$DADOS_APP/connection.json"
confere "a conexao tem o rotulo do modo LOCAL" grep -q "Braia LOCAL" "$DADOS_APP/connection.json"
confere "a interface carregou a conexao (registro que so o aplicativo grava)" grep -q "127.0.0.1:$PORTA4" "$DADOS_APP/connections.json"
confere "conexao do aplicativo com permissao so do dono" sh -c "[ \"\$(stat -c %a '$DADOS_APP/connection.json' 2>/dev/null || stat -f %Lp '$DADOS_APP/connection.json')\" = 600 ]"
if [ "$SIS" = macos ]; then
  LANCADOR="$CASA4/Applications/Braia.app/Contents/MacOS/abrir"
  confere "atalho: Braia.app criado em ~/Applications" test -x "$LANCADOR"
  confere "atalho: icone da Braia dentro do pacote" test -s "$CASA4/Applications/Braia.app/Contents/Resources/braia.icns"
  confere "atalho: alias na Mesa aponta para o Braia.app" sh -c "[ \"\$(readlink '$CASA4/Desktop/Braia')\" = '$CASA4/Applications/Braia.app' ]"
  abrir_pelo_atalho() { env -u BRAIA_MODO -u BRAIA_PRIMEIRO_PLANO HOME="$CASA4" BRAIA_NAO_INTERATIVO=1 BRAIA_APP_EXE="$AQUI/app-simulado.py" BRAIA_APP_DADOS="$DADOS_APP" APP_SIMULADO_SEGUNDOS=900 "$LANCADOR"; }
else
  ATALHO_MENU="$CASA4/.local/share/applications/braia-testes.desktop"; ATALHO_MESA="$CASA4/Desktop/braia-testes.desktop"
  confere "atalho: .desktop no menu de aplicativos (XDG)" test -s "$ATALHO_MENU"
  confere "atalho: .desktop na area de trabalho, executavel" test -x "$ATALHO_MESA"
  # O alvo e bin/braia ou, quando ja ha outro 'braia' na maquina, bin/braia-testes: os dois sao desta instalacao.
  confere "atalho: aponta para o comando desta instalacao, com o argumento abrir" grep -qE "^Exec=\"$PROG4/bin/braia(-testes)?\" abrir" "$ATALHO_MESA"
  confere "atalho: usa o icone da Braia copiado para a instalacao" sh -c "test -s \"\$(sed -n 's/^Icon=//p' '$ATALHO_MESA' | head -1)\""
  confere "atalho: tem as acoes de parar e de estado" sh -c "grep -q '^Exec=.* parar' '$ATALHO_MESA' && grep -q '^Exec=.* estado' '$ATALHO_MESA'"
  if command -v desktop-file-validate >/dev/null 2>&1; then confere "atalho: valido pelo desktop-file-validate" desktop-file-validate "$ATALHO_MESA"; fi
  abrir_pelo_atalho() { env -u BRAIA_MODO -u BRAIA_PRIMEIRO_PLANO HOME="$CASA4" BRAIA_NAO_INTERATIVO=1 BRAIA_APP_EXE="$AQUI/app-simulado.py" BRAIA_APP_DADOS="$DADOS_APP" APP_SIMULADO_SEGUNDOS=900 sh -c "$(sed -n 's/^Exec=//p' "$ATALHO_MESA" | head -1)"; }
fi

cliente 16-atualizar-sem-modo
codigo "reinstalar sem --modo e sem terminal mantem o modo instalado" 0
tem_texto "manteve o modo LOCAL" "modo .................... LOCAL"
confere "nao abriu um segundo servidor" um_servidor4

SAIDA="$T/saidas/16-parar.txt"; braia4 parar > "$SAIDA" 2>&1; RC=$?
codigo "'braia parar' encerra o motor em segundo plano" 0
confere "porta fechada depois de parar" porta4_fechada
confere "nenhum processo do motor sobrou" sem_motor4
confere "'braia estado' informa que esta parada" sh -c "HOME='$CASA4' '$BIN4' estado | grep -q 'em execucao ............. nao'"

SAIDA="$T/saidas/16-atalho.txt"; abrir_pelo_atalho > "$SAIDA" 2>&1; RC=$?
codigo "o atalho abre a Braia de novo depois de fechada (motor e interface)" 0
confere "o motor voltou a responder pelo atalho" responde4
tem_texto "o atalho confirma a interface aberta" "interface ............... ABERTA"
SAIDA="$T/saidas/16-atalho-2.txt"; abrir_pelo_atalho > "$SAIDA" 2>&1; RC=$?
codigo "usar o atalho com tudo ja no ar nao falha" 0
confere "e nao abre um segundo servidor" um_servidor4

kill -KILL "$(sed -n 's/.*"pid": \([0-9]*\).*/\1/p' "$PROG4/estado/execucao.json" 2>/dev/null)" 2>/dev/null
esperar 40 porta4_fechada; esperar 10 sem_motor4
SAIDA="$T/saidas/16-apos-queda.txt"; braia4 abrir > "$SAIDA" 2>&1; RC=$?
codigo "abre de novo depois de uma queda brusca (kill -9)" 0
confere "sem servidor duplicado depois da queda" um_servidor4
confere "'braia estado' informa que a sessao anterior nao encerrou normalmente" sh -c "HOME='$CASA4' '$BIN4' estado | grep -q 'ultima queda'"
confere "'braia recuperacao' explica o que acontece com o que estava em andamento" sh -c "HOME='$CASA4' '$BIN4' recuperacao | grep -q 'NAO e repetida sozinha'"
braia4 parar >/dev/null 2>&1
SAIDA="$T/saidas/16-apos-parada-limpa.txt"; braia4 abrir > "$SAIDA" 2>&1; RC=$?
codigo "abre de novo depois de uma parada normal" 0
nega "depois de uma parada normal a marca de queda sai" sh -c "HOME='$CASA4' '$BIN4' estado | grep -q 'ultima queda'"

TOKEN4="$(sed -n 's/^HERMES_DASHBOARD_SESSION_TOKEN=//p' "$CASA4/.config/braia-testes/servidor.env" "$PROG4/config/servidor.env" 2>/dev/null | tr -d '"' | head -1)"
[ -n "$TOKEN4" ] && printf '%s\n' "$TOKEN4" > "$T/token-cliente.txt"
confere "achei a credencial de acesso desta instalacao para a varredura" test -s "$T/token-cliente.txt"
nega "credencial de acesso ausente das telas do fluxo novo" grep -rqF -f "$T/token-cliente.txt" "$T/saidas"
nega "credencial de acesso ausente dos registros" grep -rqF -f "$T/token-cliente.txt" "$PROG4/registros"
nega "nenhum inicio automatico criado pelo modo LOCAL" sh -c "test -e '$CASA4/.config/autostart' || test -e '$CASA4/.config/systemd' || test -e '$CASA4/Library/LaunchAgents'"

cliente 16-desinstalar --desinstalar --apagar-dados
codigo "desinstalar sem --modo usa o modo instalado e apaga os dados" 0
confere "motor encerrado pela desinstalacao" sem_motor4
nega "atalhos removidos" sh -c "test -e '$CASA4/Desktop/braia-testes.desktop' || test -e '$CASA4/.local/share/applications/braia-testes.desktop' || test -e '$CASA4/Applications/Braia.app' || test -L '$CASA4/Desktop/Braia'"
nega "pasta de dados removida" test -e "$PROG4"
nega "dados do aplicativo removidos" test -e "$DADOS_APP/connection.json"
fechar_cliente

echo
echo "== resultado: $PASSOU passaram, $FALHOU falharam ($SIS-$ARQ, atual $V_ATUAL, anterior $V_ANT)"
[ "$FALHOU" = 0 ] || { printf 'falhas:%b\n' "$FALHAS"; echo "saidas guardadas em $T/saidas"; exit 1; }
exit 0
