// BRAIA (Super Brain) - identidade do aplicativo desktop.
//
// Entra somente quando BRAIA_DESKTOP_BRAND esta definida (ver product-identity.cjs).
// Parte da variante Light do Hermes Desktop (cliente somente remoto, sem Python
// nem agente local) e troca apenas os valores "em forma de nome".
//
// O que cada valor decide:
//   displayName            nome do produto: janela, atalhos, barra de tarefas, Dock
//   appId                  identificador interno exclusivo da versao de testes
//                          (AppUserModelID no Windows, bundle id no macOS)
//   appNamePascal          nome interno do pacote: pasta de instalacao e pasta de
//                          dados do usuario. Diferente de artifactNamePascal de
//                          proposito: e isso que faz o app fixar nome e pasta
//                          proprios (electron/product-identity.ts).
//   protocolScheme         esquema de link proprio; a Braia nao registra hermes://
//   defaultRemoteUrl       endereco do servidor de testes, SEM credencial
//   channel: null          sem canal de atualizacao: a Braia nunca busca o
//                          atualizador do Hermes
// @ts-check
'use strict'

/** @param {Record<string, any>} base identidade Light calculada pelo arquivo original */
module.exports = function braiaIdentity(base) {
  const brand = process.env.BRAIA_DESKTOP_BRAND
  if (brand !== 'braia') {
    throw new Error(`BRAIA_DESKTOP_BRAND desconhecida: ${brand} (esperado: braia)`)
  }
  // Variantes aceitas: bundled (completa: janela + motor embutido) e light (so cliente remoto).
  if (base.store) {
    throw new Error('A BRAIA nao usa a variante store')
  }
  const remoteUrl = (process.env.BRAIA_REMOTE_URL || '').trim()
  if (remoteUrl && !/^https?:\/\/[^\s/@]+(\/[^\s@]*)?$/.test(remoteUrl)) {
    // Sem usuario:senha na URL e sem espacos: o endereco fica legivel no pacote.
    throw new Error('BRAIA_REMOTE_URL deve ser http(s)://host[:porta][/caminho], sem credencial')
  }
  const identidade = Object.freeze({
    ...base,
    store: false,
    light: Boolean(base.light),
    displayName: 'Braia',
    appId: 'br.com.superbrain.braia',
    channel: null,
    appNamePascal: 'Braia',
    // DEVE ser diferente de appNamePascal: com os dois iguais o Hermes desliga a identidade propria
    // (pasta de dados vira Hermes-braia e o nome do produto volta a ser Hermes).
    artifactNamePascal: 'BraiaApp',
    windowsExecutableName: 'Braia',
    cliName: 'braia',
    msixAppIdWithOrg: 'SuperBrain.Braia',
    protocolScheme: 'braia',
    defaultRemoteUrl: remoteUrl || null,
    defaultRemoteLabel: 'Braia'
  })
  // Trava de build: com os dois nomes iguais o Hermes desliga a identidade propria e o app passa a
  // gravar seus dados em Hermes-braia, longe do lugar onde o `braia` grava a conexao.
  if (identidade.appNamePascal === identidade.artifactNamePascal) {
    throw new Error('identidade da Braia: appNamePascal e artifactNamePascal nao podem ser iguais')
  }
  return identidade
}
