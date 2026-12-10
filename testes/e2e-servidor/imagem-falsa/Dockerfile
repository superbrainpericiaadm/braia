# Imagem FALSA so para a prova do instalador no CI (Fase 11): imita o contrato da imagem da Braia
# (/opt/data/.braia-produto.json, /opt/data/produto.json, painel em 127.0.0.1:$HERMES_DASHBOARD_PORT
# que exige X-Hermes-Session-Token). A imagem real foi provada no sb-testes (provar-trava-imagem.sh 10/10).
FROM python:3.12-alpine
COPY servidor.py /servidor.py
ENTRYPOINT ["python3", "/servidor.py"]
