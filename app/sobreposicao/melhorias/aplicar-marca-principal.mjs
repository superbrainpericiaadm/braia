// aplicar-marca-principal.mjs - "Hermes" -> "Braia" nos textos do PROCESSO PRINCIPAL (electron-*.mjs).
// Desde o Hermes 1.0.5 o pacote e compactado e dividido em partes: le a estrutura do codigo e so mexe em
// FRASES (textos com espaco), titulo padrao de aviso e rotulos de menu. Identificadores, caminhos e valores
// comparados pelo codigo ficam como estao.  uso: BRAIA_TS_DE=<package.json> node aplicar-marca-principal.mjs <dist>
import fs from 'fs'; import path from 'path'; import { createRequire } from 'module'
const dist = process.argv[2]
const ts = createRequire(process.env.BRAIA_TS_DE)('typescript')
const MENU = {
  'Check for Updates…': 'Verificar atualizações…', File: 'Arquivo', 'New Window': 'Nova janela', 'Open Folder…': 'Abrir pasta…',
  Close: 'Fechar', Edit: 'Editar', Substitutions: 'Substituições', View: 'Exibir', Reload: 'Recarregar',
  'Toggle Developer Tools': 'Alternar ferramentas do desenvolvedor', 'Actual Size': 'Tamanho real', 'Zoom In': 'Ampliar',
  'Zoom Out': 'Reduzir', Window: 'Janela', Help: 'Ajuda', 'Show Hermes': 'Mostrar Braia', 'Quit Hermes': 'Sair do Braia'
}
const RX = /(?<![A-Za-z0-9_$.\-\/\\:@=])Hermes(?![A-Za-z0-9_$\-(\\\/])(?!\.[A-Za-z_$])(?! Cloud)/g
const FORA = /user\.name|TERM_PROGRAM|Unsafe remote Hermes home|You are Hermes/
let frases = 0, menus = 0
for (const nome of fs.readdirSync(dist).filter(n => /^electron-.*\.mjs$/.test(n))) {
  const arq = path.join(dist, nome)
  const texto = fs.readFileSync(arq, 'utf8')
  const sf = ts.createSourceFile(nome, texto, ts.ScriptTarget.Latest, true, ts.ScriptKind.JS)
  const trocas = []
  const visitar = no => {
    const pai = no.parent
    const literal = ts.isStringLiteral(no) || ts.isNoSubstitutionTemplateLiteral(no) || ts.isTemplateHead(no) || ts.isTemplateMiddle(no) || ts.isTemplateTail(no)
    if (literal) {
      const ini = no.getStart(sf), bruto = texto.slice(ini, no.end)
      const ehRotulo = pai && ts.isPropertyAssignment(pai) && pai.name.getText(sf) === 'label' && pai.initializer === no
      if (ehRotulo && Object.hasOwn(MENU, no.text)) { trocas.push([ini, no.end, JSON.stringify(MENU[no.text])]); menus++ }
      else if (/\s/.test(no.text) && !FORA.test(bruto)) {
        const novo = bruto.replace(RX, 'Braia')
        if (novo !== bruto) { trocas.push([ini, no.end, novo]); frases++ }
      } else if (no.text === 'Hermes' && pai && ts.isBinaryExpression(pai) && pai.operatorToken.kind === ts.SyntaxKind.BarBarToken && /title/.test(pai.left.getText(sf))) {
        trocas.push([ini, no.end, '"Braia"']); frases++
      }
    }
    ts.forEachChild(no, visitar)
  }
  visitar(sf)
  if (!trocas.length) continue
  let saida = texto
  for (const [a, b, por] of trocas.sort((x, y) => y[0] - x[0])) saida = saida.slice(0, a) + por + saida.slice(b)
  fs.writeFileSync(arq, saida)
}
// frase de personalidade "hype" da interface (maiusculas, fora do padrao dos demais textos)
const assets = path.join(dist, 'assets')
for (const n of fs.readdirSync(assets).filter(x => x.endsWith('.js'))) {
  const p = path.join(assets, n); const x = fs.readFileSync(p, 'utf8')
  if (x.includes('HERMES ONLINE.')) fs.writeFileSync(p, x.split('HERMES ONLINE.').join('BRAIA ONLINE.'))
}
console.log('processo principal: frases', frases, '| rotulos de menu', menus)
