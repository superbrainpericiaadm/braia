# API de licencas falsa SO para o teste e2e do modo servidor (a real esta testada 38/38 em licencas/testes)
import json, http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers['content-length'])))
        if self.path == '/v1/servidor' and b.get('chave') == 'BRAIA-TESTE-E2E' and b.get('produto') == 'contadora':
            r, c = {'ok': True, 'produto': 'contadora', 'plano': 'padrao', 'limite': 3, 'usadas': 0}, 200
        else:
            r, c = {'ok': False, 'erro': 'chave_desconhecida', 'mensagem': 'Chave de licença não encontrada.'}, 404
        d = json.dumps(r, ensure_ascii=False).encode(); self.send_response(c); self.send_header('content-type', 'application/json'); self.end_headers(); self.wfile.write(d)
    def log_message(self, *a): pass
http.server.HTTPServer(('127.0.0.1', 59398), H).serve_forever()
