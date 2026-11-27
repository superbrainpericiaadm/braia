#!/usr/bin/env node
// BRAIA - aplica a sobreposicao da marca sobre uma copia LIMPA da fonte
// do Hermes Agent (commit fixado em versao.json).
//
//   node aplicar-sobreposicao.mjs --fonte CAMINHO_DO_REPOSITORIO [--conferir]
//
// O que faz:
//   1. copia a arvore "arquivos/" por cima da fonte (arquivos novos da Braia e os
//      icones do aplicativo);
//   2. aplica as alteracoes pontuais listadas em ALTERACOES. Cada uma troca um
//      trecho que precisa existir EXATAMENTE uma vez; se o Hermes mudar esse
//      trecho numa versao futura, o script para e avisa em vez de adivinhar.
//
// Nada aqui muda o comportamento do Hermes quando BRAIA_DESKTOP_BRAND nao esta
// definida. --conferir so verifica se as ancoras existem, sem gravar.
import fs from 'node:fs'
import path from 'node:path'
import { parseArgs } from 'node:util'

const { values } = parseArgs({ options: { fonte: { type: 'string' }, conferir: { type: 'boolean' } } })
if (!values.fonte) {
  console.error('uso: node aplicar-sobreposicao.mjs --fonte CAMINHO_DO_REPOSITORIO [--conferir]')
  process.exit(2)
}
const fonte = path.resolve(values.fonte)
const aqui = import.meta.dirname
const MARCA = 'BRAIA-SOBREPOSICAO'

/** @type {{ arquivo: string, motivo: string, de: string, para: string }[]} */
const ALTERACOES = [
  {
    arquivo: 'apps/desktop/product-identity.cjs',
    motivo: 'identidade da Braia so com BRAIA_DESKTOP_BRAND definida',
    de: `module.exports = request
  ? Object.freeze({ ...request.identity, store: false, light: false, channel: request.channel })
  : identity
`,
    para: `// ${MARCA}: identidade do cliente remoto de testes. So entra com
// BRAIA_DESKTOP_BRAND definida; sem ela este arquivo se comporta como o original.
const braia = process.env.BRAIA_DESKTOP_BRAND ? require('./braia/identidade.cjs')(identity) : null
module.exports = braia || (request
  ? Object.freeze({ ...request.identity, store: false, light: false, channel: request.channel })
  : identity)
`
  },
  {
    arquivo: 'apps/desktop/product-identity.d.cts',
    motivo: 'tipos dos tres campos novos da identidade',
    de: `  /** Store-submission MSIX packaging identity. Present only when \`store\`. */
`,
    para: `  /** ${MARCA}: esquema de link proprio (nao disputa hermes:// com o Hermes). */
  readonly protocolScheme?: string
  /** ${MARCA}: endereco padrao do servidor remoto, sem credencial. */
  readonly defaultRemoteUrl?: string | null
  /** ${MARCA}: nome da conexao padrao. */
  readonly defaultRemoteLabel?: string
  /** Store-submission MSIX packaging identity. Present only when \`store\`. */
`
  },
  {
    arquivo: 'apps/desktop/electron-builder.config.cjs',
    motivo: 'alvos e nomes de pacote da Braia (NSIS, portatil, AppImage, deb, rpm, dmg)',
    de: `function windowsSigning() {
  if (!process.env.AZURE_SIGN_ENDPOINT || !process.env.AZURE_CLIENT_ID) {
    return {}
  }
`,
    para: `// ${MARCA}: alvos e nomes do cliente de testes. Sem a variavel, nada muda.
if (process.env.BRAIA_DESKTOP_BRAND) {
  require('./braia/empacotamento.cjs')(module.exports)
}

function windowsSigning() {
  if (!process.env.AZURE_SIGN_ENDPOINT || !process.env.AZURE_CLIENT_ID) {
    return {}
  }
`
  },
  {
    arquivo: 'apps/desktop/scripts/write-build-stamp.mjs',
    motivo: 'a Braia nao usa o atualizador automatico do Hermes em nenhum sistema',
    de: `    light: platform === 'darwin' ? 'electron-updater' : 'external'
`,
    para: `    // ${MARCA}: sem atualizador automatico (o feed e do Hermes).
    light: platform === 'darwin' && !env.BRAIA_DESKTOP_BRAND ? 'electron-updater' : 'external'
`
  },
  {
    arquivo: 'apps/desktop/scripts/write-build-stamp.mjs',
    motivo: 'a Braia completa (motor embutido) tambem nao usa o atualizador do Hermes: versao nova = instalador novo',
    de: `    bundled: { win32: 'app-installer', darwin: 'electron-updater' }[platform] || 'external',
`,
    para: `    // ${MARCA}: sem atualizador automatico tambem na variante completa (versao nova = instalador novo).
    bundled: (!env.BRAIA_DESKTOP_BRAND && { win32: 'app-installer', darwin: 'electron-updater' }[platform]) || 'external',
`
  },
  {
    arquivo: 'apps/desktop/scripts/set-exe-identity.mjs',
    motivo: 'empresa no executavel do Windows: SuperBrain (o LegalCopyright com a atribuicao a Nous Research fica)',
    de: `      CompanyName: 'Nous Research',
`,
    para: `      CompanyName: process.env.BRAIA_DESKTOP_BRAND ? 'SuperBrain' : 'Nous Research',
`
  },
  {
    arquivo: 'apps/desktop/scripts/set-exe-identity.mjs',
    motivo: 'nome do produto no executavel do Windows (a atribuicao a Nous Research fica)',
    de: `      ProductName: 'Hermes',
      FileDescription: 'Hermes',
`,
    para: `      // ${MARCA}: nome do produto; CompanyName e LegalCopyright ficam como no original.
      ProductName: process.env.BRAIA_DESKTOP_BRAND ? 'Braia' : 'Hermes',
      FileDescription: process.env.BRAIA_DESKTOP_BRAND ? 'Braia' : 'Hermes',
`
  },
  {
    arquivo: 'apps/desktop/electron/main.ts',
    motivo: 'esquema de link proprio da marca',
    de: `const HERMES_PROTOCOL = DEV_SERVER ? 'hermes-dev' : 'hermes'
`,
    para: `// ${MARCA}: a marca usa o proprio esquema e nao registra hermes://.
const HERMES_PROTOCOL = DEV_SERVER ? 'hermes-dev' : PRODUCT_IDENTITY.protocolScheme || 'hermes'
`
  },
  {
    arquivo: 'apps/desktop/electron/main.ts',
    motivo: 'conexao padrao com o servidor de testes quando ainda nao ha connection.json (sem credencial)',
    de: `  let config = { mode: 'local', remote: {}, profiles: {} }
`,
    para: `  // ${MARCA}: sem connection.json, o padrao e o servidor remoto da marca. So o
  // endereco vem no pacote; a credencial e informada pelo usuario no aplicativo.
  let config: { mode: string; remote: Record<string, any>; profiles: Record<string, any> } =
    PRODUCT_IDENTITY.defaultRemoteUrl
      ? {
          mode: 'remote',
          remote: {
            url: PRODUCT_IDENTITY.defaultRemoteUrl,
            label: PRODUCT_IDENTITY.defaultRemoteLabel,
            authMode: 'token'
          },
          profiles: {}
        }
      : { mode: 'local', remote: {}, profiles: {} }
`
  },
  {
    arquivo: 'apps/desktop/electron/main.ts',
    motivo: 'cliente somente remoto: nunca roda o instalador local do Hermes',
    de: `  if (backend.kind === 'bootstrap-needed' && installShape() === 'bundled') {
`,
    para: `  // ${MARCA}: cliente somente remoto. Nunca baixa nem instala o agente local.
  if (backend.kind === 'bootstrap-needed' && PRODUCT_IDENTITY.protocolScheme && isLightVariant()) {
    rememberLog('[bootstrap] REFUSING the local installer on a remote-only build')

    const remoteOnlyError: Error & { isBootstrapFailure?: boolean } = new Error(
      'This is a remote-only client: it does not install or run a local agent. Open Settings > Gateways and connect to the server.'
    )

    remoteOnlyError.isBootstrapFailure = true
    bootstrapFailure = remoteOnlyError
    throw remoteOnlyError
  }

  if (backend.kind === 'bootstrap-needed' && installShape() === 'bundled') {
`
  },
  {
    arquivo: 'apps/desktop/electron/main.ts',
    motivo: 'primeira abertura sem credencial: mensagem do cliente somente remoto, com o nome da marca',
    de: `      'Remote Hermes gateway is selected, but no session token is saved. ' +
        'Open Settings → Gateway and save a token, or switch back to Local.'
`,
    para: `      // ${MARCA}: no cliente somente remoto nao existe "voltar para Local".
      PRODUCT_IDENTITY.defaultRemoteUrl
        ? \`\${PRODUCT_IDENTITY.displayName} is not connected yet: no access token is saved for the server. Open Gateway settings and save your token.\`
        : 'Remote Hermes gateway is selected, but no session token is saved. ' +
            'Open Settings → Gateway and save a token, or switch back to Local.'
`
  },
  {
    arquivo: 'apps/desktop/electron/connection-registry.ts',
    motivo: 'a conexao padrao aparece com o nome da marca em vez do endereco',
    de: `      hostLabelFromBaseUrl(url) || (kind === 'cloud' ? 'Hermes Cloud' : 'Remote gateway'),
`,
    para: `      // ${MARCA}: um rotulo informado no bloco vence o nome derivado do endereco.
      String(block?.label || '').trim() ||
        hostLabelFromBaseUrl(url) ||
        (kind === 'cloud' ? 'Hermes Cloud' : 'Remote gateway'),
`
  }
]

function ocorrencias(texto, trecho) {
  return texto.split(trecho).length - 1
}

let falhas = 0
const pendentes = []
for (const alteracao of ALTERACOES) {
  const alvo = path.join(fonte, alteracao.arquivo)
  const texto = fs.readFileSync(alvo, 'utf8').replace(/\r\n/g, '\n')
  if (ocorrencias(texto, alteracao.para) === 1) {
    console.log(`ja aplicada   ${alteracao.arquivo}: ${alteracao.motivo}`)
    continue
  }
  const n = ocorrencias(texto, alteracao.de)
  if (n !== 1) {
    console.error(`ANCORA ${n === 0 ? 'AUSENTE' : `REPETIDA (${n}x)`}  ${alteracao.arquivo}: ${alteracao.motivo}`)
    falhas += 1
    continue
  }
  pendentes.push({ ...alteracao, alvo })
  console.log(`${values.conferir ? 'ancora ok     ' : 'aplicar       '}${alteracao.arquivo}: ${alteracao.motivo}`)
}
if (falhas) {
  console.error(`\n${falhas} ancora(s) com problema. Nada foi gravado. A fonte e o commit de versao.json?`)
  process.exit(1)
}
if (values.conferir) process.exit(0)

// Arquivos novos e icones.
const arquivos = path.join(aqui, 'arquivos')
let copiados = 0
for (const item of fs.readdirSync(arquivos, { recursive: true, withFileTypes: true })) {
  if (!item.isFile()) continue
  const origem = path.join(item.parentPath, item.name)
  const destino = path.join(fonte, path.relative(arquivos, origem))
  fs.mkdirSync(path.dirname(destino), { recursive: true })
  fs.copyFileSync(origem, destino)
  copiados += 1
}

// Uma leitura por arquivo: main.ts recebe quatro alteracoes.
const porArquivo = new Map()
for (const alteracao of pendentes) {
  const texto = porArquivo.get(alteracao.alvo) ?? fs.readFileSync(alteracao.alvo, 'utf8').replace(/\r\n/g, '\n')
  porArquivo.set(alteracao.alvo, texto.replace(alteracao.de, () => alteracao.para))
}
for (const [alvo, texto] of porArquivo) fs.writeFileSync(alvo, texto)

console.log(`\nsobreposicao aplicada: ${pendentes.length} alteracao(oes) em ${porArquivo.size} arquivo(s), ${copiados} arquivo(s) copiado(s)`)
