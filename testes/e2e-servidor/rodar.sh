#!/bin/bash
cd /root/teste-f9-e2e
for f in api.pid raw.pid; do [ -f $f ] && kill $(cat $f) 2>/dev/null; done
fuser -k 59397/tcp 59398/tcp 2>/dev/null
setsid nohup python3 api.py >/dev/null 2>&1 < /dev/null & echo $! > api.pid
(cd raw && setsid nohup python3 -m http.server 59397 --bind 127.0.0.1 >/dev/null 2>&1 < /dev/null & echo $! > ../raw.pid)
sleep 1
export BRAIA_DIR=/root/teste-f9-e2e/estado BRAIA_RAW=http://127.0.0.1:59397 BRAIA_PREFIXO=teste
exec </dev/null >/root/teste-f9-e2e/saida.txt 2>&1
echo "--- chave errada:"; bash instalar.sh --produto contadora --modo servidor --licenca BRAIA-ERRADA --cliente f9e2e --canal teste 2>&1 | tail -2
echo "--- certa:"; S=$(date +%s); timeout 500 bash instalar.sh --produto contadora --modo servidor --licenca BRAIA-TESTE-E2E --cliente f9e2e --canal teste 2>&1 | tail -15; echo "tempo: $(( $(date +%s) - S ))s"
