// aplicar-ptbr.mjs - acrescenta o idioma Portugues (Brasil) ao app desktop da COPIA PROPRIA (BRAIA-Desktop-Teste\app) e o torna o padrao.
// Entrada: ptbr/strings-pt.json (chave -> texto) e ptbr/funcs-pt.json (chave -> codigo da funcao-template), gerados a partir do ingles do app.
// Repetivel: parte sempre da copia guardada "i18n-*.js.sem-ptbr" (criada na 1a vez). Rode DEPOIS de aplicar-textos-braia.mjs.
// Faltou uma chave? O app cai no ingles so naquele texto (mesclagem nativa). Nao toca no app instalado nem no servidor.
// uso: node aplicar-ptbr.mjs [--dist <pasta dist>] [--padrao-en]
import fs from 'fs'; import path from 'path'; import { fileURLToPath } from 'url';
const aqui = path.dirname(fileURLToPath(import.meta.url));
const dist = process.argv.includes('--dist') ? process.argv[process.argv.indexOf('--dist') + 1]
  : path.join(process.env.LOCALAPPDATA || '', 'BRAIA-Desktop-Teste', 'app', 'resources', 'app', 'dist');
const BS = String.fromCharCode(92);
const assets = path.join(dist, 'assets');
const alvo = fs.readdirSync(assets).find(f => /^i18n-.*\.js$/.test(f) && fs.readFileSync(path.join(assets, f), 'utf8').includes('Q={en:po'));
// Ate o 0.21.5 o idioma era injetado no pacote compilado. Desde o 1.0.5 ele entra na fonte
// (portar-fonte.mjs); aqui ficam so o menu nativo e os textos fixos.
// --- menu nativo e bandeja (processo principal): rotulos fixos em ingles ---
const main = path.join(dist, 'electron-main.mjs'), mbak = main + '.sem-ptbr';
if (fs.existsSync(main)) {
  if (!fs.existsSync(mbak)) fs.copyFileSync(main, mbak);
  let m = fs.readFileSync(mbak, 'utf8'), n = 0;
  const U = c => c.replace(/[^\x00-\x7f]/g, ch => BS + 'u' + ch.charCodeAt(0).toString(16).padStart(4, '0'));
  const troca = (de, para) => { if (m.includes(de)) { m = m.split(de).join(para); n++; } };
  const E = BS + 'u2026';
  troca('label: "Check for Updates' + E + '"', 'label: "' + U('Verificar atualizações') + E + '"');
  troca('label: `About ${APP_NAME}`', 'label: `Sobre ${APP_NAME}`');
  troca('label: "File"', 'label: "Arquivo"');
  troca('label: "New Window"', 'label: "Nova janela"');
  troca('label: "Open Folder' + E + '"', 'label: "Abrir pasta' + E + '"');
  troca('label: "Close"', 'label: "Fechar"');
  troca('label: "Edit"', 'label: "Editar"');
  troca('label: "Substitutions"', 'label: "' + U('Substituições') + '"');
  troca('label: "View"', 'label: "Exibir"');
  troca('label: "Reload"', 'label: "Recarregar"');
  troca('label: "Toggle Developer Tools"', 'label: "Alternar ferramentas do desenvolvedor"');
  troca('label: "Actual Size"', 'label: "Tamanho real"');
  troca('label: "Zoom In"', 'label: "Ampliar"');
  troca('label: "Zoom Out"', 'label: "Reduzir"');
  troca('label: "Window"', 'label: "Janela"');
  troca('label: "Help"', 'label: "Ajuda"');
  troca('label: "Show Hermes"', 'label: "Mostrar Braia"');
  troca('label: "Quit Hermes"', 'label: "Sair do Braia"');
  fs.writeFileSync(main, m);
  console.log('menu/bandeja:', n, 'rotulos traduzidos');
}
// --- textos fixos em ingles fora do pacote de idiomas (literais em componentes), traduzidos por dicionario ---
const fixosArq = path.join(aqui, 'ptbr', 'ui-fixos-pt.json');
if (fs.existsSync(fixosArq)) {
  const fixos = JSON.parse(fs.readFileSync(fixosArq, 'utf8'));
  const lib = /^(i18n-|shiki|code-editor|mermaid|dist|rfb|erlang|chunk-|katex|cytoscape)|-embed-/;
  const ESPECIAIS = '.*+?^${}()|[]' + BS;
  const escRx = t => Array.from(t).map(c => ESPECIAIS.includes(c) ? BS + c : c).join('');
  const escT = t => t.split(BS).join(BS + BS).split('`').join(BS + '`').split('${').join(BS + '${');
  const escD = t => t.split(BS).join(BS + BS).split('"').join(BS + '"');
  const props = '(?:children|title|placeholder|aria-label|label|description|tooltip|text|alt|message|name|heading|subtitle|emptyLabel|content|hint|helperText)';
  /* NOMES-PROTOCOLO: titulos gravados no servidor e usados pelo app para achar sessoes (chat do bot, caixa de entrada). Traduzi-los
     quebra a busca ("Could not confirm ...'s Bot Chat registry") e os comandos `hermes chat -c "Bot Chat"`. Nunca trocar. */
  const PROTEGIDOS = new Set(['Bot Chat', 'Agent Inbox']);
  const multi = Object.entries(fixos).filter(([k, v]) => !PROTEGIDOS.has(k) && k.includes(' ') && v && v !== k);
  const single = Object.entries(fixos).filter(([k, v]) => !k.includes(' ') && v && v !== k);
  let total = 0, arquivos = 0;
  for (const f of fs.readdirSync(assets).filter(n => n.endsWith('.js') && !lib.test(n))) {
    const fa = path.join(assets, f), fb = fa + '.sem-ptbr';
        let t = fs.readFileSync(fs.existsSync(fb) ? fb : fa, 'utf8'), n = 0;
    for (const [en, pt] of multi) {
      const a = '`' + en + '`', b = '"' + en + '"';
      if (t.includes(a)) { t = t.split(a).join('`' + escT(pt) + '`'); n++; }
      if (t.includes(b)) { t = t.split(b).join('"' + escD(pt) + '"'); n++; }
    }
    // marca: letreiro HERMES do painel de terminal vazio -> BRAIA
    if (t.includes('text:`HERMES`')) { t = t.split('text:`HERMES`').join('text:`BRAIA`'); n++; }
    for (const [en, pt] of single) {
      const rx = new RegExp('(?<![' + BS + 'w$])(' + props + '):(`' + escRx(en) + '`|"' + escRx(en) + '")', 'g');
      t = t.replace(rx, (m0, pr, lit) => { n++; return pr + ':' + (lit[0] === '`' ? '`' + escT(pt) + '`' : '"' + escD(pt) + '"'); });
    }
    if (n) { if (!fs.existsSync(fb)) fs.copyFileSync(fa, fb); fs.writeFileSync(fa, t); total += n; arquivos++; }
    else if (fs.existsSync(fb)) { fs.copyFileSync(fb, fa); fs.unlinkSync(fb); }   /* sem trocas: devolve o original e dispensa a copia */
  }
  console.log('textos fixos:', total, 'trocas em', arquivos, 'arquivos');
}
console.log('pt-BR: menu e textos fixos aplicados');
