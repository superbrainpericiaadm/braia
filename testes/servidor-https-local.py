#!/usr/bin/env python3
"""Servidor HTTPS local para os testes dos instaladores. So para testes; nunca em producao.

Imita o que os instaladores usam do GitHub, para exercita-los sem depender de uma release real:

  /install.sh, /install.ps1                         os proprios instaladores (teste do comando de uma linha)
  /releases/download/<tag>/<arquivo>                download publico      (BRAIA_URL_BASE=https://host/releases/download)
  /api/repos/<org>/<repo>/releases/tags/<tag>       API com credencial    (BRAIA_API_BASE=https://host/api)
  /api/repos/<org>/<repo>/releases                  lista (inclui as marcadas como rascunho)
  /api/repos/<org>/<repo>/releases/assets/<id>      arquivo pela API (exige Accept: application/octet-stream)

A pasta --raiz tem uma subpasta por tag (v0.3.0/...). Uma subpasta com o arquivo `.rascunho` so
aparece na lista, como no GitHub. Cada pedido vai para --registro com o caminho, o codigo e se
veio credencial ("auth=sim"); o VALOR da credencial nunca e gravado.

  python3 servidor-https-local.py --raiz DIR --cert cert.pem --chave chave.pem --porta N \
          --registro pedidos.log [--token-arquivo ARQUIVO] [--instaladores PASTA]
"""
import argparse
import http.server
import json
import os
import ssl
import sys
import threading
import time
import zlib

ARGS = None
TRAVA = threading.Lock()


def registrar(metodo, caminho, codigo, auth):
    with TRAVA, open(ARGS.registro, "a", encoding="utf-8") as f:
        f.write(f"{time.strftime('%H:%M:%S')} {metodo} {caminho} {codigo} auth={'sim' if auth else 'nao'}\n")


def id_do_ativo(tag, nome):
    return zlib.crc32(f"{tag}/{nome}".encode()) or 1


def release_json(base, repo, tag):
    pasta = os.path.join(ARGS.raiz, tag)
    ativos = []
    for nome in sorted(os.listdir(pasta)):
        if nome.startswith("."):
            continue
        n = id_do_ativo(tag, nome)
        ativos.append({"url": f"{base}/api/repos/{repo}/releases/assets/{n}", "id": n, "node_id": f"RA_{n}", "name": nome,
                       "label": "", "uploader": {"login": "teste", "url": f"{base}/api/users/teste"},
                       "content_type": "application/octet-stream", "size": os.path.getsize(os.path.join(pasta, nome)),
                       "browser_download_url": f"{base}/releases/download/{tag}/{nome}"})
    return {"url": f"{base}/api/repos/{repo}/releases/{zlib.crc32(tag.encode())}", "assets_url": f"{base}/api/x/assets",
            "html_url": f"{base}/{repo}/releases/tag/{tag}", "id": zlib.crc32(tag.encode()),
            "author": {"login": "teste", "url": f"{base}/api/users/teste"}, "tag_name": tag, "name": f"Braia de testes {tag}",
            "draft": os.path.exists(os.path.join(pasta, ".rascunho")), "prerelease": True, "assets": ativos}


class Pedido(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _enviar(self, codigo, corpo=b"", tipo="application/octet-stream", extra=None):
        self.send_response(codigo)
        self.send_header("Content-Type", tipo)
        self.send_header("Content-Length", str(len(corpo)))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(corpo)
        registrar(self.command, self.path, codigo, bool(self.headers.get("Authorization")))

    def _arquivo(self, caminho, tipo="application/octet-stream"):
        if not os.path.isfile(caminho):
            return self._enviar(404, b"Not Found", "text/plain")
        with open(caminho, "rb") as f:
            self._enviar(200, f.read(), tipo)

    def _autorizado(self):
        return bool(ARGS.token) and self.headers.get("Authorization", "") == f"Bearer {ARGS.token}"

    def do_GET(self):  # noqa: N802
        base = f"https://{self.headers.get('Host', '127.0.0.1')}"
        partes = [p for p in self.path.split("?")[0].split("/") if p]
        if any(p in ("..", ".") for p in partes):
            return self._enviar(400, b"caminho invalido", "text/plain")
        if len(partes) == 1 and partes[0] in ("install.sh", "install.ps1") and ARGS.instaladores:
            # como o raw.githubusercontent.com: texto puro (e assim que `irm ... | iex` recebe o script)
            return self._arquivo(os.path.join(ARGS.instaladores, partes[0]), "text/plain; charset=utf-8")
        if len(partes) == 4 and partes[:2] == ["releases", "download"]:
            if os.path.exists(os.path.join(ARGS.raiz, partes[2], ".rascunho")):
                return self._enviar(404, b"Not Found", "text/plain")       # rascunho nao tem download publico
            return self._arquivo(os.path.join(ARGS.raiz, partes[2], partes[3]))
        if len(partes) >= 5 and partes[0] == "api" and partes[1] == "repos" and partes[4] == "releases":
            repo = f"{partes[2]}/{partes[3]}"
            if not self._autorizado():
                return self._enviar(401, b'{"message": "Bad credentials"}', "application/json")
            resto = partes[5:]
            tags = sorted(t for t in os.listdir(ARGS.raiz) if os.path.isdir(os.path.join(ARGS.raiz, t)))
            if not resto:
                corpo = json.dumps([release_json(base, repo, t) for t in tags], indent=2).encode()
                return self._enviar(200, corpo, "application/json")
            if len(resto) == 2 and resto[0] == "tags":
                if resto[1] not in tags or os.path.exists(os.path.join(ARGS.raiz, resto[1], ".rascunho")):
                    return self._enviar(404, b'{"message": "Not Found"}', "application/json")
                return self._enviar(200, json.dumps(release_json(base, repo, resto[1]), indent=2).encode(), "application/json")
            if len(resto) == 2 and resto[0] == "assets":
                if "application/octet-stream" not in self.headers.get("Accept", ""):
                    return self._enviar(415, b'{"message": "use Accept: application/octet-stream"}', "application/json")
                for t in tags:
                    for nome in os.listdir(os.path.join(ARGS.raiz, t)):
                        if str(id_do_ativo(t, nome)) == resto[1]:
                            return self._arquivo(os.path.join(ARGS.raiz, t, nome))
                return self._enviar(404, b'{"message": "Not Found"}', "application/json")
        return self._enviar(404, b"Not Found", "text/plain")

    do_HEAD = do_GET

    def log_message(self, *_):
        pass


def main():
    global ARGS
    p = argparse.ArgumentParser()
    p.add_argument("--raiz", required=True)
    p.add_argument("--cert", required=True)
    p.add_argument("--chave", required=True)
    p.add_argument("--porta", type=int, required=True)
    p.add_argument("--registro", required=True)
    p.add_argument("--token-arquivo", default="", help="arquivo com a credencial de teste (nunca na linha de comando)")
    p.add_argument("--instaladores", default="")
    ARGS = p.parse_args()
    ARGS.token = ""
    if ARGS.token_arquivo:
        with open(ARGS.token_arquivo, encoding="utf-8") as f:
            ARGS.token = f.read().strip()
    class Servidor(http.server.ThreadingHTTPServer):
        def server_bind(self):      # sem socket.getfqdn(): no macOS a consulta reversa atrasa a abertura da porta
            import socketserver

            socketserver.TCPServer.server_bind(self)
            self.server_name, self.server_port = self.server_address[:2]

    servidor = Servidor(("127.0.0.1", ARGS.porta), Pedido)
    contexto = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    contexto.minimum_version = ssl.TLSVersion.TLSv1_2
    contexto.load_cert_chain(ARGS.cert, ARGS.chave)
    servidor.socket = contexto.wrap_socket(servidor.socket, server_side=True)
    print(f"servidor de testes em https://127.0.0.1:{ARGS.porta} (raiz {ARGS.raiz})", flush=True)
    try:
        servidor.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
