# Aplicativo de mesa da Braia de testes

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
| `montar-manifesto.py` | `SHA256SUMS.txt`, `manifesto-app.json` e notas da release em rascunho |

## Nomes dos arquivos entregues

```
Braia-Testes-<versão>-windows-<x64|arm64>-instalador.exe
Braia-Testes-<versão>-linux-<x64|arm64>.AppImage
Braia-Testes-<versão>-linux-<x64|arm64>.deb
Braia-Testes-<versão>-linux-<x64|arm64>.rpm
Braia-Testes-<versão>-macos-<x64|arm64>.zip      (contém Braia.app)
Braia-Testes-<versão>-macos-<x64|arm64>.dmg
```

Linux x64, macOS x64, macOS arm64 e Windows x64 são obrigatórios. Linux arm64 e Windows arm64
são tentativas opcionais do fluxo; só valem quando o `manifesto-app.json` da release os lista.

## Assinatura

Não há certificados nesta entrega. O instalador do Windows sai sem assinatura Authenticode; o
aplicativo do macOS sai com assinatura local (ad-hoc), sem Developer ID e sem notarização da
Apple; os pacotes Linux não têm assinatura GPG. A integridade é conferida pelo `SHA256SUMS.txt`
da release. Com certificados da Super Brain, a assinatura entra no fluxo sem mudar o restante.

## Licenças

O aplicativo é baseado no Hermes Agent (Nous Research, licença MIT). A licença acompanha toda
cópia instalada como `LICENSE.hermes-agent.txt`, ao lado das licenças do Electron e do Chromium.
A fonte Audiowide usada no letreiro segue a licença OFL em `sobreposicao/melhorias/logo/`.
