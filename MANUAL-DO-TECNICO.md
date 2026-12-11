# Manual do técnico — instalação da Braia (plano único)

Revisão de 11/12/2026 para a versão candidata 0.5.0-rc.1. Substitui, para as instalações novas, o GUIA-DIEGO v1.3 e o
manual de implantação de 28/11. Escrito para quem instala: técnico da SuperBrain ou parceiro.

**Regras que valem em todo o manual**

- Nenhuma senha, chave, token ou código vai para documento, print, mensagem de grupo ou repositório. A chave de
  licença chega por um canal privado da SuperBrain. Use o campo de entrada do instalador para colar a chave.
- Nunca rode `hermes update`, `braia update` nem `git pull` dentro da Braia. Quem atualiza é a SuperBrain, pelo canal
  (`braia atualizar`). A Braia recusa esses comandos de propósito.
- Antes de começar, confirme com o cliente: produto (contadora, engenheira ou pericial), quantos computadores, se terá
  VPS, e qual canal vai usar no dia (WhatsApp ou Telegram) junto com o Google.

Todo capítulo segue o mesmo formato: **Pré-requisitos · Comando · O que aparece · Como conferir · Se falhar**.

---

## Sumário

0. Instalação de teste (homologação)
1. Liberar a instalação (SmartScreen, antivírus, Gatekeeper)
2. Escolher o cenário (A–G)
3. Cenário A — um computador, sem VPS (modo local)
4. Cenário B — VPS + primeiro computador
5. Cenário C — VPS sozinha (servidor), computadores depois
6. Cenário D — Mac
7. Cenário E — computador adicional numa VPS que já tem Braia
8. Cenário F — reinstalar / trocar de computador
9. Cenário G — remover
10. Depois da instalação: o que acontece na tela
11. Google (Gmail, Drive, Agenda) — vai junto com WhatsApp ou Telegram
12. WhatsApp (QR code)
13. Telegram
14. Cloudflare configurado
15. Domínio do cliente no Cloudflare
16. Vercel adequada
17. Checklist de dependências por skill e por produto
18. Se falhar — WhatsApp, túnel SSH e outros
19. Manutenção: comandos `braia`
20. Textos prontos para colar no Claude Code ou no Codex
21. Arquivos que ficam na Área de Trabalho do cliente

---

## 0. Instalação de teste (homologação)

Use o canal `rc` da Braia 0.5.0-rc.1 para ensaiar o mesmo fluxo de instalação. Os comandos deste capítulo já selecionam o canal e fixam a revisão do instalador em `$ref` no PowerShell e `ref` no Linux. O capítulo 21 tem o modelo de entrega comercial para quando o canal `producao` for publicado.

### Dados que o técnico precisa

| Campo | O que informar |
| --- | --- |
| Produto | `contadora`, `engenheira` ou `pericial`, exatamente como escrito aqui |
| Modo | `local` no Windows sem VPS, `servidor` na VPS Linux, `cliente` no Windows que vai se conectar à VPS |
| Código do cliente | Identificador sem espaços, em minúsculas, como `teste-contadora-local-01` ou `teste-contadora-vps-01`. Para Windows + VPS, use o mesmo código nos dois lados. Para outro ensaio independente, use outro código, por exemplo `teste-contadora-vps-02` |
| Chave | Chave de teste do produto, entregue pela SuperBrain por canal privado. Digite ou cole quando aparecer `Chave de licenca` |
| VPS | Só informe no modo `cliente`. Use `braia-tunel-<codigo>@<IP>`. As três instâncias iniciais de homologação usam o IP `179.199.139.199` |

O instalador do aplicativo para Windows tem cerca de 1,9 GB. Depois do download, a etapa de instalação silenciosa pode levar vários minutos. Na prova da Contadora, o Windows local levou cerca de 18 minutos e o Windows com VPS já pronta levou cerca de 6 minutos. Aguarde o relatório final antes de abrir a Braia pelo menu Iniciar.

Cada produto tem uma chave reutilizável para ambos os cenários. O plano de teste permite computadores ilimitados e novos downloads sem cota. Cada link temporário vale 15 minutos. Se expirar, rode novamente o mesmo comando para gerar outro. A instalação da VPS não consome vaga.

As instalações do Windows usam o mesmo aplicativo, diretórios e porta local. Para testar várias ao mesmo tempo, use VMs ou computadores distintos. Para repetir do zero na mesma VM, volte ao snapshot inicial. Use `braia remover` para encerrar o ensaio e liberar a vaga. Use contas de teste para Google, IA e WhatsApp ou Telegram.

| Produto | Windows local | Windows conectado à VPS |
| --- | --- | --- |
| Contadora | `teste-contadora-local-01` | `teste-contadora-vps-01` |
| Engenheira | `teste-engenheira-local-01` | `teste-engenheira-vps-01` |
| Pericial | `teste-pericial-local-01` | `teste-pericial-vps-01` |

### Windows local

Abra o PowerShell na VM ou no computador de teste. Este exemplo instala a Contadora. Para outro produto, troque `contadora` e o código na última linha pelos valores da tabela.

```powershell
$ref = '26d92c7a361aff471c7e71ca35a30155c5ec7119'
$script = (Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/superbrainpericiaadm/braia/$ref/instalar.ps1").Content
& ([scriptblock]::Create($script)) -Ref $ref -Canal rc -Produto contadora -Modo local -Cliente teste-contadora-local-01 -PedirLicenca
```

Ao terminar, abra outro PowerShell e rode `braia relatorio`. Confira `canal: rc`, `modo: local` e o produto no aplicativo. Use `braia licenca status` para conferir a licença.

### Windows com VPS de teste pronta

As três instâncias indicadas na tabela já estão na VPS de laboratório e têm o cliente OAuth preparado. Faça o login com a conta Google de teste ao seguir o capítulo 11. Para conectar o primeiro Windows ou mais um computador à mesma instância, abra o PowerShell e rode:

```powershell
$ref = '26d92c7a361aff471c7e71ca35a30155c5ec7119'
$script = (Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/superbrainpericiaadm/braia/$ref/instalar.ps1").Content
& ([scriptblock]::Create($script)) -Ref $ref -Canal rc -Produto contadora -Modo cliente -Cliente teste-contadora-vps-01 -Vps braia-tunel-teste-contadora-vps-01@179.199.139.199 -PedirLicenca
```

Troque o produto e as duas ocorrências de `teste-contadora-vps-01` se for testar outro produto. Use o IP do servidor que hospeda aquela instância.

Na primeira tentativa de cada computador, aparece `ACAO DO TECNICO` com a linha `braia servidor autorizar --cliente ... --chave 'ssh-ed25519 ...'`. Envie **essa linha com a chave pública** ao responsável pela VPS de teste. Após a autorização, rode o mesmo bloco outra vez e cole a mesma licença. A segunda tentativa usa o mesmo registro de máquina.

Em outro PowerShell, rode `braia relatorio`. Confira `modo: cliente` e `tunel SSH: respondendo`. Abra a Braia e confirme que ela mostra o produto da VPS. O nome exibido pela edição Pericial é **BRAIA PERITA**.

### Subir mais uma Braia na VPS de laboratório (SuperBrain)

Use este passo quando precisar ensaiar o modo servidor ou subir outra instância com código próprio. Quem tem o acesso de administrador executa na VPS de laboratório. O laboratório já tem as imagens dos três produtos. Em outra VPS, se a imagem daquele digest ainda não estiver disponível localmente, a SuperBrain fornece o acesso de leitura ao GitHub Container Registry.

```bash
ref=26d92c7a361aff471c7e71ca35a30155c5ec7119
cliente=teste-contadora-vps-02
pasta="/root/.config/braia-homologacao/$cliente"
install -d -m 700 "$pasta"
curl -fsSLo "$pasta/instalar.sh" "https://raw.githubusercontent.com/superbrainpericiaadm/braia/$ref/instalar.sh" &&
  BRAIA_DIR="$pasta" bash "$pasta/instalar.sh" --ref "$ref" --canal rc --produto contadora --modo servidor --cliente "$cliente" --pedir-licenca
```

Use a mesma chave de teste da Contadora. Na VPS, confira `docker ps`, a porta em `/srv/braia/$cliente/porta` e a escuta em `127.0.0.1`. Em seguida use o comando de modo `cliente` no Windows com esse código. Se for ensaiar o login do Google nessa nova instância, a SuperBrain prepara o cliente OAuth no perfil da VPS antes do capítulo 11. Se precisar encerrar o ensaio da VPS, rode `docker compose down` na pasta da instância em `/srv/braia` e libere as vagas dos computadores com `braia remover`.

### Acessos e entrega da chave

- O técnico usa PowerShell, a chave de teste do produto e, no cenário com VPS, a autorização da chave pública do computador. O instalador lê o canal do GitHub e baixa o aplicativo e os pacotes pelo Cloudflare.
- A SuperBrain guarda uma chave por produto na VPS administrativa da SB, em `/root/.config/braia-homologacao/chaves/`, com acesso restrito ao administrador. O nome do arquivo é o produto. Entregue a chave ao técnico em canal privado, separada do manual e do comando. Para os ensaios, vale a mesma chave quantas vezes for preciso.
- Os cadastros de licença são manuais e identificáveis como testes no serviço de licenças da Braia. A validação usa o fluxo real de licença e download. Os testes de pagamento ficam fora deste roteiro.

---


## 1. Liberar a instalação

A Braia ainda não tem assinatura digital paga (Windows) nem assinatura Apple (Mac). Por isso o sistema avisa na
primeira vez. Isso é esperado; o que **não** se faz é desligar a proteção do computador inteiro.

**Pré-requisitos**: usuário com permissão de instalar programas; internet; o comando de instalação do cliente
(arquivo `COMANDO-INSTALAR-BRAIA.txt` na Área de Trabalho, capítulo 21).

### Windows

**Comando**: o PowerShell é aberto pelo menu Iniciar (digite *PowerShell*, abra normalmente, sem "Executar como
administrador" no modo local). O comando já leva `-ExecutionPolicy Bypass` **só para ele mesmo**; não altere a política
do computador.

**O que aparece e o que fazer**

| Aviso | Ação |
|---|---|
| SmartScreen "O Windows protegeu o computador" | **Mais informações → Executar assim mesmo** |
| Controle Inteligente de Aplicativos (Smart App Control) bloqueia sem opção | Não desligue. Clique com o botão direito no instalador baixado em `%USERPROFILE%\.braia\cache` → **Propriedades → Desbloquear → OK** e rode o comando de novo. Se ainda bloquear, fale com a SuperBrain (o Smart App Control, uma vez desligado, não volta sem reinstalar o Windows). |
| Antivírus (Defender, Avast, Kaspersky…) coloca o arquivo em quarentena | Restaurar o arquivo e criar **exceção só para a pasta** `%USERPROFILE%\.braia` e para `%LOCALAPPDATA%\Programs\Braia`. Nunca desligar o antivírus. |
| "A execução de scripts foi desabilitada neste sistema" | Você colou o comando sem o começo `powershell -ExecutionPolicy Bypass -c`. Cole a linha inteira do arquivo. |

### Mac

**Comando**: no Mac, o **Terminal** faz o papel do PowerShell (Aplicativos → Utilitários → Terminal, ou ⌘+Espaço e
digite *Terminal*). Cole a linha do arquivo `COMANDO-INSTALAR-BRAIA.txt` e tecle Enter.

**O que aparece e o que fazer**

| Aviso | Ação |
|---|---|
| "Braia não pode ser aberto porque a Apple não pôde verificar…" | Ajustes do Sistema → **Privacidade e Segurança** → descer até "Braia foi bloqueado" → **Abrir Mesmo Assim** → senha do Mac. |
| Continua bloqueando | No Terminal: `xattr -dr com.apple.quarantine /Applications/Braia.app` (tira a marca de "baixado da internet" **só do aplicativo da Braia**; o Gatekeeper continua ligado). O instalador já faz isso; repita só se o aplicativo foi copiado à mão. |
| "zsh: command not found: curl" | Raro; peça ao cliente para instalar as Ferramentas de Linha de Comando: `xcode-select --install`. |

### Linux

`chmod +x ~/Applications/Braia.AppImage` (o instalador já faz). Em Ubuntu 24.04+ sem `libfuse2`:
`sudo apt install libfuse2t64`.

**Como conferir**: o comando continua sozinho e mostra linhas `Braia [12s] …`. **Se falhar**: capítulo 18, item
"Instalador parou".

---

## 2. Escolher o cenário

O produto, o código do cliente, a licença e o cenário vêm da ficha de entrega da SuperBrain. O técnico escolhe a linha pelo dispositivo em que está rodando o comando. `local` e `cliente` rodam no computador. `servidor` roda na VPS Linux. Use os comandos do capítulo 0 para a versão candidata; os exemplos comerciais dos capítulos 3 a 7 dependem da publicação do canal `producao`.

| Situação do cliente | Cenário | Modo do comando | Conta vaga da licença? |
|---|---|---|---|
| Um computador, sem VPS | A | `local` | 1 por computador |
| Vai ter VPS e este é o primeiro computador | B | `servidor` (na VPS) + `cliente` (no computador) | VPS não; computador sim |
| Só preparar a VPS hoje | C | `servidor` | não |
| Computador é Mac | D | igual A ou E, no Terminal | igual |
| **Já existe Braia na VPS do cliente**, falta mais um computador | **E** | **só `cliente`** (`braia conectar`) | 1 |
| Computador trocado/formatado | F | liberar vaga + instalar de novo | troca a vaga |
| Cliente cancelou / remover | G | `braia remover` | libera a vaga |

> **Atenção (aprendizado de uma instalação com vários computadores)**: num escritório com vários computadores e uma Braia na VPS, o
> comando do cenário B instala **outra** Braia na VPS se for repetido no segundo computador. Do segundo computador em
> diante é sempre o cenário E: só o computador, o túnel SSH e a conexão pelo gateway remoto.

O limite de computadores comerciais vem do plano (3, 5, 10, 20 ou ilimitado). Se passar do limite, o instalador para e mostra o
link para contratar o adicional; não tente contornar.

---

## 3. Cenário A — um computador, sem VPS (modo local)

**Pré-requisitos**: chave de licença do cliente; produto; Windows 10 1803+ / 11, macOS 13+ (Apple Silicon) ou
Linux x64; 8 GB de disco livres; conta Google do escritório e o celular do WhatsApp (ou Telegram) por perto.

**Comando** (Windows, PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -c "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/instalar.ps1))) -Produto contadora -Modo local -Licenca CHAVE-DO-CLIENTE -Cliente codigo-do-cliente"
```

Mac/Linux (Terminal):

```bash
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/instalar.sh | bash -s -- --produto contadora --modo local --licenca CHAVE-DO-CLIENTE --cliente codigo-do-cliente
```

Troque `contadora` por `engenheira` ou `pericial`. `codigo-do-cliente` é um apelido sem espaço e **sem o nome
do cliente** (ex.: `esc-0142`), o mesmo que a SuperBrain usa na planilha.

**O que aparece** (na ordem): leitura do canal e versão → `licenca ok: 1 de 3 computadores em uso` → download do pacote
do produto (menos de 1 MB) → instalação do motor (o instalador original do Hermes, cópia da SuperBrain, com a trava de
atualização) → `aplicando o pacote …` (skills, SOUL, cores e nome do produto **antes** da primeira abertura) →
`cliente do app Google gravado` → download e instalação do aplicativo → relatório final.

**Como conferir**: em `pacote aplicado`, confira o produto e a contagem de skills do pacote (94 na Contadora, 39 na Engenheira e 45 na Pericial). A linha `skills carregadas` pode incluir também skills do motor. O atalho na Área de Trabalho/Iniciar se chama **BRAIA CONTADORA**
(ou do produto). Abra: a janela mostra BRAIA com o subnome do produto.

**Se falhar**: capítulo 18. O log fica em `%USERPROFILE%\.braia\logs` (Windows) ou `~/.braia/logs`.

---

## 4. Cenário B — VPS + primeiro computador

**Pré-requisitos**: VPS Linux (Ubuntu 22.04/24.04, 2 vCPU, 4 GB RAM, 30 GB) com acesso root por chave SSH; chave de
licença; no computador, o mesmo que o cenário A.

**Comando 1 — na VPS** (como root):

```bash
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/instalar.sh | bash -s -- --produto contadora --modo servidor --licenca CHAVE-DO-CLIENTE --cliente codigo-do-cliente
```

**O que aparece**: instala Docker e docker compose se faltarem → confere a licença (não gasta vaga) → baixa a imagem
do produto **por digest** (nunca `latest`) → sobe o serviço `braia-<cliente>` → cria o usuário de túnel
`braia-tunel-<cliente>` (só encaminha a porta da Braia; não abre shell) → agenda a cópia diária dos dados (03:30) →
mostra `pronto na VPS. Para cada computador: braia conectar …`.

**Comando 2 — no computador**: é o cenário E (capítulo 7), mesmo sendo o primeiro.

**Como conferir na VPS**: `docker ps` mostra `braia-<cliente>` "Up"; `cat /srv/braia/<cliente>/porta` mostra a porta;
`ss -ltn | grep <porta>` mostra `127.0.0.1:<porta>` (só local, nada aberto para a internet).
Cada cliente fica na **sua própria rede** do Docker (`docker network ls` mostra `braia-<cliente>`): a Braia de um
cliente não enxerga a de outro cliente nem os serviços da VPS (o instalador liga o serviço `braia-isolamento`, que
recusa conexões novas da rede do cliente para o próprio servidor). Conferir: `systemctl is-enabled braia-isolamento`
mostra `enabled`.

**Se falhar**: capítulo 18 ("docker compose falhou", "imagem sem digest").

---

## 5. Cenário C — VPS sozinha

Igual ao comando 1 do cenário B. Os computadores entram depois pelo cenário E, cada um com sua vaga.

---

## 6. Cenário D — Mac

Tudo igual aos cenários A ou E, trocando PowerShell por **Terminal** e usando a linha `curl … instalar.sh`. Diferenças:

- o aplicativo vai para `/Applications/Braia.app` (ou `~/Applications` se o usuário não for administrador);
- o túnel do cenário E vira um serviço do usuário (`~/Library/LaunchAgents/br.com.superbrain.braia.tunel.plist`) que
  sobe sozinho ao entrar no Mac;
- se o Mac pedir a senha ao abrir pela primeira vez, é o "Abrir Mesmo Assim" do capítulo 1.

---

## 7. Cenário E — computador adicional numa VPS que já tem Braia

Use quando **já existe uma Braia instalada na VPS do cliente** e falta ligar mais um computador. Não reinstala nada na
VPS: instala só o aplicativo no computador, cria o túnel SSH e conecta pelo gateway remoto.

**Pré-requisitos**: o cenário B/C já feito; IP da VPS; `codigo-do-cliente` igual ao da VPS; chave de licença (cada
computador gasta 1 vaga); no Windows, o "Cliente OpenSSH" (Configurações → Apps → Recursos opcionais; já vem no 10/11).

**Comando** (Windows):

```powershell
powershell -ExecutionPolicy Bypass -c "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/instalar.ps1))) -Produto contadora -Modo cliente -Licenca CHAVE-DO-CLIENTE -Cliente codigo-do-cliente -Vps braia-tunel-codigo-do-cliente@IP-DA-VPS"
```

Mac/Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/instalar.sh | bash -s -- --produto contadora --modo cliente --licenca CHAVE-DO-CLIENTE --cliente codigo-do-cliente --vps braia-tunel-codigo-do-cliente@IP-DA-VPS
```

Se a Braia já está instalada neste computador e só falta ligar à VPS: `braia conectar --vps braia-tunel-codigo@IP --licenca CHAVE --cliente codigo`.

**O que aparece**

1. `licenca ok: 2 de 3 computadores em uso`.
2. Na primeira vez em cada computador: **ACAO DO TECNICO** com uma linha `braia servidor autorizar --cliente … --chave 'ssh-ed25519 …'`.
   Copie essa linha, rode **na VPS como root** (ela grava a chave do computador só com permissão de túnel) e rode o
   comando do computador de novo.
3. `criando o tunel SSH (127.0.0.1:59250 -> VPS 127.0.0.1:<porta>)` — no Windows vira a tarefa agendada
   **"Braia - tunel SSH"** (sobe ao entrar no Windows); no Mac, o serviço do usuário; no Linux, `braia-tunel.service`.
4. Instalação do aplicativo já apontado para a Braia da VPS (conexão "remota" com o token da VPS; o técnico não vê nem
   digita esse token).

**Como conferir**: `braia relatorio` mostra `tunel SSH: respondendo`. Abra o aplicativo: as conversas e as skills são
as da VPS (as mesmas dos outros computadores do escritório).

**Se falhar**: capítulo 18, "Túnel SSH".

> Texto pronto para colar no Claude Code/Codex deste cenário: capítulo 20, texto E.

---

## 8. Cenário F — reinstalar ou trocar de computador

1. No computador velho (se ainda liga): `braia remover` — faz cópia dos dados e **libera a vaga**.
2. Se o computador velho não existe mais: peça à SuperBrain para liberar a vaga pelo painel (ou, de outro computador da
   licença, `braia licenca status` para ver as máquinas).
3. No computador novo: cenário A ou E.

---

## 9. Cenário G — remover

`braia remover` no computador (cópia em `braia-copia-<data>` na pasta do usuário, libera a vaga, tira atalhos, túnel e
aplicativo). Na VPS: `cd /srv/braia/<cliente> && docker compose down` (os dados ficam no volume
`braia-<cliente>-dados` e na cópia diária em `/srv/braia/backup`); apagar o volume só com ordem escrita do cliente.

---

## 10. Depois da instalação: o que acontece na tela

Fluxo do dia da entrega (siga com o cliente, de preferência em chamada com tela compartilhada):

1. Abra a Braia pelo menu Iniciar ou pelo atalho. Confira **BRAIA + nome do produto** e as cores do produto.
2. Na tela de boas-vindas, escolha o provedor de IA combinado com a SuperBrain (o login é do cliente, digitado por ele).
   > A tela de boas-vindas do provedor aparece em inglês ("Let's get you setup with Braia Agent"). É normal e não se altera: quem configura o provedor de IA na instalação é você, pelo Claude Code ou pelo Codex que conduz a instalação (capítulo 20); o cliente só digita o próprio login.
3. **Google**: capítulo 11 — entra com a **conta do escritório** (a que vai ser atendida), recebe o código/página
   "Google conectado".
4. **WhatsApp**: capítulo 12 — QR code lido pelo celular do escritório; **ou Telegram**: capítulo 13.
5. Teste final: mande "oi" pelo canal e peça à Braia "liste meus 3 últimos e-mails" e "o que tenho na agenda amanhã".
6. Deixe na Área de Trabalho o manual do produto e o comando de instalação (capítulo 21) e anote o código do cliente
   na planilha da SuperBrain.

---

## 11. Google (Gmail, Drive, Agenda) — vai junto com WhatsApp ou Telegram

**Regra**: quem conecta o WhatsApp ou o Telegram **também** conecta o Google do cliente no mesmo atendimento. Uma Braia
com canal e sem Google não lê e-mail nem agenda e o cliente acha que "não funciona".

**Pré-requisitos**: conta Google do escritório (e o celular dela, se tiver verificação em 2 etapas); a skill
`braia-google-login` (já vem no pacote de todos os produtos); o cliente do app Google gravado pelo instalador
(`cliente do app Google gravado`). Se o instalador avisou `cliente Google indisponivel`, rode `braia google` antes.

**Comando**: peça à própria Braia, no aplicativo ou no WhatsApp: **"Braia, vamos conectar a conta Google do cliente"** (ou "conecte minha conta Google"). Ela usa a skill `braia-google-login`
(no terminal, o equivalente é `python <pasta da Braia>/skills/base/braia-google-login/scripts/google_login.py start`).

**O que aparece**: um link `accounts.google.com` do app Google da Braia (o mesmo app, já em produção, para todos os
clientes). O cliente entra com a conta do escritório → se aparecer o aviso "o Google não verificou este app":
**Avançado → Acessar** → marcar **todas** as caixas (Gmail, Drive, Agenda, Contatos, Planilhas,
Documentos) → **Permitir** → página **"Google conectado"**.

**Como o código chega à Braia** (não há localhost nem copiar e colar): o Google devolve o navegador para
`instalar.superbrainpericia.com.br/api/google/retorno`; o portal guarda o código por poucos minutos e a Braia, que
ficou esperando em segundo plano, busca esse código pelo `state` e troca pelo token na própria máquina (o portal
nunca vê o token: o código só vale com o verificador PKCE que fica na Braia). Plano B, só se o portal estiver fora:
`setup.py --auth-code` com o endereço que o navegador mostrar.

**Como conferir**: a Braia responde "Google conectado" e o comando de conferência
(`setup.py --check` da skill google-workspace) mostra **AUTHENTICATED**. Teste: "liste meus 3 últimos e-mails",
"crie um evento amanhã 10h teste", "liste os arquivos recentes do Drive".

**Se falhar**

| Sintoma | Causa | O que fazer |
|---|---|---|
| `partial` em vez de AUTHENTICATED | alguma caixa ficou desmarcada | refazer o `start` e marcar todas |
| Link expirou / ERRO no `status` | passou de ~15 min | `start` de novo |
| Página de retorno não abre | portal de retorno fora do ar | plano B: copie o endereço inteiro da barra do navegador depois do "Permitir" e peça à Braia "use o auth-code com este endereço" (`--auth-code`) |
| `access_denied` | app Google em modo Teste e conta não cadastrada | avisar a SuperBrain (decisão de publicar o app é do Guilherme) |
| `google_client_secret.json` ausente | instalação antiga ou serviço indisponível | `braia google` |

O token do Google fica só no computador/VPS do cliente (`google_token.json`); nunca copie, envie ou fotografe.

---

## 12. WhatsApp (QR code)

**Pré-requisitos**: celular do escritório com o WhatsApp que vai atender, na mão do cliente; o número (ou números)
que poderão falar com a Braia; Google já conectado (capítulo 11).

**Comando**: no aplicativo, **Configurações → Canais → WhatsApp → Conectar**. No modo VPS, o técnico na VPS (como root):

```bash
docker exec -it -u hermes braia-<cliente> hermes whatsapp
```

Antes, os números autorizados ficam no `.env` da Braia (`WHATSAPP_MODE` e `WHATSAPP_ALLOWED_USERS`, números com DDI e
DDD, separados por vírgula) — o aplicativo pergunta isso na tela; no terminal, o próprio `hermes whatsapp` pergunta.

**O que aparece**: um QR code. No celular: WhatsApp → **Aparelhos conectados → Conectar um aparelho** → apontar a
câmera. Aparece "conectado" e o gateway reinicia.

**Como conferir**: de um número autorizado, mande **"oi"**; a Braia responde em até 1 minuto. `braia relatorio`
continua sem mostrar segredos.

**Se falhar**: capítulo 18, "WhatsApp".

---

## 13. Telegram

**Pré-requisitos**: Telegram do responsável; Google já conectado.

**Comando**: no Telegram, abra **@BotFather** → `/newbot` → nome "Braia <produto>" → usuário terminando em `bot`. O
BotFather mostra o token **na tela do cliente**: o próprio cliente (ou o técnico, sem copiar para lugar nenhum) cola
em **Configurações → Canais → Telegram** no aplicativo. Na VPS: `docker exec -it -u hermes braia-<cliente> hermes gateway setup`
e escolha Telegram (o token é digitado no terminal, nunca em arquivo de texto avulso).

**Como conferir**: mande `/start` e "oi" ao bot; a Braia responde. Restrinja quem pode falar (lista de usuários
permitidos) na mesma tela.

**Se falhar**: token colado com espaço → apague e cole de novo; "Unauthorized" → token revogado, gere outro no
BotFather (`/token`); sem resposta → `hermes gateway restart` (computador) ou `docker restart braia-<cliente>` (VPS).

---

## 14. Cloudflare configurado

Usado para: (a) o serviço de licenças e downloads da SuperBrain (já existe; o técnico não mexe) e (b) sites e domínios
que a Braia publica para o cliente (capítulos 15 e 16).

**Pré-requisitos (checklist)**

- [ ] Conta Cloudflare **do cliente** (e-mail do escritório, verificação em 2 etapas ligada). Nunca a conta da SuperBrain.
- [ ] Plano Free é suficiente para DNS, SSL e proxy.
- [ ] Token de API criado pelo cliente com escopo mínimo (Zona → DNS → Editar, só na zona do domínio dele). O token é
      colado por ele no aplicativo quando a Braia pedir; nunca em documento.

**Comando**: nenhum na instalação. Quando a Braia precisar publicar algo, ela pede o token pela tela.

**Como conferir**: painel Cloudflare → o domínio aparece "Ativo"; SSL/TLS em **Completo (estrito)**.

**Se falhar**: "Pendente" há mais de 24 h → os servidores de nome do registrador não foram trocados (capítulo 15).

---

## 15. Domínio do cliente no Cloudflare (se ele tiver domínio)

**Pré-requisitos**: o cliente sabe onde comprou o domínio (Registro.br, GoDaddy, Hostinger…) e tem o acesso; conta
Cloudflare do capítulo 14.

**Comando (passo a passo no navegador, com o cliente)**

1. Cloudflare → **Adicionar site** → digitar o domínio → plano Free → conferir os registros importados (principalmente
   **MX** e TXT do e-mail — se sumirem, o e-mail do escritório para).
2. Anotar os 2 servidores de nome que a Cloudflare mostrar.
3. No registrador (ex.: Registro.br → Domínio → DNS → **Alterar servidores DNS**), trocar pelos 2 da Cloudflare.
4. Esperar o e-mail "domínio ativo" (minutos a 24 h).

**Como conferir**: `nslookup -type=ns dominio.com.br` mostra `*.ns.cloudflare.com`; e-mail do escritório continua
chegando (mande um teste).

**Se falhar**: e-mail parou → recriar MX/SPF/DKIM na Cloudflare com os valores antigos do registrador; site antigo saiu do
ar → registro A/CNAME do site não foi importado, recriar.

Sem domínio próprio: pule; a Vercel dá um endereço `*.vercel.app` (capítulo 16).

---

## 16. Vercel adequada

Usada quando a Braia cria um site ou página para o cliente.

**Pré-requisitos (checklist)**

- [ ] Conta Vercel **do cliente** (login com o GitHub ou e-mail do escritório). Plano **Hobby** só serve para uso
      pessoal e não comercial; escritório que usa o site para atender clientes precisa do **Pro** — explique antes e
      deixe o cliente decidir (custo dele).
- [ ] Projeto criado pela Braia ou pelo técnico com o nome `site-<codigo-do-cliente>`.
- [ ] Domínio (se houver): Vercel → Project → **Settings → Domains → Add** → na Cloudflare criar o `CNAME`
      `www → cname.vercel-dns.com` (e o registro A do domínio raiz que a Vercel indicar) com a **nuvem cinza** (só DNS)
      para a Vercel emitir o certificado.
- [ ] Nenhum segredo no repositório do site; variáveis em **Settings → Environment Variables**.

**Como conferir**: `https://dominio.com.br` abre com cadeado; Vercel mostra o domínio "Valid Configuration".

**Se falhar**: "Invalid Configuration" → CNAME errado ou nuvem laranja ligada; erro 525/526 → SSL da Cloudflare em
"Flexível", trocar para "Completo (estrito)".

---

## 17. Checklist de dependências por skill e por produto

Marque antes de entregar. "Base" vale para todos os produtos.

### Base (todos os produtos)

| Skill / recurso | Precisa de | Quem fornece | Conferir |
|---|---|---|---|
| braia-google-login + google-workspace | conta Google do escritório; cliente do app Google (`braia google`) | cliente / SuperBrain | AUTHENTICATED (cap. 11) |
| Canal WhatsApp | celular do escritório; números autorizados | cliente | "oi" respondido (cap. 12) |
| Canal Telegram | conta Telegram; bot do BotFather | cliente | "/start" respondido (cap. 13) |
| Provedor de IA | login/assinatura do provedor combinado | cliente | resposta no aplicativo |
| Equipe/orquestradora | nada além do motor | pacote | `skills carregadas` > 0 |
| Sites (opcional) | Cloudflare + Vercel do cliente | cliente | cap. 14–16 |
| Zernio (redes sociais) | **adicional pago**, não vem na entrega | SuperBrain | — |
| Meta/Instagram oficial | **não incluso** na entrega | — | — |

### Por produto

| Produto | Skills | Dependências extras a conferir |
|---|---|---|
| **Contadora** | 94 | acesso do escritório aos portais (e-CAC, prefeitura, SEFAZ) feito **pelo cliente**; certificado digital A1 só no computador do cliente (nunca na VPS sem ordem escrita); planilhas no Drive conectadas |
| **Engenheira** | 39 | Drive com as pastas de projetos; leitor de PDF/plantas no computador; ART/CREA acessado pelo cliente |
| **Pericial** | 45 | Drive com os processos; acesso aos tribunais (PJe/eproc) feito pelo cliente com o certificado dele; Agenda para prazos |

Advogada não é produto (só pacote vazio de teste de layout): não instale em cliente.

---

## 18. Se falhar

Primeiro passo sempre: `braia relatorio` (não mostra segredos; pode ser enviado à SuperBrain) e o log em
`~/.braia/logs` (Windows `%USERPROFILE%\.braia\logs`).

### WhatsApp

| Sintoma | Conferir | Resolver |
|---|---|---|
| Não responde ao "oi" | o número está em `WHATSAPP_ALLOWED_USERS` (com 55 + DDD)? | corrigir na tela de Canais e reiniciar o gateway |
| QR code não aparece | o gateway está rodando? (`hermes gateway status`; VPS: `docker ps`) | `hermes gateway restart` / `docker restart braia-<cliente>` |
| Desconecta sozinho depois de dias | no celular, **Aparelhos conectados** ainda lista a Braia? Celular ficou 14+ dias sem internet? | reconectar pelo QR; manter o celular ligado à internet; conexão lenta → preferir a VPS |
| "logged out" / sessão inválida | o WhatsApp foi desconectado pelo celular; existe `<pasta da Braia>/whatsapp/session/creds.json`? | rodar `hermes whatsapp` (VPS: `docker exec -it -u hermes braia-<cliente> hermes whatsapp`), responder **y** em "Re-pair?" (limpa a sessão) e ler o QR de novo |
| Responde a todo mundo | `WHATSAPP_MODE` | deixar no modo de números autorizados |

### Túnel SSH (cenário E e VPS)

| Sintoma | Conferir | Resolver |
|---|---|---|
| Aplicativo "não conecta ao gateway remoto" | `braia relatorio` → `tunel SSH: NAO responde` | Windows: Agendador de Tarefas → **Braia - tunel SSH** → Executar; Mac: `launchctl kickstart -k gui/$(id -u)/br.com.superbrain.braia.tunel`; Linux: `systemctl --user restart braia-tunel` |
| `Permission denied (publickey)` no log do túnel | a chave deste computador foi autorizada na VPS? | rodar na VPS a linha `braia servidor autorizar …` que o instalador mostrou |
| `administratively prohibited` | porta errada (cliente diferente) | conferir `--cliente`; o usuário de túnel só abre a porta do próprio cliente |
| `Connection timed out` | a VPS está no ar? firewall libera a porta 22 (ou a porta SSH da VPS)? | painel da hospedagem; `ssh root@IP` do técnico |
| Túnel responde mas o app pede login | token do app trocado na VPS | rodar `braia conectar …` de novo (regrava a conexão) |
| Braia da VPS sem internet (não responde ao WhatsApp, não acessa Google) | `docker exec braia-<cliente> python3 -c "import urllib.request;print(urllib.request.urlopen('https://www.google.com').status)"` | firewall da VPS bloqueando a saída do Docker; `systemctl restart docker` e depois `systemctl restart braia-isolamento` |
| Na VPS, `docker ps` não mostra a Braia | `cd /srv/braia/<cliente> && docker compose logs --tail 50` | `docker compose up -d`; persistindo, chamar a SuperBrain |

Teste manual do túnel (sem expor nada): `ssh -N -L 59250:127.0.0.1:<porta> braia-tunel-<cliente>@IP` deve ficar
parado (é o esperado); `ssh braia-tunel-<cliente>@IP` deve fechar na hora ("This account is currently not available").

### Instalação

| Sintoma | Resolver |
|---|---|
| `Seu plano permite N computadores…` | limite da licença: liberar uma máquina antiga (cap. 8) ou contratar o adicional pelo link mostrado |
| `Esta licença está suspensa` | pagamento pendente/estornado: SuperBrain |
| `SHA-256 diferente` | download corrompido ou interceptado (Wi-Fi público, proxy). Rodar de novo em outra rede; não instalar o arquivo |
| `servidor rapido indisponivel; usando o espelho do GitHub` | no canal de teste, repita o comando mais tarde se o aplicativo não baixar: o Cloudflare serve os arquivos da RC e o espelho no GitHub ainda é rascunho |
| `docker compose falhou` | `cat` no log indicado; falta de disco (`df -h`) ou de memória |
| `imagem sem digest` / `ainda nao tem imagem liberada` | o canal ainda não liberou este produto: SuperBrain |
| A Braia diz que não pode se atualizar | correto: a SuperBrain atualiza. Use `braia atualizar` só quando a SuperBrain avisar |
| Aviso "Versões diferentes" no aplicativo | rode `braia atualizar`; se continuar, SuperBrain |

---

## 19. Manutenção: comandos `braia`

| Comando | Para quê |
|---|---|
| `braia relatorio` | diagnóstico sem segredos (produto, versão, skills, licença, túnel) |
| `braia licenca status` | plano, vagas usadas e computadores |
| `braia licenca liberar` | libera a vaga deste computador |
| `braia conectar --vps … --licenca … --cliente …` | liga este computador a uma Braia da VPS (cenário E) |
| `braia google` | regrava o cliente do app Google para a skill `braia-google-login` |
| `braia atualizar` | aplica **só** a versão liberada pela SuperBrain no canal |
| `braia remover` | cópia dos dados, libera a vaga e remove |
| (VPS) `braia servidor autorizar --cliente C --chave '…'` | autoriza o túnel de um computador |

---

## 20. Textos prontos para colar no Claude Code ou no Codex

Use quando o computador do cliente tiver Claude Code/Codex e você quiser que ele conduza. Troque só o que está em
MAIÚSCULAS; **não cole a chave de licença em chat de IA** — digite-a direto no terminal quando o comando pedir.

**A — um computador**

> Instale a Braia CONTADORA neste computador em modo local. Rode exatamente o comando do arquivo
> COMANDO-INSTALAR-BRAIA.txt que está na Área de Trabalho, no PowerShell (Windows) ou no Terminal (Mac). Não rode
> `hermes update`, `git pull` nem altere a política de execução do computador. Se o SmartScreen ou o Gatekeeper
> bloquear, me diga a mensagem exata em vez de desligar a proteção. No fim, rode `braia relatorio` e me mostre.

**B/C — VPS**

> Acesse a VPS IP-DA-VPS como root por SSH. Rode o comando de modo servidor do arquivo COMANDO-INSTALAR-BRAIA.txt
> (linha "VPS"). Não exponha nenhuma porta na internet, não instale Watchtower e não use imagem `latest`. No fim mostre
> `docker ps`, `cat /srv/braia/CODIGO-DO-CLIENTE/porta` e `ss -ltn | grep <porta>` (deve aparecer só 127.0.0.1).

**E — computador adicional (já existe Braia na VPS)**

> Já existe uma Braia instalada nesta VPS do cliente (IP-DA-VPS, cliente CODIGO-DO-CLIENTE). **Não instale nada na
> VPS.** Instale só neste computador, crie o túnel SSH e conecte o aplicativo pelo gateway remoto, com:
> `braia conectar --vps braia-tunel-CODIGO-DO-CLIENTE@IP-DA-VPS --cliente CODIGO-DO-CLIENTE --licenca <eu digito>`
> (ou, se o comando `braia` não existir, o comando de modo cliente do arquivo COMANDO-INSTALAR-BRAIA.txt).
> Se aparecer "ACAO DO TECNICO" com uma linha `braia servidor autorizar`, me mostre essa linha e espere eu rodar na
> VPS. No fim, rode `braia relatorio` e confirme "tunel SSH: respondendo".

**Conferência pós-instalação (qualquer cenário)**

> Rode `braia relatorio`. Depois confira, sem mostrar tokens: (1) a skill braia-google-login existe e o Google está
> AUTHENTICATED; (2) o gateway está rodando e o canal (WhatsApp ou Telegram) está conectado; (3) no modo VPS, o túnel
> responde. Me dê a lista do que está OK e do que falta, com o comando para corrigir cada item do capítulo 18 do
> MANUAL-DO-TECNICO.

---

## 21. Arquivos que ficam na Área de Trabalho do cliente

Para entrega comercial, depois da publicação do canal `producao`, a SuperBrain envia os dados já preenchidos. O técnico deixa os arquivos na Área de Trabalho e acompanha a instalação:

1. **`COMANDO-INSTALAR-BRAIA.txt`**. Use as linhas dos capítulos 3, 4 e 7. Preencha o produto e o código do cliente antes de entregar. No modo cliente, preencha também o destino `braia-tunel-<codigo>@<IP>` e confirme que o código coincide com o cadastro na VPS. Em um computador sem VPS, o comando termina no código do cliente. Entregue a licença em canal privado, separada do arquivo.
2. **`MANUAL-BRAIA-<PRODUTO>.pdf`**. Inclua o manual de uso do produto instalado.
