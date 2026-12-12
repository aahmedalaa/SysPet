'use strict';

/* ---------- 1. Configuration (server overrides thresholds via /config.json) ---------- */
const CFG = {
  petName: 'SysPet', pollMs: 5000,
  cpu: 70, mem: 85, disk: 5, temp: 75,       // DESIGN.md section B / brain.sh
  extra: null, extraName: 'Extra metric',    // set EXTRA_THRESHOLD to enable the VM Feverish rule
  sleepCpu: 5, sleepLoad: 0.5, sleepSecs: 300, // Sleeping: idle for 5 minutes
  reportSecs: 3600,
};
const FACES = { Happy: '(^_^)', Tired: '(-_-)z', Hungry: '(o_o)~', Feverish: '(>_<)',
                Scared: '(O_O)!', Worried: '(._.)?', Sleeping: '(u_u)' };
const SPEECH = {
  Happy: 'I feel great! Nothing is burning.', Tired: 'Need a nap, the CPU is heavy...',
  Hungry: 'Feed me more storage!', Feverish: 'I am running too hot!',
  Scared: 'Who is knocking on my ports?!', Worried: 'Things look stressful ahead...',
  Sleeping: 'Zzz...',
};

/* Each gauge: key in a history row, label, unit, bar maximum, decimals,
   bad(v) = value breaks its limit, worst = which report statistic to judge, limit = text. */
const GAUGES = [
  { key: 'cpu',   label: 'CPU',        unit: ' %',  max: 100, d: 1, worst: 'max', bad: v => v > CFG.cpu,  limit: () => `> ${CFG.cpu} %` },
  { key: 'mem',   label: 'Memory',     unit: ' %',  max: 100, d: 1, worst: 'max', bad: v => v > CFG.mem,  limit: () => `> ${CFG.mem} %` },
  { key: 'disk',  label: 'Free disk',  unit: ' GB', max: 100, d: 1, worst: 'min', bad: v => v < CFG.disk, limit: () => `< ${CFG.disk} GB` },
  { key: 'load',  label: 'Load (1m)',  unit: '',    max: 4,   d: 2, worst: 'max', bad: () => false,       limit: () => '—' },
  { key: 'temp',  label: 'Temperature', unit: ' °C', max: 100, d: 1, worst: 'max', bad: v => v > CFG.temp, limit: () => `> ${CFG.temp} °C` },
  { key: 'extra', label: 'Extra',      unit: '',    max: 10,  d: 0, worst: 'max', bad: v => CFG.extra !== null && v > CFG.extra,
    limit: () => (CFG.extra === null ? '—' : `> ${CFG.extra}`) },
];

/* ---------- 2. Small helpers ---------- */
const $ = id => document.getElementById(id);
const num = s => (s !== '' && Number.isFinite(Number(s))) ? Number(s) : NaN;  // Number('') would be 0
const fmt = (v, d = 1) => Number.isFinite(v) ? v.toFixed(d) : '—';           // never prints NaN/undefined
function el(tag, cls, text) {                                                  // textContent only: log text can never inject HTML
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text !== undefined) e.textContent = text;
  return e;
}

/* ---------- 3. Parsers: skip headers, blank and half-written lines ---------- */
function parseHistory(text) {   // timestamp,cpu_pct,mem_pct,disk_free_gb,load_1m,temp_c,extra_metric,security_flag
  const rows = [];
  for (const line of text.split('\n')) {
    const p = line.trim().split(',');
    if (p.length < 8 || !/^\d+$/.test(p[0])) continue;       // header or partial line
    const n = p.slice(0, 8).map(num);
    if (n.some(Number.isNaN)) continue;
    rows.push({ ts: n[0], cpu: n[1], mem: n[2], disk: n[3], load: n[4], temp: n[5], extra: n[6], sec: n[7] });
  }
  return rows;
}
function parseGuard(text) {     // timestamp,security_event,mood,reason  (reason may contain commas)
  let last = null;
  for (const line of text.split('\n')) {
    const p = line.trim().split(',');
    if (p.length < 4 || (p[1] !== '0' && p[1] !== '1')) continue;
    last = { event: p[1] === '1', reason: p.slice(3).join(',') };
  }
  return last;
}
function parseBrain(text) {     // timestamp,mood,reason
  let last = null;
  for (const line of text.split('\n')) {
    const p = line.trim().split(',');
    if (p.length < 3 || !/^\d+$/.test(p[0])) continue;
    last = { mood: p[1], reason: p.slice(2).join(',') };
  }
  return last;
}
function parseAlerts(text) {    // "[ts] [GUARD ALERT] msg"  or  "ts [BRAIN] Worried: msg"  (both UTC)
  return text.split('\n').map(l => l.trim()).filter(Boolean).map(line => {
    const kind = line.includes('[GUARD ALERT]') ? 'guard' : line.includes('[BRAIN]') ? 'brain' : 'other';
    const m = line.match(/(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})/);
    const tag = kind === 'guard' ? '[GUARD ALERT]' : '[BRAIN]';
    return {
      kind,
      when: m ? `${m[1]} ${m[2]}` : '',
      ts: m ? Date.parse(`${m[1]}T${m[2]}Z`) / 1000 : NaN,
      text: kind === 'other' ? line : line.split(tag)[1].trim(),
    };
  });
}

/* ---------- 4. Mood decision (priority order from the brief) ---------- */
function isIdle(rows) {
  const end = rows[rows.length - 1].ts;
  const win = rows.filter(r => r.ts >= end - CFG.sleepSecs);
  const covered = end - win[0].ts >= CFG.sleepSecs - 10;       // history spans ~5 minutes
  return covered && win.every(r => r.cpu < CFG.sleepCpu && r.load < CFG.sleepLoad);
}
function decideMood(rows, guard, brain) {
  const h = rows.length ? rows[rows.length - 1] : null;
  if ((guard && guard.event) || (h && h.sec > 0))                                       // 1) Scared
    return { mood: 'Scared', reason: guard && guard.event ? guard.reason : 'security_flag=1 in history.csv' };
  if (h) {
    if (h.temp > CFG.temp)                                                              // 2) Feverish
      return { mood: 'Feverish', reason: `Temperature ${fmt(h.temp)} °C is above ${CFG.temp} °C` };
    if (CFG.extra !== null && h.extra > CFG.extra)                                      //    (VM: extra metric)
      return { mood: 'Feverish', reason: `${CFG.extraName} ${fmt(h.extra, 0)} is above ${CFG.extra}` };
    if (h.disk < CFG.disk)                                                              // 3) Hungry
      return { mood: 'Hungry', reason: `Only ${fmt(h.disk)} GB free (limit ${CFG.disk} GB)` };
    if (h.cpu > CFG.cpu)                                                                // 4) Tired
      return { mood: 'Tired', reason: `CPU at ${fmt(h.cpu)} % (limit ${CFG.cpu} %)` };
  }
  if (brain && brain.mood === 'Worried')                                                // 5) Worried
    return { mood: 'Worried', reason: brain.reason };
  if (h && isIdle(rows)) return { mood: 'Sleeping', reason: `CPU under ${CFG.sleepCpu} % for ${CFG.sleepSecs / 60} minutes` };  // 6)
  if (h) return { mood: 'Happy', reason: 'All metrics are below their warning levels' };
  return { mood: null, reason: '' };                                                    // no data yet
}

/* ---------- 5. Rendering ---------- */
const gaugeEls = {};
function buildGauges() {
  for (const g of GAUGES) {
    const box = el('div', 'gauge');
    const label = el('span', 'label', g.label), value = el('strong', 'value', '—');
    const track = el('div', 'track'), fill = el('div', 'fill');
    track.append(fill); box.append(label, value, track);
    $('gauges').append(box);
    gaugeEls[g.key] = { box, label, value, fill };
  }
}
function renderGauges(h) {
  for (const g of GAUGES) {
    const e = gaugeEls[g.key];
    if (g.key === 'extra') e.label.textContent = CFG.extraName;
    const v = h ? h[g.key] : NaN;
    const noSensor = g.key === 'temp' && v === 0;               // VM without a temperature sensor
    e.value.textContent = !Number.isFinite(v) ? '—' : noSensor ? 'n/a' : fmt(v, g.d) + g.unit;
    e.fill.style.width = (Number.isFinite(v) && !noSensor ? Math.max(0, Math.min(100, v / g.max * 100)) : 0) + '%';
    e.box.classList.toggle('warn', Number.isFinite(v) && !noSensor && g.bad(v));
  }
}
function renderMood(m, h) {
  const name = m.mood;
  document.body.dataset.mood = name || 'none';
  $('face').textContent = name ? FACES[name] : FACES.Sleeping;
  $('moodName').textContent = name || 'Waiting for data';
  $('speech').textContent = name ? SPEECH[name] : 'The pet wakes up when the collector writes history.csv.';
  $('reason').textContent = m.reason;
  $('mini').textContent = h ? `CPU ${fmt(h.cpu, 0)}%  MEM ${fmt(h.mem, 0)}%  DISK ${fmt(h.disk, 0)} GB` : '';
}
function renderAlerts(alerts) {
  const ul = $('alerts');
  ul.replaceChildren();
  if (!alerts.length) { ul.append(el('li', 'empty', 'No alerts yet. All quiet.')); return; }
  for (const a of alerts.slice(-5).reverse()) {                 // newest first
    const li = el('li');
    li.append(el('span', `badge ${a.kind}`, a.kind === 'guard' ? 'GUARD ALERT' : a.kind === 'brain' ? 'BRAIN' : 'LOG'),
              el('time', '', a.when), el('span', 'msg', a.text));
    ul.append(li);
  }
}
function renderReport(rows, alerts) {
  const kpi = $('rkpi'), body = $('rbody');
  kpi.replaceChildren(); body.replaceChildren();
  if (!rows.length) { $('rmeta').textContent = 'No history yet. The report fills in once history.csv has data.'; return; }

  const end = rows[rows.length - 1].ts;
  const win = rows.filter(r => r.ts >= end - CFG.reportSecs);   // window ends at the newest sample
  const spanMin = (end - win[0].ts) / 60;
  $('rmeta').textContent = `${win.length} samples covering ${fmt(spanMin, 0)} min, ending ${new Date(end * 1000).toLocaleString()}`;

  let crossed = 0;
  for (const g of GAUGES) {
    const vals = win.map(r => r[g.key]);
    const st = { min: Math.min(...vals), max: Math.max(...vals), avg: vals.reduce((a, b) => a + b, 0) / vals.length };
    const noSensor = g.key === 'temp' && st.max === 0;
    const hit = !noSensor && g.bad(st[g.worst]);
    if (hit) crossed++;
    const tr = el('tr');
    const cell = (t, c) => tr.append(el('td', c, t));
    cell(g.key === 'extra' ? CFG.extraName : g.label);
    for (const k of ['min', 'avg', 'max']) cell(noSensor ? 'n/a' : fmt(st[k], g.d) + g.unit);
    cell(g.limit());
    cell(noSensor ? 'no sensor' : hit ? 'limit crossed' : 'ok', hit ? 'bad' : '');
    body.append(tr);
  }

  const inWin = alerts.filter(a => a.ts >= end - CFG.reportSecs);
  const guardN = inWin.filter(a => a.kind === 'guard').length, brainN = inWin.filter(a => a.kind === 'brain').length;
  const secRows = win.filter(r => r.sec > 0).length;
  let health = 'Healthy';
  if (crossed || brainN) health = 'Warning';
  if (secRows || guardN) health = 'Critical';
  const add = (label, value, cls) => { const k = el('div', 'kpi ' + (cls || '')); k.append(el('span', '', label), el('strong', '', value)); kpi.append(k); };
  add('Overall health', health, health);
  add('Total alerts', String(inWin.length));
  add('Guard / Brain', `${guardN} / ${brainN}`);
  add('Security samples', String(secRows));
}

/* ---------- 6. Polling loop ---------- */
async function get(name) {
  try {
    const r = await fetch('/data/' + name, { cache: 'no-store' });
    return r.ok ? await r.text() : '';
  } catch { return null; }                                      // null = server unreachable
}
function setStatus(text, bad) { const s = $('status'); s.textContent = text; s.classList.toggle('bad', bad); }

async function poll() {
  try {
    const t = await Promise.all(['history.csv', 'guard_events.csv', 'brain_prediction.csv', 'alerts.log'].map(get));
    if (t.every(x => x === null)) { setStatus('server unreachable, retrying…', true); return; }
    const rows = parseHistory(t[0] || ''), guard = parseGuard(t[1] || ''), brain = parseBrain(t[2] || ''), alerts = parseAlerts(t[3] || '');
    const h = rows.length ? rows[rows.length - 1] : null;
    renderMood(decideMood(rows, guard, brain), h);
    renderGauges(h);
    renderAlerts(alerts);
    renderReport(rows, alerts);
    setStatus('updated ' + new Date().toLocaleTimeString(), false);
  } catch (err) {
    console.error(err); setStatus('display error, retrying…', true);   // one bad cycle never stops the loop
  } finally {
    setTimeout(poll, CFG.pollMs);                                       // schedule next poll only after this one ends
  }
}

async function init() {
  buildGauges();
  $('print').addEventListener('click', () => window.print());
  try {
    const j = await (await fetch('/config.json', { cache: 'no-store' })).json();
    for (const k in j) if (k in CFG) CFG[k] = j[k];
  } catch { /* keep defaults */ }
  $('petName').textContent = CFG.petName;
  document.title = CFG.petName;
  poll();
}
init();
