// Prova da Fase 6: um unico plugin.js le produto.json e aplica subnome, titulo e cores.
// Uso: node testar-plugin.mjs  (sem navegador; simula window/document do aplicativo)
import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import { fileURLToPath, pathToFileURL } from 'node:url'

const aqui = path.dirname(fileURLToPath(import.meta.url))
const fonte = fs.readFileSync(path.join(aqui, 'plugin.js'), 'utf8')
let falhas = 0
const ok = (cond, msg) => { console.log(`${cond ? 'OK ' : 'ERRO'} ${msg}`); if (!cond) falhas++ }

async function rodar(produto) {
  const raiz = fs.mkdtempSync(path.join(os.tmpdir(), 'braia-plugin-'))
  const pasta = path.join(raiz, 'desktop-plugins', 'braia-especializacao')
  fs.mkdirSync(pasta, { recursive: true })
  if (produto) fs.writeFileSync(path.join(pasta, 'produto.json'), JSON.stringify(produto))
  const props = {}
  globalThis.window = { hermesDesktop: {
    desktopPluginsRoot: async () => path.join(raiz, 'desktop-plugins'),
    readFileText: async p => ({ text: fs.readFileSync(p, 'utf8') }) } }
  globalThis.document = {
    title: 'Hermes',
    documentElement: { style: { setProperty: (k, v) => { props[k] = v } } },
    head: { appendChild() {} },
    getElementById: () => null,
    createElement: () => ({ getContext: () => ({ measureText: () => ({ width: 1 }) }), style: {} }),
    querySelectorAll: () => []
  }
  const arq = path.join(raiz, `plugin-${Date.now()}-${Math.random()}.mjs`)
  fs.writeFileSync(arq, fonte)
  const mod = (await import(pathToFileURL(arq))).default
  const timers = []
  await mod.register({ setInterval: fn => timers.push(fn) })
  fs.rmSync(raiz, { recursive: true, force: true })
  return { titulo: document.title, props }
}

const produtos = JSON.parse(process.env.PRODUTOS || '[]')
for (const p of produtos) {
  const r = await rodar(p)
  ok(r.titulo === p.titulo_janela, `${p.id}: título da janela = ${r.titulo}`)
  ok(r.props['--braia-cor-escuro'] === p.cor_destaque.escuro, `${p.id}: cor do tema escuro ${r.props['--braia-cor-escuro']}`)
}
const base = await rodar(null)
ok(base.titulo === 'BRAIA', `sem produto.json: título = ${base.titulo}`)
process.exit(falhas ? 1 : 0)
