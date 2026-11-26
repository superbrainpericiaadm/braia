# Registro de auditoria — versão 0.3.0 (26/11/2026)

Critério usado em todo o documento: **uma compilação bem-sucedida conta como validação do build. A
validação da instalação e do serviço exige execução na plataforma correspondente.** O que não foi
executado na plataforma está listado como pendente, com o motivo.

## Resumo

| Plataforma | Build | Instalação limpa, reinstalação e partida (local) | Serviço (VPS) | Motor real |
|---|---|---|---|---|
| Linux x64 | **verificado** | **verificado** (bancada 106/106) | **verificado** com systemd (bancada 74/74); reinício do host **pendente** | **verificado** nos dois modos |
| Windows x64 | **verificado** | **verificado** (bancada 111/111) | **pendente** — exige administrador | **pendente** |
| Linux ARM64 | pendente | pendente | pendente | pendente |
| macOS Intel | pendente | pendente | pendente | pendente |
| macOS Apple Silicon | pendente | pendente | pendente | pendente |
| Windows ARM64 | pendente | pendente | pendente | pendente |

## Ambientes usados

| | Ambiente | Observações |
|---|---|---|
| A | Windows 11 Home (10.0.26200), x64, Windows PowerShell 5.1, Python 3.12.10 | sessão **sem** administrador; só motor simulado (o motor real não pode ser iniciado nesta máquina) |
| B | Servidor de testes Linux: Ubuntu 26.04, x64, glibc 2.43, systemd, acesso root | hospeda outras instâncias de teste da Braia, que não podiam ser tocadas; reinício do host não autorizado |

Não havia Mac, hardware ARM64, sessão de administrador no Windows nem login no GitHub.

## Build

| Alvo | Comando | Resultado |
|---|---|---|
| Windows x64 (A) | `powershell -NoProfile -ExecutionPolicy Bypass -File build\compilar-windows.ps1` | `braia-0.3.0-windows-x64.exe`, 8.424.676 bytes, SHA-256 `2133582f8596507f5423e8cc10de7b961d58ab21bde422b4ed3961341e9d49b3`; o executável se identifica como 0.3.0, windows, x64 |
| Linux x64 (B) | `bash build/compilar-linux.sh` | `braia-0.3.0-linux-x64`, 33.268.640 bytes, SHA-256 `a54c0f8ef1ff258d0ed2a5d8d11647500c66696fa84e75992d721ee669383550`; trava de glibc: maior versão exigida 2.17, alvo 2.35, aprovado |

São compilações de verificação, feitas fora do GitHub. Os executáveis a distribuir são os que o
GitHub Actions gerar; os SHA-256 serão outros.

## Testes de unidade

`python -m unittest discover -s testes -p "test_*.py"` — 17 de 17 em A (Python 3.12.10) e em B
(Python 3.14.4).

## Instalação em uma linha, modo local

Bancadas que executam o comando de uma linha de verdade contra um servidor HTTPS local, com o motor
simulado, em pasta isolada.

| Plataforma | Comando | Resultado |
|---|---|---|
| Linux x64 (B, usuário comum) | `bash testes/testar-instalador.sh <atual> <anterior>` | 106 passaram, 0 falharam |
| Windows x64 (A) | `powershell -File testes\testar-instalador.ps1 -Atual <atual> -Anterior <anterior> -ComPath` | 111 passaram, 0 falharam, 0 pulados |

O que as bancadas conferem, nos dois sistemas:

| Exigência | Como é conferida |
|---|---|
| Instalação limpa | comando de uma linha instala, confere o SHA-256 e mostra versão, modo e se iniciou |
| Reinstalação | mesma versão por cima: reconhece a instalação e preserva configuração e credencial |
| Partida em primeiro plano | a Braia responde na porta; a tela informa versão, modo, sucesso e início automático desativado |
| Sem duplicados | instalar de novo com a Braia rodando não abre outra; segundo `braia iniciar` sai com 23 |
| Encerrar o processo interrompe a sessão | Linux: encerrar o processo; Windows: **fechar a janela do console**. Servidor e agendador saem junto e a porta fecha |
| O comando instalado volta a iniciar | `braia` inicia de novo com a porta guardada; também depois de queda brusca |
| Início automático desativado | Linux: sem unidade de usuário, autostart ou crontab. Windows: sem chave Run, atalho em Inicializar, tarefa agendada ou serviço |
| Versão explícita | versão anterior instalada por release em rascunho, com credencial só no ambiente |
| Atualização | de uma versão para outra, preservando configuração e credencial |
| Falha de download | versão inexistente e rascunho sem credencial: código 30, instalação anterior intacta |
| Falha de integridade | arquivo adulterado depois da soma e `--sha256` divergente: código 31, instalação anterior intacta |
| Artefato incompatível | release sem executável da plataforma, arquivo que não é executável e executável de outra versão: código 32, instalação anterior intacta |
| Falha de partida | a versão nova não inicia: código 20 e executável anterior restaurado |
| Limites | endereço sem HTTPS (2), opções inválidas (2), modo VPS sem elevação (10, antes de qualquer mudança) |
| Outro `braia` na máquina | é mantido; o comando passa a ser `braia-testes` |
| Credenciais | a credencial de acesso e a credencial de teste não aparecem em telas, registros nem linhas de comando; o segredo que o motor imprime chega mascarado ao registro |
| Endereços | todos os pedidos registrados pelo servidor de teste foram aos caminhos esperados (60 no Windows); os instaladores só citam `github.com`, `api.github.com` e `raw.githubusercontent.com` |
| Desinstalação | preservando dados (reinstalar aproveita) e apagando tudo; no Windows, o PATH do usuário volta byte a byte ao valor anterior |

## Serviço do sistema, modo VPS

### Linux x64 com systemd (B, root)

`sudo bash testes/testar-servico.sh <atual> <anterior>` — 74 passaram, 0 falharam (duas rodadas).

| Exigência | Como é conferida |
|---|---|
| Porta de outro programa | recusa com o código 22, sem criar usuário, unidade, regra ou pasta; o outro programa segue atendendo |
| Instalação limpa | comando de uma linha com `sudo`: serviço ativo, respondendo; resumo com versão, modo, sucesso e como consultar |
| Início no boot | unidade habilitada (`enabled`, `multi-user.target`) |
| Independe da sessão | processo sem terminal, filho do PID 1, em `/system.slice`, usuário do serviço sem sessão de login |
| Reinício em falha | `kill -9` no processo principal: volta sozinho, com PID novo, e responde |
| Operação | `servico reiniciar`, `parar`, `iniciar` e `registros` |
| Porta restrita | root alcança; outro usuário da máquina é recusado; a regra cita só a porta da Braia |
| Reinstalação | sem repetir opções: mesma porta, mesma credencial, um único servidor |
| Versão explícita e volta | troca de versão com reinício do serviço; credencial preservada |
| Falhas com o serviço no ar | download (30) e integridade (31): o serviço nem reinicia |
| Credenciais | ausentes das telas, dos registros e do journal; arquivo da credencial `640 root:braia-testes` |
| Desinstalação | preservando dados, reinstalação que os aproveita, e remoção total: sem usuário, unidade, regra, pasta ou comando |

Antes e depois de cada rodada foi tirado um retrato das outras instâncias do servidor (estado,
número de reinícios e horário de início de cada serviço, e tabelas de firewall): **idênticos**.

### Com o motor real (Linux x64, B)

| Ensaio | Executável | Resultado |
|---|---|---|
| Modo VPS, conjunto completo | compilação anterior da 0.3.0 | instalação limpa em cerca de 3,5 min; serviço em `/system.slice`, sem sessão de login; um servidor e um agendador; porta restrita; volta em 12 s após `kill -9`; reinstalação preserva porta e credencial; versão explícita por rascunho com credencial via `sudo --preserve-env`; falhas 30, 31 e 2 com o serviço no ar sem reiniciá-lo; credencial com 0 ocorrências em telas, registros, journal e linhas de comando; desinstalação sem sobras |
| Modo VPS, conjunto curto | **executável final** (`a54c0f8e…`) | instalação limpa em 206 s; "iniciou com sucesso: SIM"; etapa pendente do provedor de IA informada; porta restrita; volta em 12 s após `kill -9`; credencial com 0 ocorrências; desinstalação sem sobras |
| Modo local, terminal emulado | compilação anterior da 0.3.0 | **fechar o terminal encerra tudo em 1 s**; nada volta sozinho depois; sem unidade de usuário, autostart ou crontab; o comando instalado inicia de novo; Ctrl+C encerra em 1 s; `kill -9` no processo principal derruba servidor e agendador |

A compilação anterior difere do executável final só em rotinas de desinstalação e na checagem de
porta. O modo local com motor real não foi repetido com o executável final.

**Serviço ativo após a desconexão do SSH:** verificado. Cada conferência acima foi feita em uma
conexão SSH nova, com o serviço iniciado em conexão anterior já encerrada, e o serviço não tem
sessão de login nem terminal.

**Reinício após reboot do host: não verificado.** Reiniciar o servidor de testes não estava
autorizado, porque ele hospeda outras instâncias. A evidência disponível é estática: a unidade está
habilitada em `multi-user.target`.

## Defeito encontrado durante a verificação, com efeito fora da bancada

Durante o primeiro ensaio do modo VPS no servidor de testes, `braia servico instalar --porta 59262`
ignorou a porta pedida e usou a padrão (59230), que naquele servidor pertence a outra instância de
teste da Braia. A regra de firewall da instalação passou a recusar conexões locais a essa porta
para os demais usuários.

- **Duração:** 2 min 35 s, das 13:34:47 às 13:37:22 UTC de 26/11/2026.
- **Efeito:** quem usava a outra instância pelo túnel pode ter perdido a conexão nesse intervalo.
  Nenhum dado foi alterado e o serviço da outra instância não reiniciou.
- **Agravante:** o instalador declarou "iniciou com sucesso", porque a resposta 200 veio do outro
  programa.
- **Reparo imediato:** regra removida e serviço de teste parado; a outra instância foi conferida
  (ativa, zero reinícios, respondendo aos usuários dela).
- **Correções no produto:**
  1. o argumento `--porta` volta a ser lido (a causa era a forma de declarar os argumentos);
  2. a instalação do serviço recusa, com o código 22 e antes de qualquer alteração, a porta em uso
     por outro programa;
  3. "iniciou com sucesso" exige que o supervisor desta instalação tenha gravado a partida;
  4. testes de unidade para os três pontos e a seção "porta ocupada" na bancada de serviço.
- **Conferência das correções:** com um ouvinte de teste na porta, a instalação saiu com 22 sem
  criar usuário, unidade ou regra; depois disso, todas as rodadas mantiveram as outras instâncias
  idênticas ao retrato anterior.

## Validações pendentes

| # | O que falta | Por quê | O que já existe |
|---|---|---|---|
| 1 | Reinício do serviço após **reboot do host** (modo VPS) | reinício do servidor de testes não autorizado | unidade habilitada; conferir com `sudo reboot` e, depois, `sudo braia servico estado` |
| 2 | **Windows Service** (instalação, reinício em falha, independência da sessão, desinstalação) | não havia sessão de administrador | código do serviço e bancada `testes/testar-servico.ps1`, com sintaxe conferida e recusa sem administrador verificada; **nunca executados** |
| 3 | **Motor real no Windows** | o motor real não pode ser iniciado na máquina A | bancada com motor simulado aprovada |
| 4 | **macOS** Intel e Apple Silicon: build, instalação, LaunchDaemon | não havia Mac | roteiro de build, instalador e bancadas; **nunca executados** em macOS |
| 5 | **ARM64** em Linux e Windows | não havia hardware | o fluxo usa executores ARM64 nativos |
| 6 | **Primeira execução do fluxo no GitHub Actions** | não havia repositório nem login | YAML conferido com `actionlint` 1.7.12 (sem erros); as checagens do trabalho "conferir" foram rodadas localmente |
| 7 | **Release em rascunho** | sem acesso nem autorização para criá-la | o fluxo cria o rascunho; `build/montar-release.py` foi testado com os dois executáveis locais |
| 8 | Os comandos de uma linha contra o **GitHub real**, inclusive as variantes de repositório privado | depende dos itens 6 e 7 e do nome do repositório | exercitados contra um servidor que imita as releases e a API |
| 9 | `--exigir-atestado` | depende de um atestado real | — |
| 10 | Execução em distribuição com glibc antiga (por exemplo, Ubuntu 22.04) | o servidor de testes tem glibc 2.43 | exigência medida no executável: glibc 2.17 |
| 11 | Assinatura de código e notarização | não há certificado | ver "Limites conhecidos" em `ARQUITETURA.md` |

Os itens 2, 4 e 5 são cobertos pelo fluxo do GitHub Actions na primeira execução: cada executor
roda a bancada de instalação e a bancada de serviço da plataforma dele. Até lá, nada do que está
nesses itens pode ser tratado como validado.

## Como repetir

```
# unidade
python -m unittest discover -s testes -p "test_*.py"

# Linux ou macOS: duas compilações (a "anterior" é o mesmo código com outro número de versão)
BRAIA_VERSAO_DE_TESTE=0.0.1 bash build/compilar-linux.sh
bash build/compilar-linux.sh
bash testes/testar-instalador.sh saida/linux-x64/braia-0.3.0-linux-x64 saida/teste-0.0.1-linux-x64/braia-0.0.1-linux-x64
sudo bash testes/testar-servico.sh "$PWD/saida/linux-x64/braia-0.3.0-linux-x64" "$PWD/saida/teste-0.0.1-linux-x64/braia-0.0.1-linux-x64"

# Windows (PowerShell); a bancada de serviço exige PowerShell como Administrador
$env:BRAIA_VERSAO_DE_TESTE = '0.0.1'; powershell -File build\compilar-windows.ps1; Remove-Item Env:BRAIA_VERSAO_DE_TESTE
powershell -File build\compilar-windows.ps1
powershell -File testes\testar-instalador.ps1 -Atual saida\windows-x64\braia-0.3.0-windows-x64.exe -Anterior saida\teste-0.0.1-windows-x64\braia-0.0.1-windows-x64.exe -ComPath
powershell -File testes\testar-servico.ps1  -Atual saida\windows-x64\braia-0.3.0-windows-x64.exe -Anterior saida\teste-0.0.1-windows-x64\braia-0.0.1-windows-x64.exe

# conferências estáticas
python build/sincronizar-versao.py --conferir
actionlint .github/workflows/braia-release.yml
```

As bancadas de serviço alteram a máquina (serviço, usuário, regra de porta, PATH do sistema). Rode
só em máquina descartável ou de testes; elas se recusam a rodar onde já exista uma Braia de testes
em modo VPS.
