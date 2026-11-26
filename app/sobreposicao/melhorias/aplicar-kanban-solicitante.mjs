// aplicar-kanban-solicitante.mjs - o cartao do Kanban passa a mostrar QUEM PEDIU a tarefa (perfil que criou o cartao),
// ao lado do id: "por Beatriz · cf4c18" (cartao criado pela propria Braia: "por Braia"). O quadro so mostrava o responsavel
// (assignee), que na arquitetura da Central e sempre "default". O dado ja existe no banco (created_by); o detalhe do
// cartao ja o exibia, o rodape do cartao nao. Repetivel; mesma troca em Windows/Linux/macOS.
// uso: node aplicar-kanban-solicitante.mjs <pasta-dist>
import fs from 'fs';
import path from 'path';
const dist = process.argv[2];
if (!dist) { console.error('uso: node aplicar-kanban-solicitante.mjs <pasta-dist>'); process.exit(2); }
const assets = path.join(dist, 'assets');
const ANTES = 'let E;t[42]===T?E=t[43]:(E=(0,$.jsx)(`span`,{className:`min-w-0 truncate font-mono text-(--ui-text-quaternary)`,children:T}),t[42]=T,t[43]=E);';
const DEPOIS = 'let E=(0,$.jsx)(`span`,{className:`min-w-0 truncate font-mono text-(--ui-text-quaternary)`,children:(r.created_by?`por ${r.created_by===`default`?`Braia`:r.created_by.charAt(0).toUpperCase()+r.created_by.slice(1)} · `:``)+T});/*braia-solicitante*/';
let feito = 0, ja = 0;
for (const f of fs.readdirSync(assets).filter(n => n.endsWith('.js'))) {
  const p = path.join(assets, f); const t = fs.readFileSync(p, 'utf8');
  if (t.includes('/*braia-solicitante*/')) { ja++; continue; }
  if (!t.includes(ANTES)) continue;
  fs.writeFileSync(p, t.replace(ANTES, () => DEPOIS), 'utf8'); feito++; console.log('solicitante exibido no cartao em', f);
}
console.log(feito ? 'ok' : (ja ? 'ja estava aplicado' : 'ATENCAO: trecho do rodape do cartao nao encontrado (versao do app diferente?)'));
