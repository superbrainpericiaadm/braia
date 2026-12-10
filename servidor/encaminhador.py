#!/usr/bin/env python3
"""Braia - encaminhador TCP minimo (isolamento por cliente na VPS).

Escuta SO na porta interna do conteiner (padrao 0.0.0.0:9119, alcancavel apenas pela rede bridge
do proprio cliente e pela porta publicada em 127.0.0.1 do host) e repassa cada conexao para o
painel do motor em 127.0.0.1:<HERMES_DASHBOARD_PORT> dentro do conteiner. Assim o painel continua
em loopback com HERMES_DESKTOP=1 e o motor aceita o token do aplicativo, sem rede do host.
Nao abre nenhuma outra porta e nao le nem grava nada: so copia bytes.

  python3 encaminhador.py <ouvir_host> <ouvir_porta> <destino_porta>
"""
import socket
import sys
import threading


def copiar(origem: socket.socket, destino: socket.socket) -> None:
    try:
        while True:
            bloco = origem.recv(65536)
            if not bloco:
                break
            destino.sendall(bloco)
    except OSError:
        pass
    finally:
        for s in (origem, destino):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass


def atender(cliente: socket.socket, destino_porta: int) -> None:
    try:
        painel = socket.create_connection(("127.0.0.1", destino_porta), timeout=10)
        painel.settimeout(None)
    except OSError:
        cliente.close()
        return
    threading.Thread(target=copiar, args=(cliente, painel), daemon=True).start()
    copiar(painel, cliente)
    cliente.close()
    painel.close()


def main() -> int:
    host, porta, destino = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    servidor = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    servidor.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    servidor.bind((host, porta))
    servidor.listen(128)
    print(f"braia-encaminhador: {host}:{porta} -> 127.0.0.1:{destino}", flush=True)
    while True:
        cliente, _ = servidor.accept()
        threading.Thread(target=atender, args=(cliente, destino), daemon=True).start()


if __name__ == "__main__":
    sys.exit(main())
