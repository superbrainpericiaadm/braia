#!/usr/bin/env bash
# Prova da partida do servico DEPOIS DE REINICIAR O HOST, com o MOTOR DE VERDADE, num host
# DESCARTAVEL: um conteiner com o systemd como processo 1 (Ubuntu 24.04), criado e destruido por
# este roteiro. Nenhum host de verdade e reiniciado.
#
#   bash testes/provar-reinicio.sh [--repositorio org/repo] [--versao X.Y.Z] [--pasta DIR] [--privado]
#
#   1. instala o servico num host minimo (sem git, nftables, curl nem libatomic1) com o roteiro que o
#      modo VPS envia ao servidor, usando o executavel da release conferido;
#   2. cria uma tarefa de verdade no agendador do motor (sem IA) e espera a primeira execucao;
#   3. reinicia o sistema (docker restart: o systemd encerra tudo e sobe de novo) e NAO roda nenhum
#      comando da Braia: o servico tem de voltar sozinho, com os dados, e a tarefa tem de continuar;
#   4. derruba o host sem encerramento ordenado (docker kill + docker start), como numa falta de
#      energia, e confere de novo.
#
# O que esta prova NAO e: reinicio de hardware nem de kernel. O que ela exercita e o que decide se o
# servico volta num reinicio de verdade: a unidade habilitada no systemd, os dados gravados em disco
# e a retomada do agendador do motor.
#
# --privado: a release ainda e rascunho; baixa com o GitHub CLI (GH_TOKEN no ambiente).
set -u

REPO="superbrainpericiaadm/braia-testes"; VERSAO=""; PASTA=""; PRIVADO=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repositorio) REPO="$2"; shift 2 ;;
    --versao) VERSAO="$2"; shift 2 ;;
    --pasta) PASTA="$2"; shift 2 ;;
    --privado) PRIVADO=1; shift ;;
    *) echo "opcao desconhecida: $1" >&2; exit 2 ;;
  esac
done
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
[ -n "$VERSAO" ] || VERSAO="$(sed -n 's/.*"braia": *"\([^"]*\)".*/\1/p' "$RAIZ/versao.json" | head -1)"
[ -n "$PASTA" ] || PASTA="$(mktemp -d)"
case "$(uname -m)" in x86_64) ARQ=x64 ;; aarch64|arm64) ARQ=arm64 ;; *) echo "arquitetura sem executavel: $(uname -m)" >&2; exit 2 ;; esac
command -v docker >/dev/null 2>&1 || { echo "esta prova precisa do docker" >&2; exit 2; }

TELAS="$PASTA/telas"; mkdir -p "$TELAS" "$PASTA/dl"
NOME="braia-host-descartavel-$$"; IMAGEM="braia-host-descartavel:$$"; PORTA=59262
EXE_SERVIDOR=/opt/braia-testes/bin/braia; MARCAS=/var/lib/braia-testes/marcas-prova.txt
PASSOU=0; FALHOU=0; FALHAS=""; INICIO=$(date +%s)

ok()  { PASSOU=$((PASSOU + 1)); echo "PASSOU  $1"; }
nok() { FALHOU=$((FALHOU + 1)); FALHAS="$FALHAS
  - $1"; echo "FALHOU  $1"; [ -z "${2:-}" ] || echo "        $2"; }
confere() { d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else nok "$d" "comando: $*"; fi; }
esperar() { n="$1"; shift; i=0; while [ "$i" -lt "$n" ]; do "$@" >/dev/null 2>&1 && return 0; sleep 2; i=$((i + 2)); done; return 1; }
no_host() { docker exec "$NOME" "$@"; }
marcas() { no_host sh -c "wc -l < $MARCAS 2>/dev/null || echo 0" | tr -d ' \r'; }
ativo() { [ "$(no_host systemctl is-active braia-testes 2>/dev/null | tr -d '\r')" = active ]; }
responde() { no_host "$EXE_SERVIDOR" servico estado 2>/dev/null | grep -q 'resposta ................ 200'; }
partida_do_sistema() { no_host systemctl show -p UserspaceTimestampMonotonic --value 2>/dev/null | tr -d '\r'; }
pid_do_servico() { no_host systemctl show braia-testes -p MainPID --value 2>/dev/null | tr -d '\r'; }
tarefa() { no_host "$EXE_SERVIDOR" servico configurar -- cron list 2>/dev/null | grep -oE '^[[:space:]]+[0-9a-f]{12} ' | tr -d ' ' | head -1; }
mais_marcas_que() { [ "$(marcas)" -gt "$1" ]; }
limpar() { docker rm -f "$NOME" >/dev/null 2>&1; docker rmi -f "$IMAGEM" >/dev/null 2>&1; }
trap limpar EXIT

echo "== prova de reinicio do host | $REPO v$VERSAO | linux-$ARQ | host descartavel: conteiner com systemd | pasta $PASTA"

echo "-- 1. executavel da release, conferido, e host descartavel"
ARQUIVO="braia-$VERSAO-linux-$ARQ"
if [ "$PRIVADO" = 1 ]; then
  gh release download "v$VERSAO" --repo "$REPO" --pattern "$ARQUIVO" --pattern SHA256SUMS.txt --dir "$PASTA/dl" --clobber
else
  for a in "$ARQUIVO" SHA256SUMS.txt; do curl -fsSL -o "$PASTA/dl/$a" "https://github.com/$REPO/releases/download/v$VERSAO/$a"; done
fi
[ -s "$PASTA/dl/$ARQUIVO" ] && [ -s "$PASTA/dl/SHA256SUMS.txt" ] || { echo "nao consegui baixar $ARQUIVO da release v$VERSAO" >&2; exit 2; }
if (cd "$PASTA/dl" && grep " $ARQUIVO\$" SHA256SUMS.txt | sha256sum -c - >/dev/null 2>&1); then ok "o executavel baixado confere com o SHA256SUMS.txt da release"
else nok "o executavel baixado confere com o SHA256SUMS.txt da release"; echo "sem executavel integro a prova nao continua" >&2; exit 1; fi

cat > "$PASTA/Dockerfile" <<'DOCKERFILE'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends systemd systemd-sysv dbus ca-certificates iproute2 procps sudo xz-utils unzip bzip2 >/dev/null \
 && rm -rf /var/lib/apt/lists/*
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
DOCKERFILE
docker build -q -t "$IMAGEM" "$PASTA" > "$TELAS/00-imagem.txt" 2>&1 || { cat "$TELAS/00-imagem.txt"; echo "nao consegui montar a imagem do host descartavel" >&2; exit 2; }
docker run -d --name "$NOME" --hostname braia-descartavel --privileged --cgroupns=private --tmpfs /run --tmpfs /run/lock "$IMAGEM" > /dev/null \
  || { echo "nao consegui iniciar o host descartavel" >&2; exit 2; }
if esperar 120 no_host systemctl is-active multi-user.target; then ok "o host descartavel subiu com o systemd como processo 1 ($(no_host cat /proc/1/comm | tr -d '\r'))"
else nok "o host descartavel subiu com o systemd como processo 1" "$(no_host systemctl is-system-running 2>&1 | tr -d '\r')"; no_host systemctl --failed --no-legend 2>&1 | head -5; exit 1; fi

echo "-- 2. instalar o servico com o roteiro que o modo VPS envia ao servidor, e criar uma tarefa de verdade no agendador"
# O host e minimo de proposito: sem git, nftables, curl nem libatomic1. O roteiro e o mesmo que o
# `braia` do computador do cliente envia pelo SSH (tirado do codigo deste ramo) e roda como root.
PYTHONPATH="$RAIZ/src" python3 -c "import sys; from braia_cli import vps; sys.stdout.write(vps._ROTEIRO_SERVIDOR)" > "$PASTA/provisionar.sh" \
  || { echo "nao consegui gerar o roteiro do servidor a partir do codigo" >&2; exit 2; }
no_host mkdir -p /root/envio
docker cp "$PASTA/dl/$ARQUIVO" "$NOME:/root/envio/braia" && docker cp "$PASTA/provisionar.sh" "$NOME:/root/envio/provisionar.sh"
confere "o host comeca sem a biblioteca libatomic (imagem minima de servidor)" sh -c "! docker exec $NOME sh -c 'ldconfig -p | grep -q libatomic.so.1'"
timeout 2700 docker exec "$NOME" sh /root/envio/provisionar.sh /root/envio/braia "$PORTA" "" 0 > "$TELAS/01-instalar-servico.txt" 2>&1; RC=$?
tail -12 "$TELAS/01-instalar-servico.txt" | cut -c1-200
[ "$RC" = 0 ] && ok "o servico foi instalado (codigo 0)" || nok "o servico foi instalado" "codigo $RC; veja $TELAS/01-instalar-servico.txt"
confere "o roteiro instalou os pacotes que faltavam no servidor, inclusive a libatomic1" grep -Eq 'instalando pacotes do sistema que faltam:.*libatomic1' "$TELAS/01-instalar-servico.txt"
confere "a biblioteca de que o Node do motor precisa esta instalada" no_host sh -c 'ldconfig -p | grep -q libatomic.so.1'
confere "a instalacao informa que iniciou com sucesso" grep -q 'iniciou com sucesso ..... SIM' "$TELAS/01-instalar-servico.txt"
confere "as dicas de operacao usam o comando publicado no servidor (braia-testes)" grep -q 'sudo braia-testes servico estado' "$TELAS/01-instalar-servico.txt"
confere "o comando braia-testes esta no PATH do servidor e aponta para o executavel instalado" sh -c "[ \"\$(docker exec $NOME readlink /usr/local/bin/braia-testes | tr -d '\r')\" = $EXE_SERVIDOR ] && docker exec $NOME test -x $EXE_SERVIDOR"
confere "o servico esta ativo" ativo
confere "o servico esta habilitado para iniciar com o sistema" sh -c "[ \"\$(docker exec $NOME systemctl is-enabled braia-testes | tr -d '\r')\" = enabled ]"
confere "o motor instalado e o de verdade e responde" responde
if ! ativo; then echo "sem o servico ativo o resto da prova nao faz sentido" >&2; no_host journalctl -u braia-testes --no-pager -n 30 2>&1 | cut -c1-200; FALHOU=$((FALHOU + 1)); else

docker exec -i "$NOME" sh -c "mkdir -p /var/lib/braia-testes/hermes/scripts && cat > /var/lib/braia-testes/hermes/scripts/prova-braia.py && chown -R braia-testes:braia-testes /var/lib/braia-testes/hermes/scripts" <<ROTEIRO
import time

with open("$MARCAS", "a") as f:
    f.write(time.strftime("%Y-%m-%dT%H:%M:%S") + chr(10))
print("marca gravada")
ROTEIRO
no_host "$EXE_SERVIDOR" servico configurar -- cron create "every 1m" --no-agent --script prova-braia.py --name prova-reinicio --deliver local > "$TELAS/02-criar-tarefa.txt" 2>&1; RC=$?
[ "$RC" = 0 ] && ok "tarefa agendada criada no motor (codigo 0)" || nok "tarefa agendada criada no motor" "codigo $RC; veja $TELAS/02-criar-tarefa.txt"
TAREFA="$(tarefa)"
[ -n "$TAREFA" ] && ok "a tarefa esta na lista do agendador (id $TAREFA)" || nok "a tarefa esta na lista do agendador"
if esperar 330 mais_marcas_que 0; then ok "o agendador executou a tarefa antes do reinicio ($(marcas) execucao)"; else nok "o agendador executou a tarefa antes do reinicio" "sem marcas em $MARCAS"; fi

echo "-- 3. reiniciar o sistema: o servico volta sozinho, com os dados, e a tarefa continua"
ANTES_SISTEMA="$(partida_do_sistema)"; ANTES_PID="$(pid_do_servico)"; ANTES_MARCAS="$(marcas)"
ANTES_CONTEINER="$(docker inspect -f '{{.State.StartedAt}}' "$NOME")"
{ echo "antes: partida do sistema $ANTES_SISTEMA | PID do servico $ANTES_PID | marcas $ANTES_MARCAS | host iniciado em $ANTES_CONTEINER"; } > "$TELAS/03-reinicio.txt"
docker restart -t 90 "$NOME" >/dev/null 2>&1; RC=$?
[ "$RC" = 0 ] && ok "o host foi reiniciado (encerramento ordenado e nova partida)" || nok "o host foi reiniciado" "codigo $RC"
confere "o sistema subiu de novo" esperar 120 no_host systemctl is-active multi-user.target
[ "$(docker inspect -f '{{.State.StartedAt}}' "$NOME")" != "$ANTES_CONTEINER" ] && ok "e outra partida do host (horario de inicio diferente)" || nok "e outra partida do host"
# Daqui em diante nenhum comando que inicie a Braia e executado: so consultas.
if esperar 180 ativo; then ok "o servico voltou sozinho depois do reinicio (ativo sem nenhum comando)"; else nok "o servico voltou sozinho depois do reinicio" "$(no_host systemctl is-active braia-testes 2>&1 | tr -d '\r')"; fi
DEPOIS_PID="$(pid_do_servico)"
[ -n "$DEPOIS_PID" ] && [ "$DEPOIS_PID" != 0 ] && ok "o servico roda num processo novo (PID $DEPOIS_PID)" || nok "o servico roda num processo novo"
confere "o servico nao precisou de reinicio por falha nesta partida" sh -c "[ \"\$(docker exec $NOME systemctl show braia-testes -p NRestarts --value | tr -d '\r')\" = 0 ]"
confere "o motor responde depois do reinicio" esperar 240 responde
[ "$(tarefa)" = "$TAREFA" ] && [ -n "$TAREFA" ] && ok "a tarefa agendada continua gravada, com o mesmo id ($TAREFA)" || nok "a tarefa agendada continua gravada, com o mesmo id" "antes '$TAREFA', depois '$(tarefa)'"
[ "$(marcas)" -ge "$ANTES_MARCAS" ] && ok "as execucoes anteriores continuam registradas ($ANTES_MARCAS)" || nok "as execucoes anteriores continuam registradas"
if esperar 330 mais_marcas_que "$ANTES_MARCAS"; then ok "depois do reinicio a tarefa voltou a rodar sozinha (de $ANTES_MARCAS para $(marcas) execucoes)"
else nok "depois do reinicio a tarefa voltou a rodar sozinha" "continuam $ANTES_MARCAS marcas"; fi
{ echo "depois: partida do sistema $(partida_do_sistema) | PID do servico $DEPOIS_PID | marcas $(marcas) | host iniciado em $(docker inspect -f '{{.State.StartedAt}}' "$NOME")"
  no_host journalctl -b -u braia-testes --no-pager -n 6 2>&1 | cut -c1-180; } >> "$TELAS/03-reinicio.txt"

echo "-- 4. derrubar o host sem encerramento ordenado (como numa falta de energia) e ligar de novo"
ANTES_MARCAS="$(marcas)"; ANTES_CONTEINER="$(docker inspect -f '{{.State.StartedAt}}' "$NOME")"
docker kill -s KILL "$NOME" >/dev/null 2>&1; sleep 3
[ "$(docker inspect -f '{{.State.Running}}' "$NOME")" = false ] && ok "o host foi derrubado de repente" || nok "o host foi derrubado de repente"
docker start "$NOME" >/dev/null 2>&1
confere "o sistema subiu de novo" esperar 120 no_host systemctl is-active multi-user.target
if esperar 180 ativo; then ok "o servico voltou sozinho depois da queda do host"; else nok "o servico voltou sozinho depois da queda do host" "$(no_host systemctl is-active braia-testes 2>&1 | tr -d '\r')"; fi
confere "o motor responde depois da queda do host" esperar 240 responde
[ "$(tarefa)" = "$TAREFA" ] && [ -n "$TAREFA" ] && ok "a tarefa agendada sobreviveu a queda (mesmo id)" || nok "a tarefa agendada sobreviveu a queda" "antes '$TAREFA', depois '$(tarefa)'"
if esperar 330 mais_marcas_que "$ANTES_MARCAS"; then ok "depois da queda a tarefa voltou a rodar sozinha (de $ANTES_MARCAS para $(marcas) execucoes)"
else nok "depois da queda a tarefa voltou a rodar sozinha" "continuam $ANTES_MARCAS marcas"; fi
no_host "$EXE_SERVIDOR" servico estado > "$TELAS/04-estado-depois-da-queda.txt" 2>&1
no_host "$EXE_SERVIDOR" servico configurar -- cron runs --limit 12 > "$TELAS/05-execucoes.txt" 2>&1

echo "-- 5. credencial fora das telas"
CRED="$(no_host "$EXE_SERVIDOR" servico token 2>/dev/null | tr -d '\r' | tail -1)"
if [ -n "$CRED" ] && [ "${#CRED}" -ge 16 ]; then
  if grep -rlF -- "$CRED" "$TELAS" >/dev/null 2>&1; then nok "a credencial de acesso nao aparece em nenhuma tela"; grep -rlF -- "$CRED" "$TELAS" | while read -r f; do rm -f "$f"; done
  else ok "a credencial de acesso nao aparece em nenhuma tela"; fi
else nok "li a credencial do servico para conferir as telas (o valor nao e exibido)"; fi
CRED=""
fi

echo
echo "== resultado: $PASSOU passaram, $FALHOU falharam (linux-$ARQ, host descartavel com systemd, motor real, $(( $(date +%s) - INICIO )) s)"
[ "$FALHOU" = 0 ] || { echo "falhas:$FALHAS"; exit 1; }
exit 0
