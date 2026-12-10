# Instaladores do executável `braia` (legado)

Cópia congelada de `install.sh` e `install.ps1` no commit 943fb9e (27/11/2026), a última versão em que o
comando de uma linha instalava o executável `braia` (PyInstaller, fluxo "Braia - build e release").
Em 27/11 (451f654, 938b874) os instaladores da raiz passaram a instalar o motor Hermes da Braia, e a bancada
`testes/testar-instalador.*` / `testar-servico.*` (que testa o executável) começou a falhar por testar o arquivo errado.
Agora a bancada usa esta pasta (`BRAIA_INSTALADORES`); os instaladores da raiz são provados em
`braia-prova-cliente.yml` e `braia-prova-plano-unico.yml`. Se `versao.json` mudar a versão do executável,
atualize o bloco GERADO destes dois arquivos junto.
