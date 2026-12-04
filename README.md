# Braia

A **Braia** da Super Brain: o Hermes Agent com a identidade da Super Brain. Tudo o que o Hermes faz
continua igual; muda a marca. Há duas formas de instalar, as mesmas do Hermes.

## 1. Aplicativo (janela e motor juntos: instala, abre e usa)

Baixe o instalador na página de versões e abra:
**https://github.com/superbrainpericiaadm/braia/releases**

| Sistema | Arquivo |
|---|---|
| Windows 10/11 (64 bits) | `Braia-<versão>-windows-x64-instalador.exe` |
| macOS (Apple Silicon, M1 ou mais novo) | `Braia-<versão>-macos-arm64.dmg` |
| Linux (Ubuntu 24.04 ou mais novo) | `Braia-<versão>-linux-x64.AppImage`, `.deb` ou `.rpm` |

O aplicativo já traz o motor dentro (cerca de 2 GB); a instalação leva alguns minutos. Na primeira
abertura ele pede o provedor de inteligência artificial. Os instaladores ainda não têm assinatura
de código: o Windows e o macOS mostram um aviso de segurança antes de instalar.
**Mac com processador Intel não é suportado.**

## 2. Terminal e servidor (comando de uma linha)

| Sistema | Cole no terminal (sem administrador e sem `sudo`) |
|---|---|
| Windows (PowerShell) | `irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1 \| iex` |
| Linux e macOS | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash` |

É o instalador **original** do Hermes, sem alteração, apontado para a nossa cópia do motor. Por isso
o processo, as pastas e os comandos são os do Hermes: o comando instalado é `hermes`
(`hermes`, `hermes setup`, `hermes gateway`, `hermes serve`), e a Braia já vem pronta: identidade,
equipe de fábrica e skin. É o caminho para servidores (VPS) e para quem usa o terminal.

Numa máquina que já tem o Hermes instalado, este comando usa as mesmas pastas do Hermes
(`~/.hermes` ou `%LOCALAPPDATA%\hermes`). Não rode nela sem antes guardar o que existe.

## Conectar a um servidor remoto (VPS, outro computador)

O próprio Hermes já sabe se conectar a um servidor remoto. Não há modo especial no instalador.

1. **Na VPS** (Linux, com o usuário que vai rodar a Braia): cole o comando de uma linha da seção 2.
   Leva cerca de 3 minutos. Depois, `hermes setup` (provedor de IA) e `hermes gateway install`
   (deixa a Braia ligada 24 horas, como serviço).
2. **No computador** (aplicativo Braia): Configurações → Gateways → Esta janela → **Conectar via SSH**.
   Informe o host, o usuário e o arquivo da chave (o aplicativo sugere os do próprio computador:
   troque pelos da VPS), clique em **Testar SSH** (a resposta certa é "Acessível … Braia encontrada")
   e depois em **Salvar e reconectar**. A primeira conexão leva cerca de um minuto e pode mostrar um
   aviso de tempo esgotado; o aplicativo conecta sozinho em seguida. O endereço da VPS passa a
   aparecer no rodapé da janela, e nas próximas aberturas o aplicativo já volta ligado nela. Para
   voltar ao motor do computador, escolha **Gateway local**.

Aplicativo e VPS usam o mesmo motor, então o funcionamento é o mesmo nos dois. Na VPS não rode
`hermes update`: a versão é a que a Super Brain testou. Se preferir, peça ao Claude ou ao Codex:

> Instale a Braia no meu servidor Linux (acesso por SSH: `usuario@endereco`) e conecte o aplicativo
> Braia deste computador a ele por SSH.

## Conexões de canais na entrega

Na entrega, a Super Brain já deixa a Braia conectada ao **Google** e ao **Telegram** ou **WhatsApp**.

A única conexão que **não** é feita na entrega é a da **Meta** (Instagram e Facebook).

Para quem precisa publicar ou integrar com as redes da Meta, a alternativa mais simples é abrir uma
conta no **Zernio** em nome do cliente. Mesmo assim, o **Meta Business** continua precisando ser
configurado, pelo cliente ou pela assessoria dele.

O apoio com Zernio e Meta Business pode ser apresentado como **serviço adicional** (opcional e
diferencial). Ele não faz parte do escopo padrão da entrega.

## Como funciona (para a equipe)

- O **motor** é um só, para o comando de uma linha e para o aplicativo: o Hermes Agent de 28/09/2026,
  na nossa cópia [`braia-motor`](https://github.com/superbrainpericiaadm/braia-motor) (ramo
  `braia-0.21.4`). Sobre o Hermes entra só a roupa da Braia: ela se apresenta como Braia, já traz a
  equipe de fábrica (Juliana, Fernanda, Paulo, Angélica e Davi) e a skin do terminal. Como é o mesmo
  motor, o aplicativo de um computador conversa com a Braia de terminal instalada numa VPS.
- `install.sh` e `install.ps1` só baixam o instalador original dessa cópia, num commit travado, e o
  executam com o endereço da cópia. Nada vem do repositório oficial do Hermes: atualização do Hermes
  **não chega sozinha**. Para subir de versão, atualizamos o `braia-motor`, testamos em máquina limpa
  e só então trocamos o commit em `versao.json` (depois, `python build/sincronizar-versao.py`).
- O **aplicativo** é compilado no GitHub Actions (fluxo "Braia - aplicativo de mesa") a partir da
  fonte do Hermes, com a identidade da Braia aplicada por cima (`app/`).
- Prova do comando de uma linha em máquinas limpas: fluxo "Braia - prova do instalador original".
- As pastas `src/`, `build/` e `testes/` e os documentos em `docs/` são do instalador antigo
  (programa `braia`, até a 0.4.x), que não é mais usado.

Licenças de terceiros (Hermes Agent, MIT): [AVISOS-DE-TERCEIROS.md](AVISOS-DE-TERCEIROS.md).
