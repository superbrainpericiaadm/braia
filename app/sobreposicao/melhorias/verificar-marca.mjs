// verificar-marca.mjs - varredura de referencias a "Hermes" em uma pasta (app desktop, dist, pacote). Etapa 8: verificacao de compilacao.
// uso: node verificar-marca.mjs <pasta> [--json saida.json] [--estrito]
// Classes: A = visual/comercial (DEVE trocar) | B = tecnico renomeavel | C = tecnico necessario (nao mexer) | D = legal/atribuicao (preservar)
// Com --estrito sai com codigo 1 se houver ocorrencia classe A fora da lista de excecoes (ptbr/marca-excecoes.json).
import fs from 'fs'; import path from 'path'; import { fileURLToPath } from 'url';
const aqui = path.dirname(fileURLToPath(import.meta.url));
const pasta = process.argv[2]; if (!pasta) { console.error('uso: node verificar-marca.mjs <pasta> [--json saida.json] [--estrito]'); process.exit(2); }
const iJson = process.argv.indexOf('--json'), saida = iJson > 0 ? process.argv[iJson + 1] : null, estrito = process.argv.includes('--estrito');
const excArq = path.join(aqui, 'ptbr', 'marca-excecoes.json');
const exc = fs.existsSync(excArq) ? JSON.parse(fs.readFileSync(excArq, 'utf8')) : { trechos: [], arquivos: [] };
const PULA_DIR = /(^|[\\/])(node_modules|\.git|app-original-textos|locales|emojibase)([\\/]|$)/;
const TEXTO = /\.(js|mjs|cjs|ts|tsx|json|html|css|md|txt|yml|yaml|xml|plist|desktop|ps1|sh|py|toml|cfg|ini|nsh|nsi)$/i;
const IMG = /\.(png|jpg|jpeg|svg|ico|icns|webp|bmp|gif)$/i;
// classes por contexto (ordem importa)
const D = /(Nous Research|NousResearch|MIT License|Copyright|LICENSE|licen[cs]e|attribution)/i;
const C = /(hermes[-_.\/\\]|[-_.\/\\]hermes|hermes(Desktop|Agent|Home|Path|Url|Profile)|HERMES_|@hermes\/|\.hermes\b|hermes\s+(serve|chat|update|-p|--|profile|gateway|kanban|setup|doctor)|`hermes`|Hermes\.exe|hermes_cli|hermes:\/\/)/;
const B = /(hermes-[a-z]+|Hermes[A-Z][A-Za-z]+)/;
const reHer = /hermes/ig;
const res = { A: [], B: [], C: [], D: [], imgs: [] };
function classe(linha, i, arq) {
  const ctx = linha.slice(Math.max(0, i - 60), i + 60);
  if (D.test(ctx)) return 'D';
  // so "Hermes"/"HERMES" como palavra solta (texto de pessoa) pode ser visual; minusculo/colado a codigo e identificador
  const ant = linha[i - 1] || ' ', dep = linha[i + 6] || ' ', pal = linha.substr(i, 6);
  const solta = (pal === 'Hermes' || pal === 'HERMES') && !/[A-Za-z0-9_$.\-\/\\:@]/.test(ant) && !/[A-Za-z0-9_\-:(]/.test(dep) && !/^\.[A-Za-z_$]/.test(linha.slice(i + 6, i + 8));
  if (!solta) return C.test(ctx) ? 'C' : 'B';
  if (C.test(ctx)) return 'C';
  if (B.test(ctx)) return 'B';
  return 'A';
}
let lidos = 0;
(function anda(d) {
  for (const n of fs.readdirSync(d)) {
    const p = path.join(d, n);
    if (PULA_DIR.test(p)) continue;
    let st; try { st = fs.statSync(p); } catch { continue; }
    if (st.isDirectory()) { anda(p); continue; }
    const rel = path.relative(pasta, p);
    if (/hermes|nous/i.test(n) && IMG.test(n)) res.imgs.push(rel);
    if (!TEXTO.test(n) || st.size > 12e6 || /\.(original|sem-ptbr|bak)/i.test(n)) continue;
    let t; try { t = fs.readFileSync(p, 'utf8'); } catch { continue; } lidos++;
    if (/nome-do-arquivo-sem-marca/.test(rel)) continue;
    let m; reHer.lastIndex = 0;
    const vistos = new Set();
    while ((m = reHer.exec(t))) {
      const ini = t.lastIndexOf('\n', m.index) + 1, fim = t.indexOf('\n', m.index); const linha = t.slice(ini, fim < 0 ? undefined : Math.min(fim, ini + 400));
      const k = classe(linha, m.index - ini, rel);
      const trecho = t.slice(Math.max(0, m.index - 40), m.index + 50).replace(/\s+/g, ' ');
      const chave = k + '|' + rel + '|' + trecho;
      if (vistos.has(chave)) continue; vistos.add(chave);
      if (res[k].length < 4000) res[k].push({ arquivo: rel, trecho });
    }
  }
})(pasta);
const ignora = (o) => exc.arquivos.some(a => o.arquivo.includes(a)) || exc.trechos.some(x => o.trecho.includes(x));
const A = res.A.filter(o => !ignora(o));
const porArq = (lista) => Object.entries(lista.reduce((a, o) => (a[o.arquivo] = (a[o.arquivo] || 0) + 1, a), {})).sort((x, y) => y[1] - x[1]);
console.log(`arquivos de texto lidos: ${lidos}`);
console.log(`A (visual/comercial): ${res.A.length} (${A.length} fora das excecoes) | B (tecnico renomeavel): ${res.B.length} | C (tecnico necessario): ${res.C.length} | D (legal): ${res.D.length}`);
console.log('imagens com nome Hermes/Nous:', res.imgs.length ? res.imgs.join(', ') : 'nenhuma');
console.log('--- classe A por arquivo ---'); for (const [a, n] of porArq(A).slice(0, 25)) console.log(String(n).padStart(5), a);
if (saida) fs.writeFileSync(saida, JSON.stringify({ A, B: res.B, C: res.C.length, D: res.D.length, imgs: res.imgs }, null, 1));
if (estrito && A.length) { console.error('FALHA: referencias comerciais ao Hermes sem excecao justificada'); process.exit(1); }
