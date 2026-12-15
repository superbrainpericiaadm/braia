# Histórico de mudanças

## 15/12/2026 — aplicativo 0.3.4: tema claro com as cores da Super Brain

Feito a partir da 0.3.3 publicada (ramo `app-0.3.4`); não traz nada do trabalho 0.5.0 do `main`.

- **Tema claro.** O "BRA" da logo passa a usar o azul escuro da Super Brain (`#0A1C28`), e o "IA"
  continua vermelho (`#D4142C`), como no tema escuro. Antes, no tema claro, o "IA" ficava preto.
- **Ícone.** Continua o ícone Super Brain já usado desde a 0.3.1 (programa, atalho, barra de
  tarefas e notificações). Motor, identificador do Windows (AUMID) e dados do cliente não mudam.

## 27/11/2026 — um motor só: a Braia de terminal (VPS) igual à do aplicativo

O comando de uma linha instalava o Hermes 0.21.7 só com a skin: quem instalava numa VPS recebia
uma Braia que se apresentava como Hermes, sem a equipe, e num motor diferente do aplicativo.

- **Mesmo motor.** `install.sh` e `install.ps1` passam a instalar o motor do aplicativo
  (`braia-motor`, ramo `braia-0.21.4`): Hermes de 28/09/2026 + identidade Braia + equipe de fábrica
  (Juliana, Fernanda, Paulo, Angélica e Davi) + skin do terminal.
- **Por quê.** O caso de uso é: aplicativo no Windows ou no Mac, e a Braia de terminal numa VPS
  (`hermes gateway` e `hermes serve`), com o aplicativo conectado a ela. Com o mesmo motor nos dois
  lados o funcionamento é o mesmo e a conexão é garantida.
- **Nada muda no instalador:** continua sendo o instalador original do Hermes. Túnel, conexão e
  serviços ficam por conta do próprio Hermes, na hora da instalação.
- **Prova.** O fluxo `Braia - prova do instalador original` agora reprova se o motor instalado não
  se apresentar como Braia ou se faltar algum dos cinco agentes.

## 27/11/2026 — aplicativo 0.3.2: a Braia se apresenta como Braia e já vem com a equipe

No aplicativo 0.3.1, quem perguntava "quem é você" ouvia "sou o Hermes", e ela dizia não ter
nenhum agente. Corrigido no motor que vai dentro do aplicativo (`braia-motor`, ramo
`braia-app-0.21.4`, dois commits sobre o Hermes de 28/09/2026).

- **Identidade.** O `SOUL.md` criado na primeira abertura é o da Braia ("Sou a Braia..."), em
  português. O perfil da primeira execução, a voz e a identidade usada quando não há `SOUL.md`
  também. Ela continua dizendo a verdade sobre onde roda (Hermes Agent).
- **Equipe de fábrica.** Juliana (operação), Fernanda (secretaria), Paulo (desenvolvimento),
  Angélica (contratação e treino de agentes) e Davi (comercial e SDRs) chegam instalados, como
  skills em `skills/braia-base`, junto com `equipe-braia-base`, `braia-orquestradora` e
  `criar-agente-hermes`.
- **Quem já instalou a 0.3.1** não precisa apagar nada: ao abrir a versão nova, o `SOUL.md` que
  ainda estiver no texto de fábrica do Hermes passa para o da Braia, e as skills novas são
  copiadas. Um `SOUL.md` que a pessoa editou não é tocado.
- **Origem dos textos:** `superbrainpericiaadm/Braia-Base-Hermes` v1.0.12, adaptados ao motor do
  aplicativo. A secretária, que no kit se chama Isaura, no aplicativo se chama **Fernanda**
  (decisão do Guilherme em 27/11/2026); muda só o nome. Ficaram de fora, porque dependem de peças feitas para o Hermes 0.21.0 que este
  motor não tem: a escolha de modelo por tarefa (remendo de runtime), o registro de módulos e os
  fluxos de login do Google e do Claude. Nenhuma credencial entrou no motor nem no aplicativo.
- **Provas.** `Braia - prova do nucleo` (minutos, só o motor) e a prova de abertura do Windows,
  que agora reprova se o `SOUL.md` não for o da Braia ou se faltar algum dos cinco agentes.

## 27/11/2026 — instalação igual à do Hermes original

- **Comando de uma linha.** `install.sh` e `install.ps1` passam a chamar só o instalador original
  do Hermes na nossa cópia do motor (`braia-motor`, commit travado em `versao.json`). Mesmas pastas
  e mesmos comandos do Hermes (`hermes`), com a identidade da Braia como padrão. Deixa de depender
  de uma release publicada: o comando do `main` estava quebrado (erro 404) porque apontava para a
  `v0.4.1`, que ficou em rascunho.
- **Aplicativo completo.** O aplicativo de mesa passa a trazer o motor dentro (variante `bundled`
  do Hermes), no lugar do cliente só remoto. Instaladores na página de versões.
- **Aposentado:** o programa `braia` (pasta, portas, serviço e supervisor próprios) e a release
  `v0.4.1`. O código continua em `src/`, `build/` e `testes/`, sem uso.

## 0.4.0 — 26/11/2026 (canal de testes; rascunho, ainda não publicada)

O comando de uma linha passa a entregar a Braia pronta para uso no computador do cliente: pergunta
onde ela vai rodar, instala, cria o atalho e abre a interface.

- **Modos LOCAL e VPS no computador do cliente.** LOCAL: motor, agendador, dados e interface no
  computador, com o motor em segundo plano. VPS: o computador conecta por SSH ao servidor do
  cliente, instala lá o serviço (ou usa o que já existe) e abre a interface por túnel SSH; nenhuma
  porta é aberta para a internet e nenhuma credencial ou endereço de servidor vem embutido.
- **O antigo "modo VPS" passa a se chamar "modo servidor"** (`--modo servidor`, `-Modo servidor`):
  é o comando colado na própria máquina que hospeda. Quem repete o comando antigo num servidor
  recebe a orientação, sem alteração. `braia servico ...` não mudou.
- **Pergunta LOCAL ou VPS** lida do terminal, nunca do canal que traz o script; sem terminal e sem
  `--modo`, mantém o modo instalado ou termina com erro de uso (código 2).
- **Atalho "Braia"** com o ícone da Braia no Windows (`.lnk`), no Linux (`.desktop`) e no macOS
  (`Braia.app` e alias), mais os atalhos de parar e de estado.
- **Interface.** O instalador instala o aplicativo de mesa com a identidade Braia onde ele existe,
  grava a conexão e só informa "interface: ABERTA" quando o aplicativo carregou essa conexão.
- **Comandos novos:** `abrir`, `modo`, `atalho`, `app`, `vps` (`conectar`, `estado`, `registros`,
  `reiniciar`, `configurar`, `desconectar`, `remover-servidor`), `recuperacao` e
  `iniciar --segundo-plano`. `braia` sozinho abre a Braia quando há modo gravado.
- **Fechar a interface.** `braia app fechar` fecha só o aplicativo de mesa desta instalação.
  Desinstalar e atualizar o aplicativo fecham a interface antes de mexer nos arquivos dela (no
  Linux e no macOS o aplicativo ficava em execução com os arquivos já removidos), e abrir a
  Braia depois de trocar de modo reabre o aplicativo na conexão nova.
- **Servidor instalado pelo SSH publica só o comando `braia-testes`.** O nome curto `braia` não
  é ligado em `/usr/local/bin` do servidor: ele passaria na frente de um comando de mesmo nome
  de outro usuário daquela máquina.
- **Prova em máquina limpa também no Linux e no macOS** (`testes/provar-release.sh`, fluxo
  `braia-prova-cliente.yml`): motor de verdade, aplicativo de mesa de verdade, uma tarefa de
  verdade no agendador (sem IA) e, no Linux, o modo VPS inteiro pelo SSH local.
- **macOS: o motor não fica órfão.** Encerrar à força o processo da Braia deixava o servidor e o
  agendador em execução no macOS até a próxima abertura (o Linux e o Windows já encerravam
  junto). Agora um processo sentinela os encerra em segundos, e `braia parar` também encerra
  o que tiver sobrado de uma sessão que caiu. Achado na prova com o motor real.
- **Modo VPS com usuário que não é root.** Com `sudo` sem senha, o serviço era instalado no
  servidor e o computador concluía com "o serviço não ficou ativo": a consulta de estado
  não usava a elevação. Achado na prova pelo SSH local.
- **Mensagens corrigidas depois da validação real.** O servidor instalado pelo modo VPS mostra as
  dicas de operação com o comando que existe lá (`sudo braia-testes servico …`);
  `braia vps remover-servidor` informa o modo em que o computador realmente está; e o aviso sobre o
  motor que já estava em execução durante uma reinstalação não fala mais em "versão anterior" quando
  não houve troca de versão.
- **Windows: execução sem janela não fica esperando resposta.** Num console sem janela (processo
  criado oculto por uma automação) ou num PowerShell iniciado com `-NonInteractive`, o instalador e o
  `braia` passam a se reconhecer como não interativos: a pergunta opcional sobre o provedor de IA é
  dispensada (a etapa fica informada como pendente) e a falta de `-Modo` vira erro claro. Antes, a
  pergunta ficava esperando para sempre.
- **Servidor Linux mínimo.** Em imagens mínimas (visto no Ubuntu 24.04 mínimo) falta a biblioteca
  `libatomic1`, de que o Node do motor precisa: o serviço caía na partida com um erro difícil de ler.
  O modo VPS agora instala a biblioteca junto com os outros pacotes que faltam no servidor; nos
  outros caminhos a falta aparece antes de qualquer alteração, com o comando para resolver. Achado
  na prova de reinício em host descartável.
- **Linux e macOS: perguntas feitas no terminal.** O endereço da VPS, a confirmação antes de alterar
  o servidor e a oferta de conectar o provedor de IA derrubavam o `braia` com um erro de leitura do
  terminal quando o comando era colado por uma pessoa (o `/dev/tty` era aberto de um modo que o
  Python recusa). As provas rodavam sem terminal e não viam o defeito. Corrigido; a prova em máquina
  limpa agora cola o comando principal, sem parâmetros, num terminal de verdade (pseudoterminal),
  responde às perguntas por ele e confere que a Braia continua em execução depois de o terminal
  fechar (`testes/com_terminal.py`, `testes/provar-pergunta.sh` e, no Windows,
  `testes/provar-pergunta-windows.py`).
- **Falha conhecida explicada.** No macOS com processador Intel o motor 0.21.7 não instala
  (a dependência `cryptography` não tem pacote pronto e exigiria compilar com Rust): o erro
  agora diz isso e aponta o modo VPS como alternativa.
- **Queda anotada.** Uma sessão que não encerrou normalmente aparece em `braia estado`;
  `braia recuperacao` explica o que é retomado e o que não é.
- **`--primeiro-plano`** mantém o comportamento da 0.3.x para quem quer a Braia presa ao terminal.
- **Isolamento das bancadas.** Uma instalação em pasta própria (`BRAIA_BASE`) não toca mais o
  aplicativo, os dados do aplicativo nem a área de trabalho de quem roda os testes.

Inclui as correções da 0.3.2, que não chegou a ser publicada.

## 0.3.2 — 26/11/2026 (canal de testes; não publicada)

Correções de três defeitos que a auditoria da 0.3.1 encontrou. Nada muda para quem instala e usa;
muda o que acontece ao parar e ao desinstalar.

- **`braia parar` durante a partida.** Um pedido de parada feito enquanto a Braia ainda estava
  iniciando se perdia: a partida apaga o pedido que encontra (pode ser sobra de uma sessão anterior)
  e só depois grava o próprio PID. O comando esperava 90 s e terminava com erro, e a Braia continuava
  rodando. Apareceu no macOS Intel, na bancada, logo depois de uma queda forçada. Agora o pedido é
  refeito enquanto a Braia não encerra, a partida apaga o pedido antigo antes de qualquer espera e
  descarta o estado da sessão que caiu, e o sinal de parada só vai para um processo que seja da
  Braia. O pedido também interrompe a instalação do motor na primeira partida.
- **Desinstalar deixava arquivos e dizia que tinha removido (Windows).** Os pacotes do Git do motor
  são somente leitura (277 MB em `hermes\hermes-agent\.git\objects`) e ficavam no disco, com a
  mensagem "dados removidos". A remoção agora tira o atributo e apaga; se ainda assim sobrar algo
  (arquivo aberto por outro programa), o comando lista as pastas e termina com código 1 em vez de
  dizer que removeu. Vale também para a desinstalação do modo VPS.
- **Pasta de descarte que ficava no disco (Windows).** Ao desinstalar, o executável em uso vai para
  uma pasta `braia-testes.removendo-*`, apagada logo depois. A única tentativa acontecia 3 s depois,
  e com o motor real a desinstalação demora mais que isso: a pasta (9 MB) ficava para sempre. A
  remoção agora é repetida a cada 3 s, por até 3 minutos.
- Bancadas: o motor simulado deixa arquivos somente leitura como o real; testes de unidade para os
  dois defeitos; a prova com o motor real guarda a tela do `braia parar` e lista o que sobrar.

## 0.3.1 — 26/11/2026 (canal de testes)

Correções da primeira instalação com o motor de verdade no Windows (modo local).

### Corrigido

- **Windows: a pasta do motor voltava ao PATH do usuário.** O Hermes Agent registra a própria pasta
  de comandos (`<dados da Braia>\hermes\bin`) no início do PATH do usuário quando conclui a
  instalação na primeira partida e quando sincroniza dependências; no Windows ele não tem opção para
  desligar isso. A 0.3.0 retirava a entrada só uma vez, logo após instalar o motor, e a entrada
  voltava na partida do servidor: num terminal novo, `hermes` passava a ser o motor da Braia, na
  frente do Hermes que a pessoa já tivesse. Agora a Braia vigia o PATH enquanto o motor roda (a cada
  2 s nos primeiros 5 minutos, depois a cada 20 s, e ao encerrar), retira a entrada, devolve o valor
  idêntico ao de antes e avisa o Windows da mudança. `braia desinstalar` também limpa o que uma
  0.3.0 tenha deixado. A bancada do Windows ganhou um motor simulado que faz o mesmo que o real.
- **A credencial de download não chega mais ao motor.** Com `GH_TOKEN`, `GITHUB_TOKEN` ou
  `BRAIA_GITHUB_TOKEN` no ambiente (repositório privado ou release em rascunho), os instaladores
  retiram a variável antes de chamar o `braia`; o `install.ps1` a devolve à janela ao terminar. O
  instalador do motor também não a recebe. As bancadas conferem isso no registro do motor.
- Tela de progresso da instalação do motor só com ASCII: com a saída redirecionada, as setas e
  reticências do instalador oficial viravam `?` e letras soltas.
- Fluxo de release: publicar o rascunho cria a tag e dispara o fluxo de novo; nesse caso ele só
  compila e testa, em vez de terminar em erro.

### Novo

- `testes/provar-release.ps1` e o fluxo "prova com o motor real": num Windows limpo do GitHub
  Actions, o comando de uma linha contra a release, com o motor de verdade, do zero à desinstalação.
- `install.ps1`: no modo local em Windows x64, instala o aplicativo de mesa da release `app-0.2.1`
  (SHA-256 fixado) e o abre quando o servidor responde. Pular: `BRAIA_SEM_APP=1`.

## 0.3.0 — 26/11/2026 (canal de testes)

Primeira versão da distribuição em uma linha.

### Novo

- Instaladores de uma linha: `install.sh` (Linux e macOS) e `install.ps1` (Windows), nos modos
  local e VPS, com versão explícita, conferência de SHA-256, prova de que o executável roda na
  máquina, troca atômica e volta ao executável anterior se a versão nova não iniciar.
- Executável próprio `braia`, o mesmo nos dois modos: primeiro plano no modo local; serviço do
  sistema no modo VPS (systemd, LaunchDaemon ou Windows Service), com início no boot e reinício em
  falha.
- Acesso a repositório privado e a release em rascunho por credencial no ambiente ou pelo GitHub
  CLI, sem token em linha de comando, tela ou registro.
- Fluxo do GitHub Actions para compilar nas seis plataformas em executores nativos, testar a
  instalação em cada uma e criar a release como rascunho.
- Bancadas de teste de instalação e de serviço, com servidor HTTPS local e motor simulado.

### Corrigido durante a verificação

- `braia servico instalar --porta N` ignorava a porta e usava a porta padrão. Corrigido, com teste
  de unidade.
- A instalação do serviço agora é recusada (código 22), antes de qualquer alteração, quando a porta
  está em uso por outro programa.
- "Iniciou com sucesso" só é declarado quando o servidor desta instalação respondeu; antes, a
  resposta de outro programa na mesma porta era aceita.
- `install.sh` falhava de forma intermitente ao ler a lista de releases pela API (`pipefail` com
  leitor que encerra cedo).
- Windows: a limpeza atrasada da desinstalação podia apagar uma reinstalação feita logo em seguida,
  e a pasta de descarte não era removida.
- Windows: o PATH do usuário era reescrito mesmo quando não havia nada a mudar.

Encontrados na primeira execução do GitHub Actions (26/11/2026), em plataformas que até então não
tinham sido executadas:

- Windows ARM64: colado num PowerShell de x64 (emulado), o instalador procurava o executável x64 e
  recusava a instalação. Agora vale a arquitetura da máquina, lida do registro do sistema.
- macOS, modo VPS: reinstalar, trocar de versão ou parar e iniciar logo em seguida falhava com
  `Bootstrap failed: 5: Input/output error`. O `braia` agora espera o launchd terminar de
  descarregar o serviço e repete a carga por alguns segundos.
- Bancadas: no macOS o motor simulado levava 35 s para abrir a porta (consulta reversa de nome feita
  pelo `http.server` do Python), mais que a espera configurada nos testes. Defeito da bancada, não
  do produto.

### Pendente

Ver [docs/AUDITORIA.md](docs/AUDITORIA.md): reinício do host no modo VPS, Windows Service, macOS,
ARM64, primeira execução do fluxo no GitHub Actions e criação da release em rascunho.
