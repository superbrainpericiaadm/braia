# Registro de auditoria — versão 0.4.0 (26/11/2026)

Critério usado em todo o documento: **compilar não prova instalação; processo vivo, porta aberta ou
HTTP 200 não provam que a Braia funciona.** Cada linha abaixo diz o que foi executado, onde, com
qual executável e o que foi observado. As situações são três: **APROVADO**, **FALHOU** e
**NÃO EXECUTADO** (com o motivo). O registro da 0.3.x continua em [AUDITORIA.md](AUDITORIA.md).

## Classificação final: PARCIAL

O que foi pedido está implementado e foi demonstrado com o motor de verdade (Hermes Agent 0.21.7) e
com a interface de mesa de verdade em **Windows x64, Linux x64, Linux ARM64 e macOS Apple Silicon**,
nos modos LOCAL e VPS. A entrega não é "concluída" por cinco razões, todas detalhadas adiante:

1. **Nada foi publicado.** As releases `v0.4.0` e `app-0.3.0` são rascunhos e o `main` continua na
   0.3.1. Publicar é decisão de uma pessoa; tudo está pronto para revisão.
2. **macOS com processador Intel, modo LOCAL: FALHOU.** O motor 0.21.7 não instala nesse sistema.
3. **A interação real com a IA não foi executada**: não havia credencial de teste de nenhum provedor.
4. **Sem assinatura de código e sem notarização**: não havia certificado nem conta de desenvolvedor.
5. Há combinações **não executadas** (lista em [Pendências e limites](#pendências-e-limites)).

## Situação de publicação

| Item | Situação em 26/11/2026 |
|---|---|
| Ramo `v0.4.0` | enviado ao GitHub, **não mesclado**. Executáveis compilados do commit `6b42c7b`; a cabeça do ramo tem só documentação a mais |
| Release `v0.4.0` | **rascunho** (pré-release), 8 arquivos; sem login, os endereços dos arquivos devolvem 404 (conferido) |
| Release `app-0.3.0` (aplicativo de mesa) | **rascunho**, commit `6630ed9`, 13 arquivos |
| `main` | inalterado em `c98139c`; os comandos públicos continuam instalando a **0.3.1** |
| Visibilidade do repositório | pública, inalterada |

Ordem para publicar, quando houver o aceite (nenhum passo foi executado):

```
gh release edit app-0.3.0 --repo superbrainpericiaadm/braia-testes --draft=false --prerelease
gh release edit v0.4.0    --repo superbrainpericiaadm/braia-testes --draft=false --prerelease
# conferir sem login que os arquivos das duas releases respondem 200 e só então:
git push origin v0.4.0:main        # avanço simples (o ramo descende do main); nunca com --force
```

Enquanto o `main` não avançar, a 0.4.0 só é instalada pelas variantes de rascunho de
[INSTALACAO.md](INSTALACAO.md#repositório-privado-ou-release-em-rascunho). Não há janela em que o
comando público aponte para uma versão indisponível: o `main` só muda depois das releases.

## Resumo por sistema, arquitetura e modo

| Sistema | Arquitetura | Modo | Situação | Ambiente | Evidência |
|---|---|---|---|---|---|
| Windows 11 | x64 | LOCAL | **APROVADO** | máquina real (A); máquina limpa: Windows Server 2025 (C) | [4](#4-windows-11-de-verdade-ambiente-a), [3](#3-windows-em-máquina-limpa) |
| Windows 11 | x64 | VPS (computador do cliente) | **APROVADO** | máquina real (A) ligada ao servidor real (B) | [4](#4-windows-11-de-verdade-ambiente-a), [5](#5-servidor-de-verdade-ambiente-b) |
| Windows 11 | ARM64 | LOCAL, sem a interface (comando, motor, atalho, parada, reinstalação, desinstalação) | **APROVADO** | executor limpo (C) | [3](#3-windows-em-máquina-limpa) |
| Windows 11 | ARM64 | LOCAL, interface de mesa | **NÃO EXECUTADO** | — | não existe pacote do aplicativo para Windows ARM64 |
| Windows 11 | ARM64 | VPS | **NÃO EXECUTADO** | — | sem o aplicativo de mesa, não há interface a abrir |
| Windows 10 | x64 | LOCAL e VPS | **NÃO EXECUTADO** | — | nenhuma máquina com Windows 10 disponível |
| Linux (Ubuntu 24.04) | x64 | LOCAL | **APROVADO** | executor limpo (C) | [2](#2-computador-do-cliente-em-máquina-limpa-linux-e-macos) |
| Linux (Ubuntu 24.04) | x64 | VPS (cliente e servidor) | **APROVADO** | executor limpo (C); servidor real (B) | [2](#2-computador-do-cliente-em-máquina-limpa-linux-e-macos), [5](#5-servidor-de-verdade-ambiente-b) |
| Linux (Ubuntu 24.04) | ARM64 | LOCAL | **APROVADO** | executor limpo (C) | [2](#2-computador-do-cliente-em-máquina-limpa-linux-e-macos) |
| Linux (Ubuntu 24.04) | ARM64 | VPS (cliente e servidor) | **APROVADO** | executor limpo (C) | [2](#2-computador-do-cliente-em-máquina-limpa-linux-e-macos) |
| macOS 15 | ARM64 (Apple Silicon) | LOCAL | **APROVADO** | executor limpo (C) | [2](#2-computador-do-cliente-em-máquina-limpa-linux-e-macos) |
| macOS 15 | ARM64 | VPS (computador do cliente) | **NÃO EXECUTADO** | — | o roteiro de prova só exercita o modo VPS no Linux |
| macOS 15 | x64 (Intel) | LOCAL | **FALHOU** | executor limpo (C) | o motor não instala; ver [2](#2-computador-do-cliente-em-máquina-limpa-linux-e-macos) |
| macOS 15 | x64 (Intel) | VPS (computador do cliente) | **NÃO EXECUTADO** | — | seria a alternativa para esse sistema; não foi provada |
| Servidor Linux com systemd | x64 | serviço (destino do modo VPS) | **APROVADO** | servidor real (B), executor (C) e host mínimo descartável (D) | [5](#5-servidor-de-verdade-ambiente-b), [6](#6-reinício-do-host-em-host-descartável) |
| Servidor Linux com systemd | ARM64 | serviço | **APROVADO** | executor (C) | [2](#2-computador-do-cliente-em-máquina-limpa-linux-e-macos) |
| Servidor macOS (LaunchDaemon) | x64 e ARM64 | serviço | adaptador **APROVADO com motor simulado**; motor real **NÃO EXECUTADO** | executor (C) | [1](#1-build-testes-de-unidade-e-bancadas) |
| Servidor Windows (Windows Service) | x64 e ARM64 | serviço | adaptador **APROVADO com motor simulado**; motor real **NÃO EXECUTADO** | executor (C) | [1](#1-build-testes-de-unidade-e-bancadas) |

Suporte anunciado nesta versão, com base nessa tabela: **Windows 11 x64, Linux x64 e ARM64 (glibc,
com área de trabalho) e macOS Apple Silicon** no computador do cliente; **Linux com systemd, x64 e
ARM64**, como servidor do modo VPS. Windows ARM64, macOS Intel, Windows 10 e servidores que não são
Linux **não são anunciados**.

## Ambientes

| | Ambiente | Observações |
|---|---|---|
| A | Windows 11 Home (10.0.26200), x64, Windows PowerShell 5.1, sessão sem administrador | máquina de trabalho do responsável, com a Braia de testes 0.3.1 instalada antes desta rodada e outras instalações do Hermes que não podiam ser tocadas |
| B | Servidor de testes: Ubuntu 26.04.1, x64, glibc 2.43, systemd, acesso root por chave SSH | hospeda outras instâncias, que não podiam ser tocadas; porta do serviço de teste escolhida à mão (59262); **reinício do host não autorizado** |
| C | Executores do GitHub Actions: `ubuntu-24.04` (Ubuntu 24.04.5), `ubuntu-24.04-arm`, `macos-15` (macOS 15.8, ARM64), `macos-15-intel` (macOS 15.7), `windows-2025` (10.0.26100), `windows-11-arm` (10.0.26200) | máquinas limpas e descartáveis; no Linux, tela virtual (Xvfb) para a interface |
| D | Host mínimo descartável: contêiner Ubuntu 24.04 com o systemd como processo 1, criado e destruído pelo roteiro | sem `git`, `nftables`, `curl` nem `libatomic1`; é onde o reinício foi exercitado |

As máquinas virtuais usadas na homologação anterior não existem mais (foram apagadas a pedido do
responsável antes desta rodada); por isso não há prova em Windows 10, Fedora ou Linux Mint.

## Versão, commit e artefatos

Braia de testes **0.4.0**, canal de testes, motor **Hermes Agent 0.21.7** (commit
`71d34bad1045610252eda02ee79549436896e784`, fixado). Executáveis compilados no GitHub Actions
(execução 45907682729) a partir do commit `6b42c7beb5556013c509a5af884563aebf003851`, cada um no executor nativo do
sistema e da arquitetura dele. O `manifesto.json` da release registra versão, commit, motor e os
SHA-256; os instaladores conferem o SHA-256 antes de executar qualquer arquivo baixado.

| Arquivo (release `v0.4.0`, **rascunho**) | SHA-256 |
|---|---|
| `braia-0.4.0-windows-x64.exe` | `971f02ab46c1ae5261d6533d32858857ac68fba4fc5f20b8b08876b8743ba510` |
| `braia-0.4.0-windows-arm64.exe` | `7652d4a9058bd442de36afaaabe04b9e83e11446edef939b51f55b38827d5282` |
| `braia-0.4.0-linux-x64` | `0b87a78ff123794792d6c6870ce1febaa9b354bc2f2f598b66ca303b6a422d6f` |
| `braia-0.4.0-linux-arm64` | `50da5d1c5b6644445b34068f9f83bed378af42036cd903c670e7375d61482c26` |
| `braia-0.4.0-macos-arm64` | `d460b21bd0889f2b92b94532d39511cf43cc56e452c8480b28b55e0bd4c52f63` |
| `braia-0.4.0-macos-x64` | `14c9b27c860739ff2e1bc10676c0bd5459c9fc1483f5bd445b45b02f303e2b05` |

Aplicativo de mesa (release `app-0.3.0`, **rascunho**, commit `6630ed9`), o que o instalador usa:

| Arquivo | SHA-256 |
|---|---|
| `Braia-Testes-0.3.0-windows-x64-instalador.exe` | `b1a11d85a115ea406c2194e8b217db5f094b58ca01a74c654e9fc51e1fd8295c` |
| `Braia-Testes-0.3.0-linux-x64.AppImage` | `956def0f1fe9b8cb2c3179abdc94a4233a19d7bff875e3ebe45362cf8eb36e06` |
| `Braia-Testes-0.3.0-linux-arm64.AppImage` | `91bf04deda7c3044c007ed5d1d41dbb4d9d8651b1a2238da01ccd16233eba184` |
| `Braia-Testes-0.3.0-macos-arm64.zip` | `afaafb37f328d9e9e85444efd05fb4c9349f973d22933b5cca50e882fe0ab4a3` |
| `Braia-Testes-0.3.0-macos-x64.zip` | `55abe040bb9605d58abd4d0cc79eb40656a91a1e4610bb6bab7b21b2145b37a5` |

A release do aplicativo tem ainda `.deb`, `.rpm` e `.dmg`, que o instalador não usa e que **não
foram executados** nesta rodada. Não existe pacote do aplicativo para Windows ARM64.

Endereços conferidos **sem login** em 26/11/2026:

| Endereço | Resposta |
|---|---|
| `raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh` e `install.ps1` | 200 (embutem a 0.3.1) |
| `raw.githubusercontent.com/superbrainpericiaadm/braia-testes/v0.4.0/install.sh` e `install.ps1` | 200 (embutem a 0.4.0) |
| arquivos da release `v0.3.1` | 200 |
| arquivos das releases `v0.4.0` e `app-0.3.0` | **404** — rascunhos: preparados, não publicados |

## Comandos executados

Os comandos do cliente são os do [README](../README.md#os-comandos). Como as releases ainda são
rascunho, as provas usaram o `install.sh`/`install.ps1` **do ramo `v0.4.0`** e uma credencial de
leitura do GitHub só no ambiente (nunca na linha de comando nem nos registros):

```
# Linux e macOS (executores limpos): o texto do instalador entra pelo canal, como no comando publicado
<install.sh do ramo v0.4.0> | bash -s -- --modo local
<install.sh do ramo v0.4.0> | bash -s -- --modo vps --vps <usuario>@127.0.0.1 --porta-remota 59262 --sim

# Windows (máquina real e executores limpos)
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/v0.4.0/install.ps1))) -Modo local
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia-testes/v0.4.0/install.ps1))) -Modo vps -Vps <servidor de testes> -PortaRemota 59262 -Sim
```

Depois da publicação, os mesmos comandos passam a valer com `main` no lugar de `v0.4.0` e sem
credencial. Isso **não foi executado** (depende da publicação).

## O que foi executado e o que foi observado

### 1. Build, testes de unidade e bancadas

GitHub Actions, fluxo `braia-release.yml`, execução 45907682729, commit `6b42c7b`: seis
plataformas, cada uma no executor nativo. Bancadas com o **motor simulado** (um programa de teste no
lugar do Hermes Agent): exercitam o instalador e o serviço, não o motor.

| Plataforma | Testes de unidade | Bancada do instalador | Bancada do serviço |
|---|---|---|---|
| Linux x64 | 77, todos passaram (2 pulados) | 157 de 157 | 74 de 74 (systemd) |
| Linux ARM64 | 77, todos passaram (2 pulados) | 157 de 157 | 74 de 74 (systemd) |
| macOS ARM64 | 77, todos passaram (2 pulados) | 155 de 155 | 64 de 64 (LaunchDaemon) |
| macOS x64 | 77, todos passaram (2 pulados) | 155 de 155 | 64 de 64 (LaunchDaemon) |
| Windows x64 | 77, todos passaram (3 pulados) | 165 de 165 (1 pulado) | 65 de 65 (Windows Service) |
| Windows ARM64 | 77, todos passaram (3 pulados) | 165 de 165 (1 pulado) | 65 de 65 (Windows Service) |

Os testes pulados são os que só valem no outro sistema (POSIX no Windows e vice-versa). A bancada
do instalador cobre, em cada plataforma:

- instalação limpa pelo comando de uma linha e reinstalação da mesma versão, sem processo duplicado;
- **atualização** de uma versão anterior com a configuração e a credencial preservadas;
- **porta ocupada** por outro programa: recusada (código 22), com a orientação de escolher outra;
- **falha de download** (versão que não existe; rascunho sem credencial): código 30, instalação anterior intacta;
- **arquivo adulterado** e `--sha256` divergente: falha de integridade (código 31), instalação anterior intacta;
- **artefato incompatível** (release sem executável para a plataforma; arquivo que não é executável dela; executável que se identifica como outra versão): código 32, instalação anterior intacta;
- **retorno**: quando a versão nova não inicia, o executável anterior é restaurado e isso é informado;
- outro `braia` já existente no PATH não é substituído;
- **desinstalação** preservando os dados e desinstalação apagando os dados.

O corte no meio da transferência não foi simulado à parte: o executável é baixado para uma pasta
temporária e só substitui o instalado depois de o SHA-256 conferir, de modo que um arquivo truncado
cai na mesma verificação exercitada com o arquivo adulterado. A interrupção real observada nesta
rodada foi a do SSH, no modo VPS ([seção 4](#4-windows-11-de-verdade-ambiente-a)).

### 2. Computador do cliente em máquina limpa: Linux e macOS

Fluxo `braia-prova-cliente.yml`, execução 45908875741, roteiro `testes/provar-release.sh`, com
os executáveis do rascunho (commit `6b42c7b`), o **motor de verdade** e o **aplicativo de mesa de
verdade**. O fluxo roda no ramo `prova/v0.4.0`, que tem exatamente os mesmos arquivos do `v0.4.0`
(conferido: nenhuma diferença de conteúdo). A tarefa usada é um agendamento do próprio motor que executa um roteiro **sem IA** e
grava a hora de cada execução.

| Executor | Resultado |
|---|---|
| Linux x64 (`ubuntu-24.04`), LOCAL e VPS | **65 passaram, 0 falharam** (978 s) |
| Linux ARM64 (`ubuntu-24.04-arm`), LOCAL e VPS | **65 passaram, 0 falharam** (975 s) |
| macOS ARM64 (`macos-15`), LOCAL | **41 passaram, 0 falharam** (453 s) |
| macOS x64 (`macos-15-intel`), LOCAL | **29 passaram, 12 falharam** (849 s): o motor não instala; ver abaixo |

O que o roteiro confere, com os resultados acima:

- **LOCAL** — o comando de uma linha termina sozinho com "modo LOCAL | iniciou com sucesso: SIM |
  interface: ABERTA | provedor de IA: PENDENTE"; o atalho existe e aponta para esta instalação; o
  aplicativo de mesa está em execução e **gravou a conexão desta instalação** (o registro que só o
  aplicativo escreve); o motor é o Hermes Agent 0.21.7; a tarefa agendada executa; o processo da
  Braia é morto à força (`kill -9`) e **não sobra processo nem porta**, e a tarefa **não roda em
  outro lugar** (nenhuma execução nova em 100 s); a reabertura pelo atalho encontra a queda anotada,
  o histórico e a tarefa, que volta a rodar; `braia parar` encerra só os processos desta instalação
  e não fecha a interface; `braia app fechar` fecha a interface.
- **Reinstalação** sem informar o modo mantém o modo, a configuração e a credencial.
- **VPS (só Linux; o executor faz os dois papéis pelo SSH local, com um usuário comum e `sudo`)** —
  o instalador mostra o servidor, o usuário e o que vai fazer antes de alterar; o serviço fica ativo,
  habilitado e escutando só em 127.0.0.1; a interface abre pelo túnel; a tarefa é criada no motor
  **do servidor** e listada a partir do cliente (`braia motor -- cron list`); `braia parar` fecha o
  túnel e **não fica processo da Braia no cliente**; com o cliente desconectado a tarefa continua
  (conferido por outra conexão SSH) e o serviço segue com o mesmo processo; o processo do serviço é
  morto e o systemd o recupera; a tarefa volta a rodar; `braia abrir` refaz o túnel;
  `braia vps remover-servidor` desinstala o serviço e os dados do servidor.
- **Desinstalação** com a Braia aberta fecha a interface e não deixa processo nem arquivo.
- **Credenciais**: nenhuma aparece nas telas nem nos registros guardados como artefato.

**macOS Intel, LOCAL: FALHOU.** O instalador termina com código 21 e a mensagem: "neste sistema
(macos-x64) uma dependência do motor não tem pacote pronto e precisaria ser compilada (exige o
conjunto de ferramentas Rust) […] Esta versão da Braia não tem suporte ao modo LOCAL neste sistema."
A causa está no motor 0.21.7 (a dependência `cryptography` 50.0.1 não tem pacote para macOS x64), não
no instalador; o executável da Braia para macOS x64 compila e passa nas bancadas.

Telas capturadas nos executores (arquivo `01-tela-local.png` dos artefatos `prova-cliente-macos-arm64`
e `prova-cliente-linux-x64`): janela **Braia**, com o menu "Braia" e o ícone da Super Brain no Dock
(macOS), cores da identidade, ligada ao motor de verdade, na tela de conexão do provedor de IA. Limite visível nessa tela: os textos dessa etapa vêm do motor, em
inglês, e citam `hermes model`; o comando correto na Braia é `braia configurar`.

### 3. Windows em máquina limpa

Fluxo `braia-prova-motor-real.yml`, roteiro `testes/provar-release.ps1`, executáveis do rascunho
(commit `6b42c7b`), motor de verdade.

| Executor | Execução | Resultado |
|---|---|---|
| Windows x64 (`windows-2025`), com o aplicativo de mesa | 45908877564 | **55 passaram, 0 falharam** (640 s) |
| Windows ARM64 (`windows-11-arm`), sem o aplicativo de mesa | 45908883238 | **52 passaram, 0 falharam** (1212 s; a instalação do motor levou 18 minutos nesse executor) |

Confere: o comando termina sozinho e a sessão do PowerShell continua aberta; SHA-256 conferido; a
Braia responde depois do instalador; a interface abre e carrega a conexão (x64); o PATH do usuário
não ganha a pasta do motor e o `hermes` da pessoa continua sendo o dela; o processo é morto à força
e nada sobra; o comando do atalho inicia de novo; `braia parar` encerra; reinstalar preserva modo,
configuração e motor; desinstalar apagando os dados não deixa arquivo; nenhuma credencial nas telas.

### 4. Windows 11 de verdade (ambiente A)

Máquina de trabalho, com a Braia de testes 0.3.1 instalada e outras instalações do Hermes. Antes de
alterar, foram guardados a configuração, os arquivos de conexão do aplicativo e o PATH do usuário.

Rodada final, com os executáveis do rascunho (commit `6b42c7b`), em 26/11/2026, das 23:07 às 23:20 UTC.
O comando de uma linha foi executado num PowerShell filho, com a credencial de leitura do GitHub só no
ambiente.

**Modo LOCAL**

| Verificação | Observado |
|---|---|
| Comando de uma linha, `-Modo local` | terminou sozinho em 50 s; reconheceu a instalação existente ("configuração e dados serão preservados"); SHA-256 conferido (`971f02ab…`); executável anterior guardado; resumo: "Braia de testes 0.4.0 instalada \| modo LOCAL \| iniciou com sucesso: SIM \| interface: ABERTA \| provedor de IA: PENDENTE" |
| Executável instalado | versão 0.4.0, commit `6b42c7b`, SHA-256 igual ao da release |
| Motor | Hermes Agent 0.21.7, respondendo 200 em `127.0.0.1:59240` (só este computador) |
| Atalho | `Braia.lnk` na área de trabalho de verdade; alvo: o `braia.exe` instalado; argumento `abrir`; ícone do próprio executável |
| Interface | aplicativo de mesa em execução; a conexão principal gravada por ele é `http://127.0.0.1:59240`, "Braia LOCAL (este computador)" |
| `braia parar` | processos da Braia: 2 → 0; processos do motor: 4 → 0; porta fechada; a janela da interface fica até `braia app fechar` (depois dele, nenhum processo) |
| Fechar tudo e abrir pelo atalho | motor respondendo e interface aberta em 22 s; o banco de estado é o mesmo arquivo de antes da parada (não foi recriado) |
| PATH e outras instalações | PATH do usuário idêntico ao guardado antes da rodada; o primeiro `hermes` do PATH continua sendo o da pessoa; os três atalhos de outras instalações continuam na área de trabalho |

A **atualização de verdade da 0.3.1 para a 0.4.0** (e do aplicativo de mesa 0.2.1 para o 0.3.0) foi feita
nesta máquina no começo da rodada, com o primeiro build do ramo (commit `a7b73d4`): configuração,
credencial e dados preservados, PATH inalterado. Com o build final, o que se repetiu foi a
reinstalação sobre a 0.4.0.

**Modo VPS, desta máquina para o servidor do ambiente B**

| Verificação | Observado |
|---|---|
| Primeira tentativa do comando `-Modo vps` | o servidor não aceitou uma conexão SSH no meio do envio (tempo esgotado): falha de rede real, não simulada. O instalador terminou com "ERRO: não consegui enviar o roteiro ao servidor: ssh: connect to host <ip> port 22: Connection timed out", avisou que "a instalação anterior da Braia (versão 0.4.0) não foi alterada e continua valendo", e a máquina continuou no modo LOCAL |
| Segunda tentativa, o mesmo comando | 54 s; mostrou o servidor, o usuário, a porta SSH e o que havia lá antes de alterar; baixou o executável do servidor e conferiu o SHA-256 aqui e lá; "iniciou com sucesso: SIM"; credencial recebida pelo SSH e não exibida; túnel `127.0.0.1:59250 → servidor 127.0.0.1:59262`; resumo: "modo VPS \| iniciou com sucesso: SIM \| interface: ABERTA \| provedor de IA: PENDENTE" |
| `braia estado` | "modo VPS (este computador é o ponto de acesso)"; servidor e usuário; "motor, agendador, filas e dados: NO SERVIDOR"; túnel conectado; resposta 200 com a credencial |
| Pelo túnel, sem credencial | HTTP 401 |
| Interface | a conexão principal gravada pelo aplicativo passou a ser `http://127.0.0.1:59250`, "Braia VPS (…)"; nenhum processo de motor nesta máquina; porta do motor local fechada |
| Desconectar | `braia parar`: "túnel fechado. A Braia CONTINUA em execução no servidor"; `braia app fechar`; depois disso, nenhum processo da Braia nem de túnel e porta do túnel fechada (23:13:13 UTC) |
| Reconectar pelo atalho | túnel refeito e interface aberta em 8 s; pelo túnel, a mesma tarefa com o histórico dela (28 execuções) |
| Operar o servidor a partir do cliente | `braia vps estado` mostra o serviço (ativo, inicia com a máquina, reinício em falha, porta restrita); `braia motor -- cron remove` removeu a tarefa de prova no servidor |
| Voltar ao LOCAL | `-Modo local -NaoIniciar`: "modo anterior: VPS: o túnel deste computador foi fechado; no servidor nada foi parado nem removido" |

Estado em que a máquina ficou: modo LOCAL, Braia parada, interface fechada, PATH idêntico ao original.

Antes, com o primeiro build do ramo, a mesma sequência foi feita com a tarefa **criada pelo túnel a
partir desta máquina**: criada às 22:07:31, cliente desconectado às 22:09:34, execuções às 22:10:37 e
22:12:37 conferidas por SSH independente.

### 5. Servidor de verdade (ambiente B)

Servidor Ubuntu 26.04 compartilhado com outras instâncias. O serviço de teste usa a porta 59262,
conferida livre antes; antes e depois de cada alteração foi tirado um retrato dos outros serviços e
dos endereços em escuta.

Rodada final, com os executáveis do rascunho (commit `6b42c7b`), em 26/11/2026, das 23:09 às 23:20 UTC.
O serviço foi instalado pelo comando de uma linha do ambiente A (seção 4); as conferências abaixo
foram feitas por **outra conexão SSH**, independente do cliente.

| Verificação | Observado |
|---|---|
| Retrato de antes | 14 serviços `braia*`/`hermes*` e 8 endereços em escuta anotados |
| Desinstalar preservando os dados | serviço, programa e comando removidos; pastas de dados e de configuração preservadas; porta 59262 livre |
| Instalar de novo pelo modo VPS | executável no servidor com SHA-256 `0b87a78f…` (o do `braia-0.4.0-linux-x64` da release), commit `6b42c7b`; serviço `active` e `enabled`, com o usuário sem privilégio `braia-testes`, escutando só em `127.0.0.1:59262`; só o comando `braia-testes` publicado |
| Dados preservados | a tarefa agendada criada antes (id `c24326f3c978`, recorrente, sem IA) continuou gravada e voltou a rodar sozinha às 23:12:36, sem ser recriada. Ela atravessou duas desinstalações com reinstalação nesta rodada |
| Cliente desconectado (23:13:13) | nenhuma conexão de túnel no servidor; execuções concluídas depois disso: 23:14:34 e 23:16:34; o serviço seguiu com o mesmo processo |
| Queda forçada do serviço (`kill -9`, 23:16:47) | o systemd o trouxe de volta: ativo e respondendo em 12 s, processo novo, 1 reinício contado; a tarefa voltou a rodar às 23:18:06 |
| Cliente reconectado | pelo túnel, a mesma tarefa, com 28 execuções no histórico |
| Outras instâncias | nenhuma diferença de estado nos outros serviços e nenhuma nos endereços em escuta, entre o retrato de antes e o de depois |
| Limpeza | tarefa de prova removida a partir do cliente; arquivos da prova e pasta temporária de envio apagados |

O **reinício desse host não foi executado**: ele hospeda outras instâncias e o reinício não foi
autorizado. O reinício foi exercitado no host descartável da seção seguinte.

### 6. Reinício do host, em host descartável

Fluxo `braia-prova-cliente.yml`, execução 45908875741, roteiro `testes/provar-reinicio.sh`:
**32 passaram, 0 falharam** (417 s), com o `braia-0.4.0-linux-x64` do rascunho (SHA-256 conferido) e o
motor de verdade.

O host é o ambiente D: um contêiner Ubuntu 24.04 com o systemd como processo 1, **sem** `git`,
`nftables`, `curl` e `libatomic1`, como uma imagem mínima de servidor. O serviço é instalado pelo mesmo
roteiro que o modo VPS envia pelo SSH.

| Verificação | Observado |
|---|---|
| Instalação num servidor mínimo | o roteiro instalou os pacotes que faltavam, inclusive a `libatomic1`; "iniciou com sucesso: SIM"; serviço ativo e habilitado; só o comando `braia-testes` publicado |
| Antes do reinício | tarefa agendada criada (sem IA) e executada 1 vez |
| Reinício ordenado do host | o sistema subiu de novo (outra partida); o serviço **voltou sozinho**, sem nenhum comando, num processo novo e sem reinício por falha; o motor responde; a mesma tarefa (mesmo id) e o histórico continuam gravados; a tarefa voltou a rodar (de 1 para 2 execuções) |
| Queda repentina do host (todos os processos mortos, sem encerramento) | o sistema subiu; o serviço voltou sozinho; a mesma tarefa voltou a rodar (de 2 para 3 execuções) |
| Credencial | não aparece em nenhuma tela |

Limite desta prova: é um contêiner. Reinicia o sistema inteiro visto pelo serviço (o systemd e todos os
processos), **não** o hardware nem o kernel, e a queda repentina não reproduz falta de energia com
escrita pendente em disco. O reinício de uma máquina de verdade continua **não executado**.

### 7. Outras instalações preservadas

- **Ambiente A**: o PATH do usuário ficou idêntico ao de antes de cada execução; o primeiro `hermes`
  do PATH continua sendo o da pessoa; os três atalhos de outras instalações na área de trabalho
  continuam lá; nenhum processo de outra instalação foi encerrado (o encerramento filtra pelo caminho
  do executável desta instalação).
- **Ambiente B**: nenhuma diferença de estado nos outros serviços nem nos endereços em escuta, antes
  e depois (fora o serviço de teste). O serviço só publica o comando `braia-testes` no servidor: o
  nome curto `braia` passaria na frente do comando de outro usuário daquela máquina.

### 8. Segredos

Varredura de todo o histórico do ramo (`origin/main..v0.4.0`: mensagens, autores e todas as linhas
dos commits), da árvore de arquivos e das evidências desta rodada, por chaves privadas, credenciais do
GitHub, de provedores de IA, da AWS e do Slack, atribuições de senha, endereços IP públicos, o
endereço, o apelido e o nome do servidor de testes, as credenciais de acesso das instalações de teste
e o e-mail pessoal do responsável: **nenhuma ocorrência** (a varredura conta ocorrências, não imprime
valores). O único endereço IP que aparece no código é `203.0.113.10`, da faixa reservada para
documentação, usado como exemplo. Os roteiros de prova apagam do
artefato qualquer tela em que encontrem a credencial de acesso; nenhuma foi encontrada. A
credencial do modo VPS trafega só pelo SSH e fica num arquivo do usuário, sem ser exibida. Nenhum
endereço ou credencial do nosso servidor está embutido nos executáveis: o destino do modo VPS é
sempre informado por quem instala.

## Defeitos encontrados nesta rodada e corrigidos antes do build final

Todos apareceram ao executar o produto de verdade; nenhum chegou a ser publicado.

| Defeito | Onde apareceu | Correção |
|---|---|---|
| Desinstalar ou atualizar removia os arquivos do aplicativo de mesa com ele aberto (Linux e macOS) | revisão da prova em máquina limpa | `braia app fechar`; desinstalar e atualizar fecham a interface antes |
| macOS: matar o processo da Braia deixava o servidor e o agendador do motor em execução | prova no executor macOS ARM64 | processo sentinela encerra as sobras; `braia parar` também |
| Modo VPS com usuário comum e `sudo`: o serviço subia no servidor e o cliente concluía "não ficou ativo" | prova pelo SSH local (Linux) | a consulta de estado passa a usar a elevação disponível |
| O servidor instalado pelo SSH publicava o comando curto `braia`, que podia passar na frente do de outro usuário | servidor real (B) | só `braia-testes` é publicado no servidor |
| Windows: em console sem janela (automação) a pergunta opcional do provedor de IA esperava para sempre | executores limpos do Windows (35 min parados) | console sem janela e `-NonInteractive` passam a ser reconhecidos como não interativos |
| Servidor Linux mínimo sem `libatomic1`: o serviço caía na partida com erro difícil de ler | host mínimo descartável (D) | o modo VPS instala a biblioteca no servidor; nos outros caminhos a falta aparece antes, com o comando |
| Três mensagens imprecisas (comando sugerido no servidor, modo informado por `remover-servidor`, "versão anterior" numa reinstalação) | máquina real (A) e servidor real (B) | textos corrigidos |
| Regressão de uma dessas correções: o serviço passou a ser instalado com outro nome de arquivo e o modo VPS falhava | servidor real (B), no build de `8891bc1` | o arquivo instalado tem sempre o nome canônico; o build de `8891bc1` foi descartado |

## Incidente durante os ensaios

Num ensaio anterior a esta rodada de provas, um teste abriu o aplicativo de mesa **da instalação
real** do ambiente A e regravou o arquivo de conexão dele. O arquivo foi restaurado idêntico ao
original (comparação byte a byte) e a causa foi corrigida no produto: uma instalação em pasta
própria (`BRAIA_BASE`) não toca mais o aplicativo, os dados do aplicativo nem a área de trabalho.
Ficaram duas cópias de segurança em `%APPDATA%\BraiaTestes-braia-testes`, com `ensaio-0.4.0` no
nome, que podem ser apagadas.

## Lista de conferência

| # | Pergunta | Resposta |
|---|---|---|
| 1 | O comando baixa a versão esperada, verifica a integridade e instala em máquina limpa? | **Sim**, com o `install` do ramo e as releases em rascunho, em Windows x64 e ARM64, Linux x64 e ARM64 e macOS ARM64. Com os comandos públicos (`main`): **não executado**, depende da publicação |
| 2 | O artefato é nativo do sistema e da arquitetura? | **Sim**: seis executáveis, cada um compilado e testado no executor nativo. Aplicativo de mesa: Windows x64, Linux x64/ARM64, macOS x64/ARM64; **não há** para Windows ARM64 |
| 3 | A interface tem a identidade Braia e expõe os recursos do motor de verdade? | **Sim** quanto à identidade (nome, ícone, janela) e à ligação com o motor real. **Limite**: os textos da etapa do provedor vêm do motor, em inglês |
| 4 | O atalho abre a instalação persistente depois de reabrir a sessão? | **Sim** para fechar tudo e abrir pelo atalho (Windows real, Linux, macOS). Encerrar a sessão do usuário ou reiniciar o computador do cliente: **não executado** |
| 5 | Houve interação real concluída ou só motor simulado? | Motor **de verdade** em todas as provas das seções 2 a 6, com tarefa real do agendador. **Interação com a IA: NÃO EXECUTADA**, por falta de credencial de teste |
| 6 | O LOCAL para e preserva o estado conforme o esperado? | **Sim**: parada, filhos, queda forçada, reabertura, e nenhuma execução em outro lugar |
| 7 | A VPS continua com o cliente desconectado e recupera o serviço? | **Sim**, no servidor real e nos executores. Reinício do host: **sim no host descartável**; no servidor real, **não executado** |
| 8 | Atualização, rollback e desinstalação preservam os dados conforme a escolha? | **Sim** (bancadas nas seis plataformas; atualização real 0.3.1 → 0.4.0 no ambiente A; desinstalação preservando dados e reinstalação no servidor real) |
| 9 | As outras instalações continuam funcionais? | **Sim** quanto ao que foi conferido: PATH, comandos, atalhos, serviços e portas inalterados. As outras instalações não foram abertas nem testadas (não era permitido tocá-las) |
| 10 | Registros, binários, commits e evidências estão livres de segredos? | **Sim**, pela varredura descrita na seção 8 |
| 11 | Os comandos publicados funcionam sem acesso privilegiado ao GitHub? | Hoje os comandos públicos instalam a **0.3.1** sem login (conferido). Para a 0.4.0: **não executado**, depende da publicação |

## Pendências e limites

**Dependem de uma pessoa:**

- **Publicar** `app-0.3.0` e `v0.4.0` e avançar o `main` (comandos em [Situação de publicação](#situação-de-publicação)); depois, repetir a conferência sem login e uma instalação pelo comando público.
- **Credencial de teste de um provedor de IA**, para a interação real: não há segredo no repositório nem variável de provedor nos ambientes usados. O instalador nunca afirma que a IA funciona: informa "provedor de IA: PENDENTE".
- **Assinatura e notarização**: sem certificado de assinatura (Windows) e sem conta de desenvolvedor da Apple. No Windows o SmartScreen pode avisar; no macOS o aplicativo tem assinatura ad hoc e o Gatekeeper o recusa quando baixado pelo navegador (o instalador de uma linha baixa por `curl`, que não marca quarentena). Nenhuma proteção do sistema é desativada.

**Falhou:**

- **macOS Intel, modo LOCAL** (motor 0.21.7 sem pacote da dependência `cryptography`). Sai quando o motor fixado tiver esse pacote ou com um motor mais novo; até lá esse sistema não é anunciado.

**Não executado:**

- Reinício do servidor real (não autorizado) e reinício de hardware em qualquer ambiente.
- Modo VPS a partir de macOS e de Windows ARM64; servidor com `sudo` que pede senha; servidor em Fedora/RHEL e openSUSE (a instalação de pacotes nesses sistemas está escrita, não exercitada).
- Windows 10; Linux com área de trabalho real (as provas usaram tela virtual) e distribuições que não o Ubuntu; pacotes `.deb`, `.rpm` e `.dmg` do aplicativo; versões do macOS anteriores à 15.
- Encerrar a sessão do usuário ou reiniciar o computador do cliente e abrir pelo atalho.
- Motor real nos adaptadores de serviço do macOS e do Windows.

**Limites do produto nesta versão:**

- Windows ARM64 não tem a interface de mesa.
- No modo LOCAL não há início automático: com o computador desligado ou suspenso nada roda, e ao abrir de novo a Braia continua do que ficou gravado. Agendamento recorrente perdido roda **uma** vez ao voltar; o de execução única só se o atraso for de até 2 minutos; execução interrompida fica marcada e **não** é repetida sozinha (`braia recuperacao` explica). É a política do motor; a Braia não a altera.
- No modo VPS, tarefa que precise de arquivo ou aparelho do computador do cliente não tem acesso a ele: roda no servidor.
- Não se promete disponibilidade absoluta nem recuperação exata de um processo depois de falta de energia: o que foi provado é o que está escrito acima.
- Nos sistemas Linux que não permitem *user namespaces* sem privilégio (visto no Ubuntu 24.04), o aplicativo de mesa abre com `--no-sandbox`, isto é, **sem o isolamento do Chromium**. O parâmetro é acrescentado pelo próprio lançador do pacote; o instalador não altera nenhuma configuração do sistema para isso.
- Os textos da etapa de conexão do provedor de IA, dentro da interface, vêm do motor: estão em inglês e citam `hermes model`. O comando da Braia para essa etapa é `braia configurar`.
- `braia vps conectar` só reinstala o serviço do servidor quando a versão muda. Para trocar por outro build da **mesma** versão: `braia vps remover-servidor --confirmo` e instalar de novo (os dados ficam).

## Ponto de retomada

1. Revisar o ramo `v0.4.0` (diferença para o `main`: `git diff origin/main..origin/v0.4.0`) e este registro.
2. Dar o aceite e publicar na ordem indicada; conferir os endereços sem login; instalar uma vez pelo comando público em máquina limpa.
3. Com uma credencial de teste, executar a interação real com a IA nos dois modos e registrar aqui.
4. Decidir sobre assinatura de código (Windows) e notarização (macOS).
5. O serviço de teste continua instalado no servidor de testes, na porta 59262, com a 0.4.0 deste build. Para remover: `braia vps remover-servidor --confirmo --apagar-dados` a partir de um computador ligado a ele no modo VPS.

## Como repetir

```
# unidade
python -m unittest discover -s testes -p "test_*.py"

# build das seis plataformas + bancadas + rascunho da release (GitHub Actions)
gh workflow run braia-release.yml --ref v0.4.0 -f criar_rascunho=true -f exigir_testes=true

# máquina limpa, Linux e macOS, e reinício em host descartável: basta atualizar o ramo de prova
git push origin v0.4.0:prova/v0.4.0

# máquina limpa, Windows
gh workflow run braia-prova-motor-real.yml --ref v0.4.0 -f sistema=windows-2025   -f ramo=v0.4.0 -f rascunho=true -f com_app=true
gh workflow run braia-prova-motor-real.yml --ref v0.4.0 -f sistema=windows-11-arm -f ramo=v0.4.0 -f rascunho=true -f com_app=false
```
