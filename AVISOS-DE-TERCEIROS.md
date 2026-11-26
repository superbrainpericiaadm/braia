# Avisos de terceiros

Este repositório contém código da Super Brain. Os componentes abaixo são de terceiros e continuam
sob as licenças dos respectivos autores. Confira sempre o texto da licença na origem, na versão
indicada.

| Componente | Como é usado | Origem |
|---|---|---|
| Hermes Agent (Nous Research) | Motor da Braia. **Não** é distribuído nas releases deste repositório: o `braia` o instala na máquina do cliente, na primeira partida, com o instalador oficial do motor, a partir do commit fixado em `versao.json` e conferido por SHA-256. A experiência de instalação em uma linha do Hermes Agent serviu de referência; os instaladores deste repositório foram escritos para a Braia. | <https://github.com/NousResearch/hermes-agent> |
| Python (CPython) | Interpretador embutido no executável `braia`. | <https://www.python.org> |
| python-build-standalone | Distribuição do CPython usada para compilar o executável do Linux (compatibilidade com glibc antiga). | <https://github.com/astral-sh/python-build-standalone> |
| PyInstaller | Empacota o `braia` em um arquivo único; o carregador (bootloader) dele vai dentro do executável. | <https://pyinstaller.org> |

Ferramentas usadas só no build e nos testes, que não vão para o executável: as dependências de
`build/requirements-build-*.lock` e as actions do GitHub citadas em
`.github/workflows/braia-release.yml`, fixadas por commit.

Nenhuma marca, nome de comando ou endereço de terceiros é usado como se fosse da Braia. O nome
"Hermes Agent" aparece apenas para identificar o motor e a versão em uso.
