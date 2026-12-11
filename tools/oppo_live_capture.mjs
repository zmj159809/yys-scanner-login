import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const OUT = process.argv[2] || 'build/oppo-capture';
fs.mkdirSync(path.join(OUT, 'bodies'), { recursive: true });
const logPath = path.join(OUT, 'events.log');

function log(kind, msg) {
  const line = `[${new Date().toISOString().slice(11, 23)}] ${kind} ${msg}`;
  try { fs.appendFileSync(logPath, line + '\n'); } catch {}
  console.log(line);
}
const mask = (s) => String(s)
  .replace(/("(?:password|pwd|passwd|token|ssoid|ticket|secret|sign|captchaCode)"\s*:\s*")[^"]*"/gi, '$1***"');

const PORT = 9222;
let socketName = null;
const attached = new Map();

function resolveSocket() {
  try {
    let pid = '';
    try { pid = execFileSync('adb', ['shell', 'pidof', 'dev.yyslogin.yys_scanner_login'], { encoding: 'utf8' }).trim().split(/\s+/)[0] || ''; } catch {}
    const unix = execFileSync('adb', ['shell', 'cat', '/proc/net/unix'], { encoding: 'utf8' });
    const names = [...new Set((unix.match(/@(webview_devtools_remote_\d+)/g) || []).map((s) => s.slice(1)))];
    if (!names.length) return null;
    return (pid && names.find((n) => n.endsWith('_' + pid))) || names[names.length - 1];
  } catch { return null; }
}

function ensureForward() {
  const name = resolveSocket();
  if (!name) return false;
  if (name !== socketName) {
    try {
      execFileSync('adb', ['forward', '--remove-all']);
      execFileSync('adb', ['forward', `tcp:${PORT}`, `localabstract:${name}`]);
      socketName = name;
      log('ADB', 'forward tcp:' + PORT + ' -> ' + name);
    } catch (e) {
      log('ADB-ERR', String(e.message).slice(0, 140));
      return false;
    }
  }
  return true;
}

async function getTargets() {
  const res = await fetch(`http://127.0.0.1:${PORT}/json`, { signal: AbortSignal.timeout(3000) });
  if (!res.ok) throw new Error('json ' + res.status);
  return await res.json();
}

function saveBody(url, body) {
  const h = crypto.createHash('sha1').update(url).digest('hex').slice(0, 16);
  const isJs = /\.js(\?|$)/.test(url);
  const isApi = /\/api\//.test(url) || /\/v\d+\//.test(url) || /register|idauth|authentication/.test(url);
  const ext = isJs ? 'js' : isApi ? 'json' : 'txt';
  const file = path.join(OUT, 'bodies', `${h}.${ext}`);
  if (!fs.existsSync(file)) {
    fs.writeFileSync(file, `// ${url}\n` + body);
    log('BODY', `${path.basename(file)} ${body.length}B ${url}`);
  }
}

function attach(t) {
  if (attached.has(t.id)) return;
  const name = t.url ? t.url.slice(0, 120) : '(no url)';
  log('TARGET', `${t.id} ${name}`);
  const ws = new WebSocket(`ws://127.0.0.1:${PORT}/devtools/page/${t.id}`);
  let id = 0;
  const pend = new Map();
  const send = (method, params = {}) => new Promise((resolve) => {
    const i = ++id;
    pend.set(i, resolve);
    try { ws.send(JSON.stringify({ id: i, method, params })); } catch { resolve(null); }
  });
  const pendingBodies = new Map();

  ws.onopen = async () => {
    await send('Network.enable');
    await send('Runtime.enable');
    await send('Page.enable');
    await send('Log.enable');
    log('ATTACH', t.id);
    const info = await send('Runtime.evaluate', {
      expression: `JSON.stringify({href: location.href, title: document.title, ua: navigator.userAgent.slice(0,60), res: performance.getEntriesByType('resource').map(e=>e.name)})`,
      returnByValue: true,
    });
    const v = info?.result?.result?.value;
    if (v) log('PAGEINFO', v.slice(0, 4000));
  };

  ws.onmessage = async (ev) => {
    let m; try { m = JSON.parse(ev.data); } catch { return; }
    if (m.id && pend.has(m.id)) { pend.get(m.id)(m); pend.delete(m.id); return; }
    const p = m.params || {};
    switch (m.method) {
      case 'Network.requestWillBeSent': {
        const u = p.request?.url || '';
        if (u.startsWith('data:') || u.startsWith('blob:')) return;
        let extra = '';
        if (p.request?.postData) extra = ' body=' + mask(p.request.postData).slice(0, 1500);
        log('REQ', `${p.request?.method} ${u.slice(0, 300)}${extra}`);
        if (p.request?.postData || /\.js(\?|$)/.test(u) || /\/api\//.test(u) || /heytapmobi\.com/.test(u)) {
          pendingBodies.set(p.requestId, u);
        }
        break;
      }
      case 'Network.responseReceived':
        log('RES', `${p.response?.status} ${String(p.response?.url).slice(0, 300)}`);
        break;
      case 'Network.loadingFinished': {
        const u = pendingBodies.get(p.requestId);
        if (u) {
          pendingBodies.delete(p.requestId);
          const r = await send('Network.getResponseBody', { requestId: p.requestId });
          const body = r?.result?.body;
          if (body) { log('RESBODY', mask(body).slice(0, 2000)); saveBody(u, mask(body)); }
        }
        break;
      }
      case 'Runtime.consoleAPICalled': {
        const txt = (p.args || []).map((a) => a.value ?? a.description ?? a.type).join(' ').slice(0, 600);
        if (p.type !== 'debug' && p.type !== 'log') log('CONSOLE-' + p.type, txt);
        else if (/error|fail|exception|undefined/i.test(txt)) log('CONSOLE-log', txt);
        break;
      }
      case 'Runtime.exceptionThrown':
        log('EXC', (p.exceptionDetails?.exception?.description || p.exceptionDetails?.text || '').slice(0, 800));
        break;
      case 'Log.entryAdded':
        if (p.entry?.level === 'error' || p.entry?.level === 'warning') {
          log('LOG-' + p.entry.level, `${p.entry.source}: ${String(p.entry.text).slice(0, 600)}`);
        }
        break;
      case 'Page.frameNavigated':
        if (!p.frame?.parentId) log('NAV', String(p.frame?.url).slice(0, 300));
        break;
      case 'Page.javascriptDialogOpening':
        log('JSDIALOG', `${p.type}: ${String(p.message).slice(0, 300)} url=${p.url}`);
        break;
      default: break;
    }
  };

  ws.onclose = () => { attached.delete(t.id); log('DETACH', t.id); };
  ws.onerror = () => {};
  attached.set(t.id, ws);
}

log('START', `capture dir ${path.resolve(OUT)}`);
let lastBeat = Date.now();
setInterval(async () => {
  if (!ensureForward()) return;
  let list;
  try { list = await getTargets(); } catch { return; }
  for (const t of list) {
    if (t.type === 'page' && !attached.has(t.id)) attach(t);
  }
  if (Date.now() - lastBeat > 30000) { lastBeat = Date.now(); log('ALIVE', 'targets=' + attached.size); }
}, 1500);
