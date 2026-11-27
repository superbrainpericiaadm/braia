# Arquitetura da distribuição em uma linha

> **Documento do instalador antigo (programa `braia`, até a 0.4.x), que não é mais usado.**
> Desde 27/11/2026 o comando de uma linha só chama o instalador original do Hermes na cópia
> `braia-motor`, e o aplicativo de mesa já traz o motor dentro. Ver o [README](../README.md).

## Visão geral

```
 cliente cola o comando
        │
        ▼
 install.sh / install.ps1 ──HTTPS──▶ release de testes no GitHub
   detecta sistema e arquitetura        braia-<versão>-<sistema>-<arq>[.exe]
   baixa, confere o SHA-256             SHA256SUMS.txt
   instala e inicia                     manifesto.json
        │
        ▼
     braia  (executável próprio: lançador e supervisor)
        │   modo local: primeiro plano, no terminal
        │   modo servidor:   processo do serviço do sistema
        ▼
     motor  (Hermes Agent, versão fixada, instalado na primeira partida)
        servidor em 127.0.0.1:<porta>  +  agendador
```

A referência para a experiência de instalação é o Hermes Agent (um comando colado no terminal). O
código, a marca, os endereços e os artefatos são da própria Braia: o que o cliente baixa é o
executável `braia`, publicado nas releases deste repositório.

## O executável `braia`

Um único programa, só com a biblioteca padrão do Python, empacotado com o PyInstaller em um arquivo
por sistema e arquitetura. Ele não contém o motor: instala-o na primeira partida, com o instalador
oficial do motor, baixado de um commit fixado e conferido por SHA-256 antes de rodar
(`versao.json`, campo `motor`).

| Arquivo | Papel |
|---|---|
| `src/braia.py` | ponto de entrada |
| `src/braia_cli/__main__.py` | comandos (`iniciar`, `parar`, `estado`, `registros`, `configurar`, `servico ...`, `desinstalar`, `versao`) |
| `src/braia_cli/nucleo.py` | pastas de cada modo, configuração, credencial de acesso, sonda da porta, mascaramento de segredos |
| `src/braia_cli/motor.py` | requisitos, instalação e chamada do motor |
| `src/braia_cli/supervisor.py` | sobe o servidor e o agendador do motor, vigia os dois e encerra tudo junto |
| `src/braia_cli/servico.py` | modo servidor: systemd, LaunchDaemon e Windows Service |
| `src/braia_cli/winsvc.py` | conversa com o gerenciador de serviços do Windows |

### Os mesmos binários em dois modos

O supervisor é o mesmo. O que muda é quem o inicia e quem é o dono do processo.

| | Modo local | Modo servidor |
|---|---|---|
| Quem inicia | a pessoa, com `braia` | o gerenciador de serviços, com `braia servico executar` |
| Dono do processo | o terminal | o sistema (systemd, launchd ou o gerenciador de serviços do Windows) |
| Fim da sessão | Ctrl+C, fechar a janela, desligar | só por `servico parar` ou desinstalação |
| Início no boot | nunca | sempre |
| Reinício em falha | não | sim |
| Elevação | nenhuma | só para registrar, operar e remover o serviço |
| Conta | a da pessoa | conta própria sem login (Linux), conta indicada (macOS), conta virtual (Windows) |
| Porta padrão | 59240 | 59230 |

Em ambos o servidor escuta apenas em `127.0.0.1`, com `HERMES_HOME` próprio (nunca o `~/.hermes` da
pessoa), e a credencial de acesso é gerada na máquina, guardada em arquivo restrito e entregue ao
motor pelo ambiente — nunca pela linha de comando.

Regras que valem para os dois modos:

- **Nunca dois.** Uma segunda partida é recusada (código 23). Reinstalar reconfigura o mesmo serviço.
- **Porta de outro programa é intocável.** Se a porta escolhida estiver em uso por outro programa,
  a instalação do serviço é recusada (código 22) antes de qualquer alteração na máquina.
- **"Iniciou com sucesso" é prova, não suposição.** Só vale quando o supervisor desta instalação
  gravou a marca da partida e a porta respondeu 200.
- **Segredos fora dos registros.** O que o motor imprime passa por mascaramento antes de ir para o
  arquivo de registro.

### Serviço em cada sistema

- **Linux** — unidade `braia.service`, usuário e grupo `braia`, `Restart=always` com
  5 s, `KillMode=mixed` e endurecimento do systemd. Uma segunda unidade,
  `braia-isolamento.service`, aplica uma regra `nftables` (tabela própria
  `inet braia`) que recusa conexões locais à porta da Braia vindas de outros usuários. A
  regra cita só a porta desta instalação.
- **macOS** — LaunchDaemon `br.com.superbrain.braia`, com `RunAtLoad` e `KeepAlive`, rodando
  na conta indicada (nunca root).
- **Windows** — serviço `Braia` na conta virtual `NT SERVICE\Braia`, início automático
  atrasado e ações de falha (reiniciar em 5 s, 5 s e 60 s). A conta só escreve na pasta de dados e
  só lê a configuração.

## O computador do cliente (0.4.0)

Os modos LOCAL e VPS são do computador de quem usa; o modo servidor é o serviço do sistema na
máquina que hospeda. O instalador grava o executável e chama `braia concluir`, que faz o resto:

| Etapa | LOCAL | VPS |
|---|---|---|
| Modo | grava `config/cliente.json` (`modo: local`) | idem, com o destino SSH, a porta do serviço e a do túnel |
| Motor | `braia iniciar` desacoplado do terminal (mesmo supervisor, trava e registros do primeiro plano) | no servidor: `braia servico instalar`, enviado e executado pelo SSH (`src/braia_cli/vps.py`) |
| Acesso | `http://127.0.0.1:<porta local>` | túnel `ssh -N -L` mantido por `braia vps tunel`, que se refaz com espera crescente |
| Credencial | `config/servidor.env`, gerada no computador | lida no servidor (`servico token`) e gravada em `config/vps.env`, só do usuário |
| Interface | aplicativo de mesa com a identidade Braia, fixado por versão e SHA-256 em `versao.json` (`aplicativo`) | o mesmo aplicativo, apontado para o túnel |
| Atalho | `braia abrir` | `braia abrir` |

- **Interface.** O `braia` grava a conexão no arquivo que o aplicativo lê (`connection.json`,
  credencial em formato simples, permissão só do usuário) e abre o aplicativo. A interface só conta
  como aberta quando o aplicativo regrava o próprio registro (`connections.json`) com essa conexão
  como principal: processo em execução, porta aberta ou HTTP 200 não bastam. Uma conexão criada
  pela pessoa é guardada ao lado antes de ser trocada.
- **Atalho.** `.lnk` na área de trabalho de verdade (respeita redirecionamento e OneDrive) e no menu
  Iniciar, com "Braia - Parar" e "Braia - Estado"; `.desktop` XDG no menu e na área de trabalho, com
  as ações Parar e Estado; `Braia.app` mínimo em `~/Applications` e alias na Mesa. O ícone é o da
  identidade existente (`build/recursos`).
- **Isolamento.** Tudo fica nas pastas próprias da Braia; o `~/.hermes` da pessoa e
  outras instalações não são lidos nem alterados. Com `BRAIA_BASE` (instalação em pasta própria,
  usada pelas bancadas), o `braia` não enxerga o aplicativo, os dados do aplicativo nem a área de
  trabalho de verdade, salvo indicação explícita (`BRAIA_APP_EXE`, `BRAIA_APP_DADOS`,
  `BRAIA_ATALHOS_EM`).
- **Queda.** Uma parada normal apaga `estado/execucao.json`; se ele sobrar, a partida seguinte
  anota `estado/ultima-queda.json`, que `braia estado` e `braia recuperacao` mostram. A retomada é
  a do motor: conversas e histórico persistem; execução agendada interrompida não é repetida;
  agendamento recorrente perdido roda uma vez na volta; o de horário único atrasado é aposentado.
- **Destino SSH.** Só `usuario@host[:porta]` ou um apelido, com caracteres restritos: nada que o
  `ssh` possa ler como opção ou comando. Os roteiros vão pelo stdin do `ssh`, e os argumentos
  repassados ao servidor passam por uma lista de caracteres permitidos.

## Os instaladores

`install.sh` (Linux e macOS) e `install.ps1` (Windows) seguem a mesma sequência:

1. Leem as opções; no modo servidor, exigem elevação e avisam como obtê-la.
2. Detectam sistema e arquitetura; conferem os requisitos.
3. Pegam uma trava (uma instalação por vez) e criam uma pasta temporária ao lado da instalação.
4. Baixam `SHA256SUMS.txt` e o executável, só por HTTPS.
5. Conferem o SHA-256 (falha: código 31).
6. Executam o arquivo baixado com `versao --json` e conferem versão, sistema e arquitetura (falha: código 32).
7. Trocam o executável de uma vez, guardando o anterior.
8. Publicam os comandos (`braia` sempre; `braia` só se estiver livre ou já for desta instalação).
9. Iniciam no modo pedido. Se a versão nova não iniciar, restauram o executável anterior.

A versão padrão e o repositório ficam num bloco `GERADO` no topo de cada instalador, escrito por
`build/sincronizar-versao.py` a partir do `versao.json`. Assim, o instalador servido pelo branch
`main` sempre instala a versão que o próprio repositório declara.

Origem do download, na ordem: espelho indicado por `BRAIA_URL_BASE`; API do GitHub com a credencial
do ambiente (alcança release em rascunho e repositório privado); endereço público da release;
`gh release download`, se o GitHub CLI estiver autenticado. A credencial vai para o `curl` pela
entrada padrão e para o PowerShell por cabeçalho em memória; nunca aparece em linha de comando.

## Build

O PyInstaller não faz compilação cruzada. Cada alvo é compilado no sistema e na arquitetura dele.

| Alvo | Roteiro | Executor no GitHub Actions |
|---|---|---|
| Linux x64 | `build/compilar-linux.sh` | `ubuntu-24.04` |
| Linux ARM64 | `build/compilar-linux.sh` | `ubuntu-24.04-arm` |
| macOS Intel | `build/compilar-macos.sh` | `macos-15-intel` |
| macOS Apple Silicon | `build/compilar-macos.sh` | `macos-15` |
| Windows x64 | `build/compilar-windows.ps1` | `windows-2025` |
| Windows ARM64 | `build/compilar-windows.ps1` | `windows-11-arm` |

- As dependências de build vêm de arquivos de trava com hashes (`build/requirements-build-*.lock`).
- No Linux, o interpretador é o `python-build-standalone` (conferido por SHA-256), para que o
  executável rode em distribuições antigas. `build/trava-glibc.sh` mede a glibc exigida e reprova
  acima do alvo (2.35). Medido na versão 0.3.1: glibc 2.17 no x64 e 2.35 no ARM64 (o executável
  ARM64 não roda em distribuições com glibc mais antiga que essa, como o Ubuntu 20.04).
- Sem UPX. Sem assinatura de código (ver "Limites conhecidos").

### Combinações indisponíveis

| Combinação | Motivo |
|---|---|
| 32 bits (x86, ARMv7) | não há executor nativo para compilar, e o instalador recusa com o código 32 |
| Linux com musl (Alpine) | o executável e o motor exigem glibc; o instalador recusa com o código 32 |
| Compilação cruzada (por exemplo, ARM64 a partir de x64) | o PyInstaller não suporta; por isso cada alvo depende do executor nativo |

## Release

`.github/workflows/braia-release.yml` tem três trabalhos:

1. **conferir** — versão e tag coerentes, instaladores e documentação em dia com o `versao.json`,
   sintaxe, `install.ps1` em ASCII, endereços citados nos instaladores e testes de unidade.
2. **alvo** (um por plataforma, em paralelo) — compila, guarda o executável, roda os testes de
   unidade, a bancada de instalação em uma linha e a bancada do serviço do sistema, e registra o
   desfecho de cada etapa.
3. **rascunho** — junta os executáveis, gera o `SHA256SUMS.txt` e o `manifesto.json`
   (`build/montar-release.py`), tenta o atestado de procedência e cria ou atualiza a release
   **rascunho** `v<versão>`.

Disparos: pull request (compila e testa), execução manual (cria o rascunho se marcado) e push de
uma tag `vX.Y.Z` igual à do `versao.json`.

O fluxo nunca publica. Uma release publicada nunca é sobrescrita. Por padrão o rascunho só é criado
se as seis plataformas compilarem e passarem em tudo; na execução manual é possível desligar essa
exigência, e as notas da release passam a listar o que faltou.

Publicar uma versão nova:

1. Alterar `braia` em `versao.json` e rodar `python build/sincronizar-versao.py`.
2. Registrar a mudança e enviar ao `main`.
3. Criar a tag `vX.Y.Z` (ou rodar o fluxo manualmente com "criar_rascunho").
4. Revisar o rascunho e publicar pela página de releases.

A ordem importa: o instalador do `main` passa a pedir a versão nova assim que o passo 2 chega, e
ela só existe para o público depois do passo 4. Entre um e outro, quem instalar recebe o erro de
download (código 30) e mantém a instalação que tinha. Para não abrir essa janela, publique a
release antes de enviar ao `main` a mudança do `versao.json` (tag criada a partir de um branch).

## Bancadas de teste

| Arquivo | O que exercita | Precisa de |
|---|---|---|
| `testes/test_unidade.py` | argumentos, portas, configuração, regras de porta e de partida | Python |
| `testes/testar-instalador.sh` | instalação em uma linha, modo local, no Linux e no macOS | usuário comum |
| `testes/testar-instalador.ps1` | o mesmo no Windows | usuário comum |
| `testes/testar-servico.sh` | modo servidor com systemd ou LaunchDaemon | root, máquina descartável |
| `testes/testar-servico.ps1` | modo servidor com Windows Service | Administrador, máquina descartável |

As bancadas usam um servidor HTTPS local que imita as releases e a API do GitHub
(`testes/servidor-https-local.py`) e um motor simulado (`testes/motor-simulado.py`). Elas executam
o comando de uma linha de verdade (`curl ... | bash`, `irm ... | iex`) contra esse servidor. As de
serviço alteram a máquina e se recusam a rodar onde já exista uma Braia em modo servidor.

## Limites conhecidos

- **Sem assinatura de código.** Os executáveis não têm certificado Authenticode (Windows) nem
  Developer ID e notarização (macOS). A integridade é garantida pelo SHA-256 conferido pelo
  instalador e, quando disponível, pelo atestado de procedência do GitHub. Antivírus podem
  estranhar executáveis do PyInstaller sem assinatura.
- **Atestado de procedência em repositório privado** depende do plano do GitHub. O fluxo tenta
  gerá-lo e registra nas notas da release se conseguiu.
- **No Windows e no macOS não há restrição da porta por usuário.** Outros usuários da mesma máquina
  alcançam o servidor em `127.0.0.1`; o acesso continua exigindo a credencial. Use host dedicado.
- **O motor é baixado na primeira partida**, dos endereços que o próprio motor define. Uma máquina
  sem saída para a internet não conclui a primeira partida.
