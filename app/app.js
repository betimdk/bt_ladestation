const RESSOURCE = 'bt_ladestation';

if (typeof fetchNui !== 'function') {
  window.fetchNui = (ev, d = {}) =>
    fetch(`https://${RESSOURCE}/${ev}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json; charset=UTF-8' },
      body: JSON.stringify(d),
    }).then((r) => r.json()).catch(() => ({}));
}

if (typeof onNuiEvent !== 'function') {
  window.onNuiEvent = (ev, cb) =>
    window.addEventListener('message', (e) => {
      const d = e.data;
      if (!d || typeof d !== 'object') return;
      if (d.action === ev && d.data !== undefined) return cb(d.data);
      if (d[ev] !== undefined) return cb(d[ev]);
    });
}

const $ = (s) => document.querySelector(s);
const text = (s, v) => { const el = $(s); if (el) el.textContent = v; };
const vis = (s, show) => { const el = $(s); if (el) el.classList.toggle('skjult', !show); };
const fmtKr = (n) => `${Number(n || 0).toLocaleString('da-DK', { maximumFractionDigits: 0 })} kr`;
const fmtKwh = (n) => `${Number(n || 0).toLocaleString('da-DK', { minimumFractionDigits: 2, maximumFractionDigits: 2 })} kWh`;
const klokke = (ts) => new Date((Number(ts) || 0) * 1000).toLocaleString('da-DK', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' });
const metodeNavn = (m) => (m === 'cash' ? 'Kontant' : 'Kort');
const tidTekst = (s) => (s >= 60 ? `${Math.floor(s / 60)} min` : `${s} sek`);
const distTekst = (m) => (m > 999 ? `${(m / 1000).toFixed(1)} km` : `${Math.round(m)} m`);

let data = null;
let egnePos = null;
let soegning = '';

function hent() {
  fetchNui('appData').then((d) => {
    if (!d || d.err) return visTom('#stationTom', 'Kunne ikke hente data – prøv igen om lidt.');
    data = d;
    vis('#stationTom', false);
    tegn();
  }).catch(() => visTom('#stationTom', 'Kunne ikke hente data – prøv igen om lidt.'));
  hentKvit();
}

function hentKvit() {
  fetchNui('appKvit').then((l) => tegnKvit(Array.isArray(l) ? l : [])).catch(() => {});
}

function visTom(sel, msg) {
  text(sel, msg);
  vis(sel, true);
}

function tegn() {
  if (!data) return;
  const pris = Number(data.pris) || 0;
  const batteri = Number(data.batteri) || 0;
  const stationer = Array.isArray(data.stationer) ? data.stationer : [];
  text('#brand', data.brand || 'EnergiPlus');
  text('#iPris', `${pris.toLocaleString('da-DK')} kr`);
  text('#iBatteri', `${batteri.toLocaleString('da-DK')} kWh`);
  text('#iHastighed', `${data.hastighed ?? 0} %/sek.`);
  text('#iFuld', fmtKr(pris * batteri));
  text('#iAntal', String(stationer.length));
  tegnStationer();
}

function tegnStationer() {
  const ul = $('#stationListe');
  if (!ul || !data) return;
  ul.replaceChildren();

  let list = Array.isArray(data.stationer) ? [...data.stationer] : [];
  if (egnePos) {
    list = list
      .map((s) => ({ ...s, _dist: Math.hypot((Number(s.x) || 0) - egnePos.x, (Number(s.y) || 0) - egnePos.y) }))
      .sort((a, b) => a._dist - b._dist);
  }
  if (soegning) {
    const q = soegning.toLowerCase();
    list = list.filter((s) => String(s.navn || '').toLowerCase().includes(q) || String(s.id ?? '').toLowerCase() === q);
  }

  for (const s of list) {
    const li = document.createElement('li');
    li.className = 'station';

    const kol = document.createElement('div');
    kol.className = 'kol';
    const b = document.createElement('b');
    b.textContent = s.navn || '';
    const meta = document.createElement('div');
    meta.className = 'meta';
    meta.textContent = s._dist != null ? distTekst(s._dist) : 'afstand ukendt';
    kol.append(b, meta);

    const knap = document.createElement('button');
    knap.type = 'button';
    knap.className = 'gps-knap';
    knap.textContent = 'Sæt GPS';
    knap.addEventListener('click', (e) => {
      e.stopPropagation();
      knap.classList.add('sat');
      knap.textContent = '✓ GPS sat';
      setTimeout(() => { knap.classList.remove('sat'); knap.textContent = 'Sæt GPS'; }, 1500);
      fetchNui('appGps', { id: s.id });
    });

    li.append(kol, knap);
    ul.appendChild(li);
  }

  vis('#sogTom', false);
  if (!list.length && soegning) visTom('#stationTom', `Ingen stationer matcher "${soegning}".`);
  else if (!list.length) visTom('#stationTom', 'Henter stationer…');
  else vis('#stationTom', false);
}

function tegnKvit(liste) {
  const ul = $('#kvitListe');
  if (!ul) return;
  ul.replaceChildren();
  vis('#kvitTom', liste.length === 0);
  vis('#kvitSum', liste.length > 0);

  let kwh = 0;
  let pris = 0;
  for (const k of liste) { kwh += Number(k.kwh) || 0; pris += Number(k.pris) || 0; }
  text('#sumAntal', String(liste.length));
  text('#sumKwh', fmtKwh(kwh));
  text('#sumPris', fmtKr(pris));

  for (const k of liste) {
    const li = document.createElement('li');
    li.className = 'kvit';
    const fejl = /ikke penge|fjernet|afbrudt/i.test(String(k.aarsag || ''));

    const top = document.createElement('div');
    top.className = 'top';
    const badge = document.createElement('span');
    badge.className = `m ${fejl ? 'advarsel' : 'ok'}`;
    badge.textContent = fejl ? '!' : '✓';
    const b = document.createElement('b');
    b.textContent = fmtKr(k.pris);
    const tid = document.createElement('span');
    tid.className = 'meta';
    tid.textContent = klokke(k.tid);
    top.append(badge, b, tid);

    const d1 = document.createElement('div');
    d1.className = 'detalje';
    const d1a = document.createElement('span');
    d1a.textContent = `${fmtKwh(k.kwh)} · ${k.fra ?? ''}% → ${k.til ?? ''}%`;
    const d1b = document.createElement('span');
    d1b.textContent = metodeNavn(k.metode);
    d1.append(d1a, d1b);

    const d2 = document.createElement('div');
    d2.className = 'detalje';
    const d2a = document.createElement('span');
    d2a.textContent = k.aarsag || '';
    const d2b = document.createElement('span');
    d2b.textContent = k.varighed ? tidTekst(Number(k.varighed) || 0) : '';
    d2.append(d2a, d2b);

    li.append(top, d1, d2);
    ul.appendChild(li);
  }
}

onNuiEvent('appPos', (pos) => { egnePos = pos; if (data) tegnStationer(); });

document.querySelectorAll('.tab').forEach((t) => t.addEventListener('click', () => {
  if (t.classList.contains('aktiv')) return;
  document.querySelectorAll('.tab').forEach((x) => x.classList.remove('aktiv'));
  t.classList.add('aktiv');
  ['stationer', 'kvit', 'info'].forEach((f) => vis(`#fane-${f}`, f === t.dataset.fane));
  if (t.dataset.fane === 'kvit') hentKvit();
}));

const sogEl = $('#sogning');
if (sogEl) {
  sogEl.addEventListener('input', (e) => {
    soegning = e.target.value.trim();
    tegnStationer();
  });
}

hent();
setInterval(hent, 30000);