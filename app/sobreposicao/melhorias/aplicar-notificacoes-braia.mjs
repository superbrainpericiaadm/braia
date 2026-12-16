// aplicar-notificacoes-braia.mjs - o nome e o icone dos avisos entram na fonte (portar-fonte.mjs); aqui fica so o
// icone dentro do dist.  uso: node aplicar-notificacoes-braia.mjs <pasta-dist> [braia.ico]
import fs from 'fs'; import path from 'path'; import { fileURLToPath } from 'url'
const pos = process.argv.slice(2).filter(a => !a.startsWith('--'))
const dist = pos[0]; if (!dist) { console.error('uso: node aplicar-notificacoes-braia.mjs <pasta-dist> [braia.ico]'); process.exit(2) }
const ico = pos[1] || path.join(path.dirname(fileURLToPath(import.meta.url)), 'braia.ico')
fs.copyFileSync(ico, path.join(dist, 'braia.ico')); console.log('icone Braia no dist')
