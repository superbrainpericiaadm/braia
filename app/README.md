# Aplicativo de mesa da Braia

Esta pasta contém o que transforma a fonte pública do Hermes Agent no aplicativo de mesa da
Braia (Electron, variante Light: cliente somente remoto, sem agente local) para Linux, macOS e
Windows. Quem compila é o fluxo `.github/workflows/braia-app.yml`, sempre no executor nativo de
cada sistema e arquitetura.

> **Canal de testes.** O fluxo nunca publica: no máximo cria a release `app-<versão>` como
> rascunho. Nenhuma credencial entra nos pacotes; o endereço padrão do servidor é
> `http://127.0.0.1:59230`, sem token.

## O que há aqui

| Caminho | Para que serve |
|---|---|
| `versao.json` | Versão do aplicativo, commit fixado do Hermes Agent, versões de Node, Electron e Electron Builder |
| `sobreposicao/` | Identidade e empacotamento da Braia aplicados sobre a fonte do Hermes (`aplicar-sobreposicao.mjs`, ícones, `braia/identidade.cjs`, `braia/empacotamento.cjs`) |
| `sobreposicao/melhorias/` | Ajustes sobre o `dist` compilado: textos, pt-BR, Kanban, identidade visual (`aplicar-melhorias.mjs`) |
| `compilar.sh` | `npm ci` → sobreposição → `npm run build` → melhorias (igual nos três sistemas) |
| `linux/empacotar-linux.sh` | AppImage, `.deb` e `.rpm`; nomes finais; trava de glibc |
| `trava-glibc.sh` | Reprova o pacote Linux se algum binário exigir glibc acima de 2.35 (Ubuntu 22.04) |
| `macos/empacotar-macos.sh` | `Braia.app` com assinatura local (ad-hoc), `.zip` e `.dmg` |
| `windows/empacotar-windows-fonte.mjs` | Instalador NSIS (`.exe`), por usuário, sem pedir administrador |
| `provas/` | Prova de abertura em cada sistema, com imagem da tela e resultado em JSON |
| `provas/provar-nucleo.py` | Prova rápida, só no motor: a instalação nova se apresenta como Braia e traz os cinco agentes de fábrica |
| `montar-manifesto.py` | `SHA256SUMS.txt`, `manifesto-app.json` e notas da release em rascunho |

## Nomes dos arquivos entregues

```
Braia-<versão>-windows-<x64|arm64>-instalador.exe
Braia-<versão>-linux-<x64|arm64>.AppImage
Braia-<versão>-linux-<x64|arm64>.deb
Braia-<versão>-linux-<x64|arm64>.rpm
Braia-<versão>-macos-<x64|arm64>.zip      (contém Braia.app)
Braia-<versão>-macos-<x64|arm64>.dmg
```

Linux x64, macOS x64, macOS arm64 e Windows x64 são obrigatórios. Linux arm64 e Windows arm64
são tentativas opcionais do fluxo; só valem quando o `manifesto-app.json` da release os lista.

## O que a prova de abertura mostrou

Resultado da execução 45889763871 (commit `6630ed9`), que montou o rascunho `app-0.3.0`:

- **Linux, Ubuntu 24.04, x64 e arm64.** O `.deb` instala um perfil AppArmor próprio e abriu com
  o isolamento do Chromium ativo. O AppImage abriu sem a `libfuse2`, mas com `--no-sandbox`
  (sem o isolamento do Chromium): o lançador do AppImage acrescenta esse parâmetro sozinho
  quando o sistema não permite user namespaces sem privilégio, caso do Ubuntu 24.04. O `.rpm`
  não foi instalado nem aberto (não há executor Fedora/RHEL); só o conteúdo foi conferido.
- **macOS 15, x64 e arm64.** Abriu com `open`. O Gatekeeper rejeita a assinatura local na
  avaliação (`spctl`), como esperado sem Developer ID e notarização; a prova registra isso e
  não contorna.
- **Windows Server 2025, x64.** O instalador com `/S` instala sem abrir o aplicativo.
- **Windows arm64.** Não há instalador: a compilação parou na instalação das dependências (o
  módulo nativo `get-windows` não tem binário pronto para arm64 e não compilou no executor).

A prova é de abertura, sem servidor da Braia na máquina: a tela registrada é a de conexão.

## Identidade e equipe de fábrica

Quem a Braia é e quais agentes ela traz não ficam nesta pasta: ficam no motor, que é o que vai
dentro do aplicativo. O commit fixado em `versao.json` (`braia-motor`, ramo `braia-app-0.21.4`) é o
Hermes de 28/09/2026 mais os commits da Super Brain com:

- o `SOUL.md` de fábrica da Braia (`hermes_cli/default_soul.py`), criado na primeira abertura;
- a equipe em `skills/braia-base`: `agente-juliana-ops`, `agente-fernanda`, `agente-paulo-dev`,
  `agente-angelica`, `agente-davi-sdr`, mais `equipe-braia-base`, `braia-orquestradora` e
  `criar-agente-hermes`.

Os textos vêm de `superbrainpericiaadm/Braia-Base-Hermes` (v1.0.12), adaptados ao que este motor
tem. Para mudar um texto ou acrescentar um agente de fábrica: novo commit nesse ramo do
`braia-motor`, trocar o commit em `versao.json`, rodar `Braia - prova do nucleo` e compilar.
Nenhuma credencial entra no motor nem no aplicativo.

## Assinatura

Não há certificados nesta entrega. O instalador do Windows sai sem assinatura Authenticode; o
aplicativo do macOS sai com assinatura local (ad-hoc), sem Developer ID e sem notarização da
Apple; os pacotes Linux não têm assinatura GPG. A integridade é conferida pelo `SHA256SUMS.txt`
da release. Com certificados da Super Brain, a assinatura entra no fluxo sem mudar o restante.

## Licenças

O aplicativo é baseado no Hermes Agent (Nous Research, licença MIT). A licença acompanha toda
cópia instalada como `LICENSE.hermes-agent.txt`, ao lado das licenças do Electron e do Chromium.
A fonte Audiowide usada no letreiro segue a licença OFL em `sobreposicao/melhorias/logo/`.
