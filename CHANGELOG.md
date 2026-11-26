# Histórico de mudanças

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
