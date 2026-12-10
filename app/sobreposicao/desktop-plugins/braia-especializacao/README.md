# braia-especializacao (um plugin para todos os produtos)

Mesmo complemento que já existia em `braia-<produto>/especializacao/desktop-plugins/braia-especializacao/plugin.js`
(mesmo desenho do subnome sob a logo), agora único: a constante `SUBNOME` virou leitura do `produto.json`.

O ativador/instalador (Fase 9) grava, ANTES da primeira abertura do aplicativo:

| Arquivo | Destino | Origem |
| --- | --- | --- |
| `plugin.js` | `<pasta da Braia>/desktop-plugins/braia-especializacao/plugin.js` | este diretório |
| `produto.json` | `<pasta da Braia>/desktop-plugins/braia-especializacao/produto.json` | pacote do produto (`produto/produto.json`) |
| `SOUL.md` | `<pasta da Braia>/SOUL.md` (e de cada perfil) | pacote do produto (`produto/SOUL.md`); corrige o "Braia Base" na 1ª abertura |
| `skin.yaml` | `<pasta da Braia>/skins/braia-<produto>.yaml` + `display.skin` no `config.yaml` | pacote do produto |
| atalho / menu Iniciar / Launchpad | nome = `produto.json:atalho` | instalador |

`produto.json` lido: `subnome`, `titulo_janela` (ou `nome`), `cor_destaque.escuro` e `cor_destaque.claro`.
Sem `produto.json`, o plugin não desenha subnome e o título fica "BRAIA". Advogada: só pacote vazio para
teste de layout (não é produto).

Prova sem aplicativo: `PRODUTOS="[...]" node testar-plugin.mjs` (simula a janela; confere título e cores).
