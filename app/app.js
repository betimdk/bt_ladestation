// EnergiPlus – telefon-app til lb-phone.
// Virker med eller uden lb-phone's globale fetchNui/onNuiEvent: vi laver vores
// egne, hvis de ikke findes, så appen aldrig dør med ReferenceError.

const RESSOURCE = 'bt_ladestation';

// ── Bro (fallback) ───────────────────────────────────────────────────────────
if (typeof fetchNui !== 'function') {
  window.fetchNui = (ev, d = {}) =>
    fetch(`https://${RESSOURCE}/${ev}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json; charset=UTF-8' },
      body: JSON.stringify(d),
    }).then((r) => r.json()).catch(() => ({}));
}

if (typeof onNuiEvent !== 'function') {
  // lb-phone sender custom app-beskeder som message-events. Vi tager imod både
  // { action, data } og { nøgle: værdi }-formen.
  window.onNuiEvent = (ev, cb) =>
    window.addEventListener('message', (e) => {
      const d = e.data;
      if (!d || typeof d !== 'object') return;
      if (d.action === ev && d.data !== undefined) return cb(d.data);
      if (d[ev] !== undefined) return cb(d[ev]);
    });
}

// ── Hjælpere ─────────────────────────────────────────────────────────────────
const $ = (s) => document.querySelector(s);
const fmtKr = (n) => `${Number(n || 0).toLocaleString('da-DK', { maximumFractionDigits: 0 })} kr`;
const fmtKwh = (n) => `${Number(n || 0).toLocaleString('da-DK', { minimumFractionDigits: 2, maximumFractionDigits: 2 })} kWh`;
const klokke = (ts) => new Date(ts * 1000).toLocaleString('da-DK', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' });
const metodeNavn = (m) => (m === 'cash' ? 'Kontant' : 'Kort');
const tidTekst = (s) => (s >= 60 ? `${Math.floor(s / 60)} min` : `${s} sek`);
const distTekst = (m) => (m > 999 ? `${(m / 1000).toFixed(1)} km` : `${Math.round(m)} m`);

let data = null;
let egnePos = null;
let soegning = '';

// ── Data ─────────────────────────────────────────────────────────────────────
function hent() {
  fetchNui('appData').then((d) => {
    if (!d || d.err) return visTom('#stationTom', 'Kunne ikke hente data – prøv igen om lidt.');
    data = d;
    $('#stationTom').classList.add('skjult');
    tegn();
  }).catch(() => visTom('#stationTom', 'Kunne ikke hente data – prøv igen om lidt.'));
  hentKvit();
}

function hentKvit() {
  fetchNui('appKvit').then((l) => tegnKvit(Array.isArray(l) ? l : [])).catch(() => {});
}

function visTom(sel, tekst) {
  const el = $(sel);
  el.textContent = tekst;
  el.classList.remove('skjult');
}

// ── Info-fanen ───────────────────────────────────────────────────────────────
function tegn() {
  $('#brand').textContent = data.brand || 'EnergiPlus';
  $('#iPris').textContent = `${Number(data.pris).toLocaleString('da-DK')} kr`;
  $('#iBatteri').textContent = `${Number(data.batteri).toLocaleString('da-DK')} kWh`;
  $('#iHastighed').textContent = `${data.hastighed} %/sek.`;
  $('#iFuld').textContent = fmtKr(data.pris * data.batteri);
  $('#iAntal').textContent = (data.stationer || []).length;
  tegnStationer();
}

// ── Stationer (med søgning + GPS) ────────────────────────────────────────────
function tegnStationer() {
  const ul = $('#stationListe');
  ul.innerHTML = '';
  let stationer = [...(data.stationer || [])];
  if (egnePos) {
    stationer.forEach((s) => { s.afstand = Math.hypot(s.x - egnePos.x, s.y - egnePos.y); });
    stationer.sort((a, b) => a.afstand - b.afstand);
  }
  if (soegning) {
    const q = soegning.toLowerCase();
    stationer = stationer.filter((s) => s.navn.toLowerCase().includes(q) || String(s.id) === q);
  }
  $('#sogTom').classList.toggle('skjult', stationer.length > 0 || !!soegning === false);

  for (const s of stationer) {
    const li = document.createElement('li');
    li.className = 'station';
    li.innerHTML = `
      <div class="kol">
        <b>${s.navn}</b>
        <div class="meta">${s.afstand != null ? distTekst(s.afstand) : 'afstand ukendt'}</div>
      </div>
      <button class="gps-knap">Sæt GPS</button>`;
    li.querySelector('.gps-knap').addEventListener('click', (e) => {
      e.stopPropagation();
      const knap = e.currentTarget;
      knap.classList.add('sat');
      knap.textContent = '✓ GPS sat';
      setTimeout(() => { knap.classList.remove('sat'); knap.textContent = 'Sæt GPS'; }, 1500);
      fetchNui('appGps', { id: s.id });
    });
    ul.appendChild(li);
  }
  if (!stationer.length && soegning) {
    visTom('#stationTom', `Ingen stationer matcher "${soegning}".`);
  } else if (!stationer.length) {
    visTom('#stationTom', 'Henter stationer…');
  } else {
    $('#stationTom').classList.add('skjult');
  }
  $('#sogTom').classList.add('skjult');
}

// ── Kvitteringer ─────────────────────────────────────────────────────────────
function tegnKvit(liste) {
  const ul = $('#kvitListe');
  ul.innerHTML = '';
  $('#kvitTom').classList.toggle('skjult', liste.length > 0);
  $('#kvitSum').classList.toggle('skjult', liste.length === 0);

  let kwh = 0, pris = 0;
  for (const k of liste) { kwh += Number(k.kwh) || 0; pris += Number(k.pris) || 0; }
  $('#sumAntal').textContent = liste.length;
  $('#sumKwh').textContent = fmtKwh(kwh);
  $('#sumPris').textContent = fmtKr(pris);

  for (const k of liste) {
    const li = document.createElement('li');
    li.className = 'kvit';
    const fejl = /ikke penge|fjernet|afbrudt/i.test(k.aarsag || '');
    li.innerHTML = `
      <div class="top">
        <span class="m ${fejl ? 'advarsel' : 'ok'}">${fejl ? '!' : '✓'}</span>
        <b>${fmtKr(k.pris)}</b>
        <span class="meta">${klokke(k.tid)}</span>
      </div>
      <div class="detalje"><span>${fmtKwh(k.kwh)} · ${k.fra}% → ${k.til}%</span><span>${metodeNavn(k.metode)}</span></div>
      <div class="detalje"><span>${k.aarsag}</span><span>${k.varighed ? tidTekst(k.varighed) : ''}</span></div>`;
    ul.appendChild(li);
  }
}

// egen position – opdaterer afstandene mens appen er åben
onNuiEvent('appPos', (pos) => { egnePos = pos; if (data) tegnStationer(); });

// ── Faner + søgning ──────────────────────────────────────────────────────────
document.querySelectorAll('.tab').forEach((t) => t.addEventListener('click', () => {
  if (t.classList.contains('aktiv')) return;
  document.querySelectorAll('.tab').forEach((x) => x.classList.remove('aktiv'));
  t.classList.add('aktiv');
  ['stationer', 'kvit', 'info'].forEach((f) => $(`#fane-${f}`).classList.toggle('skjult', f !== t.dataset.fane));
  if (t.dataset.fane === 'kvit') hentKvit();
}));

$('#sogning').addEventListener('input', (e) => {
  soegning = e.target.value.trim();
  tegnStationer();
});

hent();
setInterval(hent, 30000);   // hold priser og kvitteringer friske mens appen er åben
