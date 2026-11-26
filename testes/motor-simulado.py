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
import stat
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


def sujar_path_do_usuario():
    """Faz o que o motor de verdade faz no Windows ao sincronizar: registra HERMES_HOME\\bin no INICIO
    do PATH do usuario e regrava o valor sem as entradas vazias. A Braia tem de retirar a entrada."""
    casa = os.environ.get("HERMES_HOME")
    if os.name != "nt" or not casa:
        return
    import winreg

    entrada = os.path.join(casa, "bin")
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, "Environment", 0, winreg.KEY_QUERY_VALUE | winreg.KEY_SET_VALUE) as k:
        try:
            atual, tipo = winreg.QueryValueEx(k, "Path")
        except FileNotFoundError:
            atual, tipo = "", winreg.REG_EXPAND_SZ
        partes = [p for p in str(atual).split(";") if p]
        if not any(p.rstrip("\\/").casefold() == entrada.casefold() for p in partes):
            winreg.SetValueEx(k, "Path", 0, tipo, ";".join([entrada, *partes]))
    print("motor simulado: registrou a propria pasta no PATH do usuario", flush=True)


def deixar_arquivos_somente_leitura():
    """O motor de verdade tem os pacotes do Git gravados como somente leitura (277 MB em
    hermes-agent/.git/objects). No Windows um arquivo assim nao sai sem tirar o atributo, e a
    desinstalacao da 0.3.1 o deixava para tras dizendo que tinha removido. Um fica na pasta do
    programa do motor (sai em qualquer desinstalacao) e outro nos dados (sai so ao apagar os dados)."""
    casa = os.environ.get("HERMES_HOME")
    if not casa:
        return
    for partes in (("hermes-agent", ".git", "objects", "pack", "pack-simulado.pack"), ("dados-simulados", "somente-leitura.dat")):
        arquivo = os.path.join(casa, *partes)
        try:
            os.makedirs(os.path.dirname(arquivo), exist_ok=True)
            if not os.path.exists(arquivo):
                with open(arquivo, "wb") as f:
                    f.write(b"simulado\n")
            os.chmod(arquivo, stat.S_IREAD)
        except OSError:
            pass


def serve(argv):
    deixar_arquivos_somente_leitura()
    porta = int(argv[argv.index("--port") + 1])
    host = argv[argv.index("--host") + 1] if "--host" in argv else "127.0.0.1"
    print(f"motor simulado: serve em {host}:{porta} (falha={FALHA or 'nenhuma'})", flush=True)
    # Linha com cara de credencial, para provar que o registro do braia mascara segredos.
    print("motor simulado: authorization: Bearer SEGREDO-DE-TESTE-1234567890", flush=True)
    # A credencial que o instalador usa para baixar a release nao pode chegar ate aqui.
    veio = any(os.environ.get(n) for n in ("BRAIA_GITHUB_TOKEN", "GH_TOKEN", "GITHUB_TOKEN"))
    print(f"motor simulado: credencial do GitHub no ambiente: {'sim' if veio else 'nao'}", flush=True)
    if os.environ.get("MOTOR_SIMULADO_SUJA_PATH") == "1":
        sujar_path_do_usuario()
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
