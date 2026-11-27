// BRAIA (Super Brain) - ajustes de empacotamento sobre a configuracao
// original do Electron Builder (electron-builder.config.cjs).
//
// So muda o que e proprio da marca e dos formatos pedidos:
//   Windows  instalador NSIS (.exe) + versao portatil; o original gera MSIX, que
//            exige Windows 11 22H2. NSIS roda em Windows 10 e 11.
//   Linux    AppImage + .deb + .rpm
//   macOS    .dmg + .zip (mesmos alvos do original)
// Tudo o mais (arquivos incluidos, asar, ganchos de build) fica como no original.
// @ts-check
'use strict'

const path = require('node:path')
const identity = require('../product-identity.cjs')

/** @param {Record<string, any>} config configuracao original, alterada no lugar */
module.exports = function braiaPackaging(config) {
  const nome = identity.displayName
  const base = `${nome}-\${version}`

  // Link proprio: a Braia nao disputa hermes:// com uma instalacao do Hermes.
  config.protocols = [{ name: `${nome} Protocol`, schemes: [identity.protocolScheme] }]

  // Sem canal de atualizacao automatica (nada de feed do Hermes).
  config.publish = null
  config.mac.publish = null

  config.artifactName = `${base}-\${os}-\${arch}.\${ext}`

  // A descricao do pacote vira a dica do atalho no Windows (o texto que aparece
  // ao passar o mouse) e a descricao do instalador: tem de dizer "Braia".
  config.extraMetadata = { ...config.extraMetadata, description: nome }

  // Licenca MIT e aviso de copyright do Hermes Agent (Nous Research) acompanham
  // toda copia instalada, ao lado das licencas do Electron e do Chromium.
  config.extraFiles = [
    ...(config.extraFiles || []),
    { from: path.join(__dirname, '..', '..', '..', 'LICENSE'), to: 'LICENSE.hermes-agent.txt' }
  ]

  // ---- Windows 10 e 11 -------------------------------------------------------
  config.win = {
    ...config.win,
    target: ['nsis', 'portable'],
    artifactName: `${base}-windows-\${arch}-instalador.\${ext}`
  }
  config.nsis = {
    // Instalacao por usuario, sem pedir administrador, em um clique.
    oneClick: true,
    perMachine: false,
    allowElevation: false,
    // Sem instalacao para todos os usuarios, o auxiliar de elevacao nao e necessario.
    packElevateHelper: false,
    // Pasta de instalacao: %LOCALAPPDATA%\Programs\Braia (nome interno do
    // pacote), separada de qualquer Hermes e de uma futura Braia de producao.
    createDesktopShortcut: 'always',
    createStartMenuShortcut: true,
    shortcutName: nome,
    uninstallDisplayName: nome,
    runAfterFinish: true,
    // A desinstalacao comum preserva os dados do usuario (conexao e preferencias).
    deleteAppDataOnUninstall: false,
    artifactName: `${base}-windows-\${arch}-instalador.\${ext}`
  }
  config.portable = {
    artifactName: `${base}-windows-\${arch}-portatil.\${ext}`
  }

  // ---- Linux -----------------------------------------------------------------
  config.linux = {
    ...config.linux,
    target: ['AppImage', 'deb', 'rpm'],
    executableName: 'braia',
    category: 'Office',
    maintainer: 'Super Brain',
    vendor: 'Super Brain',
    synopsis: 'Braia - assistente de IA da Super Brain',
    description: 'Braia, assistente de IA da Super Brain. Baseado no Hermes Agent (Nous Research, licenca MIT).',
    artifactName: `${base}-linux-\${arch}.\${ext}`
  }
  // Motor embutido = pacote de varios GB: compressao rapida no .deb e no .rpm (xz levava mais de 40 min).
  config.deb = { ...config.deb, compression: 'gz' }
  config.rpm = { ...config.rpm, fpm: [...((config.rpm && config.rpm.fpm) || []), '--rpm-compression', 'gzip'] }

  // ---- macOS -----------------------------------------------------------------
  config.mac = {
    ...config.mac,
    category: 'public.app-category.productivity',
    artifactName: `${base}-macos-\${arch}.\${ext}`
  }
  // Sem a arte de fundo do instalador do Hermes: janela padrao do DMG.
  const { background: _fundoOriginal, ...dmg } = config.dmg
  config.dmg = { ...dmg, title: `${nome} \${version}` }

  return config
}
