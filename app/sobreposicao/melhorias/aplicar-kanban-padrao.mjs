// aplicar-kanban-padrao.mjs - deixa o plugin interno Kanban LIGADO por padrao no app desktop (Windows/Linux/macOS).
// O Kanban ja vem no app (quadro, entrada na barra lateral e contagem na barra de status), mas desligado. Este script
// troca `defaultEnabled:!1` por `!0` so no plugin kanban. Entrada e quadro ficam na barra lateral, entao migram junto
// com ela quando o usuario usa "Trocar lados da barra lateral". Repetivel (nao faz nada se ja aplicado).
// uso: node aplicar-kanban-padrao.mjs <pasta-dist>
import fs from 'fs';
import path from 'path';
const dist = process.argv[2];
if (!dist) { console.error('uso: node aplicar-kanban-padrao.mjs <pasta-dist>'); process.exit(2); }
const assets = path.join(dist, 'assets');
const re = /(\{id:`kanban`,name:`Kanban`,description:`[^`]*`,defaultEnabled:)!1/;
let feito = 0, ja = 0;
for (const f of fs.readdirSync(assets).filter(n => n.endsWith('.js'))) {
  const p = path.join(assets, f); const t = fs.readFileSync(p, 'utf8');
  if (!t.includes('id:`kanban`,name:`Kanban`')) continue;
  if (re.test(t)) { fs.writeFileSync(p, t.replace(re, '$1!0'), 'utf8'); feito++; console.log('Kanban ligado por padrao em', f); }
  else if (/\{id:`kanban`,name:`Kanban`,description:`[^`]*`,defaultEnabled:!0/.test(t)) ja++;
}
console.log(feito ? 'ok' : (ja ? 'ja estava aplicado' : 'ATENCAO: trecho do plugin kanban nao encontrado'));
