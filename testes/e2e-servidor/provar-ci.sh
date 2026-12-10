#!/bin/bash
# Prova do modo servidor + computador adicional (cenario E) num executor Linux descartavel (Fase 11).
# O executor faz os dois papeis: VPS (root, Docker, sshd) e computador (usuario comum, chave SSH).
#   sudo bash testes/e2e-servidor/provar-ci.sh <pasta-do-repositorio>
set -uo pipefail
REPO="$(cd "${1:-.}" && pwd)"; T=/tmp/braia-e2e; rm -rf "$T"; mkdir -p "$T/raw/canal"
falhas=0; ok() { if [ "$1" = 0 ]; then echo "OK   $2"; else echo "ERRO $2"; falhas=$((falhas+1)); fi; }
docker run -d --name teste-registro -p 127.0.0.1:5000:5000 registry:2 >/dev/null; sleep 3
docker build -q -t 127.0.0.1:5000/teste-braia-contadora:ci "$REPO/testes/e2e-servidor/imagem-falsa" >/dev/null
docker push -q 127.0.0.1:5000/teste-braia-contadora:ci >/dev/null
IMG="$(docker inspect --format '{{index .RepoDigests 0}}' 127.0.0.1:5000/teste-braia-contadora:ci)"
cp -r "$REPO/servidor" "$T/raw/"
printf '{"canal":"teste","versao":"ci","licencas_url":"http://127.0.0.1:59398","downloads_url":"http://127.0.0.1:59397","github_espelho":"http://127.0.0.1:59397","motor":{"commit":"0000000000000000"},"aplicativo":{"tag":"x","arquivos":{}},"skills":{"versao":"ci"},"imagens":{"contadora":"%s"}}' "$IMG" > "$T/raw/canal/teste.json"
python3 "$REPO/testes/e2e-servidor/api.py" & API=$!
(cd "$T/raw" && exec python3 -m http.server 59397 --bind 127.0.0.1 >/dev/null 2>&1) & RAW=$!
sleep 1
export BRAIA_DIR="$T/estado" BRAIA_RAW=http://127.0.0.1:59397 BRAIA_PREFIXO=teste
S=$(date +%s)
saida=$(bash "$REPO/instalar.sh" --produto contadora --modo servidor --licenca BRAIA-ERRADA --cliente ci --canal teste 2>&1); echo "$saida" | tail -1
grep -q "Chave de licen" <<<"$saida"; ok $? "VPS: chave errada recusada"
saida=$(bash "$REPO/instalar.sh" --produto advogada --modo servidor --licenca X --cliente ci 2>&1); grep -q "nao e produto" <<<"$saida"; ok $? "advogada recusada"
bash "$REPO/instalar.sh" --produto contadora --modo servidor --licenca BRAIA-TESTE-E2E --cliente ci --canal teste > "$T/servidor.log" 2>&1; rc=$?
tail -8 "$T/servidor.log"; ok $rc "VPS: modo servidor instalou ($(( $(date +%s) - S ))s)"
porta=$(cat /srv/braia/ci/porta)
ss -ltn | grep -q "127.0.0.1:$porta " ; ok $? "painel so em 127.0.0.1:$porta"
! ss -ltn | grep -q "0.0.0.0:$porta " ; ok $? "nada em 0.0.0.0:$porta"
grep -Eq '^ *image: .*@sha256:[0-9a-f]{64}$' /srv/braia/ci/docker-compose.yml && ! grep -Eq '^ *image: .*:latest' /srv/braia/ci/docker-compose.yml; ok $? "compose por digest"
[ "$(stat -c %a /srv/braia/ci/segredos.env)" = 600 ] && [ "$(stat -c %a /srv/braia/ci)" = 700 ]; ok $? "segredos 600 / pasta 700"
bash "$REPO/instalar.sh" --produto contadora --modo servidor --licenca BRAIA-TESTE-E2E --cliente ci --canal teste >/dev/null 2>&1; ok $? "segunda execucao idempotente"
# ---- computador (usuario comum)
id pc >/dev/null 2>&1 || useradd -m -s /bin/bash pc
su - pc -c 'mkdir -p ~/.ssh && chmod 700 ~/.ssh && ssh-keygen -q -t ed25519 -N "" -f ~/.ssh/braia_ed25519 && chmod 600 ~/.ssh/braia_ed25519'
bash "$REPO/instalar.sh" servidor autorizar --cliente ci --chave "$(cat /home/pc/.ssh/braia_ed25519.pub)"; ok $? "autorizar computador"
SSHO='-i ~/.ssh/braia_ed25519 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new'
info=$(su - pc -c "ssh $SSHO braia-tunel-ci@127.0.0.1 braia-info" 2>/dev/null)
grep -q '"porta"' <<<"$info" && grep -q '"contadora"' <<<"$info"; ok $? "braia-info devolve porta e produto"
tok=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["token"])' "$info")
out=$(su - pc -c "ssh $SSHO braia-tunel-ci@127.0.0.1 id" 2>&1); grep -q "not available" <<<"$out"; ok $? "usuario de tunel sem shell nem outro comando"
su - pc -c "ssh $SSHO -f -N -o ExitOnForwardFailure=yes -L 127.0.0.1:59250:127.0.0.1:$porta braia-tunel-ci@127.0.0.1"; sleep 2
[ "$(curl -s -o /dev/null -w %{http_code} -H "X-Hermes-Session-Token: $tok" http://127.0.0.1:59250/api/sessions)" = 200 ]; ok $? "pelo tunel com token: 200"
[ "$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:59250/api/sessions)" = 401 ]; ok $? "pelo tunel sem token: 401"
out=$(su - pc -c "timeout 8 ssh $SSHO -N -o ExitOnForwardFailure=yes -L 127.0.0.1:59251:127.0.0.1:22 braia-tunel-ci@127.0.0.1 & sleep 3; (exec 3<>/dev/tcp/127.0.0.1/59251) ; sleep 2" 2>&1); grep -q "prohibited" <<<"$out"; ok $? "outra porta recusada"
bash "$REPO/instalar.sh" relatorio > "$T/rel.txt" 2>&1; cat "$T/rel.txt"
! grep -q "$tok" "$T/rel.txt" "$T/servidor.log" "$T"/estado/logs/*.log; ok $? "token nao aparece em relatorio nem log"
kill $API $RAW 2>/dev/null; pkill -u pc ssh 2>/dev/null
echo "falhas: $falhas"; exit $falhas
