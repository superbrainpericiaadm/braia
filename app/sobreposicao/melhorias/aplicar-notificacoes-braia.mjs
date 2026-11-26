// aplicar-notificacoes-braia.mjs - avisos do sistema (ex.: "Tarefa concluida") passam a sair como "Braia" com o icone da Braia.
// No Windows o nome/icone do aviso vem do AppUserModelID do processo (era com.nousresearch.hermes => "Hermes").
// Troca no processo principal: ID -> SuperBrain.Braia.Desktop (o mesmo do grupo da barra de tarefas) e titulo padrao "Hermes" -> "Braia";
// e embute no app a gravacao do registro do aviso (nome + icone), que roda a cada inicializacao no Windows.
// Repetivel.
// uso: node aplicar-notificacoes-braia.mjs <pasta-dist> [caminho-braia.ico] [--so-pacote]
//   --so-pacote : uso em BUILD/empacotamento. Nao grava nada no registro da maquina atual; so edita o dist e poe braia.ico dentro dele.
//   sem a flag  : alem do pacote, grava o registro desta maquina (copia de teste local no Windows) e o icone em resources/ e assets/.
import fs from 'fs'; import path from 'path'; import { execFileSync } from 'child_process'; import { fileURLToPath } from 'url';
const args = process.argv.slice(2); const soPacote = args.includes('--so-pacote');
const pos = args.filter(a => !a.startsWith('--'));
const dist = pos[0]; if (!dist) { console.error('uso: node aplicar-notificacoes-braia.mjs <pasta-dist> [braia.ico] [--so-pacote]'); process.exit(2); }
const ico = pos[1] || path.join(path.dirname(fileURLToPath(import.meta.url)), 'braia.ico');
const ID = 'SuperBrain.Braia.Desktop';
const f = path.join(dist, 'electron-main.mjs'); let t = fs.readFileSync(f, 'utf8');
if (!fs.existsSync(f + '.original-notif')) fs.copyFileSync(f, f + '.original-notif');
const trocas = [
  ['app7.setAppUserModelId(IDENTITY_APP_NAME ? PRODUCT_IDENTITY.appId : "com.nousresearch.hermes");', `app7.setAppUserModelId("${ID}");`],
  ['title: payload?.title || "Hermes",', 'title: payload?.title || "Braia",'],
];
let n = 0; for (const [a, b] of trocas) { if (t.includes(a)) { t = t.replace(a, () => b); n++; } }
if (n) fs.writeFileSync(f, t, 'utf8');
console.log(n ? `${n} trocas em electron-main.mjs` : 'trocas: ja aplicadas (ou trecho nao encontrado)', '| ID presente:', t.includes(ID));

// icone dentro do dist (o app o usa se nao houver resources/icon.ico)
fs.copyFileSync(ico, path.join(dist, 'braia.ico')); console.log('icone Braia em', path.join(dist, 'braia.ico'));

// o proprio app grava o registro do aviso a cada inicializacao (so Windows)
t = fs.readFileSync(f, 'utf8');
if (!t.includes('/*braia-aviso-boot*/')) {
  const ancora = `app7.setAppUserModelId("${ID}");`;
  const codigo = ancora + ' /*braia-aviso-boot*/ try { if (process.platform === "win32") { const _req = nodeCreateRequire(import.meta.url); const _cp = _req("child_process"); const _fs = _req("fs"); const _u = _req("url"); let _i = path55.join(process.resourcesPath, "icon.ico"); if (!_fs.existsSync(_i)) _i = path55.join(path55.dirname(_u.fileURLToPath(import.meta.url)), "braia.ico").replace("app.asar" + path55.sep, "app.asar.unpacked" + path55.sep); const _k = ["HKCU","Software","Classes","AppUserModelId","' + ID + '"].join(String.fromCharCode(92)); for (const [_v, _d] of [["DisplayName","Braia"],["IconUri",_i],["IconBackgroundColor","FF0B1118"]]) _cp.execFile("reg",["add",_k,"/v",_v,"/t","REG_SZ","/d",_d,"/f"],{ windowsHide: true },()=>{}); } } catch {}';
  if (t.includes(ancora)) { fs.writeFileSync(f, t.replace(ancora, () => codigo), 'utf8'); console.log('registro do aviso embutido no app (roda a cada inicializacao no Windows)'); }
  else { console.error('ATENCAO: ancora do AppUserModelId nao encontrada'); process.exit(1); }
} else console.log('registro embutido: ja aplicado');

if (!soPacote) {
  // copia de teste local: icone na pasta de recursos e registro desta maquina
  const res = path.resolve(dist, '..', '..');
  for (const d of [res, path.join(path.resolve(dist, '..'), 'assets')]) {
    try { fs.mkdirSync(d, { recursive: true }); const alvo = path.join(d, 'icon.ico');
      if (fs.existsSync(alvo) && !fs.existsSync(alvo + '.original')) fs.copyFileSync(alvo, alvo + '.original');
      fs.copyFileSync(ico, alvo); console.log('icone Braia em', alvo); } catch (e) { console.log('icone: falhou em', d, e.message); }
  }
  if (process.platform === 'win32') {
    const k = ['HKCU', 'Software', 'Classes', 'AppUserModelId', ID].join(String.fromCharCode(92));
    execFileSync('reg', ['add', k, '/v', 'DisplayName', '/t', 'REG_SZ', '/d', 'Braia', '/f']);
    execFileSync('reg', ['add', k, '/v', 'IconUri', '/t', 'REG_SZ', '/d', ico, '/f']);
    execFileSync('reg', ['add', k, '/v', 'IconBackgroundColor', '/t', 'REG_SZ', '/d', 'FF0B1118', '/f']);
    console.log('registro do aviso (nome Braia + icone) gravado em', k);
  }
}
