// aplicar-nova-sessao-perfil.mjs - Ctrl+T (nova aba/sessao) passa a criar a sessao NO PERFIL ATIVO e ja listada.
// Causa: o atalho Ctrl+T (session.newTab -> openNewSessionTab) chamava openNewSessionTile('center', {listed:false}) SEM o
// parametro `profile`; sem ele o app resolve a rota pelo "perfil de origem" (conexao padrao) e cai em `default`, e a sessao
// nasce oculta (listed:false) ate a 1a mensagem. Correcao: passar o perfil realmente selecionado (o mesmo que o app usa em
// "Nova sessao em <perfil>") e listed:true (registro imediato na lista do perfil, sem chamar modelo).
// A ramificacao da aba Bots (rota do bot) nao e alterada. Repetivel (nao faz nada se ja aplicado).
// Rode DEPOIS de aplicar-ptbr.mjs (que restaura os bundles a partir das copias .sem-ptbr).
// uso: node aplicar-nova-sessao-perfil.mjs <pasta-dist>
import fs from 'fs'; import path from 'path';
const dist = process.argv[2] || path.join(process.env.LOCALAPPDATA || '', 'BRAIA-Desktop-Teste', 'app', 'resources', 'app', 'dist');
const assets = path.join(dist, 'assets');
const ANTES = 'workspaceOwnerKey:e}});return}Qe(`center`,{listed:!1})},[Qe])';
const DEPOIS = 'workspaceOwnerKey:e}});return}Qe(`center`,{listed:!0,profile:(Xp.get()||Sp(Zp.get()))||void 0})},[Qe])/*braia-nova-sessao-perfil*/';
// Tela inicial (logo/nome/mascote do perfil) em sessao nova VAZIA criada por Ctrl+T/+: o app so mostrava a abertura em
// rascunho sem id de sessao (ftt exige !activeSessionId). Como a sessao agora ja nasce com id, a abertura tambem vale para
// sessao criada nesta execucao (O5) que continua sem mensagens; some assim que a 1a mensagem entra (messagesEmpty=false).
const F_ANTES = 'function ftt(e){return e.enabled&&e.primary&&!e.auxiliaryWindow&&e.freshDraftReady&&!e.routedSessionView&&!e.selectedSessionId&&!e.activeSessionId&&e.messagesEmpty}';
const F_DEPOIS = 'function ftt(e){return e.enabled&&!e.auxiliaryWindow&&e.messagesEmpty&&(e.primary&&e.freshDraftReady&&!e.routedSessionView&&!e.selectedSessionId&&!e.activeSessionId||e.braiaVazia===!0)}/*braia-intro-vazia*/';
const C_ANTES = 'ftt({activeSessionId:B,auxiliaryWindow:Bd(),enabled:be,freshDraftReady:pe,messagesEmpty:W,primary:L,routedSessionView:Oe,selectedSessionId:Se})';
const C_DEPOIS = 'ftt({activeSessionId:B,auxiliaryWindow:Bd(),enabled:be,freshDraftReady:pe,messagesEmpty:W,primary:L,routedSessionView:Oe,selectedSessionId:Se,braiaVazia:!!(H&&O5.has(H))})';
// Ctrl+N / "Nova sessao": o atalho desafixava o perfil (Xp.set(null)) e a sessao nascia com dono `default`. Agora mantem o perfil ativo.
const N_ANTES = '"session.new":()=>{Zf(`sessions`),Xp.set(null),e.startFreshSession()';
const N_DEPOIS = '"session.new":()=>{Zf(`sessions`),Xp.set(Xp.get()||Sp(Zp.get())||null)/*braia-ctrl-n*/,e.startFreshSession()';
let feito = 0, ja = 0;
for (const f of fs.readdirSync(assets).filter(n => /^index-.*\.js$/.test(n))) {
  const p = path.join(assets, f); const t = fs.readFileSync(p, 'utf8');
  if (t.includes('braia-nova-sessao-perfil')) { ja++; continue; }
  if (!t.includes(ANTES)) continue;
  let n = t.replace(ANTES, () => DEPOIS);
  if (n.includes(F_ANTES) && n.includes(C_ANTES)) n = n.replace(F_ANTES, () => F_DEPOIS).replace(C_ANTES, () => C_DEPOIS); else console.error('ATENCAO: trecho da abertura (ftt) nao encontrado');
  if (n.includes(N_ANTES)) n = n.replace(N_ANTES, () => N_DEPOIS); else console.error('ATENCAO: trecho do Ctrl+N nao encontrado');
  fs.writeFileSync(p, n, 'utf8'); feito++; console.log('Ctrl+T e abertura corrigidos em', f);
}
console.log(feito ? 'ok' : (ja ? 'ja estava aplicado' : 'ATENCAO: trecho do Ctrl+T nao encontrado (versao do app mudou?)'));
