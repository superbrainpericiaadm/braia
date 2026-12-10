// aplicar-cor-travada.mjs - trava o tema do app no "braia" (vermelho da marca) para qualquer perfil/usuario e remove a escolha de tema.
// O que faz no dist (bundles com nome com hash; acha pelo conteudo):
//   1 provedor de tema: tema guardado/escolhido nunca vale; sempre "braia" (inclusive perfil novo e usuario novo)
//   2 pre-visualizacao de tema desativada
//   3 Configuracoes > Aparencia: some a busca e os cartoes de tema (fica so claro/escuro/sistema)
// A cor/forma/padrao por perfil e bot e o seletor "Cor do perfil" saem em braia-agentes.js (aplicar-identidade.mjs).
// Repetivel. uso: node aplicar-cor-travada.mjs <pasta-dist>
import fs from 'fs'
import path from 'path'

const dist = process.argv[2]
if (!dist || !fs.existsSync(path.join(dist, 'assets'))) { console.error('uso: node aplicar-cor-travada.mjs <pasta-dist>'); process.exit(2) }
const assets = path.join(dist, 'assets')
const MARCA = '/*braia-cor-travada:'
const js = fs.readdirSync(assets).filter(n => n.endsWith('.js'))
const achar = trecho => js.find(n => fs.readFileSync(path.join(assets, n), 'utf8').includes(trecho))

let falhas = 0
function trocar(trecho, pares, rotulo) {
  const nome = achar(trecho)
  if (!nome) { console.error(`NAO ACHOU o bundle de ${rotulo}`); falhas++; return }
  const f = path.join(assets, nome); let t = fs.readFileSync(f, 'utf8')
  if (t.includes(MARCA + rotulo)) { console.log(`${rotulo}: ja aplicado em ${nome}`); return }
  if (!fs.existsSync(f + '.sem-cor-travada')) fs.copyFileSync(f, f + '.sem-cor-travada')
  for (const [de, para] of pares) {
    const n = t.split(de).length - 1
    if (n !== 1) { console.error(`${rotulo}: trecho esperado 1x, achou ${n}x: ${de.slice(0, 70)}`); falhas++; return }
    t = t.replace(de, () => para)
  }
  t += `\n${MARCA}${rotulo}*/\n`
  fs.writeFileSync(f, t, 'utf8'); console.log(`${rotulo}: aplicado em ${nome}`)
}

// 1 e 2: provedor de tema (context-*.js)
trocar('hermes-desktop-theme-v2', [
  ['Z=e=>e&&X(e)&&!yt.has(e)?e:V,', 'Z=e=>`braia`,'],
  ['Tt=e=>wt.stored(e)??(e===$?Pe??`nous`:`nous`),', 'Tt=e=>`braia`,'],
  ['O=(0,k.useCallback)((e,t)=>{v(X(e)?{name:e,mode:t}:null)},[])', 'O=(0,k.useCallback)((e,t)=>{v(null)},[])'],
  ['St=e=>e===`light`||e===`dark`||e===`system`?e:`system`,', 'St=e=>e===`light`||e===`dark`||e===`system`?e:`dark`,'],   // padrao escuro; usuario escolhe claro/escuro
], 'tema')

// 3: configuracoes (settings-*.js): remove busca + cartoes de tema; mantem so o seletor claro/escuro/sistema
{
  const nome = achar(".themeSearchPlaceholder")
  if (nome) {
    const f = path.join(assets, nome); let t = fs.readFileSync(f, 'utf8')
    if (t.includes(MARCA + 'cfg')) console.log(`cfg: ja aplicado em ${nome}`)
    else {
      if (!fs.existsSync(f + '.sem-cor-travada')) fs.copyFileSync(f, f + '.sem-cor-travada')
      // nomes minificados mudam a cada compilacao do motor: acha o bloco pela forma, nao pelos nomes
      const reIni = /below:\(0,([\w$]+)\.jsxs\)\(\1\.Fragment,\{children:\[\(0,\1\.jsx\)\([\w$]+,\{containerClassName:`mt-3 w-full`/g
      const reFim = /children:([\w$]+)\.themeProfileNote\([\w$]+\)\}\)\]\}\),description:\1\.themeDesc/g
      const inis = [...t.matchAll(reIni)], fins = [...t.matchAll(reFim)]
      const ini = inis.length === 1 ? inis[0].index : -1
      const fim = fins.length === 1 ? fins[0].index : -1
      if (ini < 0 || fim < ini) { console.error(`cfg: limites do bloco de temas nao achados (inicio ${inis.length}x, fim ${fins.length}x)`); falhas++ }
      else {
        const desc = `${fins[0][1]}.themeDesc`
        t = t.slice(0, ini) + `below:null,description:${desc}` + t.slice(fim + fins[0][0].length) + `\n${MARCA}cfg*/\n`
        fs.writeFileSync(f, t, 'utf8'); console.log(`cfg: cartoes de tema removidos em ${nome}`)
      }
    }
  }
}
if (falhas) { console.error(`${falhas} falha(s)`); process.exit(1) }
