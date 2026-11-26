/* BRAIA - identidade visual individual por bot/agente (24/11/2026).
   Descobre o bot ativo e aplica a identidade dele: marca <html data-braia-*> para o braia-agentes.css e ajusta o mascote
   (forma nativa do app + cor propria + acabamento). Le so o estado que o app ja guarda; nao faz rede e nao altera dados do app.

   IDENTIDADE = { hue, forma, acab, padrao, comp, nome }
     hue    0-360  matiz do bot (o mascote usa cor propria; logo/brilho usam brilho e saturacao do tema com este matiz)
     forma  circle | blob | squircle | pill | triangle | hexagon | cloud | drop      (formas nativas do mascote do app)
     acab   solido | anel | vidro | riscado                                         (acabamento grafico do mascote)
     padrao linhas | pontos | aneis | diag | grade | nenhum                         (fundo da tela inicial)
     comp   tl | tr | bl | br | l | b                                               (onde fica o brilho/elemento geometrico)
   Ordem de prioridade: personalizacao do usuario > registro abaixo > nativo do app (agente novo).
   PERSONALIZACAO FUTURA (sem retrabalho): a tela de configuracao so precisa chamar
     braiaBotEstilo.definir('<perfil>', { hue: 200, forma: 'hexagon' })   e   braiaBotEstilo.limpar('<perfil>')
   Os dados ficam em localStorage['braia.bots.estilo.v1'] = { "<perfil>": { ...campos acima... } }. */
(function () {
  'use strict';
  var K_BOT = 'hermes.plugin.hermes-bots.selected-roster-bot-v1';
  var K_PERFIL = 'hermes-desktop-active-profile-v1';
  var K_USUARIO = 'braia.bots.estilo.v1';
  var K_MASCOTES = 'braia.mascotes.v1';   /* copia do mascote de cada bot, para a tela inicial fora da lista de bots */
  var K_DONOS = 'hermes.desktop.sessionOwnerHints.v1';   /* id da sessao -> perfil dono (guardado pelo app) */
  var FORMAS = ['circle', 'blob', 'squircle', 'pill', 'triangle', 'hexagon', 'cloud', 'drop'];
  var ACABAMENTOS = ['solido', 'anel', 'vidro', 'riscado'];
  var PADROES = ['linhas', 'pontos', 'aneis', 'diag', 'grade', 'nenhum'];
  var COMPS = ['c', 'tl', 'tr', 'bl', 'br', 'l', 'b'];
  var COMPS_NOVOS = ['tl', 'tr', 'bl', 'br', 'l', 'b'];   /* agente novo nunca usa o centro (reservado a marca) */
  var APELIDOS = { 'default': 'braia', 'david': 'davi' };

  /* Registro dos bots conhecidos. A Braia e a marca: mantem o mascote e as cores atuais (nada a sobrescrever). */
  var REGISTRO = {
    braia:    { nome: '', padrao: 'nenhum', comp: 'c' },
    juliana:  { nome: 'Juliana',  hue: 170, forma: 'hexagon',  acab: 'riscado', padrao: 'linhas', comp: 'bl' },
    fernanda: { nome: 'Fernanda', hue: 335, forma: 'drop',     acab: 'vidro',   padrao: 'nenhum', comp: 'tr' },
    paulo:    { nome: 'Paulo',    hue: 215, forma: 'pill',     acab: 'anel',    padrao: 'pontos', comp: 'b' },
    angelica: { nome: 'Angélica', hue: 85,  forma: 'blob',     acab: 'solido',  padrao: 'aneis',  comp: 'l' },
    davi:     { nome: 'Davi',     hue: 50,  forma: 'triangle', acab: 'riscado', padrao: 'diag',   comp: 'tl' },
    isaura:   { nome: 'Isaura',   hue: 15,  forma: 'circle',   acab: 'vidro',   padrao: 'grade',  comp: 'br' },
    beatriz:  { nome: 'Beatriz',  hue: 125, forma: 'squircle', acab: 'vidro',   padrao: 'pontos', comp: 'tr' }
  };

  var raiz = document.documentElement;
  try { localStorage.removeItem(K_USUARIO); } catch (e) { /* sem acesso */ }   /* apaga cores escolhidas antes da trava */
  var ultimo = '';

  function slug(s) {
    return String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
      .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
  }
  function lerJSON(k, padrao) {
    try { var v = localStorage.getItem(k); return v == null ? padrao : JSON.parse(v); } catch (e) { return padrao; }
  }
  /* perfil ativo do app: o app guarda o nome puro ("robson"), nao JSON; JSON.parse falhava e tudo caia em `default` */
  function perfilAtivo() { try { var v = localStorage.getItem(K_PERFIL); if (v == null) return 'default'; try { var j = JSON.parse(v); if (typeof j === 'string') v = j; } catch (e) { /* nome puro */ } return v || 'default'; } catch (e) { return 'default'; } }
  /* nome do perfil no chip: o app acrescenta ", 1 sessao nao lida" ao rotulo quando ha pendencia */
  function rotulo(el) { return String(el.getAttribute('aria-label') || '').replace(/,s*d+s.*$/, '').trim(); }
  function titulo(s) { return s.split('-').map(function (p) { return p.charAt(0).toUpperCase() + p.slice(1); }).join(' '); }
  function hash(s) { var h = 2166136261; for (var i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619); } return h >>> 0; }
  function dentro(v, lista) { return lista.indexOf(v) >= 0 ? v : undefined; }
  function matiz(hex) {   /* matiz OKLCH (0-360) de #rrggbb: o agente novo herda a cor nativa do mascote do app */
    var m = /^#?([0-9a-f]{6})$/i.exec(String(hex || '').trim()); if (!m) return undefined;
    var n = parseInt(m[1], 16), c = [n >> 16 & 255, n >> 8 & 255, n & 255].map(function (v) {
      v /= 255; return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    });
    var l = Math.cbrt(0.4122214708 * c[0] + 0.5363325363 * c[1] + 0.0514459929 * c[2]),
        mm = Math.cbrt(0.2119034982 * c[0] + 0.6806995451 * c[1] + 0.1073969566 * c[2]),
        ss = Math.cbrt(0.0883024619 * c[0] + 0.2817188376 * c[1] + 0.6299787005 * c[2]);
    var a = 1.9779984951 * l - 2.4285922050 * mm + 0.4505937099 * ss,
        b = 0.0259040371 * l + 0.7827717662 * mm - 0.8086757660 * ss;
    if (Math.hypot(a, b) < 0.02) return undefined;
    return Math.round(((Math.atan2(b, a) * 180 / Math.PI) + 360) % 360);
  }

  /* Qual perfil e o dono do que esta na tela. Ordem: (1) dono da sessao aberta, pelo mapa que o proprio app guarda
     (sessionOwnerHints: id da sessao -> perfil); (2) bot selecionado na aba Bots (bot sem sessao ainda, ou tela vazia);
     (3) perfil ativo. Assim a identidade pertence ao perfil e acompanha toda sessao dele, nova ou antiga. */
  function perfilDaSessao() {
    var m = /#\/([^/?#]+)/.exec(location.hash || '');
    if (!m) return '';
    var id = decodeURIComponent(m[1]), lista = lerJSON(K_DONOS, []);
    if (!Array.isArray(lista)) return '';
    for (var i = lista.length - 1; i >= 0; i--) {
      var par = lista[i];
      if (par && par[0] === id && par[1]) return String(par[1].targetProfile || par[1].profile || '');
    }
    return '';
  }
  function perfilDoBot() {
    var sel = String(lerJSON(K_BOT, '') || '');
    return sel.indexOf('::') >= 0 ? sel.split('::').pop() : sel;
  }
  /* REFERENCIA VISUAL: o ultimo bot (aba Bots) ou perfil (barra inferior) escolhido
     fica guardado e vale para toda tela sem dono proprio (sessao nova/vazia, menus, depois de reabrir o app). So muda
     quando o usuario escolher outro. Assim "Sessions"/"New session" nao voltam ao visual padrao da Braia. */
  var K_REF = 'braia.perfil.ref.v1';
  var K_BASE = 'braia.mascotes.base.v1', K_PERS = 'braia.mascotes.pers.v1';
  var ultBot = null, ultPerfil = null, ultRail = null, ref = '', trava = 0;
  function norm(p) { var s = slug(p); return s ? (APELIDOS[s] || s) : ''; }
  /* perfil marcado (pressionado) na barra de perfis do canto inferior esquerdo */
  function perfilDoRail() {
    var bs = document.querySelectorAll("[data-slot='profile-rail'] button[aria-pressed='true']");
    for (var i = 0; i < bs.length; i++) {
      var n = rotulo(bs[i]);
      if (n && !/^(all profiles|this device|new profile|import|manage|todos os perfis|este dispositivo|novo perfil|importar|gerenciar)/i.test(n)) return norm(n);
    }
    return null;
  }
  function atualizarRef() {
    var b = norm(perfilDoBot()), p = norm(perfilAtivo() || 'default'), r = perfilDoRail();
    if (ref === '') ref = String(lerJSON(K_REF, '') || '');
    if (ultBot === null) { ultBot = b; ultPerfil = p; ultRail = r; if (!ref) ref = b || p; }
    var novo = ref;
    if (Date.now() < trava) { ultBot = b; ultPerfil = p; ultRail = r; return; }
    if (b !== ultBot) { ultBot = b; if (b) novo = b; }
    if (p !== ultPerfil) { ultPerfil = p; if (p) novo = p; }
    if (r !== ultRail) { ultRail = r; if (r) novo = r; }
    if (novo !== ref) { ref = novo; try { localStorage.setItem(K_REF, JSON.stringify(ref)); } catch (e) { /* segue em memoria */ } }
  }
  /* aba "Bots" da lateral esquerda selecionada (e nao "Sessions") */
  function abaBotsAberta() {
    var ts = document.querySelectorAll("[role='tab'][aria-selected='true']");
    for (var i = 0; i < ts.length; i++) if (/^bots$/i.test((ts[i].textContent || '').trim())) return true;
    return false;
  }
  function agenteAtual() {
    atualizarRef();
    var dono = norm(perfilDaSessao());
    if (dono) return dono;
    /* conversa existente sem dono conhecido: nao inventa dono; usa o perfil ativo do app */
    if (document.querySelector("[data-slot='aui_user-message-root']")) return norm(perfilAtivo() || 'default') || 'braia';
    /* aba Bots aberta: vale o bot selecionado nela */
    if (abaBotsAberta() && ultBot) return ultBot;
    return ref || norm(perfilAtivo() || 'default') || 'braia';
  }

  /* identidade efetiva de um agente (usuario > registro > derivado do nome/mascote nativo) */
  function estilo(a, corNativa) {
    var reg = REGISTRO[a], usr = (lerJSON(K_USUARIO, {}) || {})[a] || {};
    var h = hash(a), base = reg || {};
    var e = {
      nome: base.nome != null ? base.nome : titulo(a),
      hue: base.hue, forma: base.forma, acab: base.acab, padrao: base.padrao, comp: base.comp,
      nativo: !reg
    };
    if (!reg) {   /* agente novo: matiz do proprio mascote do app; resto gerado do nome */
      e.hue = matiz(corNativa); if (e.hue == null) e.hue = h % 360;
      e.acab = ACABAMENTOS[(h >>> 5) % 4]; e.padrao = PADROES[(h >>> 9) % 5]; e.comp = COMPS_NOVOS[(h >>> 13) % 6];
    }
    if (typeof usr.hue === 'number' && isFinite(usr.hue)) { e.hue = ((usr.hue % 360) + 360) % 360; e.corUsuario = true; }
    e.forma = dentro(usr.forma, FORMAS) || e.forma;
    e.acab = dentro(usr.acab, ACABAMENTOS) || e.acab;
    e.padrao = dentro(usr.padrao, PADROES) || e.padrao;
    e.comp = dentro(usr.comp, COMPS) || e.comp;
    if (typeof usr.nome === 'string' && usr.nome.trim()) e.nome = usr.nome.trim().slice(0, 40);
    e.personalizado = !!Object.keys(usr).length;
    /* COR TRAVADA (25/11/2026): cor, forma, acabamento, padrao e posicao por perfil/bot foram removidos; so o nome fica. */
    e.hue = undefined; e.forma = undefined; e.acab = undefined; e.padrao = 'nenhum'; e.comp = 'c'; e.corUsuario = false; e.personalizado = false;
    return e;
  }

  function marcarRaiz(a, e) {
    raiz.setAttribute('data-braia-agente', a);
    var temCor = e.hue != null;
    raiz.toggleAttribute('data-braia-cor', temCor);
    raiz.toggleAttribute('data-braia-tema', !!e.corUsuario);
    if (temCor) raiz.style.setProperty('--ag-hue', String(e.hue)); else raiz.style.removeProperty('--ag-hue');
    raiz.style.setProperty('--ag-nome', JSON.stringify(e.nome || ''));
    raiz.toggleAttribute('data-braia-legenda', !!e.nome);
    raiz.setAttribute('data-braia-padrao', e.padrao || 'nenhum');
    raiz.setAttribute('data-braia-comp', e.comp || 'tl');
    raiz.setAttribute('data-braia-acab', e.acab || 'solido');
  }

  function rostoDe(svg, atual) {
    var emVazio = svg.closest("[data-slot='bot_chat_empty']");
    if (emVazio) return atual;
    var f = slug(svg.getAttribute('data-bot-face') || '');
    return APELIDOS[f] || f || 'braia';
  }

  function aplicarMascotes(atual) {
    var rostos = document.querySelectorAll('svg[data-bot-face]');
    for (var i = 0; i < rostos.length; i++) {
      var svg = rostos[i], a = rostoDe(svg, atual);
      var corNativa = svg.getAttribute('data-braia-cor-nativa');
      if (!corNativa) {
        var corpo = svg.querySelector('[data-hb-body]');
        corNativa = corpo && corpo.getAttribute('fill') || '';
        if (corNativa) svg.setAttribute('data-braia-cor-nativa', corNativa);
      }
      var e = estilo(a, corNativa);
      svg.setAttribute('data-braia-ag', a);
      /* forma: troca o atributo que o proprio app le a cada quadro (a animacao nativa continua) */
      if (e.forma) {
        var original = svg.getAttribute('data-braia-forma-nativa');
        if (!original) { original = svg.getAttribute('data-hb-shape') || 'circle'; svg.setAttribute('data-braia-forma-nativa', original); }
        if (svg.getAttribute('data-hb-shape') !== e.forma) svg.setAttribute('data-hb-shape', e.forma);
      } else {
        var nat = svg.getAttribute('data-braia-forma-nativa');
        if (nat && svg.getAttribute('data-hb-shape') !== nat) svg.setAttribute('data-hb-shape', nat);
      }
      /* cor propria (so quando o bot define matiz); a Braia mantem o roxo nativo */
      /* cor travada: todo mascote usa o vermelho da marca */
      svg.setAttribute('data-braia-cor', '1');
      svg.style.setProperty('--m', '#D4142C');
      if (e.acab) svg.setAttribute('data-braia-acab', e.acab); else svg.removeAttribute('data-braia-acab');
    }
  }

  /* A legenda (nome do bot) fica sempre logo abaixo da logo: o letreiro do app muda de altura conforme o tamanho do
     nome, entao a posicao e medida a partir da propria logo (largura, centro) e atualizada quando o letreiro muda. */
  var observados = (typeof WeakSet === 'function') ? new WeakSet() : null;
  var ro = (typeof ResizeObserver === 'function') ? new ResizeObserver(function () { ajustarLegenda(); }) : null;
  function ajustarLegenda() {
    /* uma legenda por aba/tile (as abas ocultas continuam no DOM e a primeira nao e necessariamente a visivel) */
    var ps = document.querySelectorAll("[data-slot='bot_chat_empty'] .wordmark, [data-slot='aui_intro'][data-braia-bot] .wordmark");
    for (var i = 0; i < ps.length; i++) legenda1(ps[i]);
  }
  function legenda1(p) {
    var folha = p.querySelector(':scope > span:not([aria-hidden]) > span');
    if (!folha) return;
    if (ro && observados && !observados.has(p)) { observados.add(p); ro.observe(p); }
    var pr = p.getBoundingClientRect(), fr = folha.getBoundingClientRect();
    if (!fr.width) return;
    /* tela do bot: logo com 68% da largura; tela inicial generica (letreiro global): altura de 58% da linha */
    var altLogo = p.closest("[data-slot='aui_intro']") ? 0.58 * fr.height : 0.68 * fr.width * 261 / 1586;
    var topo = (fr.top - pr.top) + fr.height / 2 + altLogo / 2 + 0.018 * fr.width;
    var v = Math.round(topo) + 'px';
    if (p.style.getPropertyValue('--cap-top') !== v) p.style.setProperty('--cap-top', v);
  }

  /* Mascote personalizado: (a) edicao do usuario salva em braia.bots.estilo.v1, ou (b) o mascote nativo do app (forma/cor)
     mudou em relacao ao que era quando foi visto pela primeira vez (edicao feita na aba Bots). Estado guardado no navegador
     do app (localStorage), por perfil, e o desenho editado fica em cache para aparecer nas novas sessoes do perfil. */
  function mascotePersonalizado(a) {
    if (estilo(a, '').personalizado) return true;
    return !!(lerJSON(K_PERS, {}) || {})[a];
  }
  function acompanharRoster() {
    var rostos = document.querySelectorAll("[data-slot='bots-roster'] svg[data-bot-face]");
    if (!rostos.length) return;
    var base = lerJSON(K_BASE, {}) || {}, pers = lerJSON(K_PERS, {}) || {}, cache = lerJSON(K_MASCOTES, {}) || {};
    var mudou = false;
    for (var i = 0; i < rostos.length; i++) {
      var r = rostos[i], f = slug(r.getAttribute('data-bot-face') || ''), a = APELIDOS[f] || f;
      var corpo = r.querySelector('[data-hb-body]');
      var forma = r.getAttribute('data-braia-forma-nativa') || r.getAttribute('data-hb-shape'),
          cor = r.getAttribute('data-braia-cor-nativa') || (corpo && corpo.getAttribute('fill'));
      if (!a || !forma || !cor) continue;           /* ainda sem leitura do original nativo */
      var sig = forma + '|' + cor;
      if (base[a] == null) { base[a] = sig; mudou = true; }
      var p = base[a] !== sig;
      if (!!pers[a] !== p) { if (p) pers[a] = true; else delete pers[a]; mudou = true; }
      var html = r.outerHTML;
      if (cache[a] !== html) { cache[a] = html; mudou = true; }
    }
    if (mudou) { try { localStorage.setItem(K_BASE, JSON.stringify(base)); localStorage.setItem(K_PERS, JSON.stringify(pers)); localStorage.setItem(K_MASCOTES, JSON.stringify(cache)); } catch (e) { /* sem espaco */ } }
  }

  /* Bot sem sessao iniciada: o app mostra a tela inicial generica (aui_intro, sem mascote). Marca essa tela com o
     perfil e acrescenta o mascote do bot (copia do da lista de bots); remove tudo quando deixa de valer. */
  function telaInicialDoBot(a) {
    /* cada aba/tile de sessao tem a sua tela inicial (as ocultas continuam no DOM): marca TODAS, cada uma conforme o seu proprio
       conteudo, e nao so a primeira (que podia ser de outra aba e deixava a sessao visivel com o fundo base da Braia) */
    var secao = abaBotsAberta() ? 'bots' : 'perfis';
    if (raiz.getAttribute('data-braia-secao') !== secao) raiz.setAttribute('data-braia-secao', secao);
    var rail = document.querySelector("[data-slot='profile-rail']"); if (rail && rail.getAttribute('data-braia-secao') !== 'perfis') rail.setAttribute('data-braia-secao', 'perfis');
    var intros = document.querySelectorAll("[data-slot='aui_intro']");
    var antigos = document.querySelectorAll('[data-braia-bot]');
    for (var i = 0; i < antigos.length; i++) { var ok = false; for (var q = 0; q < intros.length; q++) if (intros[q] === antigos[i]) ok = true; if (!ok) antigos[i].removeAttribute('data-braia-bot'); }
    var semBot = !!document.querySelector("[data-slot='bot_chat_empty']");
    for (var n = 0; n < intros.length; n++) intro1(intros[n], a, semBot);
    var masc = document.querySelectorAll('[data-braia-mascote]');
    for (var z = 0; z < masc.length; z++) { var pai = masc[z].closest("[data-slot='aui_intro']"); if (!pai || !pai.hasAttribute('data-braia-bot')) masc[z].remove(); }
  }
  function intro1(intro, a, semBot) {
    var escopo = intro.closest("[data-slot='composer-bounds']") || document;
    var vale = a !== 'braia' && !semBot && !escopo.querySelector("[data-slot='aui_user-message-root']");
    var velho = intro.querySelectorAll('[data-braia-mascote]');
    if (!vale) { intro.removeAttribute('data-braia-bot'); for (var j = 0; j < velho.length; j++) velho[j].remove(); return; }
    intro.setAttribute('data-braia-bot', a);
    /* o bichinho aparece na aba Bots e, fora dela, so quando o usuario personalizou o mascote deste perfil
       (a personalizacao fica salva e vale em toda nova sessao dele) */
    var caixa = intro.firstElementChild, atual = intro.querySelector('[data-braia-mascote]');
    /* SECOES: BOTS (aba Bots) tem mascote proprio; PERFIS (sessoes do usuario) so nome, cores e fundo, nunca mascote */
    if (!abaBotsAberta()) { for (var m = 0; m < velho.length; m++) velho[m].remove(); return; }
    var rosto = null, rostos = document.querySelectorAll("[data-slot='bots-roster'] svg[data-bot-face]");
    for (var k = 0; k < rostos.length; k++) { var f = slug(rostos[k].getAttribute('data-bot-face') || ''); if ((APELIDOS[f] || f) === a) { rosto = rostos[k]; break; } }
    /* o mascote vem da lista de bots; fora dela usa a copia guardada (acompanharRoster) com a ultima edicao */
    var cache = lerJSON(K_MASCOTES, {}) || {};
    var origem = rosto ? rosto.outerHTML : cache[a];
    if (!caixa || !origem) { if (atual) atual.remove(); return; }
    if (atual && atual.getAttribute('data-braia-mascote') === a) return;
    if (atual) atual.remove();
    var cx = document.createElement('div'); cx.setAttribute('data-braia-mascote', a); cx.setAttribute('aria-hidden', 'true');
    cx.innerHTML = origem;
    var c = cx.firstElementChild; if (!c) return;
    c.removeAttribute('width'); c.removeAttribute('height'); c.removeAttribute('style');
    caixa.insertBefore(cx, caixa.firstChild);
  }

  /* NOVA SESSAO NO PROPRIO PERFIL: o app volta ao perfil padrao (Braia) ao iniciar uma nova sessao. Se o usuario estava
     num perfil proprio, devolvo esse perfil logo depois (clicando no chip dele na barra de perfis), para a sessao nascer nele. */
  function chipPressionado() {
    var bs = document.querySelectorAll("[data-slot='profile-rail'] button[aria-pressed='true']");
    for (var i = 0; i < bs.length; i++) { var n = rotulo(bs[i]); if (n && !/^(all profiles|this device|new profile|import|manage|todos os perfis|este dispositivo|novo perfil|importar|gerenciar)/i.test(n)) return n; }
    return '';
  }
  function ehNovaSessao(el) {
    var b = el && el.closest && el.closest("button,a,[role='button'],[role='tab'],[role='menuitem']");
    if (!b || b.closest("[data-slot='profile-rail']")) return false;
    var t = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' + (b.textContent || '')).toLowerCase();
    return /new (session|chat|conversation)|nova (sess|conversa)/.test(t);
  }
  function manterPerfil() {
    var antes = chipPressionado();
    if (!antes || norm(antes) === 'braia') return;
    var fim = Date.now() + 3000; trava = fim; cancelar = false;
    (function volta() {
      if (cancelar || Date.now() > fim) return;
      var atual = chipPressionado();
      if (atual !== antes) {
        var rail = document.querySelectorAll("[data-slot='profile-rail'] button");
        for (var i = 0; i < rail.length; i++) if (rotulo(rail[i]) === antes) { rail[i].click(); break; }
      }
      setTimeout(volta, 150);
    })();
  }
  var cancelar = false;
  /* clique do proprio usuario na barra de perfis cancela a restauracao */
  document.addEventListener('mousedown', function (ev) { if (ev.isTrusted && ev.target.closest && ev.target.closest("[data-slot='profile-rail']")) { cancelar = true; trava = 0; } }, true);
  document.addEventListener('click', function (ev) { if (ehNovaSessao(ev.target)) manterPerfil(); }, true);
  document.addEventListener('keydown', function (ev) { if ((ev.ctrlKey || ev.metaKey) && !ev.shiftKey && !ev.altKey && String(ev.key).toLowerCase() === 'n') manterPerfil(); }, true);

  /* PERSISTENCIA: ao reabrir/recarregar o app ele volta ao perfil padrao (le active-profile.json do disco). Devolve o ultimo
     perfil escolhido pelo usuario (K_REF) clicando no chip dele, nos primeiros segundos; um clique do usuario na barra cancela. */
  (function restaurarNaAbertura() {
    var fim = Date.now() + 25000, alvo = String(lerJSON(K_REF, '') || '');
    if (!alvo || alvo === 'braia') return;
    trava = fim;
    (function volta() {
      if (cancelar || Date.now() > fim) { if (Date.now() > fim) trava = 0; return; }
      var atual = norm(chipPressionado());
      if (atual === alvo) { trava = 0; return; }
      var rail = document.querySelectorAll("[data-slot='profile-rail'] button");
      for (var i = 0; i < rail.length; i++) if (norm(rotulo(rail[i])) === alvo) { rail[i].click(); break; }
      setTimeout(volta, 400);
    })();
  })();

  var chave = '';
  function aplicar() {
    acompanharRoster();
    var a0 = agenteAtual(); telaInicialDoBot(a0);
    ajustarLegenda();
    var a = agenteAtual();
    var vazio = document.querySelector("[data-slot='bot_chat_empty'] svg[data-bot-face] [data-hb-body]");
    var corNativa = vazio ? (vazio.getAttribute('data-braia-cor-nativa') || vazio.getAttribute('fill')) : '';
    var e = estilo(a, vazio && vazio.ownerSVGElement && vazio.ownerSVGElement.getAttribute('data-braia-cor-nativa') || corNativa);
    corChips(); seletorDeCor();
    var k = a + '|' + JSON.stringify(e) + '|' + document.querySelectorAll('svg[data-bot-face]').length + '|' + (vazio ? 1 : 0) + '|' + (document.querySelector('[data-braia-bot]') ? 1 : 0);
    if (k === chave) return;
    chave = k; ultimo = a;
    marcarRaiz(a, e);
    aplicarMascotes(a);
  }

  /* troca de bot/tema/sessao: reage na hora (clique, mudanca de DOM) e confere de tempos em tempos */
  var agendado = false;
  function logo() { if (agendado) return; agendado = true; requestAnimationFrame(function () { agendado = false; aplicar(); }); }
  aplicar();
  setInterval(aplicar, 400);
  window.addEventListener('hashchange', aplicar);
  window.addEventListener('resize', ajustarLegenda);
  window.addEventListener('storage', aplicar);
  document.addEventListener('click', function () { setTimeout(aplicar, 60); setTimeout(aplicar, 350); }, true);
  try {
    new MutationObserver(logo).observe(document.documentElement, { childList: true, subtree: true });
  } catch (e) { /* so o intervalo */ }

  /* COR DO PERFIL (escolhida pelo usuario): guardada so neste computador (localStorage braia.bots.estilo.v1, campo hue),
     nunca enviada ao servidor nem a outros usuarios. A cor vale para o tema da sessao do perfil ativo e para o icone do perfil na barra. */
  var RESERV = /^(all profiles|this device|new profile|import|manage|todos os perfis|este dispositivo|novo perfil|importar|gerenciar)/i;
  var MATIZES = [15, 40, 70, 110, 150, 180, 205, 230, 265, 295, 325, 350];
  function corDe(h) { return 'oklch(0.72 0.17 ' + h + ')'; }
  function matizUsuario(p) { return null; var u = (lerJSON(K_USUARIO, {}) || {})[p]; return u && typeof u.hue === 'number' && isFinite(u.hue) ? u.hue : null; }
  function chipsDoRail() {
    var out = [], bs = document.querySelectorAll("[data-slot='profile-rail'] button[aria-label]");
    for (var i = 0; i < bs.length; i++) { var n = rotulo(bs[i]); if (n && !RESERV.test(n)) out.push({ el: bs[i], nome: n, chave: norm(n) }); }
    return out;
  }
  /* o icone do perfil na barra segue a cor escolhida; sem escolha, fica como o app desenha */
  function corChips() {
    var cs = chipsDoRail();
    for (var i = 0; i < cs.length; i++) {
      var b = cs[i].el, h = matizUsuario(cs[i].chave), marcado = b.hasAttribute('data-braia-chip');
      if (h != null) {
        if (!marcado) { b.setAttribute('data-braia-chip', '1'); b.setAttribute('data-braia-chip-cor', b.style.getPropertyValue('color')); b.setAttribute('data-braia-chip-fundo', b.style.getPropertyValue('background-color')); }
        var c = corDe(h);
        b.style.setProperty('color', c, 'important');
        b.style.setProperty('background-color', 'color-mix(in srgb, ' + c + ' 24%, transparent)', 'important');
      } else if (marcado) {
        b.removeAttribute('data-braia-chip');
        var c0 = b.getAttribute('data-braia-chip-cor'), f0 = b.getAttribute('data-braia-chip-fundo');
        if (c0) b.style.setProperty('color', c0); else b.style.removeProperty('color');
        if (f0) b.style.setProperty('background-color', f0); else b.style.removeProperty('background-color');
        b.removeAttribute('data-braia-chip-cor'); b.removeAttribute('data-braia-chip-fundo');
      }
    }
  }
  /* seletor de cor na tela Configuracoes > Aparencia > Tema */
  var selPerfil = '';
  function el(tag, attrs, filhos) {
    var e = document.createElement(tag);
    for (var k in (attrs || {})) { if (k === 'texto') e.textContent = attrs[k]; else e.setAttribute(k, attrs[k]); }
    (filhos || []).forEach(function (f) { e.appendChild(f); });
    return e;
  }
  function desenharSeletor(sec) {
    var cs = chipsDoRail(), vistos = {}, perfis = [];
    cs.forEach(function (c) { if (!vistos[c.chave]) { vistos[c.chave] = 1; perfis.push(c); } });
    if (!perfis.length) { perfis.push({ nome: 'Braia', chave: 'braia' }); vistos.braia = 1; }
    if (!selPerfil || !vistos[selPerfil]) selPerfil = vistos[ultimo] ? ultimo : perfis[0].chave;
    var h = matizUsuario(selPerfil);
    while (sec.firstChild) sec.removeChild(sec.firstChild);
    sec.appendChild(el('h3', { texto: 'Cor do perfil' }));
    sec.appendChild(el('p', { texto: 'Escolha a cor de cada perfil. O tema da sessão e o ícone do perfil passam a usá-la. A escolha fica salva só neste computador e não muda nada para os outros usuários.' }));
    var linha = el('div', { 'data-braia-linha': 'perfis' });
    perfis.forEach(function (p) {
      var b = el('button', { type: 'button', texto: p.nome, 'aria-pressed': p.chave === selPerfil ? 'true' : 'false' });
      var hp = matizUsuario(p.chave); if (hp != null) b.style.setProperty('--c', corDe(hp));
      b.addEventListener('click', function () { selPerfil = p.chave; desenharSeletor(sec); });
      linha.appendChild(b);
    });
    sec.appendChild(linha);
    var cores = el('div', { 'data-braia-linha': 'cores' });
    MATIZES.forEach(function (m) {
      var b = el('button', { type: 'button', 'aria-label': 'Escolher esta cor', title: 'Escolher esta cor', 'aria-pressed': h === m ? 'true' : 'false' });
      b.style.setProperty('--c', corDe(m));
      b.addEventListener('click', function () { window.braiaBotEstilo.definir(selPerfil, { hue: m }); desenharSeletor(sec); });
      cores.appendChild(b);
    });
    sec.appendChild(cores);
    var ajuste = el('div', { 'data-braia-linha': 'ajuste' });
    var r = el('input', { type: 'range', min: '0', max: '360', step: '1', value: String(h == null ? 0 : h), 'aria-label': 'Ajuste fino da cor' });
    r.addEventListener('input', function () { window.braiaBotEstilo.definir(selPerfil, { hue: Number(r.value) }); });
    r.addEventListener('change', function () { desenharSeletor(sec); });
    ajuste.appendChild(r);
    var pad = el('button', { type: 'button', texto: 'Voltar ao padrão' });
    pad.addEventListener('click', function () { window.braiaBotEstilo.limparCor(selPerfil); desenharSeletor(sec); });
    ajuste.appendChild(pad);
    sec.appendChild(ajuste);
  }
  function seletorDeCor() {
    var _x = document.querySelector('[data-braia-seletor-cor]'); if (_x) _x.remove(); return;
    var ex = document.querySelector('[data-braia-seletor-cor]'), alvo = null, ps = document.querySelectorAll('p');
    for (var i = 0; i < ps.length; i++) if (/^(Salvo para o perfil|Saved to profile)/i.test((ps[i].textContent || '').trim()) && ps[i].offsetParent) { alvo = ps[i]; break; }
    if (!alvo) { if (ex) ex.remove(); return; }
    if (ex && ex.previousElementSibling === alvo) return;
    if (ex) ex.remove();
    var sec = el('section', { 'data-braia-seletor-cor': '' });
    alvo.parentNode.insertBefore(sec, alvo.nextSibling);
    desenharSeletor(sec);
  }

  /* API para a futura tela de personalizacao pelo usuario */
  window.braiaBotEstilo = {
    formas: FORMAS.slice(), acabamentos: ACABAMENTOS.slice(), padroes: PADROES.slice(), posicoes: COMPS.slice(),
    ler: function (perfil) { return estilo(APELIDOS[slug(perfil)] || slug(perfil)); },
    definir: function (perfil, campos) { return; /* cor travada */
      var todos = lerJSON(K_USUARIO, {}) || {}, p = APELIDOS[slug(perfil)] || slug(perfil);
      todos[p] = Object.assign({}, todos[p], campos || {});
      localStorage.setItem(K_USUARIO, JSON.stringify(todos)); chave = ''; aplicar();
    },
    limparCor: function (perfil) { return;
      var todos = lerJSON(K_USUARIO, {}) || {}, p = APELIDOS[slug(perfil)] || slug(perfil);
      if (todos[p]) { delete todos[p].hue; if (!Object.keys(todos[p]).length) delete todos[p]; }
      localStorage.setItem(K_USUARIO, JSON.stringify(todos)); chave = ''; aplicar();
    },
    limpar: function (perfil) {
      var todos = lerJSON(K_USUARIO, {}) || {}; delete todos[APELIDOS[slug(perfil)] || slug(perfil)];
      localStorage.setItem(K_USUARIO, JSON.stringify(todos)); chave = ''; aplicar();
    }
  };
})();
