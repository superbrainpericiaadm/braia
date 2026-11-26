// aplicar-marca-principal.mjs - Etapa 2/3 da revisao de identidade: textos visiveis do PROCESSO PRINCIPAL (electron-main.mjs).
// O aplicar-textos-braia.mjs cobre so o renderer (dist/assets). Aqui entram os textos que o usuario ve fora dele: progresso de
// inicializacao, pagina de erro, avisos de atualizacao, dica da bandeja, titulo padrao de avisos, janelas de login, mensagens de saida.
// NAO toca: identificadores (hermesHome, hermes:ipc, HERMES_*), comandos (`hermes serve`), caminhos, appId/appNamePascal/artifactName/
// windowsExecutableName (identidade tecnica: pasta de dados, atualizacao, nome do executavel), "Hermes Cloud" (servico de terceiro),
// git user.name, TERM_PROGRAM e comentarios. Cada troca e a palavra "Hermes" solta em literal de texto.
// Rode DEPOIS de aplicar-ptbr.mjs e aplicar-notificacoes-braia.mjs (ambos regravam electron-main.mjs a partir de copias). Repetivel.
// uso: node aplicar-marca-principal.mjs [pasta-dist]
import fs from 'fs'; import path from 'path';
const dist = process.argv[2] || path.join(process.env.LOCALAPPDATA || '', 'BRAIA-Desktop-Teste', 'app', 'resources', 'app', 'dist');
const arq = path.join(dist, 'electron-main.mjs');
if (!fs.existsSync(arq)) { console.error('electron-main.mjs nao encontrado em', dist); process.exit(2); }

// (1) frase de personalidade "hype" do renderer (texto visivel). aplicar-textos so cobre "Hermes" com so a inicial maiuscula.
let fr = 0;
for (const f of fs.readdirSync(path.join(dist, 'assets')).filter(n => /^index-.*\.js$/.test(n))) {
  const p = path.join(dist, 'assets', f); const x = fs.readFileSync(p, 'utf8');
  if (x.includes('HERMES ONLINE.')) { fs.writeFileSync(p, x.split('HERMES ONLINE.').join('BRAIA ONLINE.')); fr++; }
}
console.log('frases do renderer ajustadas:', fr);

// (2) processo principal
let t = fs.readFileSync(arq, 'utf8');
if (t.includes('/*braia-marca-principal*/')) { console.log('processo principal: ja estava aplicado'); process.exit(0); }
fs.writeFileSync(arq + '.sem-marca', t);
const RX = /(?<![A-Za-z0-9_$.\-\/\\:@])Hermes(?![A-Za-z0-9_$\-:(])(?!\.[A-Za-z_$])/g;
const EXCECAO = [/user\.name=Hermes/, /TERM_PROGRAM/, /artifactNamePascal/, /windowsExecutableName/, /^\s*\/\//, /\/\*|\*\//, /Unsafe remote Hermes home/];
let n = 0;
t = t.split('\n').map(l => {
  if (!l.includes('Hermes')) return l;
  if (EXCECAO.some(r => r.test(l))) return l;
  // "Hermes Cloud" e servico de terceiro: protegido por marcador; o resto da linha continua tratado
  const m = l.replace(/Hermes Cloud/g, 'Hermes\u0001Cloud').replace(RX, () => { n++; return 'Braia'; });
  return m.replace(/Hermes\u0001Cloud/g, 'Hermes Cloud');
}).join('\n');
// nome mostrado no menu/painel "Sobre"/titulo do HUD (APP_NAME vem da identidade tecnica "Hermes", que nao muda)
for (const [de, para] of [
  ['label: APP_NAME,', 'label: "Braia",'],
  ['label: `Sobre ${APP_NAME}`', 'label: "Sobre Braia"'],
  ['label: `About ${APP_NAME}`', 'label: "About Braia"'],
  ['applicationName: APP_NAME,', 'applicationName: "Braia",'],
  ['HUD_WINDOW_TITLE = `${APP_NAME} HUD`', 'HUD_WINDOW_TITLE = "Braia HUD"'],
]) { if (t.includes(de)) { t = t.split(de).join(para); n++; } }
t += '\n/*braia-marca-principal*/\n';
fs.writeFileSync(arq, t);
console.log('textos do processo principal trocados:', n);
