#!/usr/bin/env python3
"""Motor simulado para os testes do `braia` (usado por BRAIA_MOTOR_BIN).

Aceita os mesmos comandos que o `braia` da ao motor de verdade, sem instalar nada:
  serve --host H --port P      servidor HTTP que responde 200 em /api/status
  gateway run ...              fica em execucao ate receber o sinal de parada
  auth list                    nao imprime nada (nenhum provedor conectado)
  profile rename default NOME  grava profile.yaml em HERMES_HOME

Falhas simuladas (variavel MOTOR_SIMULADO_FALHA):
  nao-responde   o "serve" fica vivo, mas nunca atende a porta
  cai            o "serve" encerra com codigo 3 logo apos iniciar
  cai-depois     o "serve" responde e encerra com codigo 3 apos MOTOR_SIMULADO_SEGUNDOS (padrao 8)
"""
import http.server
import json
import os
import signal
import socketserver
import sys
import threading
import time

FALHA = os.environ.get("MOTOR_SIMULADO_FALHA", "")
parar = threading.Event()


def _sinal(*_):
    parar.set()


for nome in ("SIGTERM", "SIGINT", "SIGBREAK"):
    if hasattr(signal, nome):
        signal.signal(getattr(signal, nome), _sinal)


class Resposta(http.server.BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        corpo = json.dumps({"version": "simulado", "overall": "ok", "hermes_home": os.environ.get("HERMES_HOME", ""),
                            "token_no_ambiente": bool(os.environ.get("HERMES_DASHBOARD_SESSION_TOKEN"))}).encode()
        self.send_response(200 if self.path.startswith("/api/status") else 404)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(corpo)))
        self.end_headers()
        self.wfile.write(corpo)

    def log_message(self, *_):
        pass


class Servidor(http.server.ThreadingHTTPServer):
    def server_bind(self):
        # O http.server consulta o nome da maquina aqui (socket.getfqdn). No macOS essa consulta
        # reversa levou 35 s nos executores do GitHub e a porta so abria depois; o nome nao e usado.
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


def serve(argv):
    porta = int(argv[argv.index("--port") + 1])
    host = argv[argv.index("--host") + 1] if "--host" in argv else "127.0.0.1"
    print(f"motor simulado: serve em {host}:{porta} (falha={FALHA or 'nenhuma'})", flush=True)
    # Linha com cara de credencial, para provar que o registro do braia mascara segredos.
    print("motor simulado: authorization: Bearer SEGREDO-DE-TESTE-1234567890", flush=True)
    if FALHA == "cai":
        return 3
    # Espera em fatias: no Windows o sinal de parada (Ctrl+Break) so e tratado quando a espera volta.
    if FALHA == "nao-responde":
        while not parar.wait(0.5):
            pass
        return 0
    servidor = Servidor((host, porta), Resposta)
    threading.Thread(target=servidor.serve_forever, daemon=True).start()
    print(f"motor simulado: porta {porta} aberta", flush=True)   # marca de tempo no registro: quanto levou para abrir
    if FALHA == "cai-depois":
        fim = time.monotonic() + float(os.environ.get("MOTOR_SIMULADO_SEGUNDOS", "8"))
        while time.monotonic() < fim and not parar.wait(0.5):
            pass
        return 0 if parar.is_set() else 3
    while not parar.wait(0.5):
        pass
    servidor.shutdown()
    print("motor simulado: serve encerrado", flush=True)
    return 0


def main(argv):
    if not argv:
        return 0
    if argv[0] == "serve":
        return serve(argv)
    if argv[:2] == ["gateway", "run"]:
        print("motor simulado: agendador em execucao", flush=True)
        while not parar.wait(0.5):
            pass
        return 0
    if argv[:2] == ["auth", "list"]:
        return 0
    if argv[:2] == ["profile", "rename"]:
        casa = os.environ.get("HERMES_HOME")
        if casa:
            os.makedirs(casa, exist_ok=True)
            with open(os.path.join(casa, "profile.yaml"), "w", encoding="utf-8") as f:
                f.write(f"display_name: {argv[3]}\n")
        return 0
    print("motor simulado: " + " ".join(argv), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
