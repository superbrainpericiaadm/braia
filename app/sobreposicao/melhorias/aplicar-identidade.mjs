// aplicar-identidade.mjs - versao multiplataforma (Windows 10/11, Linux, macOS) de aplicar-identidade-global.ps1.
// Embute, no index.html de uma compilacao do app desktop, a identidade BRAIA: letreiro/rodape em todos os temas
// (braia-identidade-global.css), fundo e estilo por agente (braia-agentes.css + braia-agentes.js) e as mascaras da logo.
// O bundle web (dist) e o mesmo em todas as plataformas; so muda o lugar onde ele fica dentro do pacote.
//
// uso: node aplicar-identidade.mjs <pasta-dist>
//   Windows (copia de teste): %LOCALAPPDATA%\BRAIA-Desktop-Teste\app\resources\app\dist
//   Linux  (extraido):        <app>/resources/app/dist
//   macOS:                    <Nome>.app/Contents/Resources/app/dist
// Repetivel: parte sempre do index.html.original (criado na 1a execucao). Se o app vier empacotado em app.asar,
// extraia antes (npx @electron/asar extract app.asar app) e reempacote depois.
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const aqui = path.dirname(fileURLToPath(import.meta.url));
const dist = process.argv[2];
if (!dist || !fs.existsSync(path.join(dist, 'index.html'))) {
  console.error('uso: node aplicar-identidade.mjs <pasta-dist> (precisa conter index.html)');
  process.exit(2);
}
const html = path.join(dist, 'index.html');
const original = html + '.original';
if (!fs.existsSync(original)) fs.copyFileSync(html, original);

fs.mkdirSync(path.join(dist, 'braia-logo'), { recursive: true });
for (const f of fs.readdirSync(path.join(aqui, 'logo')).filter(n => /\.(png|ttf|txt)$/.test(n))) {
  fs.copyFileSync(path.join(aqui, 'logo', f), path.join(dist, 'braia-logo', f));
}
const ler = n => fs.readFileSync(path.join(aqui, n), 'utf8');
let h = fs.readFileSync(original, 'utf8');
h = h.replace('<title>Hermes</title>', '<title>Braia</title>');
const bloco =
  `    <style id="braia-identidade">\n${ler('braia-identidade-global.css')}</style>\n` +
  `    <style id="braia-agentes">\n${ler('braia-agentes.css')}</style>\n` +
  `    <script id="braia-agentes-js">\n${ler('braia-agentes.js')}</script>\n` +
  `    <script id="braia-ptbr-js">\n${ler('braia-ptbr.js').replace('__DICIONARIO__', () => ler('ptbr/dinamicos-pt.json').trim().split('<').join(String.fromCharCode(92) + 'u003c'))}</script>\n  </head>`;
h = h.replace('</head>', () => bloco);
fs.writeFileSync(html, h, 'utf8');
console.log('identidade global + agentes aplicadas em', html);
