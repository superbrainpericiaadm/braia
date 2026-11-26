# Instalação da Braia de testes

> **Repositório público, release `v0.3.1` publicada como pré-release (decisão da Super Brain em
> 26/11/2026; a `v0.3.0` continua disponível).** Os comandos usam `superbrainpericiaadm/braia-testes` e o branch `main` e funcionam
> sem login no GitHub. As variantes da seção sobre repositório privado, mais abaixo, valem para uma
> versão nova ainda em rascunho ou se o repositório voltar a ser privado.
> Para trocar o endereço, edite `versao.json` e rode `python build/sincronizar-versao.py`.

## Os seis comandos de uma linha

Cada comando instala **e** inicia a Braia.

### Linux

| Modo | Onde colar | Comando |
|---|---|---|
| local | Terminal, usuário comum, **sem** `sudo` | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh \| bash` |
| VPS | Terminal da máquina remota (sessão SSH), usuário com `sudo` | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh \| sudo bash -s -- --modo vps` |

### macOS

| Modo | Onde colar | Comando |
|---|---|---|
| local | Terminal, usuário comum, **sem** `sudo` | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh \| bash` |
| VPS | Terminal do Mac remoto (sessão SSH), conta administradora | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh \| sudo bash -s -- --modo vps` |

### Windows

| Modo | Onde colar | Comando |
|---|---|---|
| local | PowerShell comum (**não** como Administrador) | `irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.ps1 \| iex` |
| VPS | PowerShell aberto **como Administrador**, na máquina remota | `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.ps1))) -Modo vps` |

No Windows, cole no **PowerShell**, não no Prompt de Comando (`cmd`). A forma `irm ... | iex` não
aceita parâmetros; por isso o comando do modo VPS usa a outra forma.

## Repositório privado ou release em rascunho

Os endereços acima só respondem com o repositório público e a release publicada (situação atual da
`v0.3.1`). Fora disso, quem instala precisa de acesso de leitura ao repositório. Nenhuma das formas abaixo põe o token na linha
de comando, na tela ou em registro.

**Com o GitHub CLI autenticado** (`gh auth login`), no usuário que vai instalar:

```
# Linux e macOS, modo local
gh api -H "Accept: application/vnd.github.raw" repos/superbrainpericiaadm/braia-testes/contents/install.sh | bash

# Linux e macOS, modo VPS (o root não tem o login do gh; a credencial vai pelo ambiente)
export GH_TOKEN="$(gh auth token)"
gh api -H "Accept: application/vnd.github.raw" repos/superbrainpericiaadm/braia-testes/contents/install.sh | sudo --preserve-env=GH_TOKEN bash -s -- --modo vps
```

```
# Windows, modo local (PowerShell comum)
gh api -H "Accept: application/vnd.github.raw" repos/superbrainpericiaadm/braia-testes/contents/install.ps1 | Out-String | iex

# Windows, modo VPS (PowerShell como Administrador)
& ([scriptblock]::Create((gh api -H "Accept: application/vnd.github.raw" repos/superbrainpericiaadm/braia-testes/contents/install.ps1 | Out-String))) -Modo vps
```

**Sem o GitHub CLI**, com um token só de leitura (token de acesso refinado, permissão *Contents:
Read-only* neste repositório):

```
read -rs GH_TOKEN && export GH_TOKEN      # cole o token e aperte Enter; ele não aparece na tela
printf 'header = "Authorization: Bearer %s"\n' "$GH_TOKEN" | curl -fsSL --config - -H "Accept: application/vnd.github.raw" https://api.github.com/repos/superbrainpericiaadm/braia-testes/contents/install.sh | sudo --preserve-env=GH_TOKEN bash -s -- --modo vps
```

O instalador reconhece `BRAIA_GITHUB_TOKEN`, `GH_TOKEN` ou `GITHUB_TOKEN` e baixa o executável pela
API do GitHub, inclusive de uma release em rascunho. Sem variável, usa o `gh` autenticado, se houver.
Ao terminar, apague a variável (`unset GH_TOKEN`; no PowerShell, `Remove-Item Env:GH_TOKEN`).

> Estas variantes foram exercitadas contra um servidor de teste que imita a API do GitHub (rascunho,
> credencial pelo ambiente, `sudo --preserve-env`). **Não** foram exercitadas contra o GitHub real,
> porque esta entrega não teve login no GitHub.

## Requisitos

| | Requisito |
|---|---|
| Linux | x64 ou ARM64 com glibc (Ubuntu, Debian, Fedora e semelhantes; Alpine/musl é recusado). `curl` e um programa de SHA-256 (`sha256sum`, `shasum` ou `openssl`). Para o motor: `bash`, `git` e 6 GB livres. No modo VPS: systemd e `nftables` (o instalador instala `git` e `nftables` se faltarem, salvo com `--sem-pacotes`). |
| macOS | Intel ou Apple Silicon. `curl` e `shasum` já vêm no sistema. Para o motor: `git` (Xcode Command Line Tools) e 6 GB livres. |
| Windows | Windows 10 ou 11, x64 ou ARM64, com Windows PowerShell 5.1 ou mais novo. 6 GB livres. |

O instalador confere o que consegue antes de alterar a máquina e, se faltar algo, sai com o código
11 dizendo o que falta.

## Opções

| Linux e macOS (depois de `bash -s --`) | Windows | Para quê |
|---|---|---|
| `--modo local\|vps` | `-Modo local\|vps` | modo de execução (padrão: local) |
| `--versao X.Y.Z` | `-Versao X.Y.Z` | instala uma versão específica |
| `--porta N` | `-Porta N` | porta local do servidor (padrão: 59240 no local, 59230 no VPS) |
| `--nao-iniciar` | `-NaoIniciar` | instala sem iniciar (local) ou sem registrar o serviço (VPS) |
| `--enxuto` | `-Enxuto` | motor sem navegador automatizado e sem controle do computador |
| `--sha256 HEX` | `-Sha256 HEX` | exige este SHA-256 para o executável |
| `--exigir-atestado` | `-ExigirAtestado` | exige o atestado de procedência do GitHub (precisa do `gh` autenticado) |
| `--sem-path` | `-SemPath` | não mexe no PATH (modo local) |
| `--permitir-usuario U` | — | VPS no Linux: outro usuário do sistema que também pode usar a porta |
| `--usuario U` | — | VPS no macOS: conta que roda o serviço (padrão: quem chamou o `sudo`) |
| `--sem-pacotes` | — | VPS no Linux: não instala pacotes do sistema que faltarem |
| `--desinstalar [--apagar-dados]` | `-Desinstalar [-ApagarDados]` | remove a Braia deste modo |
| `--ajuda` | `-Ajuda` | mostra a ajuda |

Exemplos:

```
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh | bash -s -- --versao 0.3.0
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh | sudo bash -s -- --modo vps --porta 59262
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.ps1))) -Versao 0.3.0
```

As mesmas escolhas podem vir por variável de ambiente, o que serve à forma `irm ... | iex`:
`BRAIA_MODO`, `BRAIA_VERSAO`, `BRAIA_PORTA`, `BRAIA_SEM_PATH=1`, `BRAIA_REPOSITORIO`. Exemplo:
`$env:BRAIA_VERSAO = '0.3.0'; irm <endereço> | iex`.

## O que aparece no final

Modo local:

```
Braia de testes 0.3.0  |  modo local (primeiro plano)  |  motor Hermes Agent 0.21.7
  iniciando o servidor em http://127.0.0.1:59240 ...
  iniciou com sucesso ..... SIM (respondeu 200 em 3 ms)
  endereco ................ http://127.0.0.1:59240 (somente esta maquina)
  inicio automatico ....... desativado (modo local): ao religar a maquina, rode de novo:  braia
  encerrar ................ Ctrl+C aqui, ou feche esta janela
```

Modo VPS:

```
Braia de testes 0.3.0  |  modo vps (servico do sistema)  |  motor Hermes Agent 0.21.7
  servico ................. braia-testes.service: active
  inicia com a maquina .... sim (enabled, multi-user.target)
  reinicio em falha ....... Restart=always, a cada 5 s
  independe de login ...... sim (unidade do sistema, usuario braia-testes sem sessao de login)
  endereco ................ http://127.0.0.1:59230 (somente esta maquina)
  iniciou com sucesso ..... SIM (respondeu 200 em 4 ms)
  etapa pendente .......... conectar um provedor de IA:  sudo braia servico configurar
Como consultar e operar:
  estado ......... sudo braia servico estado
  registros ...... sudo braia servico registros
  ...
```

"Iniciou com sucesso: SIM" só aparece quando o servidor desta instalação respondeu. Se não iniciar,
o instalador diz o motivo e sai com código diferente de zero.

Na primeira partida o motor é baixado e instalado, o que leva alguns minutos (cerca de 3,5 minutos
no ensaio em Linux). As partidas seguintes levam segundos.

### Etapa pendente: provedor de IA

A Braia inicia sem provedor de IA conectado. Para conectar, use o fluxo do próprio motor:

- modo local: `braia configurar`
- modo VPS: `sudo braia servico configurar` (no Windows, PowerShell como Administrador, sem `sudo`)

O instalador mostra essa etapa pendente e não pede, não recebe e não exibe nenhuma chave.

### Se já existir outro `braia` na máquina

O instalador nunca substitui um comando `braia` que não seja o dele. Nesse caso ele avisa e o
comando desta instalação passa a ser `braia-testes`, que está sempre disponível.

## Modo local no dia a dia

- A Braia roda no terminal em que foi iniciada. **Ctrl+C, fechar a janela ou desligar a máquina
  encerra a sessão**: o servidor e o agendador saem junto.
- **Não há início automático.** Depois de religar a máquina, abra o terminal e rode `braia`.
- Em outra janela: `braia estado`, `braia registros`, `braia conversar`, `braia parar`.
- Uma segunda tentativa de iniciar, com a Braia já em execução, é recusada (código 23): nunca há
  duas.

Pastas do modo local:

| Sistema | Programa e dados | Configuração |
|---|---|---|
| Linux | `~/.local/share/braia-testes` | `~/.config/braia-testes` |
| macOS | `~/Library/Application Support/braia-testes` | dentro da mesma pasta, em `config` |
| Windows | `%LOCALAPPDATA%\braia-testes` | dentro da mesma pasta, em `config` |

No Linux e no macOS os comandos ficam em `~/.local/bin`; se essa pasta não estiver no PATH, o
instalador acrescenta uma linha marcada ao arquivo do seu terminal (`.bashrc`, `.zshrc` ou
`.profile`). No Windows, a pasta `bin` entra no PATH do usuário. A desinstalação desfaz as duas
coisas.

## Modo VPS no dia a dia

O comando é colado **no terminal da máquina remota**. O serviço pertence ao sistema, não à sessão:
fechar o terminal, cair o SSH ou desligar o computador do cliente não o afeta.

| | Linux | macOS | Windows |
|---|---|---|---|
| Serviço | `braia-testes.service` (systemd) | LaunchDaemon `br.com.superbrain.braia-testes` | Windows Service `BraiaTestes` |
| Conta | usuário próprio `braia-testes`, sem login | a conta que chamou o `sudo` (ou `--usuario`) | conta virtual `NT SERVICE\BraiaTestes` |
| Início no boot | sim | sim | sim (automático, atrasado) |
| Reinício em falha | sim, após 5 s | sim | sim (5 s, 5 s e 60 s) |
| Programa | `/opt/braia-testes` | `/usr/local/braia-testes` | `C:\Program Files\braia-testes` |
| Dados | `/var/lib/braia-testes` | `/usr/local/var/braia-testes` | `C:\ProgramData\braia-testes` |
| Configuração | `/etc/braia-testes` | `/usr/local/etc/braia-testes` | `C:\ProgramData\braia-testes\config` |

### Consultar, ver registros, reiniciar e desinstalar

No Linux e no macOS use `sudo`; no Windows, PowerShell como Administrador, sem `sudo`.

| Para | Comando |
|---|---|
| ver o estado | `sudo braia servico estado` |
| ver os registros | `sudo braia servico registros` (ou `sudo braia servico registros 200`) |
| reiniciar | `sudo braia servico reiniciar` |
| parar / iniciar | `sudo braia servico parar` / `sudo braia servico iniciar` |
| obter a credencial de acesso | `sudo braia servico token` (imprime só a credencial; use canal seguro) |
| desinstalar, preservando dados | `sudo braia servico desinstalar --confirmo` |
| desinstalar, apagando tudo | `sudo braia servico desinstalar --apagar-dados --confirmo` |

Comandos nativos equivalentes: `systemctl status braia-testes` e `journalctl -u braia-testes -f`
(Linux); `sudo launchctl print system/br.com.superbrain.braia-testes` (macOS);
`sc.exe query BraiaTestes` ou `Get-Service BraiaTestes` (Windows).

### Confirmar que o serviço independe da sessão

1. Feche o terminal ou a sessão SSH.
2. Conecte de novo e rode `sudo braia servico estado`: o serviço continua ativo e respondendo.
3. Para conferir o início no boot: reinicie o host, conecte e rode o mesmo comando.

No Linux, `systemctl show -p ControlGroup braia-testes` mostra o serviço em `/system.slice`, fora de
qualquer sessão de usuário.

### Porta

O servidor escuta só em `127.0.0.1`. **Se a porta escolhida já estiver em uso por outro programa, o
instalador recusa com o código 22 e não altera nada**; repita com `--porta N`. No Linux, a porta é
ainda restrita por regra de firewall ao root, ao usuário do serviço e aos usuários indicados com
`--permitir-usuario`. No Windows e no macOS não há restrição por usuário: use um host dedicado.

## Reinstalar, atualizar e voltar de versão

Rode o mesmo comando de novo. O instalador reconhece a instalação existente e:

- preserva a configuração, a porta escolhida e a credencial de acesso;
- no modo VPS, reconfigura e reinicia **o mesmo** serviço; nunca cria um segundo;
- no modo local, se a Braia estiver rodando, avisa e não abre outra;
- guarda o executável anterior e o devolve se a versão nova não iniciar.

Para instalar uma versão específica, inclusive uma anterior, use `--versao X.Y.Z` (`-Versao`).

## Erros e códigos de saída

Em qualquer falha o instalador explica o que aconteceu e diz se a instalação anterior foi mantida.

| Código | Significado | A instalação anterior |
|---|---|---|
| 0 | instalou (e iniciou, salvo `--nao-iniciar`) | — |
| 2 | uso incorreto (opção inválida, endereço sem HTTPS) | intacta |
| 10 | falta elevação para o modo VPS | intacta |
| 11 | requisito ausente | intacta |
| 30 | falha de download (versão inexistente, sem acesso, sem rede) | intacta |
| 31 | SHA-256 não confere, ou atestado exigido e ausente | intacta |
| 32 | artefato incompatível (sem executável para a plataforma, arquivo que não roda, versão trocada) | intacta |
| 33 | outra instalação em andamento | intacta |
| 20, 21, 25, 26 | a Braia ou o motor não iniciou, caiu logo após iniciar ou não respondeu | executável anterior restaurado |
| 22 | porta em uso por outro programa | nada foi alterado |
| 23 | a Braia já está em execução | intacta |

## Endereços usados

| Quem | Endereço | Para quê |
|---|---|---|
| você | `raw.githubusercontent.com` | baixar o próprio instalador |
| instalador | `github.com` | executável e `SHA256SUMS.txt` da release (o GitHub redireciona para o armazenamento de arquivos dele; só HTTPS é aceito, inclusive nos redirecionamentos) |
| instalador | `api.github.com` | só com credencial: repositório privado ou release em rascunho |
| `braia`, na primeira partida | `raw.githubusercontent.com/NousResearch/hermes-agent/<commit fixado>` | instalador oficial do motor, conferido por SHA-256 antes de rodar |
| instalador do motor | os endereços que o próprio motor define | código do motor e dependências dele; não são controlados por este repositório |

`BRAIA_URL_BASE` aponta o instalador para um espelho próprio com a mesma estrutura das releases; só
HTTPS é aceito.

## Desinstalar

Pelo comando instalado:

- modo local: `braia desinstalar --confirmo` (acrescente `--apagar-dados` para remover tudo)
- modo VPS: `sudo braia servico desinstalar --confirmo` (idem)

Ou pelo instalador, que também desfaz o PATH:

```
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh | bash -s -- --desinstalar
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.sh | sudo bash -s -- --modo vps --desinstalar
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.ps1))) -Desinstalar
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/main/install.ps1))) -Modo vps -Desinstalar
```

Sem `--apagar-dados` (`-ApagarDados`), a configuração e os dados ficam na máquina e uma nova
instalação os aproveita.
