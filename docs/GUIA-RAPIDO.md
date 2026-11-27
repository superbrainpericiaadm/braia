# Guia rápido da Braia

> **Documento do instalador antigo (programa `braia`, até a 0.4.x), que não é mais usado.**
> Desde 27/11/2026 a instalação é a do [README](../README.md): o aplicativo completo, pela página
> de versões, ou o instalador original do Hermes pelo comando de uma linha. Os comandos `braia ...`
> descritos abaixo não existem na instalação atual.

Para quem vai instalar e usar. O detalhe de cada opção está em [INSTALACAO.md](INSTALACAO.md).

## 1. Escolha onde a Braia vai rodar

| | **LOCAL** | **VPS** |
|---|---|---|
| Motor, agendador, tarefas e dados | no seu computador | no **seu** servidor (Linux com systemd) |
| O que fica no seu computador | tudo | a interface, o atalho e um túnel SSH |
| Computador desligado ou suspenso | nada roda; ao abrir de novo, continua do que ficou gravado | as tarefas continuam no servidor |
| Fechar a janela da interface | o motor continua até você parar ou desligar | nada muda no servidor |
| O que você precisa ter | 6 GB livres | acesso SSH ao servidor, com `sudo` ou como root |

Nos dois modos a IA responde pelo provedor que você conectar (etapa 3). Rodar em modo LOCAL não é
rodar a IA sem internet: o motor fica no seu computador, o modelo fica no provedor.

## 2. Cole o comando do seu sistema

O comando pergunta **LOCAL ou VPS** e, no modo VPS, o endereço SSH do seu servidor. Use um terminal
comum, sem administrador e sem `sudo`.

| Sistema | Onde colar | Comando |
|---|---|---|
| Windows 11 | PowerShell | `irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1 \| iex` |
| Linux | Terminal | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash` |
| macOS | Terminal | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash` |

Para escolher o modo já no comando (necessário quando não há terminal interativo):

| Sistema | Modo | Comando |
|---|---|---|
| Windows | LOCAL | `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -Modo local` |
| Windows | VPS | `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -Modo vps -Vps usuario@endereco` |
| Linux e macOS | LOCAL | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash -s -- --modo local` |
| Linux e macOS | VPS | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash -s -- --modo vps --vps usuario@endereco` |

O instalador baixa o executável da release por HTTPS, confere o SHA-256, prova que ele roda na sua
máquina e só então instala. No fim ele mostra uma linha de resumo com o modo, se iniciou e se a
interface abriu, e cria o atalho **Braia** (área de trabalho e menu no Windows e no Linux;
`Braia.app` e um alias na Mesa no macOS).

A primeira instalação do motor demora vários minutos e ocupa cerca de 3 GB, no computador (LOCAL)
ou no servidor (VPS).

### Modo VPS: o que acontece no servidor

`usuario@endereco` é o **seu** servidor; pode ter porta (`usuario@endereco:2222`) ou ser um apelido
do seu `~/.ssh/config`. O instalador usa o SSH do seu computador, com a sua chave ou a sua senha:
nenhuma credencial de servidor vem embutida, e nenhum servidor da Super Brain é usado.

Antes de alterar qualquer coisa ele mostra o servidor, o usuário e o que vai fazer, e pede
confirmação (`--sim` ou `-Sim` confirma sem perguntar). No servidor ele instala a Braia como
serviço do sistema: usuário próprio sem login, início junto com o servidor, reinício em caso de
falha, porta só em `127.0.0.1`. Nenhuma porta é aberta para a internet; a interface chega ao
servidor pelo túnel SSH. Se o servidor já tiver a Braia, ele só conecta.

## 3. Conecte o provedor de IA

É uma etapa separada da instalação. Enquanto ela não for feita, a Braia abre mas não responde.

```
braia configurar
```

No modo VPS o mesmo comando abre o fluxo no servidor, pelo seu SSH. A chave do provedor é digitada
no fluxo do próprio motor; o instalador não a pede, não a mostra e não a grava em registro.

## 4. Dia a dia

| Para | Faça |
|---|---|
| Abrir | atalho **Braia**, ou `braia abrir` |
| Ver o que está rodando e onde | `braia estado` |
| Parar | `braia parar` (LOCAL: encerra o motor e tudo o que ele iniciou; VPS: fecha só o túnel) |
| Fechar só a janela da interface | feche a janela, ou `braia app fechar` (o motor e as tarefas não são afetados) |
| Ver registros | `braia registros` |
| Saber o que aconteceu depois de uma queda | `braia recuperacao` |
| VPS: estado, registros e reinício do serviço | `braia vps estado`, `braia vps registros`, `braia vps reiniciar` |
| Conferir o modo | `braia modo` |

Fechar a janela da interface **não** para o motor. No modo LOCAL ele para com `braia parar`, com o
atalho **Braia - Parar** (menu Iniciar, ou botão direito no atalho no Linux) ou quando o
computador é desligado; não há início automático, então depois de religar use o atalho.

Depois de uma queda (falta de energia, processo encerrado à força), a conversa e o histórico
gravados continuam lá. Uma execução agendada que estava em andamento **não** é repetida sozinha;
`braia recuperacao` mostra o que ficou interrompido. Agendamentos recorrentes perdidos enquanto
estava desligado rodam uma vez na volta; os de horário único com mais de dois minutos de atraso
não rodam.

## 5. Atualizar, trocar de modo, desinstalar

- **Atualizar ou reinstalar:** cole de novo o comando da etapa 2. Sem informar o modo, o
  instalado é mantido; configuração, credenciais, dados e atalho são preservados, e nunca ficam
  dois motores nem dois serviços. Se a versão nova não iniciar, o executável anterior volta.
- **Trocar de modo:** repita o comando com o outro modo. De VPS para LOCAL, nada é parado nem
  removido no servidor.
- **Desinstalar do computador, guardando os dados:** acrescente `--desinstalar` (Windows:
  `-Desinstalar`).
- **Desinstalar apagando os dados:** `--desinstalar --apagar-dados` (Windows: `-Desinstalar
  -ApagarDados`).
- **Remover do servidor (modo VPS):** `braia vps remover-servidor --confirmo`, com
  `--apagar-dados` para apagar também os dados. Desinstalar do computador não mexe no servidor.

Só o que é da Braia sai: outras instalações do Hermes ou da Braia no mesmo computador
não são tocadas.

## Sistemas e limites

| Sistema | Situação |
|---|---|
| Windows 11 x64 | motor, atalho e interface com a identidade Braia |
| Windows 11 ARM64 | motor e atalho; **sem a interface**: não há aplicativo de mesa para essa arquitetura |
| Linux x64 e ARM64, com glibc e área de trabalho (verificado no Ubuntu 24.04) | motor, atalho e interface com a identidade Braia |
| macOS Apple Silicon (verificado no macOS 15) | motor, atalho e interface com a identidade Braia |
| macOS Intel | o modo LOCAL **não funciona** nesta versão: o motor não instala nesse sistema, e o instalador explica isso. O modo VPS a partir dele não foi verificado |
| Servidor do modo VPS | Linux x64 ou ARM64 com systemd (verificado no Ubuntu 24.04 e 26.04) |

Onde não há aplicativo de mesa da Braia para o sistema, o instalador diz isso e instala o motor e
o atalho; nenhum painel genérico é aberto no lugar. A situação verificada de cada combinação, com
as evidências, está em [AUDITORIA-0.4.0.md](AUDITORIA-0.4.0.md).

Os executáveis não têm assinatura de código nem notarização (não há certificado): o Windows pode
mostrar o aviso do SmartScreen e o macOS, o do Gatekeeper. A integridade é garantida pelo SHA-256
conferido antes de instalar. Nenhuma proteção do sistema é desativada pelo instalador.
