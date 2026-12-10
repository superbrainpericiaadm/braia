# Runbook da VPS do cliente (Fase 7, C2 e C3)

Decisão D-4 (10/12/2026): o cliente **não** tem shell, Docker nem SSH na VPS. Ele usa a Braia só pelo
aplicativo. Só a SuperBrain (técnico) entra na VPS.

## Como fica a VPS

| Item | Regra |
| --- | --- |
| Conteiner | um por cliente: `braia-<cliente>`, imagem `ghcr.io/superbrainpericiaadm/braia-<produto>@sha256:<digest>` |
| Imagem | sempre por digest; `:latest` proibido; sem Watchtower (rótulo `watchtower.enable=false`) |
| Código | `/opt/hermes` e `/opt/braia` somente leitura dentro do conteiner (imagem); `hermes update` recusa (stamp commit-build) |
| Dados | volume `braia-<cliente>-dados` em `/opt/data` (sessões, memória, skills do cliente, `config.yaml`) |
| Segredos | `/srv/braia/<cliente>/segredos.env` (chmod 600, root). Nunca em repositório, pacote ou log |
| Rede | uma rede bridge por cliente (`braia-<cliente>`, interface `brb-…`); no host só `127.0.0.1:<porta>`; serviço `braia-isolamento` recusa conexões novas da rede do cliente para o host |
| Backup | diário por cliente: `docker run --rm -v braia-<cliente>-dados:/d -v /srv/braia/backup:/b alpine tar czf /b/<cliente>-$(date +%F).tgz -C /d .` |

## Acesso do aplicativo (C3)

O aplicativo do cliente chega ao painel por **túnel SSH** com um usuário restrito que **só abre túnel**:

```
# /etc/ssh/sshd_config.d/braia-<cliente>.conf
Match User braia-tunel-<cliente>
    ForceCommand /usr/local/lib/braia/tunel-comando
    PermitTTY no
    X11Forwarding no
    AllowAgentForwarding no
    PermitTunnel no
    GatewayPorts no
    AllowTcpForwarding local
    PermitOpen 127.0.0.1:<porta-do-cliente>
```

```bash
useradd -m -s /usr/sbin/nologin braia-tunel-<cliente>
install -d -m 700 -o braia-tunel-<cliente> /home/braia-tunel-<cliente>/.ssh
# chave pública gerada no computador do cliente pelo `braia conectar` (uma por computador; conta uma vaga da licença)
echo 'restrict,port-forwarding,permitopen="127.0.0.1:<porta>" ssh-ed25519 AAAA... pc-recepcao' >> /home/braia-tunel-<cliente>/.ssh/authorized_keys
sshd -t && systemctl reload ssh
```

Esse usuário não roda `hermes`, `docker` nem shell: o `ForceCommand nologin` e o `restrict` barram tudo,
menos o encaminhamento para a porta do cliente. Conferir: `ssh braia-tunel-<cliente>@VPS` deve fechar na hora;
`ssh -N -L 59250:127.0.0.1:<porta> braia-tunel-<cliente>@VPS` deve manter o túnel.

## Atualizar (só a SuperBrain, pipeline da Fase D)

1. Aviso ao cliente com 2 dias úteis de antecedência (D-3); correção de segurança em até 7 dias.
2. Backup do volume (linha "Backup" acima).
3. Trocar só o digest no `docker-compose.yml` e `docker compose up -d`.
4. Conferir: `docker exec braia-<cliente> hermes --version`; `docker exec braia-<cliente> cat /opt/hermes/install-stamp.json`.
5. Volta atrás: digest anterior + restaurar o backup do volume.

## Prova no sb-testes (10/12/2026, Fase 7/9)

- Imagem `braia-contadora` (motor 27c0d2b + pacote contadora 0.1.0-rc.1): `testes/provar-trava-imagem.sh` **10/10 OK**
  (stamp commit-build, `hermes update` e `--set-channel main` recusam com a mensagem da Braia, código e pacote
  somente leitura, SOUL da Braia, pacote aplicado, `updates.check: false`, rótulo do produto).
- Autenticação do aplicativo: com o painel em `0.0.0.0` (mapeamento de porta) o motor recusa o token do app (401).
  Com o painel em loopback + `HERMES_DESKTOP=1` + `HERMES_DASHBOARD_SESSION_TOKEN`: `/api/sessions` sem token 401,
  token certo 200, token errado 401. (Substituído em 10/12 07:25: a rede do host saiu; ver "Isolamento por cliente".)
- Túnel restrito (usuário `braia-tunel-*`, `restrict,port-forwarding,permitopen`): pelo túnel, token 200 / sem token 401;
  shell recusado ("This account is currently not available"); encaminhar outra porta (22) recusado
  ("administratively prohibited"). Tudo de teste foi removido do sb-testes ao final.
- O token do aplicativo fica só em `/srv/braia/<cliente>/token-app` e `segredos.env` (pasta 700, arquivos 600) e no
  `connection.json` do computador do cliente; nunca em repositório, log ou relatório.

## Prova de ponta a ponta do modo servidor (10/12/2026, sb-testes)

`instalar.sh --modo servidor` com registro local (imagem por digest), API de licenças de teste e canal de teste
(`testes/e2e-servidor/`):
- chave errada: para com "Chave de licença não encontrada.";
- chave certa: instala o docker compose que faltava, sobe o serviço por digest, aplica o pacote (94 skills do produto,
  160 no total com as do motor), cria o usuário de túnel, o ForceCommand e a cópia diária; 2ª execução é idempotente (2 s);
- `braia servidor autorizar` grava a chave do computador com `restrict,port-forwarding,permitopen`;
- do computador: `ssh braia-tunel-<cliente>@VPS braia-info` devolve porta, produto e token (só para chave autorizada);
  qualquer outro comando ou shell: "This account is currently not available."; outra porta: "administratively prohibited";
  pelo túnel, `/api/sessions` com o token 200, sem token 401.
- O usuário de túnel tem shell `/bin/sh` só para o ForceCommand `/usr/local/lib/braia/tunel-comando` rodar.
Tudo de teste foi removido do sb-testes ao final.

## Isolamento por cliente (decisão de 10/12/2026 07:25)

- Sem `network_mode: host`. Cada cliente tem a sua rede bridge (`braia-<cliente>`, interface `brb-<10 hex>`).
- Dentro do contêiner o painel ouve só em `127.0.0.1:9120` (`HERMES_DESKTOP=1` + token, como o motor exige). O
  encaminhador da imagem (`/opt/braia/encaminhador.py`, serviço s6 `braia-encaminhador`, Python da própria imagem,
  sem pacote novo) ouve na porta interna `9119` e repassa para `127.0.0.1:9120`. Não abre outra porta.
- No host: `127.0.0.1:<porta-do-cliente>:9119`, nunca `0.0.0.0`. O túnel SSH continua apontando para `127.0.0.1:<porta>`.
- `/usr/local/lib/braia/isolar-redes` (serviço `braia-isolamento`, sobe depois do Docker): para cada `/srv/braia/*/rede`,
  `iptables INPUT -i <rede>`: aceita só respostas (ESTABLISHED,RELATED) e recusa o resto. A internet (FORWARD) continua.
  Redes de clientes diferentes já são isoladas pelo Docker.
- Prova: `testes/e2e-servidor/provar-ci.sh` (duas Braias, imagem falsa no CI e imagem real no sb-testes).
