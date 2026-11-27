# Instalação da Braia

> **Documento do instalador antigo (programa `braia`, até a 0.4.x), que não é mais usado.**
> Desde 27/11/2026 a instalação é a do [README](../README.md): o aplicativo completo, pela página
> de versões, ou o instalador original do Hermes pelo comando de uma linha. As opções e os comandos
> `braia ...` descritos abaixo não existem na instalação atual.

> **Repositório público, release `v0.3.1` publicada como pré-release (decisão da Super Brain em
> 26/11/2026; a `v0.3.0` continua disponível).** Os comandos usam `superbrainpericiaadm/braia` e o branch `main` e funcionam
> sem login no GitHub. As variantes da seção sobre repositório privado, mais abaixo, valem para uma
> versão nova ainda em rascunho ou se o repositório voltar a ser privado.
> Para trocar o endereço, edite `versao.json` e rode `python build/sincronizar-versao.py`.

## Os comandos de uma linha

O comando principal pergunta onde a Braia vai rodar: **LOCAL** (tudo no computador) ou **VPS**
(motor no servidor do cliente; o computador só abre a interface). Cole num terminal comum, **sem**
administrador e **sem** `sudo`.

| Sistema | Onde colar | Comando principal |
|---|---|---|
| Windows | PowerShell comum | `irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1 \| iex` |
| Linux | Terminal, usuário comum | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash` |
| macOS | Terminal, usuário comum | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash` |

Variantes com o modo já escolhido (obrigatórias quando não há terminal interativo):

| Sistema | Modo | O que roda onde | Comando |
|---|---|---|---|
| Windows | LOCAL | tudo no computador | `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -Modo local` |
| Windows | VPS | computador: interface, atalho e túnel SSH; servidor: motor, agendador e dados | `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -Modo vps -Vps usuario@endereco` |
| Linux e macOS | LOCAL | tudo no computador | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash -s -- --modo local` |
| Linux e macOS | VPS | computador: interface, atalho e túnel SSH; servidor: motor, agendador e dados | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash -s -- --modo vps --vps usuario@endereco` |

No Windows, cole no **PowerShell**, não no Prompt de Comando (`cmd`). A forma `irm ... | iex` não
aceita parâmetros; por isso as variantes usam a outra forma.

A pergunta é lida do terminal (`/dev/tty` no Linux e no macOS, o console no Windows), nunca do
mesmo canal que traz o script. Sem terminal interativo e sem `--modo`, o instalador mantém o modo já
instalado; se não houver instalação, termina com o código 2 e mostra as variantes acima.

### Modo servidor (direto na máquina que vai hospedar)

É o que até a 0.3.x se chamava "modo VPS": instala a Braia como serviço do sistema **na máquina em
que o comando é colado**. O modo VPS de agora faz isso por você, pelo SSH, a partir do seu
computador; o comando abaixo continua disponível para quem prefere instalar direto no servidor, e é
o caminho para servidores macOS e Windows.

| Sistema | Onde colar | Comando |
|---|---|---|
| Linux e macOS | Terminal da máquina remota, usuário com `sudo` | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| sudo bash -s -- --modo servidor` |
| Windows | PowerShell **como Administrador**, na máquina remota | `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -Modo servidor` |

Quem repete o comando antigo (`--modo vps` com `sudo`) num servidor que já tem a Braia recebe a
orientação do novo nome, com código 2, sem que nada seja alterado.

## Repositório privado ou release em rascunho

Os endereços acima só respondem com o repositório público e a release publicada (situação atual da
`v0.3.1`). Fora disso, quem instala precisa de acesso de leitura ao repositório. Nenhuma das formas abaixo põe o token na linha
de comando, na tela ou em registro.

**Com o GitHub CLI autenticado** (`gh auth login`), no usuário que vai instalar:

```
# Linux e macOS, computador do cliente (acrescente  bash -s -- --modo local  ou  --modo vps --vps usuario@endereco)
gh api -H "Accept: application/vnd.github.raw" repos/superbrainpericiaadm/braia/contents/install.sh | bash

# Linux e macOS, modo servidor (o root não tem o login do gh; a credencial vai pelo ambiente)
export GH_TOKEN="$(gh auth token)"
gh api -H "Accept: application/vnd.github.raw" repos/superbrainpericiaadm/braia/contents/install.sh | sudo --preserve-env=GH_TOKEN bash -s -- --modo servidor
```

```
# Windows, computador do cliente (PowerShell comum; a forma com -Modo e a de baixo, sem o -Modo servidor)
gh api -H "Accept: application/vnd.github.raw" repos/superbrainpericiaadm/braia/contents/install.ps1 | Out-String | iex

# Windows, modo servidor (PowerShell como Administrador)
& ([scriptblock]::Create((gh api -H "Accept: application/vnd.github.raw" repos/superbrainpericiaadm/braia/contents/install.ps1 | Out-String))) -Modo servidor
```

**Sem o GitHub CLI**, com um token só de leitura (token de acesso refinado, permissão *Contents:
Read-only* neste repositório):

```
read -rs GH_TOKEN && export GH_TOKEN      # cole o token e aperte Enter; ele não aparece na tela
printf 'header = "Authorization: Bearer %s"\n' "$GH_TOKEN" | curl -fsSL --config - -H "Accept: application/vnd.github.raw" https://api.github.com/repos/superbrainpericiaadm/braia/contents/install.sh | sudo --preserve-env=GH_TOKEN bash -s -- --modo servidor
```

O instalador reconhece `BRAIA_GITHUB_TOKEN`, `GH_TOKEN` ou `GITHUB_TOKEN` e baixa o executável pela
API do GitHub, inclusive de uma release em rascunho. Sem variável, usa o `gh` autenticado, se houver.
Ao terminar, apague a variável (`unset GH_TOKEN`; no PowerShell, `Remove-Item Env:GH_TOKEN`).

**Versão ainda em rascunho, num ramo** (caso da 0.4.0 enquanto não for publicada): o instalador tem
de ser lido do ramo, porque o do `main` instala a versão publicada. Só quem tem permissão de escrita
no repositório enxerga uma release em rascunho.

```
# Windows (PowerShell comum), com o gh autenticado
$env:GH_TOKEN = (gh auth token)
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/v0.4.0/install.ps1))) -Modo local
Remove-Item Env:GH_TOKEN

# Linux e macOS, com o gh autenticado
gh api -H "Accept: application/vnd.github.raw" "repos/superbrainpericiaadm/braia/contents/install.sh?ref=v0.4.0" | bash -s -- --modo local
```

> Estas variantes foram exercitadas contra um servidor de teste que imita a API do GitHub (rascunho,
> credencial pelo ambiente, `sudo --preserve-env`) e, na 0.4.0, contra o GitHub real com as releases
> em rascunho: pelo `gh` autenticado (Linux, macOS e Windows, em máquina limpa) e pela credencial no
> ambiente (Windows, em máquina real). As formas com `sudo --preserve-env` e com o token colado por
> `read -rs` **não** foram exercitadas contra o GitHub real.

## Requisitos

| | Requisito |
|---|---|
| Linux | x64 ou ARM64 com glibc (Ubuntu, Debian, Fedora e semelhantes; Alpine/musl é recusado). `curl` e um programa de SHA-256 (`sha256sum`, `shasum` ou `openssl`). Para o motor: `bash`, `git`, a biblioteca `libatomic1` (`libatomic` no Fedora/RHEL; já vem na maioria das instalações) e 6 GB livres. No modo servidor: systemd e `nftables` (o instalador instala `git` e `nftables` se faltarem, salvo com `--sem-pacotes`). No modo VPS, o que faltar no servidor (`git`, `nftables`, `curl`, `libatomic1`) é instalado pelo SSH. |
| macOS | Apple Silicon (verificado no macOS 15). `curl` e `shasum` já vêm no sistema. Para o motor: `git` (Xcode Command Line Tools) e 6 GB livres. No macOS com processador Intel o executável da Braia roda, mas o motor desta versão não instala: o modo LOCAL não funciona lá e o instalador explica o motivo. |
| Windows | Windows 11 x64 (verificado), com Windows PowerShell 5.1 ou mais novo e 6 GB livres. No Windows ARM64 o motor e o atalho funcionam, sem a interface de mesa. O Windows 10 não foi verificado nesta versão. |

A situação verificada de cada sistema está em [AUDITORIA-0.4.0.md](AUDITORIA-0.4.0.md).

O instalador confere o que consegue antes de alterar a máquina e, se faltar algo, sai com o código
11 dizendo o que falta.

## Opções

| Linux e macOS (depois de `bash -s --`) | Windows | Para quê |
|---|---|---|
| `--modo local\|vps\|servidor` | `-Modo local\|vps\|servidor` | onde a Braia roda (sem a opção: pergunta) |
| `--vps usuario@endereco[:porta]` | `-Vps usuario@endereco[:porta]` | modo VPS: o servidor do cliente, pelo SSH do computador (aceita apelido do `~/.ssh/config`) |
| `--porta-remota N` | `-PortaRemota N` | modo VPS: porta do serviço no servidor (padrão 59230; só `127.0.0.1`) |
| `--sim` | `-Sim` | modo VPS: confirma a instalação no servidor mostrado, sem perguntar |
| `--primeiro-plano` | `-PrimeiroPlano` | modo LOCAL: roda preso ao terminal, como até a 0.3.x (sem atalho nem interface) |
| `--sem-app` | `-SemApp` | não instala o aplicativo de mesa |
| `--sem-atalho` | `-SemAtalho` | não cria o atalho |
| `--versao X.Y.Z` | `-Versao X.Y.Z` | instala uma versão específica |
| `--porta N` | `-Porta N` | porta local do servidor (padrão: 59240 no LOCAL, 59230 no servidor) |
| `--nao-iniciar` | `-NaoIniciar` | instala sem iniciar (LOCAL e VPS) ou sem registrar o serviço (servidor) |
| `--enxuto` | `-Enxuto` | motor sem navegador automatizado e sem controle do computador |
| `--sha256 HEX` | `-Sha256 HEX` | exige este SHA-256 para o executável |
| `--exigir-atestado` | `-ExigirAtestado` | exige o atestado de procedência do GitHub (precisa do `gh` autenticado) |
| `--sem-path` | `-SemPath` | não mexe no PATH (LOCAL e VPS) |
| `--permitir-usuario U` | — | servidor Linux: outro usuário do sistema que também pode usar a porta |
| `--usuario U` | — | servidor macOS: conta que roda o serviço (padrão: quem chamou o `sudo`) |
| `--sem-pacotes` | — | servidor Linux: não instala pacotes do sistema que faltarem |
| `--desinstalar [--apagar-dados]` | `-Desinstalar [-ApagarDados]` | remove a Braia desta máquina (sem `--modo`: o modo instalado) |
| `--ajuda` | `-Ajuda` | mostra a ajuda |

Exemplos:

```
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh | bash -s -- --versao 0.3.0
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh | sudo bash -s -- --modo servidor --porta 59262
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -Versao 0.3.0
```

As mesmas escolhas podem vir por variável de ambiente, o que serve à forma `irm ... | iex`:
`BRAIA_MODO`, `BRAIA_VPS`, `BRAIA_VERSAO`, `BRAIA_PORTA`, `BRAIA_SEM_PATH=1`, `BRAIA_SEM_APP=1`,
`BRAIA_NAO_INTERATIVO=1`, `BRAIA_PRIMEIRO_PLANO=1`, `BRAIA_REPOSITORIO`. Exemplo:
`$env:BRAIA_VERSAO = '0.3.0'; irm <endereço> | iex`.

## O que aparece no final

Modo LOCAL:

```
Braia 0.4.0  |  modo LOCAL (tudo neste computador)  |  motor Hermes Agent 0.21.7
  aplicativo de mesa ...... instalado (...)
  atalho .................. C:\Users\...\Desktop\Braia.lnk
  motor ................... em execucao em segundo plano (http://127.0.0.1:59240, somente este computador)
  provedor de IA .......... NAO conectado (sem ele a Braia abre, mas nao responde)

Braia 0.4.0 instalada | modo LOCAL | iniciou com sucesso: SIM | interface: ABERTA | provedor de IA: PENDENTE
  onde roda ............... tudo neste computador; com ele desligado ou suspenso, nada roda, e ao abrir de novo continua do que ficou gravado
  abrir ................... atalho "Braia", ou:  braia abrir
  parar ................... braia parar     (fechar a janela NAO para o motor: as tarefas continuam ate voce parar ou desligar)
```

Modo VPS (no computador do cliente):

```
Braia 0.4.0  |  modo VPS (este computador e o ponto de acesso)  |  motor Hermes Agent 0.21.7
  servidor ................ usuario@endereco (porta SSH 22)
  o que ha la ............. <nome do servidor>: linux x64, glibc 2.39, systemd sim, ...
  ...
Braia 0.4.0 instalada | modo VPS | iniciou com sucesso: SIM | interface: ABERTA | provedor de IA: PENDENTE
  onde roda ............... motor, agendador, filas e dados no servidor usuario@endereco; neste computador, so a interface e o tunel SSH
  parar ................... braia parar     (fecha so o tunel; no servidor nada para)
  servidor ................ braia vps estado | registros | reiniciar
```

"Interface: ABERTA" só aparece quando o aplicativo de mesa abriu **e** carregou a conexão desta
instalação. Onde não há aplicativo de mesa da Braia para o sistema, a linha diz `NAO DISPONIVEL
para <sistema>-<arquitetura>` e nenhum painel genérico é aberto no lugar. "Provedor de IA:
conectado" quer dizer que há um provedor configurado; a resposta da IA só é dada como certa depois
de uma conversa de verdade.

Modo servidor:

```
Braia 0.3.0  |  modo servidor (servico do sistema)  |  motor Hermes Agent 0.21.7
  servico ................. braia.service: active
  inicia com a maquina .... sim (enabled, multi-user.target)
  reinicio em falha ....... Restart=always, a cada 5 s
  independe de login ...... sim (unidade do sistema, usuario braia sem sessao de login)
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

- modos LOCAL e VPS: `braia configurar` (no VPS, o fluxo roda no servidor, pelo SSH)
- modo servidor: `sudo braia servico configurar` (no Windows, PowerShell como Administrador, sem `sudo`)

O instalador mostra essa etapa pendente e não pede, não recebe e não exibe nenhuma chave.

### Se já existir outro `braia` na máquina

O instalador nunca substitui um comando `braia` que não seja o dele. Nesse caso ele avisa e o
comando desta instalação passa a ser `braia`, que está sempre disponível.

## Modo LOCAL no dia a dia

- O motor roda em segundo plano, sem terminal aberto. **Fechar a janela da interface não o para**:
  as tarefas continuam até `braia parar`, o atalho "Braia - Parar" ou o desligamento do computador.
- **Não há início automático.** Depois de religar, use o atalho "Braia" (ou `braia abrir`): ele
  inicia o motor, espera responder e abre a interface. Com tudo já no ar, só traz a interface.
- `braia parar` encerra o motor e tudo o que ele iniciou (servidor, agendador e os processos
  filhos), e só o que é desta instalação. A janela da interface, se estiver aberta, fica (sem
  conexão) até ser fechada; `braia app fechar` fecha só ela, sem tocar no motor.
- Atualizar o aplicativo de mesa e desinstalar fecham a interface desta instalação antes de
  trocar ou remover os arquivos dela. Abrir a Braia com o aplicativo já aberto em outra conexão
  (depois de trocar de modo, por exemplo) fecha e reabre o aplicativo na conexão certa.
- `braia estado` mostra se está rodando, em que porta, o modo e, se a sessão anterior não encerrou
  normalmente, a anotação da queda. `braia recuperacao` explica o que acontece com o que estava em
  andamento: conversas e histórico gravados ficam; uma execução agendada interrompida **não** é
  repetida sozinha; agendamentos recorrentes perdidos rodam uma vez na volta; os de horário único
  com mais de dois minutos de atraso não rodam.
- Nada deste modo roda em outro lugar: com o computador desligado ou suspenso, nenhuma tarefa
  desta instalação é executada.
- `--primeiro-plano` (`-PrimeiroPlano`) mantém o comportamento da 0.3.x: a Braia presa ao
  terminal, encerrando com Ctrl+C ou ao fechar a janela.
- Uma segunda tentativa de iniciar, com a Braia já em execução, é recusada (código 23): nunca há
  duas.

Pastas do modo local:

| Sistema | Programa e dados | Configuração |
|---|---|---|
| Linux | `~/.local/share/braia` | `~/.config/braia` |
| macOS | `~/Library/Application Support/braia` | dentro da mesma pasta, em `config` |
| Windows | `%LOCALAPPDATA%\braia` | dentro da mesma pasta, em `config` |

No Linux e no macOS os comandos ficam em `~/.local/bin`; se essa pasta não estiver no PATH, o
instalador acrescenta uma linha marcada ao arquivo do seu terminal (`.bashrc`, `.zshrc` ou
`.profile`). No Windows, a pasta `bin` entra no PATH do usuário. A desinstalação desfaz as duas
coisas.

## Modo VPS no dia a dia (computador do cliente)

O computador é o ponto de acesso. O motor, o agendador, as filas e os dados ficam no servidor, num
serviço do sistema que inicia com o servidor e reinicia em caso de falha (ver "Modo servidor no dia
a dia"). **Fechar a interface, fechar o túnel, perder a internet ou desligar o computador não para
nada no servidor.**

| Comando no computador | O que faz |
|---|---|
| `braia abrir` (ou o atalho) | abre o túnel SSH se preciso, confere que o servidor respondeu por ele e abre a interface |
| `braia estado` | modo, servidor de destino, se o túnel está no ar e o estado do serviço lido no servidor |
| `braia parar` | fecha só o túnel deste computador |
| `braia vps estado`, `braia vps registros [N]`, `braia vps reiniciar` | estado, registros e reinício do serviço, pelo SSH |
| `braia configurar` | fluxo do provedor de IA, executado no servidor |
| `braia vps conectar --destino usuario@endereco` | conecta a outro servidor (ou reinstala neste) |
| `braia vps desconectar` | fecha o túnel deste computador; o servidor fica como está |
| `braia vps remover-servidor --confirmo [--apagar-dados]` | remove o serviço do servidor |
| `braia motor -- <comando do motor>` | executa o comando do motor no servidor (por exemplo `braia motor -- cron list`) |

Como funciona a conexão:

- O SSH é o do seu computador (`ssh`, ou `ssh.exe` do Windows), com as suas chaves, o seu
  `~/.ssh/config` e a sua confirmação de servidor conhecido. Nada do servidor vem embutido.
- Antes de qualquer mudança o instalador mostra servidor, usuário, porta e o que será feito, e
  pede confirmação. O executável enviado é o da mesma release, conferido por SHA-256 no servidor.
- No servidor, o comando publicado por esta instalação é `braia` (por exemplo
  `sudo braia servico estado`). O nome curto `braia` não é ligado lá, para não passar na
  frente de um comando de mesmo nome de outro usuário do servidor.
- A elevação no servidor é a do seu usuário (root, `sudo` sem senha ou `sudo` com senha digitada no
  terminal). Só a etapa de instalar o serviço usa elevação.
- A credencial de acesso do serviço é lida no servidor e gravada no computador num arquivo só do
  seu usuário (`config/vps.env`); não aparece na tela nem em registro.
- O serviço escuta só em `127.0.0.1` do servidor. Nenhuma porta é aberta para a internet; o túnel
  liga uma porta local do computador (padrão 59250) a ela. Se a porta local estiver ocupada, outra é
  escolhida.
- O túnel se refaz sozinho quando a rede volta. Ao reconectar, a interface mostra de novo as
  tarefas e o histórico, que estão no servidor.
- Tarefas que dependem de arquivos ou dispositivos do seu computador não os enxergam: no modo VPS
  elas rodam no servidor e veem os arquivos do servidor.

Clientes Windows, Linux e macOS usam o mesmo servidor Linux. Servidores macOS e Windows existem
pelo modo servidor (comando colado na própria máquina) e não são instalados pelo SSH.

## Modo servidor no dia a dia

O comando é colado **no terminal da máquina remota**. O serviço pertence ao sistema, não à sessão:
fechar o terminal, cair o SSH ou desligar o computador do cliente não o afeta.

| | Linux | macOS | Windows |
|---|---|---|---|
| Serviço | `braia.service` (systemd) | LaunchDaemon `br.com.superbrain.braia` | Windows Service `Braia` |
| Conta | usuário próprio `braia`, sem login | a conta que chamou o `sudo` (ou `--usuario`) | conta virtual `NT SERVICE\Braia` |
| Início no boot | sim | sim | sim (automático, atrasado) |
| Reinício em falha | sim, após 5 s | sim | sim (5 s, 5 s e 60 s) |
| Programa | `/opt/braia` | `/usr/local/braia` | `C:\Program Files\braia` |
| Dados | `/var/lib/braia` | `/usr/local/var/braia` | `C:\ProgramData\braia` |
| Configuração | `/etc/braia` | `/usr/local/etc/braia` | `C:\ProgramData\braia\config` |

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

Comandos nativos equivalentes: `systemctl status braia` e `journalctl -u braia -f`
(Linux); `sudo launchctl print system/br.com.superbrain.braia` (macOS);
`sc.exe query Braia` ou `Get-Service Braia` (Windows).

### Confirmar que o serviço independe da sessão

1. Feche o terminal ou a sessão SSH.
2. Conecte de novo e rode `sudo braia servico estado`: o serviço continua ativo e respondendo.
3. Para conferir o início no boot: reinicie o host, conecte e rode o mesmo comando.

No Linux, `systemctl show -p ControlGroup braia` mostra o serviço em `/system.slice`, fora de
qualquer sessão de usuário.

### Porta

O servidor escuta só em `127.0.0.1`. **Se a porta escolhida já estiver em uso por outro programa, o
instalador recusa com o código 22 e não altera nada**; repita com `--porta N`. No Linux, a porta é
ainda restrita por regra de firewall ao root, ao usuário do serviço e aos usuários indicados com
`--permitir-usuario`. No Windows e no macOS não há restrição por usuário: use um host dedicado.

## Reinstalar, atualizar e voltar de versão

Rode o mesmo comando de novo. O instalador reconhece a instalação existente e:

- preserva a configuração, a porta escolhida e a credencial de acesso;
- no modo servidor, reconfigura e reinicia **o mesmo** serviço; nunca cria um segundo;
- sem `--modo`, mantém o modo instalado; o atalho e a conexão da interface são refeitos, não duplicados;
- no modo LOCAL, se a Braia estiver rodando, avisa e não abre outra (para usar a versão nova: `braia parar` e `braia abrir`);
- no modo VPS, reabre o túnel com o executável novo; no servidor nada é parado;
- guarda o executável anterior e o devolve se a versão nova não iniciar.

Para instalar uma versão específica, inclusive uma anterior, use `--versao X.Y.Z` (`-Versao`).

## Erros e códigos de saída

Em qualquer falha o instalador explica o que aconteceu e diz se a instalação anterior foi mantida.

| Código | Significado | A instalação anterior |
|---|---|---|
| 0 | instalou (e iniciou, salvo `--nao-iniciar`) | — |
| 2 | uso incorreto (opção inválida, endereço sem HTTPS, modo não informado sem terminal, destino SSH inválido) | intacta |
| 10 | falta elevação para o modo servidor | intacta |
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

- modos LOCAL e VPS (no computador): `braia desinstalar --confirmo` (acrescente `--apagar-dados` para remover tudo); sai também o atalho, o aplicativo de mesa e, no VPS, o túnel. O servidor não é tocado: para removê-lo, `braia vps remover-servidor --confirmo` antes de desinstalar
- modo servidor: `sudo braia servico desinstalar --confirmo` (idem)

Ou pelo instalador, que também desfaz o PATH:

```
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh | bash -s -- --desinstalar
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh | sudo bash -s -- --modo servidor --desinstalar
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -Desinstalar
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -Modo servidor -Desinstalar
```

Sem `--apagar-dados` (`-ApagarDados`), a configuração e os dados ficam na máquina e uma nova
instalação os aproveita.
