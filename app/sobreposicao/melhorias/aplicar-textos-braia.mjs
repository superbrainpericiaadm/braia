// aplicar-textos-braia.mjs - troca o nome "Hermes" por "Braia" nos TEXTOS VISIVEIS do app (COPIA PROPRIA em BRAIA-Desktop-Teste\app).
// Repetivel: le sempre dos originais guardados em BRAIA-Desktop-Teste\app-original-textos e grava em resources\app\dist.
// uso: node aplicar-textos-braia.mjs [--relatorio arquivo.txt]
// O que NAO e trocado: identificadores de codigo (remoteHermesPath, window.hermesDesktop, hermes-...), caminhos,
// o letreiro "HERMES AGENT" em maiusculas (o CSS da BRAIA depende dele), "Hermes Cloud" (servico de terceiro) e os
// prompts enviados ao modelo (trecho do assistente de boas-vindas), para nao mudar o comportamento do agente.
import fs from 'fs'; import path from 'path';
const raiz = path.join(process.env.LOCALAPPDATA, 'BRAIA-Desktop-Teste');
const dist = path.join(raiz, 'app', 'resources', 'app', 'dist');
const orig = path.join(raiz, 'app-original-textos');
const rel = process.argv.includes('--relatorio') ? process.argv[process.argv.indexOf('--relatorio') + 1] : null;
const RX = /(?<![A-Za-z0-9_$.\-\/])Hermes(?![A-Za-z0-9_$\-(])(?!\.[A-Za-z_$])/g;
const PROTEGE = [/Hermes Cloud/g];            // trocados por marcador e devolvidos
const PROMPTS = (f, i, s) => f.startsWith('index-') && s.slice(Math.max(0, i - 400), i + 200).match(/You are Hermes|you are Hermes|Hermes installs and runs|Hermes can build pieces|piece of the Hermes|never touch the Hermes install|Hermes will offer to link|so Hermes can connect/);
let total = 0; const linhas = [];
fs.mkdirSync(path.join(orig, 'assets'), { recursive: true });
const alvos = fs.readdirSync(path.join(dist, 'assets')).filter(f => f.endsWith('.js')).map(f => ['assets/' + f, f]);
for (const [relp, f] of alvos) {
  const bk = path.join(orig, relp);
  if (!fs.existsSync(bk)) fs.copyFileSync(path.join(dist, relp), bk);   // 1a vez: guarda o original
  let s = fs.readFileSync(bk, 'utf8');
  if (!/Hermes/.test(s)) continue;
  let n = 0;
  s = s.replace(/Hermes Cloud/g, 'Hermes\u0001Cloud');
  s = s.replace(RX, (m, off, str) => {
    if (PROMPTS(f, off, str)) return m;
    n++; return 'Braia';
  });
  s = s.replace(/Hermes\u0001Cloud/g, 'Hermes Cloud');
  if (n) { fs.writeFileSync(path.join(dist, relp), s); total += n; linhas.push(`${f}\t${n}`); }
}
console.log('trocas:', total, 'em', linhas.length, 'arquivos');
if (rel) fs.writeFileSync(rel, linhas.join('\n'));
