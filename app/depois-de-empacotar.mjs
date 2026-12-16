// O electron-builder nao leva pastas vazias nem arquivos como .gitkeep para dentro de "resources".
// A conferencia do motor embutido (scripts/after-pack.mjs do Hermes) exige copia identica: aqui sao
// recriados SO os itens vazios; depois roda a conferencia original, que continua valendo para o resto.
import fs from 'node:fs'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

export function recriarVazios(preparado, empacotado, rel = '') {
  let feitos = 0
  for (const e of fs.readdirSync(path.join(preparado, rel), { withFileTypes: true })) {
    const nome = path.join(rel, e.name)
    const destino = path.join(empacotado, nome)
    if (e.isDirectory()) {
      if (!fs.existsSync(destino)) { fs.mkdirSync(destino, { recursive: true }); feitos++ }
      // so desce recriando vazios; pasta cheia que sumiu continua reprovada pelos arquivos que faltam
      feitos += recriarVazios(preparado, empacotado, nome)
    } else if (e.isFile() && !fs.existsSync(destino) && fs.statSync(path.join(preparado, nome)).size === 0) {
      fs.writeFileSync(destino, ''); feitos++
    }
  }
  return feitos
}

export default async function depoisDeEmpacotar(context) {
  const projeto = context.packager.projectDir
  const recursos = context.electronPlatformName === 'darwin'
    ? path.join(context.appOutDir, `${context.packager.appInfo.productFilename}.app`, 'Contents', 'Resources')
    : path.join(context.appOutDir, 'resources')
  const preparado = path.join(projeto, 'build', 'agent-payload')
  const empacotado = path.join(recursos, 'agent-payload')
  if (fs.existsSync(preparado) && fs.existsSync(empacotado)) {
    console.log(`Braia: itens vazios recriados no motor embutido: ${recriarVazios(preparado, empacotado)}`)
  }
  const original = await import(pathToFileURL(path.join(projeto, 'scripts', 'after-pack.mjs')).href)
  return original.default(context)
}
