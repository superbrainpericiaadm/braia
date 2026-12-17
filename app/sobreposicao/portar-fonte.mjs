#!/usr/bin/env node
// BRAIA - personalizacoes que, ate o Hermes 0.21.5, eram remendos no "dist" minificado.
// Desde o 1.0.5 sao aplicadas na FONTE, antes de compilar. Cada trecho precisa existir
// EXATAMENTE uma vez; se o Hermes mudar, a compilacao para aqui.
//   node portar-fonte.mjs --fonte CAMINHO_DO_REPOSITORIO
import fs from 'node:fs'
import path from 'node:path'
import { parseArgs } from 'node:util'

const { values } = parseArgs({ options: { fonte: { type: 'string' } } })
if (!values.fonte) { console.error('uso: node portar-fonte.mjs --fonte CHECKOUT'); process.exit(2) }
const src = path.join(path.resolve(values.fonte), 'apps', 'desktop', 'src')
const aqui = import.meta.dirname
const ler = f => fs.readFileSync(path.join(src, f), 'utf8').replace(/\r\n/g, '\n')
const gravar = (f, t) => fs.writeFileSync(path.join(src, f), t)
function trocar(f, de, para) {
  const t = ler(f)
  if (t.split(de).length !== 2) throw new Error(`${f}: trecho esperado 1x: ${de.slice(0, 90)}`)
  gravar(f, t.replace(de, () => para))
  console.log('ok', f)
}

// ---------- 1. idioma Portugues (Brasil), pelo registro de idiomas do proprio app ----------
const json = n => JSON.parse(fs.readFileSync(path.join(aqui, 'melhorias', 'ptbr', n), 'utf8'))
const arvore = {}
function por(chave, codigo) {
  const p = chave.split('.')
  let o = arvore
  for (let i = 0; i < p.length - 1; i++) o = o[p[i]] && typeof o[p[i]] === 'object' ? o[p[i]] : (o[p[i]] = {})
  o[p.at(-1)] = codigo
}
for (const [k, v] of Object.entries(json('strings-pt.json'))) por(k, JSON.stringify(v))
for (const [k, v] of Object.entries(json('funcs-pt.json'))) por(k, v)
const campos = json('fields-pt.json')
const tabela = pre => JSON.stringify(Object.fromEntries(Object.entries(campos).filter(([k]) => k.startsWith(pre)).map(([k, v]) => [k.slice(pre.length), v])))
por('settings.fieldLabels', `defineFieldCopy(${tabela('co.')})`)
por('settings.fieldDescriptions', `defineFieldCopy(${tabela('lo.')})`)
const escrever = o => typeof o === 'string' ? o : `{${Object.entries(o).map(([k, v]) => `${JSON.stringify(k)}:${escrever(v)}`).join(',\n')}}`
gravar('i18n/braia-pt.ts', `// @ts-nocheck
// GERADO por app/sobreposicao/portar-fonte.mjs. Portugues (Brasil) da Braia.
import { defineFieldCopy } from '@/app/settings/field-copy'

import { TRANSLATIONS } from './catalog'
import { registerAppLocale } from './registry'

// So entra o que tem o mesmo formato do ingles desta versao: chave que o Hermes mudou cai no ingles.
const conferir = (nosso, base) => {
  const saida = {}
  for (const [k, v] of Object.entries(nosso)) {
    const b = base?.[k]
    if (b === undefined) continue
    if (k === 'fieldLabels' || k === 'fieldDescriptions') saida[k] = v
    else if (typeof v === 'object') { if (b && typeof b === 'object') saida[k] = conferir(v, b) }
    else if (typeof v === typeof b || (typeof v === 'string' && typeof b === 'function')) saida[k] = v
  }
  return saida
}

registerAppLocale('pt', {
  endonym: 'Português (Brasil)',
  englishName: 'Portuguese (Brazil)',
  translations: conferir(${escrever(arvore)}, TRANSLATIONS.en)
})
`)
trocar('i18n/context.tsx', "import { TRANSLATIONS } from './catalog'\n", "import './braia-pt'\nimport { TRANSLATIONS } from './catalog'\n")
trocar('i18n/context.tsx', 'normalizeLocale(initialLocale))', "normalizeLocale(initialLocale ?? 'pt'))")
trocar('i18n/context.tsx', 'setLocaleState(DEFAULT_LOCALE)\n\n          if (retryCount', "setLocaleState('pt')\n\n          if (retryCount")
trocar('i18n/languages.ts', 'return osPreferredLocale(osLocale) ?? DEFAULT_LOCALE', "return 'pt'")
trocar('i18n/languages.ts', "const LOCALE_ALIASES: Record<string, BundledLocale> = {\n", "const LOCALE_ALIASES: Record<string, BundledLocale> = {\n  pt: 'pt' as BundledLocale,\n  'pt-br': 'pt' as BundledLocale,\n  pt_br: 'pt' as BundledLocale,\n  'pt-pt': 'pt' as BundledLocale,\n")

// ---------- 2. Kanban ligado de fabrica ----------
trocar('plugins/kanban/plugin.tsx', 'live in-flight count in the status bar.\',\n  defaultEnabled: false,', 'live in-flight count in the status bar.\',\n  defaultEnabled: true,')

// ---------- 3. cartao do Kanban mostra quem pediu ----------
trocar('plugins/kanban/board.tsx', 'text-(--ui-text-quaternary)">{shortId(task.id)}</span>',
  'text-(--ui-text-quaternary)">{task.created_by ? `por ${task.created_by === \'default\' ? \'Braia\' : task.created_by.charAt(0).toUpperCase() + task.created_by.slice(1)} · ` : \'\'}{shortId(task.id)}</span>')

// ---------- 4. Ctrl+T e Ctrl+N criam a sessao no perfil ativo ----------
trocar('app/chat/new-session-tab.ts', "singleFlight(DEFAULT_TAB_KEY, () => openNewSessionTile('center', { listed: false }))",
  "singleFlight(DEFAULT_TAB_KEY, () => openNewSessionTile('center', { listed: true, profile: $activeGatewayProfile.get() || undefined }))")
trocar('app/chat/new-session-tab.ts', "import { type AgentProfileRoute, normalizeProfileKey } from '@/store/profile'", "import { $activeGatewayProfile, type AgentProfileRoute, normalizeProfileKey } from '@/store/profile'")
trocar('app/hooks/use-keybinds.ts', "setWorkspaceScope('sessions')\n      $newChatProfile.set(null)\n      deps.startFreshSession()",
  "setWorkspaceScope('sessions')\n      $newChatProfile.set($activeGatewayProfile.get() || null)\n      deps.startFreshSession()")
if (!/import[^;]*\$activeGatewayProfile[^;]*from '@\/store\/profile'/s.test(ler('app/hooks/use-keybinds.ts'))) {
  trocar('app/hooks/use-keybinds.ts', '$newChatProfile,', '$activeGatewayProfile,\n  $newChatProfile,')
}

// ---------- 5. tema travado na marca; sem escolha de tema ----------
trocar('themes/context.tsx', `const normalizeSkin = (name: string | null, portalShell = $portalShell.get()): string =>
  name && resolveTheme(name) && !RETIRED_SKINS.has(name) && skinInShell(name, portalShell)
    ? name
    : defaultSkinName(portalShell)`, `// Braia: o tema e sempre o da marca.
const normalizeSkin = (_name: string | null, _portalShell = $portalShell.get()): string => 'braia'`)
trocar('themes/context.tsx', "value === 'light' || value === 'dark' || value === 'system' ? value : 'system'", "value === 'light' || value === 'dark' || value === 'system' ? value : 'dark'")
trocar('themes/context.tsx', 'setPreview(resolveTheme(name) ? { name, mode: previewMode } : null)', 'setPreview(null)')
{
  const f = 'app/settings/appearance-settings.tsx'
  const t = ler(f)
  const fim = t.indexOf('      description={a.themeDesc}\n')
  const ini = t.lastIndexOf('      below={\n', fim)
  if (ini < 0 || fim < 0 || t.indexOf('a.themeProfileNote', ini) > fim) throw new Error(`${f}: bloco dos temas nao encontrado`)
  gravar(f, t.slice(0, ini) + '      below={null}\n' + t.slice(fim))
  console.log('ok', f, '(cartoes de tema removidos)')
}
// ---------- 7. tela inicial volta a escrever o nome (o 1.0.5 trocou por um desenho de asa); a marca veste este nome ----------
trocar('components/chat/intro.tsx', "import { Wing } from './wing'", "import { Wordmark } from './wordmark'")
trocar('components/chat/intro.tsx', '<Wing className="mb-3" />', '<Wordmark className="mb-1" text="HERMES AGENT" />')

// ---------- 8. motor embutido: recria os itens vazios antes da conferencia (app/depois-de-empacotar.mjs) ----------
{
  const desk = path.join(path.resolve(values.fonte), 'apps', 'desktop')
  fs.copyFileSync(path.join(aqui, '..', 'depois-de-empacotar.mjs'), path.join(desk, 'scripts', 'braia-depois-de-empacotar.mjs'))
  const f = path.join(desk, 'electron-builder.config.cjs')
  const t = fs.readFileSync(f, 'utf8')
  const de = "afterPack: 'scripts/after-pack.mjs'"
  if (t.split(de).length !== 2) throw new Error('electron-builder.config.cjs: afterPack nao encontrado')
  fs.writeFileSync(f, t.replace(de, () => "afterPack: 'scripts/braia-depois-de-empacotar.mjs'"))
  console.log('ok electron-builder.config.cjs (itens vazios do motor embutido)')
}

// ---------- 9. visual: o 1.0.5 liga um desenho novo por padrao; a marca veste o desenho anterior ----------
{
  const f = path.join(path.resolve(values.fonte), 'apps', 'shared', 'src', 'portal-shell-flag.ts')
  const t = fs.readFileSync(f, 'utf8')
  const de = 'PORTAL_SHELL_RELEASE_ENABLED: boolean = true'
  if (t.split(de).length !== 2) throw new Error('portal-shell-flag.ts: chave do visual novo nao encontrada')
  fs.writeFileSync(f, t.replace(de, () => 'PORTAL_SHELL_RELEASE_ENABLED: boolean = false'))
  console.log('ok portal-shell-flag.ts (visual anterior)')
}

// ---------- 10. tela de carregamento: nome da marca no lugar da asa ----------
{
  const f = 'components/gateway-connecting-overlay.tsx'
  const t = ler(f)
  const ini = t.indexOf('<div className="portal-connecting-wing">')
  const fim = t.indexOf('</div>', ini)
  if (ini < 0 || fim < 0 || !t.slice(ini, fim).includes('<WingBreeze')) throw new Error(`${f}: asa nao encontrada`)
  gravar(f, t.slice(0, ini) + '<div className="w-[min(34rem,80vw)]" data-slot="aui_intro">\n            <Wordmark className="mb-1" text="HERMES AGENT" />\n          ' + t.slice(fim))
  trocar(f, "import './gateway-connecting-overlay.css'\n", "import './gateway-connecting-overlay.css'\nimport { Wordmark } from '@/components/chat/wordmark'\n")
}

// ---------- 11. nenhuma imagem do Hermes: mascote e icones passam a ser o icone da Braia ----------
{
  const desk = path.join(path.resolve(values.fonte), 'apps', 'desktop')
  const icone = path.join(desk, 'assets', 'icon.png') // ja e o da Braia (copiado pela sobreposicao)
  const publico = path.join(desk, 'public')
  const alvos = ['apple-touch-icon.png', 'hermes.png', 'hermes-sprite.png', 'nous-girl.png', 'nous-girl-dark.png',
    ...fs.readdirSync(path.join(publico, 'hermes-frames')).map(n => path.join('hermes-frames', n))]
  for (const n of alvos) fs.copyFileSync(icone, path.join(publico, n))
  console.log('ok public/ (icone da Braia em', alvos.length, 'imagens)')
}

// ---------- 12. primeiro uso sem o destaque "Nous Portal - recomendado" ----------
trocar('components/onboarding/index.tsx', 'const featured = ordered.find(p => p.id === FEATURED_ID) ?? null', 'const featured = null as (typeof ordered)[number] | null // Braia: sem provedor em destaque')
trocar('components/onboarding/index.tsx', 'const rest = featured ? ordered.filter(p => p.id !== FEATURED_ID) : ordered', 'const rest = ordered.filter(p => p.id !== FEATURED_ID)')

console.log('personalizacoes aplicadas na fonte')

// ---------- 6. avisos do sistema como "Braia" (Windows: nome e icone vem do AppUserModelID) ----------
{
  const f = path.join(path.resolve(values.fonte), 'apps', 'desktop', 'electron', 'main.ts')
  let t = fs.readFileSync(f, 'utf8').replace(/\r\n/g, '\n')
  const de = "app.setAppUserModelId(IDENTITY_APP_NAME ? PRODUCT_IDENTITY.appId : 'com.nousresearch.hermes')"
  if (t.split(de).length !== 2) throw new Error('electron/main.ts: setAppUserModelId nao encontrado')
  t = t.replace(de, () => `app.setAppUserModelId('SuperBrain.Braia.Desktop') /*braia-aviso-boot*/
  try {
    const { execFileSync } = require('child_process')
    const icone = require('path').join(process.resourcesPath, 'icon.ico')
    const chave = 'HKCU\\\\Software\\\\Classes\\\\AppUserModelId\\\\SuperBrain.Braia.Desktop'
    const gravar = (nome, valor) => execFileSync('reg', ['add', chave, '/v', nome, '/t', 'REG_SZ', '/d', valor, '/f'], { stdio: 'ignore', windowsHide: true })
    gravar('DisplayName', 'Braia')
    if (require('fs').existsSync(icone)) gravar('IconUri', icone)
  } catch {
    // sem o registro o aviso sai com o nome tecnico; nao impede a partida
  }`)
  fs.writeFileSync(f, t)
  console.log('ok electron/main.ts (avisos)')
}
