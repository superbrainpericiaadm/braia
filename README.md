# Braia de testes — instalação em uma linha

Distribuição da **Braia de testes** da Super Brain: o cliente cola um único comando no terminal e a
Braia é instalada e iniciada, em Windows, Linux e macOS. Este repositório contém os instaladores, o
código do executável `braia`, o processo de build e o fluxo de release.

> **Canal de testes.** Nada aqui é a Braia de produção nem altera a configuração de produção.

> **Repositório público, release `v0.3.1` publicada como pré-release (decisão da Super Brain em
> 26/11/2026; a `v0.3.0` continua disponível).** Os comandos abaixo usam `superbrainpericiaadm/braia-testes` e o branch `main` e
> funcionam como estão, sem login no GitHub. Para mudar o endereço, troque em `versao.json` e rode
> `python build/sincronizar-versao.py`: os instaladores e esta documentação são atualizados juntos.

## Os comandos

O comando principal pergunta onde a Braia vai rodar. Terminal comum, sem administrador e sem `sudo`.

| Sistema | Comando principal |
|---|---|
| Windows (PowerShell) | `irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.ps1 \| iex` |
| Linux | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh \| bash` |
| macOS | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh \| bash` |

| Sistema | Modo | Comando |
|---|---|---|
| Windows | LOCAL | `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.ps1))) -Modo local` |
| Windows | VPS | `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.ps1))) -Modo vps -Vps usuario@endereco` |
| Linux e macOS | LOCAL | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh \| bash -s -- --modo local` |
| Linux e macOS | VPS | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh \| bash -s -- --modo vps --vps usuario@endereco` |

Esses endereços funcionam com o repositório **público** e a release **publicada**. Uma versão nova
nasce como rascunho: enquanto ela não for publicada, o `main` continua apontando para a versão
publicada anterior, e a nova é instalada pelas variantes de
[docs/INSTALACAO.md](docs/INSTALACAO.md#repositório-privado-ou-release-em-rascunho).

## Os modos

- **LOCAL** — motor, agendador, tarefas, dados e interface no computador do cliente. O motor roda em
  segundo plano; fechar a janela não o para. Com o computador desligado ou suspenso, nada desta
  instalação roda em outro lugar; ao abrir de novo, continua do que ficou gravado.
- **VPS** — motor, agendador, filas e dados no servidor do cliente (Linux com systemd), como serviço
  do sistema que inicia com o servidor e reinicia em caso de falha. O computador é o ponto de
  acesso: interface, atalho e um túnel SSH. Fechar a interface, cair o SSH, perder a internet ou
  desligar o computador não para as tarefas do servidor.
- **servidor** — o que até a 0.3.x se chamava "VPS": o comando é colado na própria máquina que vai
  hospedar (systemd no Linux, LaunchDaemon no macOS, Windows Service no Windows) e exige elevação. O
  modo VPS usa este mesmo serviço, instalado pelo SSH.

Ao final o instalador mostra a versão, o modo, se a Braia iniciou e se a interface abriu, cria o
atalho **Braia** e informa a etapa pendente do provedor de IA. Guia de uso:
[docs/GUIA-RAPIDO.md](docs/GUIA-RAPIDO.md).

## O que o instalador faz

1. Detecta o sistema e a arquitetura (x64 ou ARM64).
2. Baixa o executável da release de testes, só por HTTPS.
3. Confere o SHA-256 contra o `SHA256SUMS.txt` da release e prova que o executável roda na máquina.
4. Instala trocando o executável de uma vez e guardando o anterior.
5. Conclui no modo escolhido: inicia o motor (LOCAL) ou conecta ao servidor (VPS), instala a
   interface, cria o atalho e abre a Braia. Se a versão nova não iniciar, o executável anterior volta.

Reinstalar preserva a configuração, a porta e a credencial de acesso, e nunca deixa dois processos
ou dois serviços. Em falha de download, de integridade ou de partida, o erro é explicado e a
instalação anterior continua valendo.

Na primeira partida, o `braia` instala o motor (Hermes Agent, versão fixada) com o instalador
oficial do próprio motor, conferido por SHA-256. A conexão com o provedor de IA é a etapa seguinte,
feita pelo fluxo do motor (`braia configurar`); o instalador informa essa etapa pendente sem pedir
nem mostrar segredo.

## Situação da verificação (26/11/2026)

| Plataforma | Compilação | Instalação em uma linha (local) | Serviço (servidor) |
|---|---|---|---|
| Linux x64 | verificada | verificada, com motor simulado e com motor real | verificada com systemd, com motor simulado e com motor real; falta só o reinício do host |
| Windows x64 | verificada | verificada, com motor simulado e com motor real | verificada como Windows Service, com motor simulado |
| Linux ARM64 | verificada | verificada com motor simulado | verificada com systemd, com motor simulado |
| macOS Intel e Apple Silicon | verificada | verificada com motor simulado | verificada como LaunchDaemon, com motor simulado |
| Windows ARM64 | verificada | verificada com motor simulado | verificada como Windows Service, com motor simulado |

Cada plataforma foi compilada e testada no executor nativo dela, no GitHub Actions (versão 0.3.1).
"Motor simulado" quer dizer que a bancada troca o Hermes Agent por um programa de teste; o motor real
foi exercitado no Linux x64 (dois modos) e no Windows x64 (modo local). Há dois defeitos conhecidos
na 0.3.1, com correção preparada no ramo `v0.3.2` (ainda não publicada): `braia parar` dado durante a partida se
perde, e desinstalar no Windows deixa 278 MB de arquivos somente leitura do motor. O detalhe, os comandos de verificação, os resultados e o que continua
pendente estão em [docs/AUDITORIA.md](docs/AUDITORIA.md).

## Documentação

- [docs/GUIA-RAPIDO.md](docs/GUIA-RAPIDO.md) — primeira instalação, provedor de IA, conexão com a VPS, iniciar e parar, atualizar e desinstalar.
- [docs/INSTALACAO.md](docs/INSTALACAO.md) — os comandos, opções, operação do serviço, erros e desinstalação.
- [docs/ARQUITETURA.md](docs/ARQUITETURA.md) — como o `braia`, os instaladores, o build e a release se encaixam.
- [docs/AUDITORIA.md](docs/AUDITORIA.md) — o que foi verificado, como, e o que falta.
- [CHANGELOG.md](CHANGELOG.md) e [AVISOS-DE-TERCEIROS.md](AVISOS-DE-TERCEIROS.md).

## Para quem mantém

```
python build/sincronizar-versao.py          # propaga o versao.json (versão, repositório, comando)
bash build/compilar-linux.sh                # Linux, na arquitetura da própria máquina
bash build/compilar-macos.sh <python3.12>   # macOS, idem
powershell -File build\compilar-windows.ps1 # Windows, idem
python -m unittest discover -s testes -p "test_*.py"
```

As bancadas de instalação (`testes/testar-instalador.*` e `testes/testar-servico.*`) e o fluxo
`.github/workflows/braia-release.yml` estão descritos em [docs/ARQUITETURA.md](docs/ARQUITETURA.md).
A release é sempre criada como **rascunho**; publicar é uma decisão de uma pessoa. O instalador do
branch `main` aponta para a versão do `versao.json`: só suba essa versão no `main` depois de publicar
a release correspondente, senão o comando de uma linha fica sem o que baixar.
