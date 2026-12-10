#!/usr/bin/env bash
# Prova "trava de atualizacao" dentro da imagem da Braia (Fase 7, aceite 1 no modo servidor).
#   bash testes/provar-trava-imagem.sh <imagem> <produto> [prefixo-do-conteiner]
set -uo pipefail
img="$1"; prod="$2"; nome="${3:-teste-trava-$$}"
falhas=0
ok() { if [ "$1" = 0 ]; then echo "OK   $2"; else echo "ERRO $2"; falhas=$((falhas+1)); fi; }
limpar() { docker rm -f "$nome" >/dev/null 2>&1; docker volume rm -f "$nome-dados" >/dev/null 2>&1; }
trap limpar EXIT
limpar
docker run -d --name "$nome" -v "$nome-dados:/opt/data" "$img" >/dev/null
for i in $(seq 1 60); do docker exec "$nome" test -f /opt/data/.braia-produto.json 2>/dev/null && break; sleep 2; done
ex() { docker exec -u hermes -e HOME=/opt/data "$nome" "$@"; }

stamp=$(docker exec "$nome" cat /opt/hermes/install-stamp.json)
grep -q '"source": *"commit-build"' <<<"$stamp"; ok $? "install-stamp.json commit-build"
saida=$(ex hermes update 2>&1); rc=$?
[ $rc != 0 ] && grep -q "atualizada pela SuperBrain" <<<"$saida"; ok $? "hermes update recusa com a mensagem da Braia"
saida=$(ex hermes update --set-channel main 2>&1); rc=$?
[ $rc != 0 ] && grep -q "atualizada pela SuperBrain" <<<"$saida"; ok $? "hermes update --set-channel main recusa"
ex sh -c 'test ! -f /opt/data/config.yaml || ! grep -q "channel: *main" /opt/data/config.yaml'; ok $? "canal nao foi gravado"
ex sh -c 'touch /opt/hermes/x 2>/dev/null'; [ $? != 0 ]; ok $? "codigo do motor somente leitura para o usuario"
ex sh -c 'touch /opt/braia/x 2>/dev/null'; [ $? != 0 ]; ok $? "pacote do produto somente leitura"
ex grep -q "Nunca atualizo a mim mesma" /opt/data/SOUL.md; ok $? "SOUL da Braia com a regra de nao se atualizar"
ex python3 -c "import json;d=json.load(open('/opt/data/.braia-produto.json'));assert d['produto']=='$prod', d" 2>/dev/null || \
  docker exec "$nome" grep -q "\"produto\": \"$prod\"" /opt/data/.braia-produto.json; ok $? "pacote $prod aplicado em /opt/data"
ex sh -c 'grep -q "check: false" /opt/data/config.yaml'; ok $? "updates.check: false"
docker inspect "$nome" --format '{{json .Config.Labels}}' | grep -q '"br.com.superbrain.braia.produto":"'"$prod"'"'; ok $? "rotulo do produto na imagem"
echo "falhas: $falhas"; exit $falhas
