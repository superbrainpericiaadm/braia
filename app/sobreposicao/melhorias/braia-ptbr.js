/* BRAIA - camada de portugues (pt-BR) para o que NAO esta no pacote de idiomas do app: conteudo que chega de fora
   (catalogo de plugins/skills/conectores, texto de extensoes como o Kanban, mensagens do servidor).
   1) Troca o nome "Hermes" por "Braia" no que o usuario enxerga (exceto "Hermes Cloud", servico de terceiro, e o letreiro HERMES AGENT, que o CSS usa).
   2) Traduz por dicionario exato (ptbr/dinamicos-pt.json, embutido na hora de aplicar).
   3) Anota em localStorage 'braia.ptbr.pendentes.v1' os textos em ingles ainda sem traducao, para a proxima rodada
      (console do app: __braiaPtbr.pendentes()). Nao altera conversas (mensagens do chat), codigo, campos de digitacao nem editores.
   Nao faz rede. Nao altera dados do app. Ferramentas (ex.: "Kanban Create") mantem o nome em ingles se estiverem fora do dicionario. */
(function () {
  'use strict';
  if (window.__braiaPtbr) return;
  var DIC = __DICIONARIO__;
  var K_PEND = 'braia.ptbr.pendentes.v1';
  var NAO = "script,style,textarea,input,select,code,pre,kbd,samp,svg,[contenteditable],[data-braia-no-tr]," +
            "[data-slot^='aui_'][data-slot*='message'],[data-slot='composer-dock'],.cm-editor,.xterm";
  var RX_HERMES = /\bHermes\b(?! Cloud)/g, RX_HERMES_UP = /\bHERMES\b(?! AGENT)/g;
  var ATTRS = ['title', 'aria-label', 'placeholder', 'alt'];

  function marca(t) { return t.indexOf('ermes') < 0 && t.indexOf('ERMES') < 0 ? t : t.replace(RX_HERMES, 'Braia').replace(RX_HERMES_UP, 'BRAIA'); }

  var pend = {}, sujo = false;
  try { var salvo = JSON.parse(localStorage.getItem(K_PEND) || '[]'); for (var i = 0; i < salvo.length; i++) pend[salvo[i]] = 1; } catch (e) { /* vazio */ }
  var EN = /\b(the|and|for|with|your|you|from|this|that|are|not|can|will|has|have|use|used|new|all|more|to|of|in|an|by)\b/i;
  var PT = /\b(de|da|do|das|dos|para|com|que|uma|em|os|um|se|por|ao|na|no|este|esta|seu|sua)\b/i;
  function pareceIngles(t) {
    if (t.length < 4 || t.length > 400) return false;
    if (!/[A-Za-z]{3}/.test(t) || /[À-ÿ]/.test(t)) return false;           /* ja tem acento: provavelmente portugues */
    if (/^[\w.\-\/\\:@#%$&=+~?*()\[\]{}<>,;'"!|^` ]*$/.test(t) && !/ /.test(t)) return false;  /* identificador, caminho, codigo */
    if (/^https?:|^[\w.-]+@[\w.-]+$/.test(t)) return false;
    return / /.test(t) && EN.test(t) && !PT.test(t);
  }
  function anota(t) { if (!pend[t]) { pend[t] = 1; sujo = true; } }
  var timer = null;
  function grava() {
    if (!sujo) return; sujo = false;
    try { var l = Object.keys(pend); if (l.length > 3000) l = l.slice(l.length - 3000); localStorage.setItem(K_PEND, JSON.stringify(l)); } catch (e) { /* cheio */ }
  }
  setInterval(grava, 4000);

  /* Padroes com parte variavel (ex.: "New task in Triage"); $1 tambem e traduzido pelo dicionario. */
  var PADROES = [
    [/^New task in (.+)$/, 'Nova tarefa em $1'], [/^Could not open (.+)['’]s chat$/, 'Não foi possível abrir o chat de $1'], [/^Try again.?$/, 'Tente novamente.'], [/^Collapse (.+)$/, 'Recolher $1'], [/^Expand (.+)$/, 'Expandir $1'],
    [/^Board: (.+)$/, 'Quadro: $1'], [/^Comments · (\d+)$/, 'Comentários · $1'], [/^Activity · (\d+)$/, 'Atividade · $1'],
    [/^Runs · (\d+)$/, 'Execuções · $1'], [/^Attachments · (\d+)$/, 'Anexos · $1'],
    [/^working · (.+)$/, 'em andamento · $1'], [/^(.+) \(current\)$/, '$1 (atual)'],
    [/^Switch to profile (\d+)$/, 'Ir para o perfil $1'], [/^Switch to recent session (\d+)$/, 'Ir para a sessão recente $1'], [/^Switch to tab (\d+)$/, 'Ir para a aba $1'],
    [/^Perfis em This device$/, 'Perfis em Este dispositivo']
  ];
  function padroes(t) {
    if (t.indexOf('This device') >= 0) { t = t.replace(/This device/g, 'Este dispositivo'); return marca(t); }
    for (var i = 0; i < PADROES.length; i++) {
      var r = PADROES[i], m = r[0].exec(t); if (!m) continue;
      var out = r[1];
      for (var k = 1; k < m.length; k++) { var v = m[k]; out = out.replace('$' + k, DIC[v] != null ? DIC[v] : marca(v)); }
      return out;
    }
    return null;
  }
  function traduz(t) {
    var m = /^(\s*)([\s\S]*?)(\s*)$/.exec(t); if (!m || !m[2]) return t;
    var core = m[2], pt = DIC[core];
    if (pt == null) { pt = padroes(core); }
    if (pt == null) { var c2 = marca(core); pt = DIC[c2] != null ? DIC[c2] : c2; }
    if (pt === core && pareceIngles(core)) anota(core);
    return pt === core ? t : m[1] + pt + m[3];
  }
  function ignorado(el) { return !el || (el.closest && el.closest(NAO)); }

  function texto(no) {
    var v = no.nodeValue; if (!v || !/[A-Za-z]/.test(v)) return;
    if (ignorado(no.parentElement)) return;
    var n = traduz(v); if (n !== v) no.nodeValue = n;
  }
  function attrs(el) {
    if (ignorado(el)) return;
    for (var i = 0; i < ATTRS.length; i++) {
      var a = ATTRS[i], v = el.getAttribute(a); if (!v || !/[A-Za-z]/.test(v)) continue;
      if (a === 'aria-label' && /^HERMES AGENT$/i.test(v)) continue;
      var n = traduz(v); if (n !== v) el.setAttribute(a, n);
    }
  }
  function varre(raiz) {
    if (raiz.nodeType === 3) { texto(raiz); return; }
    if (raiz.nodeType !== 1) return;
    if (ignorado(raiz)) return;
    attrs(raiz);
    var w = document.createTreeWalker(raiz, 1 | 4, null), n;
    while ((n = w.nextNode())) { if (n.nodeType === 3) texto(n); else attrs(n); }
  }

  var fila = [], agend = false;
  function roda() { agend = false; var f = fila; fila = []; for (var i = 0; i < f.length; i++) { try { varre(f[i]); } catch (e) { /* segue */ } } }
  function enfileira(n) { fila.push(n); if (!agend) { agend = true; setTimeout(roda, 60); } }
  function inicia() {
    varre(document.body);
    try {
      new MutationObserver(function (muts) {
        for (var i = 0; i < muts.length; i++) {
          var m = muts[i];
          if (m.type === 'characterData') enfileira(m.target);
          else if (m.type === 'attributes') enfileira(m.target);
          else for (var j = 0; j < m.addedNodes.length; j++) enfileira(m.addedNodes[j]);
        }
      }).observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ATTRS });
    } catch (e) { /* so a varredura inicial */ }
    document.title = marca(document.title);
  }
  window.__braiaPtbr = {
    pendentes: function () { return Object.keys(pend); },
    limpar: function () { pend = {}; try { localStorage.removeItem(K_PEND); } catch (e) { /* ok */ } },
    dicionario: function () { return Object.keys(DIC).length; }
  };
  if (document.body) inicia(); else document.addEventListener('DOMContentLoaded', inicia);
})();
