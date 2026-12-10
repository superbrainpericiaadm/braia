// Braia - subnome da especializacao sob a logo, justificado da borda do "B" ate o fim do ultimo "A".
// Complemento do aplicativo de mesa: vale para todos os perfis e temas. Nao importa nada.
// No tema claro, o "IA" da logo (e as duas ultimas letras do subnome) usam a cor do tema escuro.
// Um unico plugin.js para todos os produtos: subnome, titulo da janela e cores vem do produto.json
// gravado pelo ativador ao lado deste arquivo (desktop-plugins/braia-especializacao/produto.json).
// Sem produto.json (Braia Base), nao desenha subnome e o titulo fica "BRAIA".
const PRODUTO = { subnome: '', titulo_janela: 'BRAIA', cor_destaque: { escuro: '#D4142C', claro: '#141414' } }
let SUBNOME = ''
const ALVOS = "[data-slot='aui_intro'] .wordmark[aria-label='HERMES AGENT' i], [data-slot='bot_chat_empty'] .wordmark"
const PROPORCAO = 1586 / 261 // mascara da logo: a largura util vai do "B" ao ultimo "A"

const CSS = `
.braia-sub { position: absolute; display: flex; justify-content: space-between; align-items: flex-start;
  margin: 0; padding: 0; line-height: 1; white-space: nowrap; pointer-events: none; text-transform: uppercase;
  letter-spacing: 0; font-family: 'Braia Nome', 'Audiowide', sans-serif; font-weight: 400; }
.braia-sub > i { font-style: normal; display: block; flex: 0 0 auto !important; width: auto !important; min-width: 0 !important; margin: 0 !important; padding: 0 !important; }
.braia-sub > i.fim { color: var(--braia-cor-escuro, #D4142C); }
:root[data-hermes-mode='light'] .braia-sub > i.fim { color: var(--braia-cor-claro, #141414); }
:root[data-hermes-mode='light'] [data-slot='aui_intro'] .wordmark[aria-label='HERMES AGENT' i] > span:not([aria-hidden]) > span::after,
:root[data-hermes-mode='light'] [data-slot='bot_chat_empty'] .wordmark > span:not([aria-hidden]) > span::after {
  background: var(--braia-cor-claro, #141414) !important; }
/* o nome do perfil (quando existe) desce para baixo do subnome */
:root [data-slot] .wordmark[data-braia-sub]::after { margin-top: var(--braia-sub-passo, 0px); }
:root [data-slot] .wordmark[data-braia-sub] { position: relative; margin-bottom: var(--braia-sub-reserva, 0px) !important; }
`

const regua = document.createElement('canvas').getContext('2d')

const SEP = /\\/.test(String(window.hermesDesktop?.platform || '')) ? '\\' : '/'

function juntar(...partes) {
  const sep = partes.some(x => /\\/.test(x)) ? '\\' : SEP
  return partes.join(sep).replace(/[\\/]+/g, sep)
}

async function lerProduto() {
  const desk = window.hermesDesktop
  if (!desk?.readFileText || !desk?.desktopPluginsRoot) return
  const raiz = await desk.desktopPluginsRoot()
  if (!raiz) return
  const candidatos = [juntar(raiz, 'braia-especializacao', 'produto.json'), juntar(raiz, '..', 'produto.json')]
  for (const caminho of candidatos) {
    try {
      const dados = JSON.parse((await desk.readFileText(caminho)).text)
      if (dados && typeof dados === 'object') {
        Object.assign(PRODUTO, dados, { cor_destaque: { ...PRODUTO.cor_destaque, ...(dados.cor_destaque || {}) } })
        return
      }
    } catch {}
  }
}

function aplicarProduto() {
  SUBNOME = String(PRODUTO.subnome || '').toUpperCase().slice(0, 14)
  const raiz = document.documentElement
  raiz.style.setProperty('--braia-cor-escuro', PRODUTO.cor_destaque.escuro)
  raiz.style.setProperty('--braia-cor-claro', PRODUTO.cor_destaque.claro)
  const titulo = String(PRODUTO.titulo_janela || PRODUTO.nome || 'BRAIA')
  if (document.title !== titulo) document.title = titulo
}

function desenhar(p) {
  if (!SUBNOME) return
  const folha = p.querySelector(':scope > span:not([aria-hidden]) > span')
  if (!folha) return
  const fr = folha.getBoundingClientRect()
  const pr = p.getBoundingClientRect()
  if (!fr.width || !fr.height) return
  const naAbertura = !!p.closest("[data-slot='aui_intro']")
  // medido na tela: a tinta do subnome cobre a tinta da logo, do "B" ao ultimo "A" (justificado: so o espaco entre as letras muda)
  const largura = (naAbertura ? 0.58 * fr.height * PROPORCAO : 0.68 * fr.width) * 1.0025
  const altura = largura / PROPORCAO
  const corpo = altura * 0.36
  const vao = altura * 0.2
  const esquerda = fr.left - pr.left + fr.width / 2 - largura / 2 
  const sobe = altura * 0.14 // sobe a palavra sem mexer no espaco reservado, para afastar da frase de baixo
  const topo = fr.top - pr.top + fr.height / 2 + altura / 2 + vao - sobe

  let sub = p.querySelector(':scope > .braia-sub')
  if (!sub) {
    sub = document.createElement('span')
    sub.className = 'braia-sub'
    sub.setAttribute('aria-label', SUBNOME)
    const letras = Array.from(SUBNOME)
    letras.forEach((letra, i) => {
      const el = document.createElement('i')
      el.setAttribute('aria-hidden', 'true')
      el.textContent = letra
      if (i >= letras.length - 2) el.className = 'fim'
      sub.appendChild(el)
    })
    p.appendChild(sub)
    p.setAttribute('data-braia-sub', '')
  }

  // desconta a folga lateral da primeira e da ultima letra, para o desenho encostar nas duas margens
  regua.font = `${corpo}px 'Braia Nome', 'Audiowide', sans-serif`
  const primeira = regua.measureText(SUBNOME[0])
  const ultimaLetra = SUBNOME[SUBNOME.length - 1]
  const ultima = regua.measureText(ultimaLetra)
  const folgaE = Math.max(0, -(primeira.actualBoundingBoxLeft || 0))
  const folgaD = Math.max(0, ultima.width - (ultima.actualBoundingBoxRight || ultima.width))

  const estilo = {
    left: `${(esquerda - folgaE).toFixed(2)}px`,
    top: `${topo.toFixed(2)}px`,
    width: `${(largura + folgaE + folgaD).toFixed(2)}px`,
    fontSize: `${corpo.toFixed(2)}px`
  }
  for (const [chave, valor] of Object.entries(estilo)) if (sub.style[chave] !== valor) sub.style[chave] = valor

  const passo = `${Math.round(vao + corpo)}px`
  const reserva = `${Math.round(Math.max(0, topo + sobe + corpo - pr.height) + (p.closest('[data-braia-bot], [data-slot=bot_chat_empty]') ? 42 : 6))}px`
  if (p.style.getPropertyValue('--braia-sub-passo') !== passo) p.style.setProperty('--braia-sub-passo', passo)
  if (p.style.getPropertyValue('--braia-sub-reserva') !== reserva) p.style.setProperty('--braia-sub-reserva', reserva)
}

export default {
  id: 'braia-especializacao',
  name: 'Braia · especialização',
  description: 'Subnome da especialização sob a logo da Braia.',
  async register(ctx) {
    await lerProduto().catch(() => {})
    aplicarProduto()
    document.getElementById('braia-especializacao-css')?.remove()
    const estilo = document.createElement('style')
    estilo.id = 'braia-especializacao-css'
    estilo.textContent = CSS
    document.head.appendChild(estilo)
    const aplicar = () => {
      const titulo = String(PRODUTO.titulo_janela || PRODUTO.nome || 'BRAIA')
      if (document.title !== titulo) document.title = titulo
      document.querySelectorAll(ALVOS).forEach(desenhar)
    }
    if (ctx && ctx.setInterval) ctx.setInterval(aplicar, 300)
    else setInterval(aplicar, 300)
    aplicar()
  }
}
