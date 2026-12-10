# Imagem FALSA so para a prova do instalador no CI (Fase 11): imita o contrato da imagem da Braia
# (/opt/data/.braia-produto.json, /opt/data/produto.json, painel em 127.0.0.1:$HERMES_DASHBOARD_PORT que
# exige X-Hermes-Session-Token, e o MESMO encaminhador da imagem real na porta $BRAIA_ENCAMINHAR_PORTA).
# A imagem real e provada no sb-testes (provar-trava-imagem.sh e provar-isolamento com a imagem real).
FROM python:3.12-alpine
COPY servidor.py encaminhador.py inicio.sh /
ENTRYPOINT ["sh", "/inicio.sh"]
