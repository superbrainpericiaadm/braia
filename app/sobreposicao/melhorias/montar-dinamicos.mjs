// montar-dinamicos.mjs - junta as fontes de traducao da camada dinamica (braia-ptbr.js) em ptbr/dinamicos-pt.json.
// Fontes (em ptbr/): kanban-pt.json (Kanban, conexoes, rotulos fixos) e lote-*-pt.json (descricoes de skills/plugins/conectores/modelos).
// Depois rode: powershell -File aplicar-identidade-global.ps1  (embute o dicionario no index.html)
import fs from 'fs'; import path from 'path'; import { fileURLToPath } from 'url';
const aqui = path.join(path.dirname(fileURLToPath(import.meta.url)), 'ptbr');
const out = {};
for (const f of fs.readdirSync(aqui).filter(n => n === 'kanban-pt.json' || /^lote-.*-pt\.json$/.test(n)).sort()) {
  const o = JSON.parse(fs.readFileSync(path.join(aqui, f), 'utf8'));
  for (const [k, v] of Object.entries(o)) if (typeof v === 'string' && v && v !== k) out[k] = v;
}
fs.writeFileSync(path.join(aqui, 'dinamicos-pt.json'), JSON.stringify(out));
console.log('dicionario dinamico:', Object.keys(out).length, 'entradas');
