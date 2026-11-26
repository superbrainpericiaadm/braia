#!/usr/bin/env bash
# Braia de testes (Super Brain) - prova da PERGUNTA do instalador num terminal de verdade (Linux e macOS).
#
# O comando de uma linha chega por `curl ... | bash`: a entrada padrao do bash e o proprio roteiro. A
# pergunta "LOCAL, VPS ou servidor" e o endereco do servidor tem de ser lidos do TERMINAL, nunca dessa
# entrada. Esta prova monta exatamente essa situacao: o roteiro entra por um pipe e as respostas sao
# digitadas num pseudoterminal (testes/com_terminal.py), que e o terminal de controle do comando.
#
# Confere:
#   1. com terminal e sem --modo, a pergunta aparece e a resposta "1" instala no modo LOCAL;
#   2. uma resposta que nao existe termina com erro de uso (codigo 2) e nada muda;
#   3. numa reinstalacao, Enter mantem o modo instalado;
#   4. a resposta "2" (VPS) leva a pergunta do endereco SSH, tambem lida do terminal; um endereco
#      invalido e recusado (codigo 2) antes de qualquer conexao, e o modo instalado nao muda;
#   5. sem terminal nenhum e sem --modo, numa instalacao nova: erro de uso (codigo 2), sem ficar esperando.
#
# Nao instala o motor nem inicia nada (--nao-iniciar), e usa uma pasta propria (BRAIA_BASE): nao toca
# outra instalacao, o PATH, a area de trabalho nem o aplicativo de mesa. Leva menos de um minuto.
#
# Uso:  bash testes/provar-pergunta.sh [--repositorio dono/nome] [--ramo main] [--privado] [--pasta DIR]
#   --privado   le o install.sh pela API (gh) e a release em rascunho com GH_TOKEN, como provar-release.sh
set -u
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
REPO="superbrainpericiaadm/braia-testes"; RAMO="main"; PRIVADO=0; T=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repositorio) REPO="${2:-}"; shift 2 ;;
    --ramo) RAMO="${2:-}"; shift 2 ;;
    --privado) PRIVADO=1; shift ;;
    --pasta) T="${2:-}"; shift 2 ;;
    *) echo "opcao desconhecida: $1"; exit 2 ;;
  esac
done
printf '%s' "$REPO" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' || { echo "repositorio invalido"; exit 2; }
printf '%s' "$RAMO" | grep -Eq '^[A-Za-z0-9_./-]+$' || { echo "ramo invalido"; exit 2; }
[ -n "$T" ] || T="$(mktemp -d)"; mkdir -p "$T/telas"; T="$(cd "$T" && pwd)"; TELAS="$T/telas"
command -v python3 >/dev/null 2>&1 || { echo "falta o python3 (so para montar o pseudoterminal da prova)"; exit 2; }

export BRAIA_BASE="$T/base"
unset BRAIA_NAO_INTERATIVO BRAIA_MODO BRAIA_VPS
BIN="$BRAIA_BASE/bin/braia"
OPCOES="--nao-iniciar --sem-app --sem-atalho --sem-path"
LIMITE=300

PASSOU=0; FALHOU=0; SAIDA=""; RC=0; INICIO=$(date +%s)
ok()  { PASSOU=$((PASSOU + 1)); echo "PASSOU  $1"; }
nok() { FALHOU=$((FALHOU + 1)); echo "FALHOU  $1"; [ -z "${2:-}" ] || echo "        $2"; }
codigo()  { if [ "$RC" = "$2" ]; then ok "$1 (codigo $RC)"; else nok "$1" "codigo $RC, esperado $2; veja $SAIDA"; fi; }
tem_texto() { if grep -aqF -- "$2" "$SAIDA"; then ok "$1"; else nok "$1" "nao achei '$2' em $SAIDA"; fi; }
sem_texto() { if grep -aqF -- "$2" "$SAIDA"; then nok "$1" "achei '$2' em $SAIDA"; else ok "$1"; fi; }
modo_e() { if [ "$("$BIN" modo 2>/dev/null </dev/null | tr -d '\r' | head -1)" = "$2" ]; then ok "$1"; else nok "$1" "braia modo: $("$BIN" modo 2>&1 </dev/null | head -1)"; fi; }
obter() {
  if [ "$PRIVADO" = 1 ]; then gh api -H "Accept: application/vnd.github.raw" "repos/$REPO/contents/install.sh?ref=$RAMO"
  else curl -fsSL "https://raw.githubusercontent.com/$REPO/$RAMO/install.sh"; fi
}
# O roteiro entra pela entrada padrao do bash, por um pipe, como em `curl ... | bash`.
COLADO="cat '$T/install.sh' | bash -s -- $OPCOES"
no_terminal() {  # no_terminal <nome da tela> [--resposta "esperado=resposta"]...
  SAIDA="$TELAS/$1.txt"; shift
  python3 "$RAIZ/testes/com_terminal.py" "$SAIDA" "$LIMITE" "$@" -- bash -c "$COLADO"; RC=$?
}

echo "== prova da pergunta do instalador | $REPO ($RAMO) | $(uname -s) $(uname -m) | pasta $T"
obter > "$T/install.sh" 2> "$TELAS/00-obter.txt" || true
head -1 "$T/install.sh" 2>/dev/null | grep -q '^#!' || { echo "nao consegui ler o install.sh de $REPO ($RAMO); veja $TELAS/00-obter.txt"; exit 2; }

echo "-- 1. com terminal e sem --modo: a pergunta aparece e a resposta 1 instala no modo LOCAL"
no_terminal 01-resposta-1 --resposta "Escolha [1/2/3]=1"
codigo "o instalador terminou depois da resposta" 0
tem_texto "a pergunta apareceu no terminal" "onde a Braia vai rodar?"
tem_texto "as tres opcoes foram mostradas" "2) VPS"
tem_texto "o resumo informa o modo LOCAL, sem iniciar" "modo LOCAL | NAO iniciada"
sem_texto "nenhuma pergunta ficou sem aparecer" "pergunta que NAO apareceu"
modo_e "o modo gravado e LOCAL" local

echo "-- 2. resposta que nao existe: erro de uso, nada muda"
no_terminal 02-resposta-invalida --resposta "Escolha [1/2/3]=x"
codigo "resposta nao reconhecida termina com erro de uso" 2
tem_texto "o erro diz o que responder" "responda 1, 2 ou 3"
modo_e "o modo instalado continua LOCAL" local

echo "-- 3. reinstalacao: Enter mantem o modo instalado"
no_terminal 03-enter --resposta "Escolha [1/2/3]="
codigo "a reinstalacao terminou" 0
tem_texto "a pergunta oferece manter o modo instalado" "Enter mantem o modo instalado: local"
tem_texto "o resumo informa o modo LOCAL" "modo LOCAL"
modo_e "o modo instalado continua LOCAL" local

echo "-- 4. resposta 2 (VPS): o endereco do servidor tambem e perguntado no terminal"
no_terminal 04-resposta-2 --resposta "Escolha [1/2/3]=2" --resposta "Endereco SSH da sua VPS=-oProxyCommand=x"
tem_texto "a pergunta do endereco SSH apareceu no terminal" "Endereco SSH da sua VPS"
sem_texto "nenhuma pergunta ficou sem aparecer" "pergunta que NAO apareceu"
codigo "endereco que parece opcao do ssh e recusado" 2
tem_texto "o erro explica o formato do endereco" "destino invalido"
modo_e "o modo instalado continua LOCAL (nenhuma conexao foi tentada)" local

echo "-- 5. sem terminal e sem --modo, instalacao nova: erro de uso, sem ficar esperando"
export BRAIA_BASE="$T/base-sem-terminal"; BIN="$BRAIA_BASE/bin/braia"
SAIDA="$TELAS/05-sem-terminal.txt"
python3 "$RAIZ/testes/com_terminal.py" "$SAIDA" "$LIMITE" --sem-terminal -- bash -c "$COLADO"; RC=$?
codigo "sem terminal e sem --modo termina com erro de uso" 2
tem_texto "o erro diz que nao ha terminal e mostra as formas com --modo" "nao ha terminal interativo"
sem_texto "a pergunta nao foi feita para ninguem" "Escolha [1/2/3]"

# nenhuma credencial nas telas
if [ -n "${GH_TOKEN:-}" ] && grep -rlF -- "$GH_TOKEN" "$TELAS" >/dev/null 2>&1; then
  nok "a credencial do GitHub nao aparece nas telas" "apagando as telas"; rm -f "$TELAS"/*.txt
else ok "a credencial do GitHub nao aparece nas telas"; fi

echo "== resultado: $PASSOU passaram, $FALHOU falharam ($(uname -s) $(uname -m), pergunta pelo terminal, $(( $(date +%s) - INICIO )) s)"
[ "$FALHOU" = 0 ]
