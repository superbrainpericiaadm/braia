#!/usr/bin/env node
// verificar-sem-atualizador.mjs - Fase 7 (B1/B5) da trava de atualizacao: reprova a compilacao se o pacote
// do aplicativo levar qualquer arquivo ou endereco de feed de atualizacao.
//   node verificar-sem-atualizador.mjs <pasta> [<pasta> ...] [--json saida.json]
// <pasta>: saida do electron-builder (release/, com win-unpacked/, linux-unpacked/, mac*/Braia.app) ou pasta
// com os pacotes. Varre tambem dentro de .asar (cabecalho e arquivos de texto de configuracao).
// Reprova: app-update.yml, dev-app-update.yml, latest*.yml, *.appinstaller, *.msix/*.appx, AppImageUpdate/zsync,
// "publish:" nao nulo no builder-effective-config.yaml e URLs de feed (releases do Hermes, update servers).
import fs from 'node:fs'
import path from 'node:path'

const args = process.argv.slice(2)
const iJson = args.indexOf('--json')
const saida = iJson >= 0 ? args.splice(iJson, 2)[1] : null
if (!args.length) { console.error('uso: node verificar-sem-atualizador.mjs <pasta> [...] [--json saida.json]'); process.exit(2) }

const NOMES_PROIBIDOS = [/^app-update\.yml$/i, /^dev-app-update\.yml$/i, /^latest(-[a-z0-9]+)?\.yml$/i, /\.appinstaller$/i, /\.msix(bundle)?$/i, /\.appx(bundle)?$/i, /\.zsync$/i, /^AppImageUpdate/i, /^Squirrel\.exe$/i, /^Update\.exe$/i, /^RELEASES$/]
// enderecos de feed: nao o texto da licenca nem links de documentacao
const FEEDS = [
  /https?:\/\/github\.com\/NousResearch\/hermes-agent\/releases\/(download|latest)/i,
  /https?:\/\/[a-z0-9.-]*nousresearch\.com\/[^\s"']*(update|releases|latest)[^\s"']*\.(yml|json|appinstaller)/i,
  /https?:\/\/[^\s"']+\/latest(-[a-z0-9]+)?\.yml/i,
  /https?:\/\/[^\s"']+\.appinstaller/i,
  /zsync\|https?:/i,
  /gh-releases-zsync\|/i
]
const TEXTO_CONFIG = /(\.ya?ml|\.json|\.appinstaller|\.desktop|\.plist|\.xml|\.ini|\.cfg)$/i
const achados = []
let arquivos = 0

function achado(tipo, onde, detalhe) { achados.push({ tipo, onde, detalhe }) }

function varrerTexto(texto, onde) {
  for (const re of FEEDS) { const m = texto.match(re); if (m) achado('url-de-feed', onde, m[0].slice(0, 160)) }
  if (/builder-effective-config\.ya?ml$/i.test(onde)) {
    const m = texto.match(/^publish:\s*(.*)$/m)
    if (m && !/^(null|~|\[\]|)$/.test(m[1].trim())) achado('publish-ligado', onde, m[0])
  }
}

function lerAsar(arq) {
  // formato asar: [4 bytes][4 tamanho do pickle][4][4 tamanho do json] json  -> lista de arquivos
  const fd = fs.openSync(arq, 'r')
  try {
    const cab = Buffer.alloc(16); fs.readSync(fd, cab, 0, 16, 0)
    const tam = cab.readUInt32LE(12)
    const js = Buffer.alloc(tam); fs.readSync(fd, js, 0, tam, 16)
    const indice = JSON.parse(js.toString('utf8'))
    const base = 8 + cab.readUInt32LE(4)
    const andar = (no, pre) => {
      for (const [nome, item] of Object.entries(no.files || {})) {
        const rel = pre ? `${pre}/${nome}` : nome
        if (item.files) { andar(item, rel); continue }
        arquivos++
        if (NOMES_PROIBIDOS.some(r => r.test(nome))) achado('arquivo-de-feed', `${arq}!/${rel}`, nome)
        if (TEXTO_CONFIG.test(nome) && !item.unpacked && item.size < 2_000_000 && !/node_modules\//.test(rel)) {
          const b = Buffer.alloc(item.size); fs.readSync(fd, b, 0, item.size, base + Number(item.offset))
          varrerTexto(b.toString('utf8'), `${arq}!/${rel}`)
        }
      }
    }
    andar(indice, '')
  } finally { fs.closeSync(fd) }
}

function andar(p) {
  let st
  try { st = fs.lstatSync(p) } catch { return }
  if (st.isSymbolicLink()) return
  if (st.isDirectory()) { for (const n of fs.readdirSync(p)) if (n !== 'node_modules' || !p.includes('app.asar')) andar(path.join(p, n)); return }
  arquivos++
  const nome = path.basename(p)
  if (NOMES_PROIBIDOS.some(r => r.test(nome))) achado('arquivo-de-feed', p, nome)
  if (/\.asar$/i.test(nome)) { try { lerAsar(p) } catch (e) { achado('asar-ilegivel', p, String(e.message || e)) } return }
  if (TEXTO_CONFIG.test(nome) && st.size < 2_000_000 && !/[\\/]node_modules[\\/]/.test(p)) varrerTexto(fs.readFileSync(p, 'utf8'), p)
}

for (const a of args) andar(path.resolve(a))
const r = { ok: achados.length === 0, arquivos, achados }
if (saida) fs.writeFileSync(saida, JSON.stringify(r, null, 1))
for (const x of achados) console.log(`REPROVADO ${x.tipo}: ${x.onde} -> ${x.detalhe}`)
console.log(`${arquivos} arquivos varridos; ${achados.length ? 'pacote COM feed de atualizacao (reprovado)' : 'nenhum arquivo ou URL de feed de atualizacao'}`)
process.exit(achados.length ? 1 : 0)
