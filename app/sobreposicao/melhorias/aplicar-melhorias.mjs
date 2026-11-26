#!/usr/bin/env node
// aplicar-melhorias.mjs - aplica TODAS as personalizacoes da Braia, na ordem certa, sobre o "dist" de um build do app desktop.
// Windows, Linux e macOS (Node 22+). Serve para a esteira de build e para refazer a copia de teste.
//
//   node aplicar-melhorias.mjs --dist CAMINHO/apps/desktop/dist [--relatorio ARQUIVO] [--manter-fase]
//
// Ordem (combinada com a sessao que mantem o pt-BR):
//   1 aplicar-textos-braia        "Hermes" -> "Braia" nos textos visiveis
//   2 aplicar-ptbr                idioma Portugues (Brasil) como padrao
//   3 montar-dinamicos            junta as fontes da traducao dinamica (ptbr/dinamicos-pt.json)
//   4 aplicar-kanban-padrao       plugin Kanban ligado por padrao (entrada na barra lateral, quadro, contagem)
//   5 aplicar-kanban-solicitante  cartao mostra "por <Nome>" (quem pediu a tarefa)
//   6 aplicar-nova-sessao-perfil  Ctrl+T cria a sessao no perfil ativo e ja listada
//   7 aplicar-identidade          letreiro BRAIA, fundo/estilo por agente (cor do perfil), mascaras da logo, camada pt-BR dinamica
//   8 aplicar-notificacoes-braia  avisos do sistema como "Braia" + icone da SuperBrain (registro gravado pelo proprio app)
//   9 aplicar-cor-travada         tema fixo no vermelho da marca; sem cor por perfil/bot e sem escolha de tema (so o nome dos perfis fica)
// O executavel (icone/nome no Hermes.exe) e feito a parte, no Windows: aplicar-icone-exe.ps1.
//
// Como funciona: os scripts 1-6 foram escritos para a copia de teste (pasta %LOCALAPPDATA%\BRAIA-Desktop-Teste). Este executor monta
// uma area temporaria com essa mesma forma, copia o dist para la, roda os 6 passos e so devolve o resultado ao dist se TODOS passarem.
// Se algum passo falhar, o dist original nao e tocado. Repetivel: rodar de novo sobre um dist ja tratado nao muda nada.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { execFileSync } from 'node:child_process'
import { parseArgs } from 'node:util'

const { values } = parseArgs({ options: { dist: { type: 'string' }, relatorio: { type: 'string' }, 'manter-fase': { type: 'boolean' } } })
if (!values.dist || !fs.existsSync(path.join(values.dist, 'index.html'))) {
  console.error('uso: node aplicar-melhorias.mjs --dist CAMINHO/dist [--relatorio ARQUIVO]  (a pasta precisa conter index.html)')
  process.exit(2)
}
const dist = path.resolve(values.dist)
const aqui = import.meta.dirname
const ico = path.join(aqui, 'braia.ico')
const linhas = []
const log = t => { console.log(t); linhas.push(t) }

// dist ja tratado por este executor (os arquivos de apoio foram removidos): rodar de novo nao e seguro nem necessario.
if (fs.readFileSync(path.join(dist, 'index.html'), 'utf8').includes('id="braia-identidade"') && !fs.existsSync(path.join(dist, 'index.html.original'))) {
  console.log('este dist ja foi tratado (identidade da Braia presente). Para refazer, parta de um dist novo do build. Nada alterado.')
  process.exit(0)
}

const area = fs.mkdtempSync(path.join(os.tmpdir(), 'braia-melhorias-'))
const distFase = path.join(area, 'BRAIA-Desktop-Teste', 'app', 'resources', 'app', 'dist')
fs.mkdirSync(path.dirname(distFase), { recursive: true })
fs.cpSync(dist, distFase, { recursive: true })
log(`dist de entrada: ${dist}`)
log(`area temporaria: ${area}`)

const env = { ...process.env, LOCALAPPDATA: area }
const passos = [
  ['1 textos Hermes -> Braia', 'aplicar-textos-braia.mjs', []],
  ['2 idioma pt-BR', 'aplicar-ptbr.mjs', ['--dist', distFase]],
  ['3 dicionario dinamico pt-BR', 'montar-dinamicos.mjs', []],
  ['4 Kanban ligado por padrao', 'aplicar-kanban-padrao.mjs', [distFase]],
  ['5 solicitante no cartao do Kanban', 'aplicar-kanban-solicitante.mjs', [distFase]],
  ['6 Ctrl+T na sessao do perfil ativo', 'aplicar-nova-sessao-perfil.mjs', [distFase]],
  ['7 identidade visual e agentes', 'aplicar-identidade.mjs', [distFase]],
  ['8 avisos do sistema como Braia', 'aplicar-notificacoes-braia.mjs', [distFase, ico, '--so-pacote']],
  ['8b textos visiveis do processo principal (Hermes -> Braia)', 'aplicar-marca-principal.mjs', [distFase]],
  ['9 cor travada no vermelho da marca (sem cor por perfil, sem escolha de tema)', 'aplicar-cor-travada.mjs', [distFase]],
]
let falhou = null
for (const [nome, script, args] of passos) {
  log(`\n== ${nome}`)
  try {
    const saida = execFileSync(process.execPath, [path.join(aqui, script), ...args], { env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })
    for (const l of saida.trim().split('\n').slice(-6)) log('   ' + l)
  } catch (e) {
    falhou = nome
    log(`   FALHOU: ${(e.stderr || e.message || '').toString().trim().split('\n').slice(-6).join('\n   ')}`)
    break
  }
}

// conferencias finais no resultado (antes de devolver)
const conferencias = []
if (!falhou) {
  const ler = f => fs.readFileSync(path.join(distFase, f), 'utf8')
  const assets = fs.readdirSync(path.join(distFase, 'assets')).filter(n => n.endsWith('.js'))
  const todos = assets.map(n => ler('assets/' + n))
  const html = ler('index.html')
  const main = ler('electron-main.mjs')
  conferencias.push(['titulo Braia', html.includes('<title>Braia</title>')])
  conferencias.push(['identidade e agentes no index.html', html.includes('id="braia-identidade"') && html.includes('id="braia-agentes-js"') && html.includes('id="braia-ptbr-js"')])
  conferencias.push(['Kanban ligado por padrao', todos.some(s => /\{id:`kanban`,name:`Kanban`,description:`[^`]*`,defaultEnabled:!0/.test(s))])
  conferencias.push(['solicitante no cartao', todos.some(s => s.includes('/*braia-solicitante*/'))])
  conferencias.push(['Ctrl+T no perfil ativo', todos.some(s => s.includes('/*braia-nova-sessao-perfil*/'))])
  conferencias.push(['pt-BR presente', assets.some(n => n.startsWith('i18n-') && ler('assets/' + n).includes('Portugu'))])
  conferencias.push(['aviso como Braia (AUMID + registro embutido)', main.includes('SuperBrain.Braia.Desktop') && main.includes('/*braia-aviso-boot*/')])
  conferencias.push(['cor travada (tema e configuracoes)', todos.some(s => s.includes('/*braia-cor-travada:tema*/')) && todos.some(s => s.includes('/*braia-cor-travada:cfg*/'))])
  conferencias.push(['sem seletor de cor por perfil', html.includes('cor travada') && html.includes('limparCor: function (perfil) { return;')])
  conferencias.push(['marca no processo principal', main.includes('/*braia-marca-principal*/')])
  try { execFileSync(process.execPath, [path.join(aqui, 'verificar-marca.mjs'), distFase, '--estrito'], { stdio: 'pipe' }); conferencias.push(['verificacao de marca (sem Hermes comercial fora das excecoes)', true]) } catch { conferencias.push(['verificacao de marca (sem Hermes comercial fora das excecoes)', false]) }
  conferencias.push(['icone dentro do dist', fs.existsSync(path.join(distFase, 'braia.ico'))])
  for (const n of [...assets, 'electron-main.mjs']) {
    const arq = path.join(distFase, n.endsWith('.mjs') ? n : 'assets/' + n)
    try { execFileSync(process.execPath, ['--check', arq], { stdio: 'ignore' }) } catch { conferencias.push([`sintaxe ${n}`, false]) }
  }
  log('\n== conferencias')
  for (const [nome, ok] of conferencias) log(`   ${ok ? 'ok    ' : 'FALHA '} ${nome}`)
  if (conferencias.some(c => !c[1])) falhou = 'conferencias'
}

if (falhou) {
  log(`\nABORTADO em: ${falhou}. O dist de entrada NAO foi alterado.`)
  if (values.relatorio) fs.writeFileSync(values.relatorio, linhas.join('\n') + '\n')
  if (!values['manter-fase']) fs.rmSync(area, { recursive: true, force: true })
  process.exit(1)
}

// devolve ao dist: arquivos novos e alterados (inclui os .original-notif/.sem-ptbr/.original de apoio, que ficam fora do pacote final)
fs.cpSync(distFase, dist, { recursive: true, force: true })
for (const sobra of ['index.html.original', 'electron-main.mjs.original-notif']) fs.rmSync(path.join(dist, sobra), { force: true })
for (const n of fs.readdirSync(path.join(dist, 'assets'))) if (/\.(sem-ptbr|sem-cor-travada)$/.test(n)) fs.rmSync(path.join(dist, 'assets', n), { force: true })
log(`\nmelhorias aplicadas em ${dist}`)
if (values.relatorio) fs.writeFileSync(values.relatorio, linhas.join('\n') + '\n')
if (!values['manter-fase']) fs.rmSync(area, { recursive: true, force: true })
