#!/usr/bin/env node
// Braia - aplicativo de mesa: fecha o instalador do Windows (NSIS) a partir de um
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

// 4b. Instalador com UMA barra so, sem voltar: remendo nos modelos NSIS do Electron Builder travado acima.
//   a) descompacta direto na pasta final (sem pasta temporaria seguida de copia);
//   b) a barra fica escondida enquanto o instalador se prepara (essa fase enchia a barra ate o fim)
//      e aparece na descompactacao, ja com a posicao certa; dali em diante so avanca;
//   c) sem a faixa do SpiderBanner: aparece a janela do instalador.
// Cada troca exige o trecho exato; se o modelo mudar, a compilacao para aqui.
// pnpm nao deixa os pacotes na raiz: resolve a partir do apps/desktop
// (o campo "exports" do pacote nao deixa pedir o package.json pelo nome: vai pelo caminho)
const raizBuilder = fs.realpathSync(path.join(app, 'node_modules', 'electron-builder'))
const raizLib = fs.realpathSync(path.join(raizBuilder, '..', 'app-builder-lib'))
const modeloNsis = relativo => path.join(raizLib, 'templates', 'nsis', relativo)
function remendar(relativo, de, para) {
  const texto = fs.readFileSync(modeloNsis(relativo), 'utf8').replace(/\r\n/g, '\n')
  if (texto.includes(para)) return
  if (texto.split(de).length !== 2) throw new Error(`modelo NSIS inesperado: ${relativo}`)
  fs.writeFileSync(modeloNsis(relativo), texto.replace(de, () => para))
}
remendar('include/extractAppPackage.nsh',
  '!insertmacro extractUsing7za "$PLUGINSDIR\\app-$packageArch.7z"',
  ['SetOutPath "$INSTDIR"',
    '    GetFunctionAddress $R9 braiaAvanco',
    '    Nsis7z::ExtractWithCallback "$PLUGINSDIR\\app-$packageArch.7z" $R9',
    '    ShowWindow $braiaBarra 5'].join('\n'))
remendar('installSection.nsh', '!insertmacro installApplicationFiles\n',
  ['FindWindow $R0 "#32770" "" $HWNDPARENT',
    'GetDlgItem $braiaBarra $R0 1004',
    'ShowWindow $braiaBarra 0',
    '!insertmacro installApplicationFiles', ''].join('\n'))
{
  const texto = fs.readFileSync(modeloNsis('installSection.nsh'), 'utf8').replace(/\r\n/g, '\n')
  if (texto.includes('SpiderBanner::Show')) {
    const faixa = /!ifdef HEADER_ICO\n\s+SpiderBanner::Show[\s\S]*?(?=StrCpy \$1 \$hwndparent)/
    if (!faixa.test(texto)) throw new Error('modelo NSIS inesperado: installSection.nsh')
    fs.writeFileSync(modeloNsis('installSection.nsh'), texto.replace(faixa, () => ''))
  }
}

// NSIS "0.0.0": o gerador novo passa por um makensis.cmd que embaralha as aspas do VIAddVersionKey.
// 4. Electron Builder na versao travada pelo package-lock do Hermes
const builder = raizBuilder
const pacote = JSON.parse(fs.readFileSync(path.join(builder, 'package.json'), 'utf8'))
if (pacote.version !== versao.electronBuilder) throw new Error(`electron-builder ${pacote.version}; versao.json pede ${versao.electronBuilder}`)
rodar(
  [path.join(builder, pacote.bin['electron-builder']), '--win', ...alvos, `--${values.arch}`,
    '--config', 'electron-builder.config.cjs', '--publish', 'never',
    `-c.nsis.include=${path.join(import.meta.dirname, 'instalador.nsh')}`, `-c.extraMetadata.version=${versao.braia}`, `-c.extraMetadata.author.name=SuperBrain`, `-c.copyright=Copyright 2026 SuperBrain. Baseado no Hermes Agent - Copyright 2026 Nous Research - licenca MIT`, `-c.electronDist=${preparado.electron}`, '-c.toolsets.nsis=0.0.0', `-c.afterPack=${path.join(import.meta.dirname, '..', 'depois-de-empacotar.mjs')}`, ...ferramentas],
  {
    ...process.env,
    HERMES_DESKTOP_VARIANT: versao.variante,
    BRAIA_DESKTOP_BRAND: versao.marca,
    BRAIA_REMOTE_URL: process.env.BRAIA_REMOTE_URL || versao.servidorPadrao,
    CSC_IDENTITY_AUTO_DISCOVERY: process.env.CSC_LINK ? 'true' : 'false'
  }
)
