# Braia

A **Braia** da Super Brain: o Hermes Agent com a identidade da Super Brain. Tudo o que o Hermes faz
continua igual; muda a marca. Instala em Windows, Linux e macOS com um comando.

## Instalar

| Sistema | Cole no terminal (sem administrador e sem `sudo`) |
|---|---|
| Windows (PowerShell) | `irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1 \| iex` |
| Linux | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash` |
| macOS (Apple Silicon, M1 ou mais novo) | `curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh \| bash` |

A primeira instalação baixa o motor e pode levar vários minutos (cerca de 3 GB). O instalador mostra
o andamento. Depois, a Braia abre sozinha. Para conectar a inteligência artificial, rode `braia configurar`.

Requisitos: Windows 10/11, Linux (glibc 2.35 ou mais novo, por exemplo Ubuntu 22.04+) ou macOS com
chip Apple Silicon; 8 GB livres em disco; internet. **Mac com processador Intel não é suportado.**

## Comandos do dia a dia

`braia` (abre) · `braia parar` · `braia reiniciar` · `braia estado` · `braia configurar` · `braia desinstalar`

## Conectar a um servidor remoto (VPS, outro computador)

O próprio Hermes já sabe se conectar a um servidor remoto. Não há modo especial no instalador. Se o
cliente quiser isso, peça ao Claude ou ao Codex, por exemplo:

> Instale a Braia no meu servidor Linux (acesso por SSH: `usuario@endereco`), crie o túnel SSH até a
> porta do servidor da Braia e conecte a Braia deste computador a ele.

## Como funciona (para a equipe)

- O instalador baixa o executável `braia` desta release, confere o SHA-256 e roda.
- O `braia` instala o **motor**, que é o Hermes Agent **fixado na versão 0.21.7**, a partir da nossa
  cópia [`braia-motor`](https://github.com/superbrainpericiaadm/braia-motor) (ramo e tag `braia-0.21.7`).
  Atualizações do Hermes oficial **não chegam sozinhas**: para subir de versão, atualizamos o
  `braia-motor`, testamos em máquina limpa e só então trocamos a versão aqui (`versao.json`).
- A identidade visual é aplicada por skin e CSS, sem alterar o código do Hermes.
- Versão, endereço do repositório e do motor ficam em `versao.json`; depois de editar, rode
  `python build/sincronizar-versao.py`.
- Registro de testes: [docs/AUDITORIA-0.4.0.md](docs/AUDITORIA-0.4.0.md). Detalhes de instalação:
  [docs/INSTALACAO.md](docs/INSTALACAO.md).

Licenças de terceiros (Hermes Agent, MIT): [AVISOS-DE-TERCEIROS.md](AVISOS-DE-TERCEIROS.md).
