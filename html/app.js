'use strict';

// In FiveM, callbacks POST to https://<resource>/<name>. In a plain browser there is no resource, so posts are recorded
// on window.__posts for the screenshot harness instead.
const RESOURCE = typeof GetParentResourceName === 'function' ? GetParentResourceName() : null;
if (!RESOURCE) window.__posts = [];

function post(name, data = {}) {
  if (!RESOURCE) {
    window.__posts.push({ name, data });
    return Promise.resolve({ ok: true });
  }
  return fetch(`https://${RESOURCE}/${name}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json; charset=UTF-8' },
    body: JSON.stringify(data),
  }).then((r) => r.json()).catch(() => ({ ok: false }));
}

const $ = (id) => document.getElementById(id);
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const num = (v, d = 0) => (Number.isFinite(Number(v)) && v !== null && v !== '' ? Number(v) : d);
const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
// Lua tables arrive as arrays, or as objects when sparse or empty.
const list = (v) => (Array.isArray(v) ? v : v && typeof v === 'object' ? Object.values(v) : []);
const money = (v) => `$${Math.round(num(v)).toLocaleString('en-US')}`;
const pad = (n) => String(n).padStart(2, '0');
function clock(ms) {
  const s = Math.max(0, Math.ceil(ms / 1000));
  const h = Math.floor(s / 3600);
  return h ? `${h}:${pad(Math.floor((s % 3600) / 60))}:${pad(s % 60)}` : `${pad(Math.floor(s / 60))}:${pad(s % 60)}`;
}
const show = (el, on) => el.classList.toggle('on', on);

const ICONS = new Set(['arrow', 'bolt', 'bonds', 'box', 'brake', 'cash', 'check', 'chip', 'clock', 'container', 'contraband',
  'crew', 'crosshair', 'diamond', 'dispatch', 'dot', 'escape', 'flame', 'gear', 'gold', 'info', 'lock', 'pin', 'search',
  'sell', 'shield', 'siren', 'train', 'warning', 'x']);
const ALIAS = {
  coins: 'gold', 'money-bill-wave': 'cash', 'money-bill': 'cash', 'hand-holding-dollar': 'cash', 'dollar-sign': 'cash',
  gem: 'diamond', diamonds: 'diamond', 'file-invoice-dollar': 'bonds', microchip: 'chip', electronics: 'chip',
  cubes: 'contraband', 'laptop-code': 'dispatch', laptop: 'dispatch', terminal: 'dispatch', hack: 'dispatch',
  hand: 'brake', 'magnifying-glass': 'search', inspect: 'search', cut: 'bolt', grinder: 'bolt', fire: 'flame',
  thermite: 'flame', 'door-open': 'container', open: 'container', breach: 'container', 'box-open': 'box',
  'boxes-stacked': 'box', crates: 'box', cargo: 'box', handshake: 'sell', buyer: 'sell', users: 'crew',
  'user-plus': 'crew', comments: 'crew', 'person-walking-arrow-right': 'escape', 'person-running': 'escape',
  'shield-halved': 'shield', guards: 'shield', security: 'shield', 'train-subway': 'train', intercept: 'crosshair',
  zone: 'crosshair', 'location-crosshairs': 'crosshair', 'location-dot': 'pin', 'triangle-exclamation': 'warning',
  danger: 'warning', 'circle-info': 'info', stopwatch: 'clock', timer: 'clock', police: 'siren', alarm: 'siren',
  play: 'arrow', loot: 'gold',
};
const KEYWORDS = [['gold', 'gold'], ['cash', 'cash'], ['money', 'cash'], ['diamond', 'diamond'], ['jewel', 'diamond'],
  ['necklace', 'diamond'], ['bond', 'bonds'], ['electr', 'chip'], ['chip', 'chip'], ['contraband', 'contraband'],
  ['coke', 'contraband'], ['thermite', 'flame'], ['grinder', 'bolt'], ['card', 'dispatch']];
function iconName(name) {
  const k = String(name ?? '').trim().toLowerCase().replace(/^fa-\w+\s+/, '').replace(/^fa-/, '');
  if (ICONS.has(k)) return k;
  if (ALIAS[k]) return ALIAS[k];
  const hit = KEYWORDS.find(([w]) => k.includes(w));
  return hit ? hit[1] : 'dot';
}
const icon = (name, style = '') => `<i class="i" style="--i:url(img/${iconName(name)}.svg)${style}"></i>`;

const ui = {
  cfg: { tracker: { anchor: 'top-right', offsetX: 1.6, offsetY: 3.2, scale: 1 }, safeZone: true, toasts: true },
  safeZone: 1,
  colours: {},
};
const root = $('root');
const dock = $('dock');

function place() {
  const t = ui.cfg.tracker;
  const margin = ui.cfg.safeZone ? ((1 - ui.safeZone) / 2) * 100 : 0;
  root.style.setProperty('--szx', `${margin}vw`);
  root.style.setProperty('--szy', `${margin}vh`);
  const a = String(t.anchor || 'top-right').toLowerCase();
  const v = a.includes('bottom') ? 'bottom' : a.includes('top') ? 'top' : 'middle';
  const h = a.includes('left') ? 'left' : a.includes('right') ? 'right' : 'center';
  const x = `${num(t.offsetX) + margin}vw`;
  const y = `${num(t.offsetY) + margin}vh`;
  const s = dock.style;
  const transform = [];
  s.top = s.bottom = s.left = s.right = '';
  if (v === 'middle') { s.top = '50%'; transform.push('translateY(-50%)'); } else s[v] = y;
  if (h === 'center') { s.left = '50%'; transform.push('translateX(-50%)'); } else s[h] = x;
  transform.push(`scale(${clamp(num(t.scale, 1), 0.5, 2)})`);
  s.transform = transform.join(' ');
  s.transformOrigin = `${h} ${v === 'middle' ? 'center' : v}`;
  dock.dataset.v = v;
  dock.dataset.h = h;
}

function onBoot(d) {
  const cfg = d.ui || {};
  ui.cfg = { ...ui.cfg, ...cfg, tracker: { ...ui.cfg.tracker, ...(cfg.tracker || {}) } };
  ui.safeZone = clamp(num(d.safeZone, 1), 0.8, 1);
  ui.colours = d.colours || {};
  place();
}

const onCinematic = (d) => root.classList.toggle('cine', !!d.on);

// Each panel that takes focus names the callback that releases it. Escape and the close buttons post it; a close sent by
// the client does not.
const PANELS = { hack: 'hack:cancel', buyer: 'buyer:cancel', admin: 'admin:close' };
const TEARDOWN = {};
const focus = [];

function openPanel(name) {
  if (!focus.includes(name)) focus.push(name);
  show($(name), true);
}
function closePanel(name, notify) {
  const i = focus.indexOf(name);
  if (i < 0) return;
  focus.splice(i, 1);
  show($(name), false);
  TEARDOWN[name]?.();
  if (notify) post(PANELS[name]);
}

const STAGES = {
  contract: { layout: 'compact', clock: 'clock' },
  hack: { layout: 'compact', clock: 'clock' },
  intercept: { layout: 'arriving', clock: 'clock' },
  chase: { layout: 'train', clock: 'clock' },
  braking: { layout: 'train', clock: 'clock' },
  stopped: { layout: 'train', clock: 'siren' },
  escape: { layout: 'compact', clock: 'siren' },
};
const STAGE_ORDER = Object.keys(STAGES);
const SECURITY = 'guards';
const CRITICAL_S = 30;
// Past these counts each tick or pip stands for a share of the total, so the row and the header keep their width.
const TICKS = 10;
const PIPS = 6;
const TRACK_W = 260;
const ENGINE_W = 60;
const BREACHED = new Set(['open']);
const GLYPH = {
  loot: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M0 19.5 2 12h7l2 7.5zm13 0 2-7.5h7l2 7.5zM6.5 10l2-7.5h7l2 7.5z"/></svg>',
  breach: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M1.5 4.5h21v15h-21zM5 8v8m14-8v8"/>
    <path class="tk-shackle-ic" d="M9.5 12V9a2.5 2.5 0 1 1 5 0v3" stroke-width="1.8"/><path d="M8 11h8v6H8z" fill="currentColor" stroke="none"/></svg>`,
  intercept: `<svg viewBox="0 0 24 24" fill="currentColor"><g fill="none" stroke="currentColor" stroke-width="2.2"><circle cx="12" cy="12" r="8"/>
    <path d="M0 12h7m10 0h7M12 0v7m0 10v7"/></g><circle cx="12" cy="12" r="2"/></svg>`,
};
const STAMP = '<svg class="tk-stamp" viewBox="0 0 24 24" aria-hidden="true"><rect x="2.4" y="2.4" width="19.2" height="19.2" rx="2.4" stroke-width="2"/><rect x="5" y="5" width="14" height="14" rx="1" stroke-width=".8"/><path d="M7.8 12.4l3 3.1 5.6-7" stroke-width="2.6"/></svg>';
const SHIELD = 'M7 1 13 3v4q0 4.7-6 8-6-3.3-6-8V3z';
const PIP = `<svg viewBox="0 0 14 16" fill="none" stroke="currentColor" stroke-width="1.5"><path d="${SHIELD}"/></svg>
  <svg class="fill" viewBox="0 0 14 16"><path d="${SHIELD}" fill="currentColor" stroke="currentColor" stroke-width="1.5"/><path d="m3.6 7.4 2.3 2.3 4.6-5" stroke="#14161c" stroke-width="1.8" fill="none"/></svg>`;
const SPOTS = { 1: [[10.5, 14]], 2: [[6.25, 14], [14.75, 14]] };
const PYRAMID = [[2, 14], [10.5, 14], [19, 14], [6.25, 8.5], [14.75, 8.5], [10.5, 3]];

const trackerEl = $('tracker');
const securityEl = $('tk-security');
const pipsEl = $('tk-pips');
const trainEl = $('tk-train');
const drawingEl = $('tk-drawing');
const consistEl = $('tk-consist');
const carsEl = $('tk-cars');
const markEl = $('tk-mark');
const clockEl = $('tk-clock');
const timeEl = $('tk-time');
const railEl = $('tk-rail');
const capEl = $('tk-cap');
const fuelEl = $('tk-fuel');
const footEl = $('tk-foot');

const blankTimer = () => ({ label: '', max: 0, deadline: 0, danger: false, tick: 0 });
const blankTracker = () => ({ stage: null, obj: new Map(), seq: 0, row: null, side: null, pips: null, units: new Map(), shape: '', cars: new Map(), timer: blankTimer() });
const TK = blankTracker();

function roll(el, text, dir) {
  [...text].forEach((ch, i) => {
    let cell = el.children[i];
    if (!cell) { cell = document.createElement('span'); cell.className = 'tk-cell'; el.append(cell); }
    const cur = cell.lastElementChild;
    if (cur && cur.textContent === ch) return;
    const d = document.createElement('span');
    d.textContent = ch;
    if (cur && dir) {
      cur.className = `out-${dir}`;
      cur.addEventListener('animationend', () => cur.remove(), { once: true });
      d.className = `in-${dir}`;
    } else if (cur) cur.remove();
    cell.append(d);
  });
  while (el.children.length > text.length) el.lastElementChild.remove();
}
const rollCount = (el, from, to) => roll(el, String(to), to > from ? 'up' : to < from ? 'dn' : null);
const marks = (have, need, cap = TICKS) => (need <= cap ? [have, need] : [Math.floor((have * cap) / need), cap]);

function light(list, from, on) {
  list.forEach((m, i) => {
    if (i < on && !m.classList.contains('on')) {
      m.classList.add('on', 'snap');
      m.style.setProperty('--d', `${Math.max(0, i - from) * 70}ms`);
    } else if (i >= on) m.classList.remove('on', 'snap');
  });
}

function syncObjectives(rows, advanced) {
  const next = new Map();
  for (const o of rows) {
    const id = String(o.id ?? o.label);
    const need = Math.max(0, num(o.need));
    const have = clamp(num(o.have), 0, need);
    const prev = TK.obj.get(id);
    const done = !!o.done;
    const phase = !prev ? (done ? 'retired' : 'open') : !done ? 'open' : prev.phase === 'open' ? 'done' : prev.phase;
    const seq = prev && have > prev.have ? ++TK.seq : prev?.seq ?? 0;
    const mark = o.mark && { car: num(o.mark.car), slot: num(o.mark.slot, 1) };
    next.set(id, { id, icon: o.icon, label: String(o.label ?? ''), hint: String(o.hint ?? ''), mark, have, need, from: prev ? prev.have : have, phase, seq });
  }
  // The objective on screen left with a forward stage change, so it was achieved.
  const shown = TK.row && TK.obj.get(TK.row.id);
  if (shown && !next.has(shown.id) && (shown.phase === 'done' || (advanced && shown.phase === 'open'))) {
    next.set(shown.id, { ...shown, have: shown.need, from: shown.have, phase: 'done', seq: shown.phase === 'done' ? shown.seq : ++TK.seq, gone: true });
  }
  TK.obj = next;
}

// The active objective is the one that last made progress, so the label follows what the crew just did.
function pick(except) {
  let best = null;
  for (const o of TK.obj.values()) {
    if (o === except || o.id === SECURITY || o.phase === 'retired' || (except && (o.gone || o.phase !== 'open'))) continue;
    if (!best || o.seq > best.seq) best = o;
  }
  return best;
}

const glyph = (o) => GLYPH[o.id] || icon(o.icon);

function newRow(o) {
  const el = document.createElement('div');
  el.className = 'tk-row enter';
  el.innerHTML = `<div class="tk-ic">${glyph(o)}</div>${STAMP}<div class="tk-lab"></div><div class="tk-hint"></div><div class="tk-ticks"></div>
    <div class="tk-num"><span class="tk-roll"></span><span class="tk-of"></span></div>`;
  el.addEventListener('animationend', (e) => {
    if (e.target !== el) return;
    if (e.animationName === 'tk-row-in') el.classList.remove('enter');
    if (e.animationName === 'tk-collapse' && TK.row?.el === el) retire(o.id);
  });
  roll(el.querySelector('.tk-roll'), String(o.from), null);
  footEl.prepend(el);
  return { id: o.id, el, ticks: [], n: 0, have: o.from, on: marks(o.from, o.need)[0] };
}

function paintRow(r, o) {
  const [on, n] = marks(o.have, o.need);
  const el = r.el;
  if (n !== r.n) {
    const box = el.querySelector('.tk-ticks');
    box.style.setProperty('--n', n);
    box.innerHTML = '<i></i>'.repeat(n);
    r.ticks = [...box.children];
    r.ticks.forEach((t, i) => t.classList.toggle('on', i < r.on));
    r.n = n;
  }
  light(r.ticks, r.on, on);
  el.classList.toggle('single', o.need <= 1);
  el.querySelector('.tk-lab').textContent = o.label;
  el.querySelector('.tk-hint').textContent = o.hint;
  rollCount(el.querySelector('.tk-roll'), r.have, o.have);
  el.querySelector('.tk-of').textContent = `/${o.need}`;
  if (o.phase === 'done') el.classList.add('done');
  r.have = o.have;
  r.on = on;
}

// An objective that reopened while its stamp played (more loot appeared) stays open and is picked again.
function retire(id) {
  const o = TK.obj.get(id);
  if (o?.gone) TK.obj.delete(id);
  else if (o?.phase === 'done') o.phase = 'retired';
  TK.row?.el.remove();
  TK.row = null;
  paintFoot();
  paintMark();
}

function paintFoot() {
  if (!TK.row?.el.classList.contains('done')) {
    const active = pick(null);
    if (TK.row && TK.row.id !== active?.id) { TK.row.el.remove(); TK.row = null; }
    if (active && !TK.row) TK.row = newRow(active);
    if (active) paintRow(TK.row, active);
  }
  const showing = TK.row && TK.obj.get(TK.row.id);
  const side = STAGES[TK.stage].layout === 'compact' ? null : pick(showing);
  if (TK.side && TK.side.id !== side?.id) { TK.side.el.remove(); TK.side = null; }
  if (!side) return;
  if (!TK.side) {
    const el = document.createElement('div');
    el.className = 'tk-side enter';
    el.innerHTML = `<div class="tk-ic">${glyph(side)}</div><div class="tk-num"><span class="tk-roll"></span><span class="tk-of"></span></div>`;
    roll(el.querySelector('.tk-roll'), String(side.from), null);
    footEl.append(el);
    TK.side = { id: side.id, el, have: side.from };
  }
  rollCount(TK.side.el.querySelector('.tk-roll'), TK.side.have, side.have);
  TK.side.el.querySelector('.tk-of').textContent = `/${side.need}`;
  TK.side.have = side.have;
}

function paintSecurity() {
  const o = TK.obj.get(SECURITY);
  securityEl.hidden = !o;
  if (!o) { TK.pips = null; return; }
  const [on, n] = marks(o.have, o.need, PIPS);
  if (!TK.pips || TK.pips.n !== n) {
    pipsEl.innerHTML = `<span class="tk-pip">${PIP}</span>`.repeat(n);
    TK.pips = { n, on, have: o.have, list: [...pipsEl.children] };
    TK.pips.list.forEach((p, i) => p.classList.toggle('on', i < on));
  }
  light(TK.pips.list, TK.pips.on, on);
  rollCount(securityEl.querySelector('.tk-roll'), TK.pips.have, o.have);
  securityEl.querySelector('.tk-of').textContent = `/${o.need}`;
  securityEl.classList.toggle('resolved', o.need > 0 && o.have >= o.need);
  TK.pips.on = on;
  TK.pips.have = o.have;
}

// Empty carriages share what the loaded ones leave of the track, so the usual train fills it exactly.
function buildConsist(cars, units) {
  const byCar = new Map();
  for (const u of units) {
    if (u.car >= 1 && u.car <= cars) byCar.set(u.car, [...(byCar.get(u.car) || []), u]);
  }
  const loadedW = (n) => 6 + 34 * n;
  let loaded = 0;
  for (const list of byCar.values()) loaded += loadedW(list.length);
  const empties = cars - byCar.size;
  const emptyW = empties ? clamp((TRACK_W - ENGINE_W - loaded) / empties, 26, 40) : 0;
  let x = ENGINE_W;
  let html = '';
  TK.cars = new Map();
  for (let car = 1; car <= cars; car++) {
    const list = (byCar.get(car) || []).sort((a, b) => a.slot - b.slot);
    const w = list.length ? loadedW(list.length) : emptyW;
    TK.cars.set(car, { x, w, slots: list.map((u) => u.slot) });
    html += `<g transform="translate(${x} 0)"><path class="tk-hitch" d="M-2 35h4m${w - 4} 0h4"/><path class="tk-deck" d="M1 32h${w - 2}v4H1z"/>
      <path class="tk-seam" d="M4 34h${w - 8}"/><path class="tk-deck" d="M${w / 2 - 9} 36h18l-2 2H${w / 2 - 7}z"/>
      <use href="#tk-bogie" x="3" y="36"/><use href="#tk-bogie" x="${w - 14}" y="36"/>
      ${list.map((u, i) => `<g class="tk-unit" data-key="${u.key}" transform="translate(${6 + 34 * i} 10)"></g>`).join('')}</g>`;
    x += w;
  }
  carsEl.innerHTML = html;
  drawingEl.setAttribute('viewBox', `0 -4 ${Math.max(TRACK_W, x)} 48`);
}

function paintUnit(g, u, prev) {
  const open = BREACHED.has(u.state);
  const shown = Math.min(u.total, PYRAMID.length);
  const filled = (t) => (u.total <= PYRAMID.length ? t : Math.floor((t * PYRAMID.length) / u.total));
  const spots = SPOTS[shown] || PYRAMID.slice(0, shown);
  const now = filled(u.taken);
  const before = prev ? filled(Math.min(prev.taken, u.taken)) : now;
  const emptied = u.total > 0 && u.taken >= u.total;
  const emptying = emptied && prev && prev.taken < u.taken;
  g.setAttribute('class', ['tk-unit', open ? 'breached' : 'sealed', u.state === 'burning' && 'burning',
    prev && open && !BREACHED.has(prev.state) && 'breaching', prev && !prev.total && u.total && 'reveal', emptying && 'collected']
    .filter(Boolean).join(' '));
  const bars = spots.slice(0, now).map(([x, y], i) => `<use href="#tk-ingot" x="${x}" y="${y}" class="tk-bar ${i >= before ? 'falling' : ''}"
    style="--d:${0.15 + (i - before) * 0.12}s"/>`).join('');
  g.innerHTML = `<path class="tk-box" d="M0 0h28v21H0z"/><path class="tk-hold" d="M1.5 2h25v17h-25z"/>
    ${spots.map(([x, y]) => `<path class="tk-slot" d="M${x} ${y + 4} ${x + 1.25} ${y}h4.5l1.25 4z"/>`).join('')}
    ${emptied && !emptying ? '' : `<g class="tk-bullion">${bars}</g>`}
    ${emptied ? '<path class="tk-tick" d="m7.5 10.5 4.4 4.4L21 5.8"/>' : ''}
    <g transform="translate(0 1.5)"><g class="tk-door"><use href="#tk-door"/></g><g class="tk-door right"><use href="#tk-door" transform="translate(28 0) scale(-1 1)"/></g></g>
    ${open || u.state === 'cut' ? '' : `<rect class="tk-plate" x="8" y="4.5" width="12" height="12.5"/><path class="tk-shackle" d="M11.5 10V8a2.5 2.5 0 0 1 5 0v2"/>
      <rect class="tk-lock" x="10" y="9.5" width="8" height="6"/><path class="tk-key" d="M14 11v3"/>`}`;
}

function paintConsist(c) {
  const units = c ? list(c.units).map((u) => ({
    key: `c${num(u.car)}s${num(u.slot)}`, car: num(u.car), slot: num(u.slot), state: String(u.state ?? 'sealed'),
    taken: Math.max(0, num(u.taken)), total: Math.max(0, num(u.total)),
  })) : [];
  const drawn = STAGES[TK.stage].layout !== 'compact' && !!c;
  trainEl.hidden = !drawn;
  if (!drawn) return;
  const cars = clamp(Math.round(num(c.cars)), 0, 16);
  const shape = `${cars}:${units.map((u) => u.key).join(',')}`;
  const fresh = shape !== TK.shape;
  if (fresh) { buildConsist(cars, units); TK.shape = shape; TK.units = new Map(); }
  for (const u of units) {
    const prev = TK.units.get(u.key);
    const g = carsEl.querySelector(`[data-key="${u.key}"]`);
    if (g && (!prev || prev.state !== u.state || prev.taken !== u.taken || prev.total !== u.total)) paintUnit(g, u, prev);
    TK.units.set(u.key, u);
  }
}

// Points at the carriage end the labelled objective names: above its container when one is drawn there, else above
// that half of the deck.
function paintMark() {
  const o = TK.row && TK.obj.get(TK.row.id);
  const car = o?.mark && !trainEl.hidden && o.phase === 'open' && TK.cars.get(o.mark.car);
  markEl.toggleAttribute('hidden', !car);
  if (!car) return;
  const i = car.slots.indexOf(o.mark.slot);
  const [x, y] = i >= 0 ? [car.x + 20 + 34 * i, 9] : [car.x + car.w * (o.mark.slot === 1 ? 0.3 : 0.7), 30];
  markEl.setAttribute('transform', `translate(${x} ${y})`);
}

// Restarting with a negative delay keeps a countdown animation continuous across resyncs.
function restart(el) {
  el.style.animation = 'none';
  void el.getBoundingClientRect();
  el.style.animation = '';
}

function tickClock(dir) {
  const T = TK.timer;
  const left = Math.max(0, T.deadline - performance.now());
  const s = Math.ceil(left / 1000);
  roll(timeEl, clock(left), dir);
  trackerEl.classList.toggle('crit', T.danger && s <= CRITICAL_S);
  if (s > 0) T.tick = setTimeout(() => tickClock('dn'), left - (s - 1) * 1000 + 20);
}

function setTimer(t) {
  const T = TK.timer;
  clearTimeout(T.tick);
  const on = !!t && t.ms != null;
  clockEl.hidden = !on;
  railEl.classList.toggle('idle', !on);
  capEl.textContent = on ? String(t.label ?? '') : '';
  // The arrival countdown is the intercept stage's only timer that is not a deadline.
  trackerEl.classList.toggle('coasting', on && TK.stage === 'intercept' && !t.danger);
  if (!on) { TK.timer = blankTimer(); trackerEl.classList.remove('crit'); return; }
  const ms = Math.max(0, num(t.ms));
  const label = String(t.label ?? '');
  const fresh = label !== T.label;
  if (fresh || ms > T.max) T.max = ms;
  T.label = label;
  T.deadline = performance.now() + ms;
  T.danger = !!t.danger;
  clockEl.setAttribute('aria-label', label);
  trackerEl.style.setProperty('--total', `${Math.max(1, T.max)}ms`);
  trackerEl.style.setProperty('--elapsed', `${ms - T.max}ms`);
  restart(fuelEl);
  restart(consistEl);
  tickClock(fresh ? null : 'dn');
}

function resetTracker() {
  clearTimeout(TK.timer.tick);
  Object.assign(TK, blankTracker());
}

function onTracker(d) {
  trackerEl.classList.toggle('off', d.visible === false);
  if (d.visible === false) { resetTracker(); return; }
  if (!TK.stage) { footEl.replaceChildren(); carsEl.replaceChildren(); timeEl.replaceChildren(); }
  const stage = STAGES[d.stage] ? d.stage : 'contract';
  const advanced = !!TK.stage && STAGE_ORDER.indexOf(stage) > STAGE_ORDER.indexOf(TK.stage);
  TK.stage = stage;
  trackerEl.dataset.layout = STAGES[stage].layout;
  clockEl.dataset.icon = STAGES[stage].clock;
  $('tk-title').textContent = d.title || 'TRAIN HEIST';
  syncObjectives(list(d.objectives), advanced);
  paintSecurity();
  paintFoot();
  paintConsist(d.consist);
  paintMark();
  setTimer(d.timer);
}

const toastsEl = $('toasts');
const TOAST_ICON = { loot: 'gold', info: 'info', danger: 'warning' };

function onToast(d) {
  if (ui.cfg.toasts === false) return;
  const kind = TOAST_ICON[d.kind] ? d.kind : 'info';
  const value = d.value == null || d.value === '' ? '' : typeof d.value === 'number' ? d.value.toLocaleString('en-US') : d.value;
  const el = document.createElement('div');
  el.className = `toast ${kind}`;
  el.innerHTML = `<div class="tile">${icon(d.icon || TOAST_ICON[kind])}</div>
    <div><div class="tt">${esc(d.title)}</div>${d.text ? `<div class="tx">${esc(d.text)}</div>` : ''}</div>
    ${value === '' ? '<div></div>' : `<div class="val num">${esc(value)}</div>`}`;
  toastsEl.prepend(el);
  while (toastsEl.children.length > 4) toastsEl.lastElementChild.remove();
  setTimeout(() => { el.classList.add('out'); setTimeout(() => el.remove(), 380); }, 5200);
}

const introEl = $('intro');
let introHide = 0;

function onIntro(d) {
  const lines = list(d.lines);
  introEl.innerHTML = `${d.subtitle ? `<div class="sec in-sub">${esc(d.subtitle)}</div>` : ''}
    <div class="h1 in-title">${esc(d.title)}</div><div class="in-rule"></div>
    <ul class="in-lines">${lines.map((l, i) => `<li style="animation-delay:${0.45 + i * 0.15}s">${esc(l)}</li>`).join('')}</ul>`;
  introEl.classList.remove('on');
  void introEl.offsetWidth;
  show(introEl, true);
  clearTimeout(introHide);
  introHide = setTimeout(() => show(introEl, false), 5000 + lines.length * 900);
}

const SWATCH = { red: '#A3322A', green: '#4E6B3A', orange: '#C2682B', blue: '#2F5584' };
function colour(v) {
  const name = typeof v === 'number' ? ui.colours[v] ?? ui.colours[String(v)] : v;
  return { name: String(name ?? 'Unknown'), hex: SWATCH[String(name).toLowerCase()] || '#5D6271' };
}
const END = { front: 'Front', rear: 'Rear' };
const UNIT_STATE = { sealed: ['Sealed', 'muted'], burning: ['Burning', 'red'], cut: ['Lock cut', 'gold'], open: ['Open', 'gold'] };
const tierText = (tier) => (tier === 'high' ? 'Thermite only' : tier === 'standard' ? 'Standard lock' : null);

const cargoEl = $('cargo');
let cargoHide = 0;

function onCargo(d) {
  clearTimeout(cargoHide);
  if (!d.open) { show(cargoEl, false); return; }
  const c = d.card || {};
  const col = colour(c.colour);
  const [stateText, stateTone] = UNIT_STATE[c.state] || ['Unknown', 'muted'];
  const tier = tierText(c.tier);
  cargoEl.innerHTML = `<div class="card">
    <div class="cg-head"><div><div class="sec">Container</div><div class="cg-code">${esc(c.code || 'UNMARKED')}</div></div>
      <span class="chip ${stateTone}">${esc(stateText)}</span></div>
    <div class="cg-grid">
      <div><div class="sec">Position</div><div class="v"><span class="ic">${icon('train')}</span>Car ${esc(pad(num(c.car)))} · ${esc(END[c['end']] || '?')}</div></div>
      <div><div class="sec">Colour</div><div class="v"><span class="ic" style="background:${col.hex}"></span>${esc(col.name)}</div></div>
      <div><div class="sec">Cargo</div><div class="v ${c.cargo ? '' : 'dim'}"><span class="ic">${icon('box')}</span>${esc(c.cargo || 'Unverified')}</div></div>
      <div><div class="sec">Security</div><div class="v ${tier ? '' : 'dim'}"><span class="ic">${icon('lock')}</span>${esc(tier || 'Unknown')}</div></div>
    </div></div>`;
  cargoEl.classList.remove('on');
  void cargoEl.offsetWidth;
  show(cargoEl, true);
  cargoHide = setTimeout(() => show(cargoEl, false), 7000);
}

const COMPASS = { north: 0, northeast: 45, east: 90, southeast: 135, south: 180, southwest: 225, west: 270, northwest: 315 };
const manifestEl = $('manifest');
const TB = { tick: 0, deadline: 0 };

function tabletClock() {
  const el = $('tb-eta');
  if (el) el.querySelector('.num').textContent = clock(TB.deadline - performance.now());
}

// Sets, moves or removes the countdown on the open tablet. The client sends it again with every crew view.
function tabletTimer(t) {
  clearInterval(TB.tick);
  let el = $('tb-eta');
  if (!(t && t.ms != null)) { if (el) el.remove(); return; }
  if (!el) {
    const head = manifestEl.querySelector('.tb-head');
    if (!head) return;
    head.insertAdjacentHTML('beforeend', '<div class="tb-eta" id="tb-eta"><div class="sec"></div><span class="num"></span></div>');
    el = $('tb-eta');
  }
  el.classList.toggle('danger', !!t.danger);
  el.querySelector('.sec').textContent = t.label || 'ETA';
  TB.deadline = performance.now() + Math.max(0, num(t.ms));
  tabletClock();
  TB.tick = setInterval(tabletClock, 250);
}

// The manifest is read on the tablet the player holds. It takes no focus: the client puts the tablet away.
function onManifest(d) {
  clearInterval(TB.tick);
  if (!d.open) { show(manifestEl, false); return; }
  const m = d.manifest || {};
  const t = d.timer;
  const flagged = list(m.flagged);
  const cars = clamp(Math.max(num(m.cars), ...flagged.map((f) => num(f.car))), 0, 16);
  const dirKey = String(m.direction ?? '').toLowerCase().replace(/bound$/, '').replace(/[\s-]/g, '');
  const deg = COMPASS[dirKey] ?? 0;
  const slots = new Map(flagged.map((f) => [`${num(f.car)}:${f['end']}`, f]));
  const slot = (car, end) => {
    const f = slots.get(`${car}:${end}`);
    return f ? `<div class="slot ${f.highValue ? 'hv' : ''}" style="background:${colour(f.colour).hex}"></div>` : '<div class="slot"></div>';
  };
  const consist = `<div class="consist"><div class="car eng"><div class="body"></div><div class="sec cn-no">ENG</div></div>
    ${Array.from({ length: cars }, (_, i) => i + 1).map((n) => `<div class="car ${flagged.some((f) => num(f.car) === n) ? 'flag' : ''}">
      <div class="body">${slot(n, 'front')}${slot(n, 'rear')}</div><div class="sec cn-no">${pad(n)}</div></div>`).join('')}</div>`;
  const rows = flagged.map((f, i) => {
    const col = colour(f.colour);
    return `<div class="cn ${f.highValue ? 'hv' : ''}" style="animation-delay:${0.35 + i * 0.12}s"><div class="sw" style="background:${col.hex}"></div>
      <div><div class="code"><span>${esc(f.code)}</span>${f.highValue ? `<span class="chip gold"><span class="ic">${icon('diamond')}</span>High value</span>` : ''}</div>
      <div class="meta">CAR <b class="num">${esc(pad(num(f.car)))}</b> &nbsp;·&nbsp; ${esc((END[f['end']] || '').toUpperCase())} &nbsp;·&nbsp; <b>${esc(col.name)}</b></div></div>
      <div class="right"><div class="c">${esc(f.cargo || 'Unlisted')}</div><div class="w ${f.tier === 'high' ? 'hi' : ''}">${esc(tierText(f.tier) || '')}</div></div></div>`;
  }).join('');
  manifestEl.innerHTML = `<div class="tablet"><div class="tb-screen">
    <div class="tb-bar"><span><i></i>LS Rail dispatch &nbsp;/&nbsp; manifest</span><span class="num">${esc(m.shipment || '')}</span></div>
    <div class="tb-head"><div><div class="sec">Freight service</div><div class="h1">${esc(m.code || 'FREIGHT')}</div></div></div>
    <div class="tb-meta">
      <div><div class="sec">Route</div><div class="v wrap"><span class="ic">${icon('pin')}</span>${esc(m.area || 'Unknown')}${m.approx ? ` <small>±${esc(num(m.approx))} m</small>` : ''}</div></div>
      <div><div class="sec">Heading</div><div class="v"><span class="ic">${icon('arrow', `;transform:rotate(${deg}deg)`)}</span>${esc(m.direction || '—')}</div></div>
      <div><div class="sec">Speed</div><div class="v"><span class="num">${esc(num(m.speedMph))}</span> <small>mph</small></div></div>
    </div>
    ${consist}
    <div class="cn-list"><div class="sec">Flagged containers <span class="of">${flagged.length} of ${cars} cars</span></div>
      ${rows || '<div class="cn-none">No containers flagged on this run.</div>'}</div>
    <div class="tb-foot"><span>${cars} cars behind the engine</span><span><span class="kbd">ESC</span><span class="kbd">BACKSPACE</span><b>Put away</b></span></div>
  </div></div>`;
  tabletTimer(t);
  void manifestEl.offsetWidth;
  show(manifestEl, true);
}

const N = 1, E = 2, S = 4, W = 8;
const MASK = { straight: N | S, corner: N | E, tee: N | E | S, cross: N | E | S | W, empty: 0 };
const STEPS = [[N, -1, 0], [E, 0, 1], [S, 1, 0], [W, 0, -1]];
const turn = (m, k) => { for (let i = 0; i < ((k % 4) + 4) % 4; i++) m = ((m << 1) | (m >> 3)) & 15; return m; };
const opposite = (d) => ((d << 2) | (d >> 2)) & 15;
const ARM = { [N]: [50, 50, 50, 0], [E]: [50, 50, 100, 50], [S]: [50, 50, 50, 100], [W]: [50, 50, 0, 50] };

const hackEl = $('hack');
const H = { n: 0, tiles: [], src: 0, dst: 0, cur: [0, 0], state: 'idle', total: 0, deadline: 0, tick: 0, gen: 0, timedOut: false, freight: '' };

// JS mirror of hackpuzzle.verify: flood from the source cell entered from the west, every step connected on both
// sides; solved when the target cell is reached and is open to the east.
function hackFlow() {
  const { n, tiles } = H;
  const mask = (r, c) => turn(tiles[r * n + c].base, tiles[r * n + c].rot);
  const on = new Set();
  if (mask(H.src, 0) & W) {
    const queue = [[H.src, 0]];
    on.add(H.src * n);
    while (queue.length) {
      const [r, c] = queue.shift();
      const m = mask(r, c);
      for (const [d, dr, dc] of STEPS) {
        const r2 = r + dr, c2 = c + dc;
        if (!(m & d) || r2 < 0 || c2 < 0 || r2 >= n || c2 >= n || on.has(r2 * n + c2)) continue;
        if (mask(r2, c2) & opposite(d)) { on.add(r2 * n + c2); queue.push([r2, c2]); }
      }
    }
  }
  return { on, solved: on.has(H.dst * n + n - 1) && !!(mask(H.dst, n - 1) & E) };
}

function tileSvg(t) {
  const arms = [N, E, S, W].filter((d) => t.base & d).map((d) => ARM[d]);
  const lines = (cls) => arms.map(([a, b, c, d]) => `<line class="${cls}" x1="${a}" y1="${b}" x2="${c}" y2="${d}"/>`).join('');
  const hub = t.base ? '<rect class="hub" x="46" y="46" width="8" height="8"/>' : '';
  return `<svg viewBox="0 0 100 100"><g class="rg" style="transform:rotate(${t.turns * 90}deg)">${lines('bed')}${lines('slp')}${lines('core')}${hub}</g></svg>`;
}

function hackOpen(d) {
  const p = d.puzzle || {};
  const n = clamp(Math.round(num(p.size, 5)), 2, 9);
  const raw = list(p.tiles);
  H.n = n;
  H.tiles = Array.from({ length: n * n }, (_, i) => {
    const kind = MASK[raw[i]?.kind] === undefined ? 'empty' : raw[i].kind;
    const rot = ((Math.round(num(raw[i]?.rot)) % 4) + 4) % 4;
    return { base: MASK[kind], rot, turns: rot };
  });
  // Puzzle rows are 1-based (Lua), matching "enters column 1 ... leaves column n".
  H.src = clamp(num(p.source?.row, 1) - 1, 0, n - 1);
  H.dst = clamp(num(p.target?.row, 1) - 1, 0, n - 1);
  H.cur = [H.src, 0];
  H.state = 'play';
  H.timedOut = false;
  H.gen++;
  H.freight = String(d.freight || 'Freight');
  H.total = Math.max(1, num(p.seconds, 45)) * 1000;
  H.deadline = performance.now() + H.total;
  const ts = Math.min(8.4, 46 / n);
  let cells = '';
  for (let r = 0; r < n; r++) {
    cells += r === H.src ? `<div class="hk-end src"><span>Dispatch<br>line</span><div class="ei">${icon('dispatch')}</div><div class="stub"></div></div>` : '<div></div>';
    for (let c = 0; c < n; c++) cells += `<button class="hk-tile" data-r="${r}" data-c="${c}">${tileSvg(H.tiles[r * n + c])}</button>`;
    cells += r === H.dst ? `<div class="hk-end dst"><div class="stub"></div><div class="ei">${icon('train')}</div><span>${esc(H.freight)}</span></div>` : '<div></div>';
  }
  hackEl.innerHTML = `<div class="term" id="hk-term">
    <div class="term-head"><div><div class="sec">LS Rail dispatch &nbsp;/&nbsp; ${esc(d.terminal || 'Junction terminal')}</div><div class="h1">Signal routing</div></div>
      <div class="clock" id="hk-clock"><div class="sec">Trace in</div><span class="num"></span></div></div>
    <div class="bar tbar" id="hk-bar"><b></b></div>
    <div class="hk-body">
      <div class="hk-grid" style="--ts:${ts}rem;grid-template-columns:10rem repeat(${n},var(--ts)) 10rem">${cells}</div>
      <div class="side-col">
        <p>Rotate track sections to route the <b>dispatch line</b> onto <b>${esc(H.freight)}</b> before the trace completes.</p>
        <div class="keys"><span class="kbd">LMB / SPACE</span>Rotate clockwise<span class="kbd">RMB / Q</span>Rotate back<span class="kbd">ARROWS</span>Move cursor<span class="kbd">ESC</span>Abort</div>
        <div class="status"><span>Live segments <span class="num" id="hk-live"></span></span><span>Grid <span class="num">${n}×${n}</span></span></div>
      </div>
    </div><div id="hk-result"></div></div>`;
  openPanel('hack');
  hackClock();
  hackUpdate();
  clearInterval(H.tick);
  H.tick = setInterval(hackClock, 100);
}

function hackClock() {
  const left = Math.max(0, H.deadline - performance.now());
  const low = left <= 10000;
  $('hk-clock').querySelector('.num').textContent = clock(left);
  $('hk-clock').classList.toggle('danger', low);
  $('hk-bar').classList.toggle('danger', low);
  $('hk-bar').firstChild.style.setProperty('--p', `${(left / H.total) * 100}%`);
  if (left <= 0 && H.state === 'play') { H.timedOut = true; hackSubmit(); }
}

function hackUpdate() {
  const { on, solved } = hackFlow();
  for (const b of hackEl.querySelectorAll('.hk-tile')) {
    const r = Number(b.dataset.r), c = Number(b.dataset.c);
    b.classList.toggle('on', on.has(r * H.n + c));
    b.classList.toggle('cur', H.cur[0] === r && H.cur[1] === c);
  }
  hackEl.querySelector('.hk-end.dst').classList.toggle('on', solved);
  $('hk-live').textContent = on.size;
  if (solved && H.state === 'play') hackSubmit();
}

const RESULT = {
  wait: ['wait', 'check', 'Route locked', 'Confirming the route with dispatch.'],
  solved: ['', 'check', 'Route locked', 'Dispatch accepted the route.'],
  failed: ['fail', 'x', 'Route rejected', 'Dispatch flagged the terminal.'],
  timeout: ['fail', 'x', 'Trace complete', 'Dispatch traced the terminal.'],
};
function hackResult(key) {
  const [cls, glyph, title, text] = RESULT[key];
  $('hk-result').innerHTML = `<div class="result ${cls}"><div class="ri">${icon(glyph)}</div><div><div class="h1">${title}</div><p>${text}</p></div></div>`;
}

// The server verifies; a timed-out board is submitted as it stands so the timeout costs an attempt.
function hackSubmit() {
  H.state = 'wait';
  clearInterval(H.tick);
  $('hk-term').classList.add(H.timedOut ? 'lost' : 'won');
  hackResult(H.timedOut ? 'timeout' : 'wait');
  post('hack:submit', { rotations: H.tiles.map((t) => t.rot) });
}

function hackClose(d) {
  if (!focus.includes('hack')) return;
  const result = d.result;
  if (result !== 'solved' && result !== 'failed') { closePanel('hack', false); return; }
  H.state = 'done';
  clearInterval(H.tick);
  const term = $('hk-term');
  term.classList.toggle('won', result === 'solved');
  term.classList.toggle('lost', result === 'failed');
  hackResult(result === 'solved' ? 'solved' : H.timedOut ? 'timeout' : 'failed');
  const gen = H.gen;
  setTimeout(() => { if (H.gen === gen) closePanel('hack', false); }, result === 'solved' ? 1500 : 1900);
}

function hackRotate(r, c, dir) {
  if (H.state !== 'play') return;
  const t = H.tiles[r * H.n + c];
  t.rot = (t.rot + dir + 4) % 4;
  t.turns += dir;
  hackEl.querySelector(`.hk-tile[data-r="${r}"][data-c="${c}"] .rg`).style.transform = `rotate(${t.turns * 90}deg)`;
  H.cur = [r, c];
  hackUpdate();
}

const MOVE = { ArrowUp: [-1, 0], ArrowDown: [1, 0], ArrowLeft: [0, -1], ArrowRight: [0, 1] };
function hackKey(e) {
  if (H.state !== 'play') return;
  const mv = MOVE[e.key];
  if (mv) {
    H.cur = [clamp(H.cur[0] + mv[0], 0, H.n - 1), clamp(H.cur[1] + mv[1], 0, H.n - 1)];
    hackUpdate();
  } else if (e.key === ' ') hackRotate(H.cur[0], H.cur[1], 1);
  else if (e.key === 'q' || e.key === 'Q') hackRotate(H.cur[0], H.cur[1], -1);
  else return;
  e.preventDefault();
}

hackEl.addEventListener('click', (e) => {
  const t = e.target.closest('.hk-tile');
  if (t) hackRotate(Number(t.dataset.r), Number(t.dataset.c), 1);
});
hackEl.addEventListener('contextmenu', (e) => {
  const t = e.target.closest('.hk-tile');
  if (t) hackRotate(Number(t.dataset.r), Number(t.dataset.c), -1);
});
TEARDOWN.hack = () => { clearInterval(H.tick); H.state = 'idle'; H.gen++; };

const buyerEl = $('buyer');

function buyerOpen(d) {
  const lines = list(d.lines);
  const total = num(d.total, lines.reduce((s, l) => s + num(l.count) * num(l.price), 0));
  const rows = lines.map((l) => `<div class="by-row"><div class="ic">${icon(l.item)}</div><div class="lb">${esc(l.label || l.item)}</div>
    <div class="ct num"><span class="of">×</span>${esc(num(l.count))}</div>
    <div class="pr num">${money(num(l.count) * num(l.price))}<small>${money(l.price)} each</small></div></div>`).join('');
  buyerEl.innerHTML = `<div class="term by">
    <div class="term-head"><div><div class="sec">Black market</div><div class="h1">${esc(d.buyer || 'Buyer')}</div></div></div>
    <div class="by-table"><div class="by-row head"><div></div><div class="sec">Goods</div><div class="sec" style="text-align:right">Qty</div><div class="sec" style="text-align:right">Offer</div></div>
      ${rows || '<div class="sm-none" style="padding:1rem 0">Nothing the buyer wants.</div>'}</div>
    <div class="by-total"><div class="sec">Total offer</div><span class="num">${money(total)}</span></div>
    <div class="by-actions"><button class="btn" data-close="buyer"><span class="kbd">ESC</span>Walk away</button>
      <button class="btn primary" id="by-ok" ${lines.length ? '' : 'disabled'}><span class="kbd">ENTER</span>Sell</button></div></div>`;
  openPanel('buyer');
}
function buyerConfirm() {
  if ($('by-ok').disabled) return;
  closePanel('buyer', false);
  post('buyer:confirm');
}
buyerEl.addEventListener('click', (e) => { if (e.target.closest('#by-ok')) buyerConfirm(); });

const OUTCOME = {
  sold: ['Haul sold', ''], escaped: ['Escaped', ''], failed_hack: ['Hack failed', 'fail'], missed_train: ['Train missed', 'fail'],
  wiped: ['Crew down', 'fail'], timeout: ['Out of time', 'fail'], abandoned: ['Job abandoned', 'neutral'],
  system: ['Job called off', 'neutral'], admin_reset: ['Reset', 'neutral'],
};
const summaryEl = $('summary');
let summaryHide = 0;

function onSummary(d) {
  const [label, tone] = OUTCOME[d.outcome] || ['Job over', 'neutral'];
  const haul = list(d.haul);
  summaryEl.className = `layer hud summary ${tone}`;
  summaryEl.innerHTML = `<div class="card">
    <div class="sec sm-out">${esc(label)}</div><div class="h1 sm-title">${esc(d.title || 'Train heist')}</div>
    <div class="sm-stats"><div><div class="sec">Paid out</div><span class="num ${num(d.paid) > 0 ? 'paid' : ''}">${money(d.paid)}</span></div>
      <div><div class="sec">Duration</div><span class="num">${clock(num(d.durationMs))}</span></div></div>
    <div class="sm-haul"><div class="sec">Haul</div>
      ${haul.map((h) => `<div class="sm-item"><span>${esc(h.label)}</span><span class="num">×${esc(num(h.count))}</span></div>`).join('') || '<div class="sm-none">Nothing taken.</div>'}</div>
  </div>`;
  void summaryEl.offsetWidth;
  show(summaryEl, true);
  clearTimeout(summaryHide);
  summaryHide = setTimeout(() => show(summaryEl, false), 14000);
}

// Forms are generated from commands[].params: { name, label|help, type = number|string|select|bool, options, default,
// optional, min, max, step }. admin:run sends args keyed by param name.
const adminEl = $('admin');
const A = { commands: [], sel: null, formFor: null, snapshot: {} };
const TYPES = new Set(['number', 'string', 'select', 'bool']);

function parseParam(p) {
  return {
    name: String(p.name),
    label: String(p.label || p.help || p.name),
    type: TYPES.has(p.type) ? p.type : 'string',
    options: list(p.options).map((o) => (o && typeof o === 'object'
      ? { value: String(o.value ?? o.label), label: String(o.label ?? o.value) }
      : { value: String(o), label: String(o) })),
    def: p.default,
    optional: !!p.optional,
    min: p.min, max: p.max, step: p.step,
  };
}

function adminOpen(d) {
  A.commands = list(d.commands).map((c) => ({
    name: String(c.name), label: String(c.label || c.name), group: String(c.group || 'Commands'), params: list(c.params).map(parseParam),
  }));
  A.snapshot = d.snapshot || {};
  if (!A.commands.some((c) => c.name === A.sel)) A.sel = A.commands[0]?.name ?? null;
  if (!focus.includes('admin')) {
    A.formFor = null;
    adminEl.innerHTML = `<div class="term ad">
      <div class="term-head"><div><div class="sec">spacex-train-heist &nbsp;/&nbsp; recording</div><div class="h1">Heist console</div></div>
        <button class="btn" data-close="admin"><span class="kbd">ESC</span>Close</button></div>
      <div class="ad-body"><div class="ad-col" id="ad-list"></div><div class="ad-form" id="ad-form"></div><div class="ad-col ad-snap" id="ad-snap"></div></div></div>`;
  }
  adminList();
  adminForm();
  adminSnapshot();
  openPanel('admin');
}

function adminList() {
  const groups = new Map();
  for (const c of A.commands) groups.set(c.group, [...(groups.get(c.group) || []), c]);
  $('ad-list').innerHTML = [...groups].map(([g, cmds]) => `<div class="ad-group"><div class="sec">${esc(g)}</div>
    ${cmds.map((c) => `<button class="ad-cmd ${c.name === A.sel ? 'sel' : ''}" data-cmd="${esc(c.name)}">${esc(c.label)}<small>/${esc(c.name)}</small></button>`).join('')}</div>`).join('')
    || '<div class="ad-none">No commands registered.</div>';
}

function field(p) {
  const hint = p.optional ? 'optional' : p.type;
  let input;
  if (p.type === 'bool') {
    const on = p.def === true || p.def === 'true';
    input = `<div class="seg" data-v="${on}"><button data-b="true" class="${on ? 'on' : ''}">On</button><button data-b="false" class="${on ? '' : 'on'}">Off</button></div>`;
  } else if (p.type === 'select') {
    const def = p.def == null ? null : String(p.def);
    input = `<select>${p.optional ? '<option value="">Default</option>' : ''}${p.options.map((o) => `<option value="${esc(o.value)}" ${o.value === def ? 'selected' : ''}>${esc(o.label)}</option>`).join('')}</select>`;
  } else {
    const attrs = p.type === 'number' ? `type="number" ${['min', 'max', 'step'].map((k) => (p[k] == null ? '' : `${k}="${esc(p[k])}"`)).join(' ')}` : 'type="text"';
    input = `<input ${attrs} value="${esc(p.def ?? '')}" placeholder="${p.optional ? 'Default' : ''}" spellcheck="false">`;
  }
  return `<div class="ad-field" data-p="${esc(p.name)}"><div class="sec">${esc(p.label)}<span>${hint}</span></div>${input}</div>`;
}

function adminForm() {
  const c = A.commands.find((x) => x.name === A.sel);
  if (!c) { $('ad-form').innerHTML = '<div class="ad-none">Select a command.</div>'; A.formFor = null; return; }
  if (A.formFor === c.name) return;
  A.formFor = c.name;
  $('ad-form').innerHTML = `<h2>${esc(c.label)}</h2><div class="cmd">/${esc(c.name)}</div>
    <div class="ad-fields">${c.params.map(field).join('') || '<div class="ad-none">No parameters.</div>'}</div>
    <div class="ad-run"><button class="btn primary" id="ad-go"><span class="kbd">ENTER</span>Run</button><div class="ad-msg" id="ad-msg"></div></div>`;
}

const snapValue = (v) => {
  if (v === null || v === undefined) return ['—', false];
  if (typeof v !== 'object') return [String(v), false];
  const s = Object.entries(v).map(([k, x]) => `${k} ${typeof x === 'object' ? JSON.stringify(x) : x}`).join('  ·  ');
  return [s.length > 160 ? `${s.slice(0, 157)}...` : s, true];
};
function adminSnapshot() {
  const rows = Object.entries(A.snapshot).map(([k, v]) => {
    const [text, obj] = snapValue(v);
    return `<dt>${esc(k)}</dt><dd class="${obj ? 'obj' : ''}">${esc(text)}</dd>`;
  }).join('');
  $('ad-snap').innerHTML = `<div class="sec">Snapshot</div>${rows ? `<dl class="kv">${rows}</dl>` : '<div class="ad-none">No heist running.</div>'}`;
}

function adminRun() {
  const c = A.commands.find((x) => x.name === A.sel);
  if (!c) return;
  const args = {};
  let bad = false;
  for (const p of c.params) {
    const f = adminEl.querySelector(`.ad-field[data-p="${CSS.escape(p.name)}"]`);
    f.classList.remove('bad');
    if (p.type === 'bool') { args[p.name] = f.querySelector('.seg').dataset.v === 'true'; continue; }
    const raw = f.querySelector('input, select').value.trim();
    if (raw === '') {
      if (!p.optional) { f.classList.add('bad'); bad = true; }
      continue;
    }
    const value = p.type === 'number' ? Number(raw) : raw;
    if (p.type === 'number' && !Number.isFinite(value)) { f.classList.add('bad'); bad = true; continue; }
    args[p.name] = value;
  }
  const msg = $('ad-msg');
  if (bad) { msg.className = 'ad-msg err'; msg.textContent = 'Fill in the marked fields.'; return; }
  msg.className = 'ad-msg';
  msg.textContent = 'Running...';
  post('admin:run', { name: c.name, args }).then((res) => {
    if (A.formFor !== c.name) return;
    msg.className = `ad-msg ${res && res.ok === false ? 'err' : 'ok'}`;
    msg.textContent = res?.msg || (res && res.ok === false ? 'Command failed.' : 'Done.');
  });
}

adminEl.addEventListener('click', (e) => {
  const cmd = e.target.closest('[data-cmd]');
  if (cmd) { A.sel = cmd.dataset.cmd; adminList(); adminForm(); return; }
  const b = e.target.closest('[data-b]');
  if (b) {
    const seg = b.parentElement;
    seg.dataset.v = b.dataset.b;
    for (const x of seg.children) x.classList.toggle('on', x === b);
    return;
  }
  if (e.target.closest('#ad-go')) adminRun();
});

document.addEventListener('click', (e) => {
  const c = e.target.closest('[data-close]');
  if (c) closePanel(c.dataset.close, true);
});
document.addEventListener('contextmenu', (e) => e.preventDefault());
window.addEventListener('keydown', (e) => {
  const top = focus[focus.length - 1];
  if (!top) return;
  if (e.key === 'Escape') { e.preventDefault(); closePanel(top, true); return; }
  if (top === 'hack') hackKey(e);
  else if (top === 'buyer' && e.key === 'Enter') { e.preventDefault(); buyerConfirm(); }
  else if (top === 'admin' && e.key === 'Enter' && e.target.tagName !== 'BUTTON') { e.preventDefault(); adminRun(); }
});

const ACTIONS = {
  boot: onBoot,
  tracker: onTracker,
  cinematic: onCinematic,
  intro: onIntro,
  manifest: onManifest,
  'manifest:timer': (d) => tabletTimer(d.timer),
  'hack:open': hackOpen,
  'hack:close': hackClose,
  cargo: onCargo,
  toast: onToast,
  'buyer:open': buyerOpen,
  'buyer:close': () => closePanel('buyer', false),
  summary: onSummary,
  'admin:open': adminOpen,
  'admin:close': () => closePanel('admin', false),
};

window.addEventListener('message', (e) => {
  const m = e.data;
  const fn = m && ACTIONS[m.action];
  if (!fn) return;
  try { fn(m.data || {}); } catch (err) { console.error(`[train-heist] ${m.action}`, err); }
});

place();
post('ui:ready');
