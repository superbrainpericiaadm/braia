import http.server, json, os, pathlib
d = pathlib.Path('/opt/data'); (d / 'skills' / 'base' / 'x').mkdir(parents=True, exist_ok=True)
(d / 'skills' / 'base' / 'x' / 'SKILL.md').write_text('---\nname: x\n---\n')
(d / 'produto.json').write_text(json.dumps({'id': 'contadora', 'nome': 'BRAIA CONTADORA', 'atalho': 'BRAIA CONTADORA', 'subnome': 'CONTADORA'}))
(d / '.braia-produto.json').write_text(json.dumps({'produto': 'contadora', 'skills': 1}))
TOKEN = os.environ.get('HERMES_DASHBOARD_SESSION_TOKEN', '')
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        ok = self.path == '/api/status' or (TOKEN and self.headers.get('X-Hermes-Session-Token') == TOKEN)
        self.send_response(200 if ok else 401); self.end_headers(); self.wfile.write(b'{}')
    def log_message(self, *a): pass
http.server.HTTPServer((os.environ.get('HERMES_DASHBOARD_HOST', '127.0.0.1'), int(os.environ.get('HERMES_DASHBOARD_PORT', '9119'))), H).serve_forever()
