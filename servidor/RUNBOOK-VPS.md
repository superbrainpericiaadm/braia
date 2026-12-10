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
| Rede | painel/API em `127.0.0.1:<porta>` da VPS; nada exposto na internet |
| Backup | diário por cliente: `docker run --rm -v braia-<cliente>-dados:/d -v /srv/braia/backup:/b alpine tar czf /b/<cliente>-$(date +%F).tgz -C /d .` |

## Acesso do aplicativo (C3)

O aplicativo do cliente chega ao painel por **túnel SSH** com um usuário restrito que **só abre túnel**:

```
# /etc/ssh/sshd_config.d/braia-<cliente>.conf
Match User braia-tunel-<cliente>
    ForceCommand /usr/sbin/nologin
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
