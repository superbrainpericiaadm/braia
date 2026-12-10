#!/bin/bash
# Prova do modo servidor com DUAS Braias de clientes diferentes na mesma VPS + computador adicional pelo tunel.
# O executor faz os dois papeis: VPS (root, Docker, sshd) e computador (usuario comum "pc", chave SSH).
#   sudo bash testes/e2e-servidor/provar-ci.sh <pasta-do-repositorio> [imagem-local-ja-construida]
# Sem o 2o argumento, usa a imagem falsa (contrato da imagem da Braia); com ele, prova a imagem real.
set -uo pipefail
REPO="$(cd "${1:-.}" && pwd)"; IMG_LOCAL="${2:-}"; T=/tmp/braia-e2e; rm -rf "$T"; mkdir -p "$T/raw/canal"
falhas=0; ok() { if [ "$1" = 0 ]; then echo "OK   $2"; else echo "ERRO $2"; falhas=$((falhas+1)); fi; }
docker rm -f teste-registro >/dev/null 2>&1; docker run -d --name teste-registro -p 127.0.0.1:5000:5000 registry:2 >/dev/null; sleep 3
if [ -z "$IMG_LOCAL" ]; then
  cp "$REPO/servidor/encaminhador.py" "$REPO/testes/e2e-servidor/imagem-falsa/"
  docker build -q -t teste-braia-falsa:ci "$REPO/testes/e2e-servidor/imagem-falsa" >/dev/null; IMG_LOCAL=teste-braia-falsa:ci
fi
docker tag "$IMG_LOCAL" 127.0.0.1:5000/teste-braia-contadora:ci && docker push -q 127.0.0.1:5000/teste-braia-contadora:ci >/dev/null
IMG="$(docker inspect --format '{{index .RepoDigests 0}}' 127.0.0.1:5000/teste-braia-contadora:ci)"
cp -r "$REPO/servidor" "$T/raw/"
printf '{"canal":"teste","versao":"ci","licencas_url":"http://127.0.0.1:59398","downloads_url":"http://127.0.0.1:59397","github_espelho":"http://127.0.0.1:59397","motor":{"commit":"0000000000000000"},"aplicativo":{"tag":"x","arquivos":{}},"skills":{"versao":"ci"},"imagens":{"contadora":"%s"}}' "$IMG" > "$T/raw/canal/teste.json"
python3 "$REPO/testes/e2e-servidor/api.py" & API=$!
(cd "$T/raw" && exec python3 -m http.server 59397 --bind 127.0.0.1 >/dev/null 2>&1) & RAW=$!
python3 -m http.server 59390 --bind 0.0.0.0 >/dev/null 2>&1 & HOSTSVC=$!     # "servico da VPS" ouvindo no host
sleep 1
export BRAIA_DIR="$T/estado" BRAIA_RAW=http://127.0.0.1:59397 BRAIA_PREFIXO=teste
inst() { bash "$REPO/instalar.sh" --produto contadora --modo servidor --licenca "$1" --cliente "$2" --canal teste; }
saida=$(inst BRAIA-ERRADA ci-a 2>&1); grep -q "Chave de licen" <<<"$saida"; ok $? "VPS: chave errada recusada"
saida=$(bash "$REPO/instalar.sh" --produto advogada --modo servidor --licenca X --cliente ci-a 2>&1); grep -q "nao e produto" <<<"$saida"; ok $? "advogada recusada"
for c in ci-a ci-b; do S=$(date +%s); inst BRAIA-TESTE-E2E $c > "$T/servidor-$c.log" 2>&1; ok $? "VPS: cliente $c instalado ($(( $(date +%s) - S ))s)"; done
pa=$(cat /srv/braia/ci-a/porta); pb=$(cat /srv/braia/ci-b/porta); ra=$(cat /srv/braia/ci-a/rede); rb=$(cat /srv/braia/ci-b/rede)
espera() { for i in $(seq 120); do c=$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:$1/api/sessions); { [ "$c" = 401 ] || [ "$c" = 200 ]; } && return 0; sleep 2; done; return 1; }
espera $pa && espera $pb; ok $? "painel das duas Braias respondendo (imagem pode demorar a subir)"
[ "$pa" != "$pb" ] && [ "$ra" != "$rb" ]; ok $? "portas ($pa, $pb) e redes ($ra, $rb) diferentes"
for p in $pa $pb; do ss -ltn | grep -q "127.0.0.1:$p " && ! ss -ltn | grep -Eq "(0.0.0.0|\[::\]|\*):$p "; ok $? "host: porta $p so em 127.0.0.1"; done
! grep -q "network_mode" /srv/braia/ci-a/docker-compose.yml; ok $? "compose sem rede do host"
grep -Eq '^ *image: .*@sha256:[0-9a-f]{64}$' /srv/braia/ci-a/docker-compose.yml; ok $? "compose por digest"
[ "$(stat -c %a /srv/braia/ci-a/segredos.env)" = 600 ] && [ "$(stat -c %a /srv/braia/ci-a)" = 700 ]; ok $? "segredos 600 / pasta 700"
inst BRAIA-TESTE-E2E ci-a >/dev/null 2>&1; ok $? "segunda execucao idempotente"
# ---- isolamento de dentro do conteiner do cliente A
gw_a=$(docker network inspect teste-ci-a -f '{{(index .IPAM.Config 0).Gateway}}')
ip_b=$(docker inspect teste-ci-b -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
tenta() { docker exec teste-ci-a sh -c 'P=/opt/hermes/.venv/bin/python; [ -x "$P" ] || P=python3; exec "$P" "$@"' py -c "import socket,sys;s=socket.socket();s.settimeout(4);sys.exit(0 if s.connect_ex(('$1',$2))==0 else 1)"; }
! tenta "$ip_b" 9119; ok $? "A nao alcanca o conteiner de B ($ip_b:9119)"
! tenta "$gw_a" "$pb"; ok $? "A nao alcanca a porta de B pelo host ($gw_a:$pb)"
! tenta "$gw_a" 59390; ok $? "A nao alcanca servico do host em 0.0.0.0:59390"
! tenta "$gw_a" 22; ok $? "A nao alcanca o sshd do host"
tenta 127.0.0.1 9120; ok $? "dentro de A o painel ouve em 127.0.0.1:9120"
# ---- computador (usuario comum) com tunel para cada cliente
id pc >/dev/null 2>&1 || useradd -m -s /bin/bash pc
su - pc -c 'mkdir -p ~/.ssh && chmod 700 ~/.ssh && rm -f ~/.ssh/braia_ed25519* && ssh-keygen -q -t ed25519 -N "" -f ~/.ssh/braia_ed25519 && chmod 600 ~/.ssh/braia_ed25519'
for c in ci-a ci-b; do bash "$REPO/instalar.sh" servidor autorizar --cliente $c --chave "$(cat /home/pc/.ssh/braia_ed25519.pub)" >/dev/null; ok $? "autorizar computador em $c"; done
SSHO='-i ~/.ssh/braia_ed25519 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new'
ia=$(su - pc -c "ssh $SSHO braia-tunel-ci-a@127.0.0.1 braia-info" 2>/dev/null); ib=$(su - pc -c "ssh $SSHO braia-tunel-ci-b@127.0.0.1 braia-info" 2>/dev/null)
grep -q "\"porta\":$pa" <<<"$ia" && grep -q "\"porta\":$pb" <<<"$ib"; ok $? "braia-info de cada cliente devolve a propria porta"
ta=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["token"])' "$ia"); tb=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["token"])' "$ib")
[ "$ta" != "$tb" ]; ok $? "tokens diferentes por cliente"
out=$(su - pc -c "ssh $SSHO braia-tunel-ci-a@127.0.0.1 id" 2>&1); grep -q "not available" <<<"$out"; ok $? "usuario de tunel sem shell nem outro comando"
livre() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])'; }
la=$(livre); lb=$(livre); lx=$(livre); while [ "$lb" = "$la" ]; do lb=$(livre); done; while [ "$lx" = "$la" ] || [ "$lx" = "$lb" ]; do lx=$(livre); done
su - pc -c "ssh $SSHO -f -N -o ExitOnForwardFailure=yes -L 127.0.0.1:$la:127.0.0.1:$pa braia-tunel-ci-a@127.0.0.1"
su - pc -c "ssh $SSHO -f -N -o ExitOnForwardFailure=yes -L 127.0.0.1:$lb:127.0.0.1:$pb braia-tunel-ci-b@127.0.0.1"; sleep 2
cod() { curl -s -o /dev/null -w '%{http_code}' ${2:+-H "X-Hermes-Session-Token: $2"} "http://127.0.0.1:$1/api/sessions"; }
[ "$(cod $la "$ta")" = 200 ]; ok $? "tunel A com token de A: 200"
[ "$(cod $lb "$tb")" = 200 ]; ok $? "tunel B com token de B: 200"
[ "$(cod $la)" = 401 ] && [ "$(cod $lb)" = 401 ]; ok $? "sem token: 401 nos dois"
[ "$(cod $la "$tb")" = 401 ]; ok $? "token de B no cliente A: 401"
out=$(su - pc -c "timeout 8 ssh $SSHO -N -o ExitOnForwardFailure=yes -L 127.0.0.1:$lx:127.0.0.1:$pb braia-tunel-ci-a@127.0.0.1 & sleep 3; (exec 3<>/dev/tcp/127.0.0.1/$lx); sleep 2" 2>&1); grep -q "prohibited" <<<"$out"; ok $? "tunel de A nao abre a porta de B"
bash "$REPO/instalar.sh" relatorio > "$T/rel.txt" 2>&1
! grep -qF -e "$ta" -e "$tb" "$T/rel.txt" "$T"/servidor-*.log "$T"/estado/logs/*.log; ok $? "tokens nao aparecem em relatorio nem log"
kill $API $RAW $HOSTSVC 2>/dev/null; pkill -u pc ssh 2>/dev/null
echo "falhas: $falhas"; exit $falhas
