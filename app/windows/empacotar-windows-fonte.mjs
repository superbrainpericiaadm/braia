#!/usr/bin/env node
// Braia de testes - aplicativo de mesa: fecha o instalador do Windows (NSIS) a partir de um
// checkout COMPLETO do Hermes Agent ja com "npm ci", sobreposicao da Braia e "npm run build"
// feitos (app/compilar.sh). E o caminho do GitHub Actions.
//
//   node app/windows/empacotar-windows-fonte.mjs --fonte CHECKOUT [--arch x64|arm64] [--alvos nsis,portable]
//
// Usa as etapas de preparacao do proprio Hermes (modulos nativos e ferramentas travadas) e
// chama o Electron Builder direto, porque o "npm run builder" do Hermes so admite MSIX no
// Windows (Windows 11 22H2 + assinatura); o NSIS roda em Windows 10 e 11.
//
// Sem certificado de assinatura de codigo (CSC_LINK), o instalador sai SEM assinatura
// Authenticode: o Windows mostra o aviso do SmartScreen a quem baixa pelo navegador.
import fs from 'node:fs'
import path from 'node:path'
import { spawnSync } from 'node:child_process'
import { parseArgs } from 'node:util'

const { values } = parseArgs({ options: { fonte: { type: 'string' }, arch: { type: 'string', default: process.arch }, alvos: { type: 'string', default: 'nsis' } } })
if (!values.fonte) {
  console.error('uso: node empacotar-windows-fonte.mjs --fonte CHECKOUT [--arch x64|arm64] [--alvos nsis,portable]')
  process.exit(2)
}
if (process.platform !== 'win32') throw new Error('Este script fecha o instalador do Windows e so roda no Windows.')
if (!['x64', 'arm64'].includes(values.arch)) throw new Error(`Arquitetura nao prevista: ${values.arch}`)
const alvos = values.alvos.split(',').map(a => a.trim()).filter(Boolean)
if (!alvos.length || alvos.some(a => !['nsis', 'portable'].includes(a))) throw new Error(`Alvos nao previstos: ${values.alvos}`)

const versao = JSON.parse(fs.readFileSync(path.join(import.meta.dirname, '..', 'versao.json'), 'utf8'))
const fonte = path.resolve(values.fonte)
const app = path.join(fonte, 'apps', 'desktop')
const alvo = `win32-${values.arch}`
const nativo = path.join(app, 'build', 'native-deps')
const preparadoDir = path.join(app, 'build', 'packager', alvo)

function rodar(argumentos, env = process.env) {
  const r = spawnSync(process.execPath, argumentos, { cwd: app, stdio: 'inherit', env })
  if (r.error) throw r.error
  if (r.status !== 0) process.exit(r.status ?? 1)
}

// 1. modulos nativos do Windows, pela etapa do proprio Hermes
if (!fs.existsSync(`${nativo}.prepared.json`)) {
  rodar([path.join(app, 'scripts', 'stage-native-deps.mjs'), '--source', fonte, '--out', nativo, '--platform', 'win32', '--arch', values.arch])
}

// 2. Electron e ferramentas nas versoes travadas, pela etapa do proprio Hermes
rodar([path.join(app, 'scripts', 'prepare-packaging-tools.mjs'), '--source', fonte, '--out', preparadoDir,
  '--target', alvo, '--cache', path.join(fonte, '.cache', 'desktop-inputs', 'packager'), '--format', 'dir'])
const preparado = JSON.parse(fs.readFileSync(path.join(preparadoDir, 'prepared.json'), 'utf8'))

// 3. mesmo contrato do script original: ferramentas dentro de build/prepared-packaging-tools
const ferramentas = []
for (const nome of ['sevenZip', 'icons', 'winCodeSign']) {
  if (!preparado.toolsets?.[nome]) continue
  const destino = path.join(app, 'build', 'prepared-packaging-tools', nome)
  fs.rmSync(destino, { recursive: true, force: true })
  fs.cpSync(preparado.toolsets[nome], destino, { recursive: true, verbatimSymlinks: true })
  ferramentas.push(`-c.toolsets.${nome}.url=file://${destino}`)
}

// 4. Electron Builder na versao travada pelo package-lock do Hermes
const builder = path.join(fonte, 'node_modules', 'electron-builder')
const pacote = JSON.parse(fs.readFileSync(path.join(builder, 'package.json'), 'utf8'))
if (pacote.version !== versao.electronBuilder) throw new Error(`electron-builder ${pacote.version}; versao.json pede ${versao.electronBuilder}`)
rodar(
  [path.join(builder, pacote.bin['electron-builder']), '--win', ...alvos, `--${values.arch}`,
    '--config', 'electron-builder.config.cjs', '--publish', 'never',
    `-c.extraMetadata.version=${versao.braia}`, `-c.extraMetadata.author.name=SuperBrain`, `-c.copyright=Copyright (c) 2026 SuperBrain. Baseado no Hermes Agent, Copyright (c) 2026 Nous Research (licenca MIT)`, `-c.electronDist=${preparado.electron}`, ...ferramentas],
  {
    ...process.env,
    HERMES_DESKTOP_VARIANT: versao.variante,
    BRAIA_DESKTOP_BRAND: versao.marca,
    BRAIA_REMOTE_URL: process.env.BRAIA_REMOTE_URL || versao.servidorPadrao,
    CSC_IDENTITY_AUTO_DISCOVERY: process.env.CSC_LINK ? 'true' : 'false'
  }
)
