const $ = s => document.querySelector(s);
const fmt = (n, d = 2) => Number(n).toLocaleString('da-DK', { minimumFractionDigits: d, maximumFractionDigits: d });
const kr = n => `${fmt(n, 0)} kr`;
const tid = s => { s = Math.max(0, Math.floor(s)); return String(Math.floor(s / 60)).padStart(2, '0') + ':' + String(s % 60).padStart(2, '0'); };
const metodeNavn = m => (m === 'cash' ? 'Kontant' : 'Kort');
const post = (n, d = {}) => fetch(`https://${GetParentResourceName()}/${n}`, { method: 'POST', body: JSON.stringify(d) }).then(r => r.json()).catch(() => ({}));

let kioskAaben = false, klokT, bootT, valgt = false, minSaldo = 0, brand = '';
const VIEWS = ['boot', 'vaelg', 'behandler', 'faerdig', 'fejl'];
const vis = id => VIEWS.forEach(v => $('#' + v).classList.toggle('hidden', v !== id));
const trin = n => ['s1', 's2', 's3'].forEach((id, i) => { const e = $('#' + id); e.classList.toggle('on', i + 1 === n); e.classList.toggle('ok', i + 1 < n); });
const klok = () => { $('#klok').textContent = new Date().toLocaleTimeString('da-DK', { hour: '2-digit', minute: '2-digit' }); };

function saldo(m, b) {
  const k = $(m === 'cash' ? '#kCash' : '#kBank');
  $(m === 'cash' ? '#sCash' : '#sBank').textContent = `Saldo: ${kr(b)}`;
  const lav = b < minSaldo;
  k.classList.toggle('laast', lav);
  k.querySelector('.advarsel').classList.toggle('hidden', !lav);
  k.dataset.lav = lav ? '1' : '';
}

function aabenKiosk(d) {
  kioskAaben = true; valgt = false; minSaldo = d.min; brand = d.navn;
  $('#brand').textContent = d.navn;
  $('#prisKwh').textContent = `${fmt(d.kwh)} kr/kWh`;
  $('#stationNr').textContent = `#${String(d.station).padStart(2, '0')}`;
  saldo('cash', d.cash); saldo('bank', d.bank);
  klok(); klokT = setInterval(klok, 15000);
  $('#kiosk').classList.remove('hidden', 'ud');
  trin(1); vis('boot');
  const tekster = ['Starter ladestander…', 'Kontrollerer forbindelse…', 'Henter priser…', 'Klar'];
  const bar = $('#bootBar'); bar.style.transform = 'scaleX(0)';
  let i = 0; clearInterval(bootT);
  bootT = setInterval(() => {
    i++;
    $('#bootTekst').textContent = tekster[Math.min(i, 3)];
    bar.style.transform = `scaleX(${i / 4})`;
    if (i >= 4) { clearInterval(bootT); setTimeout(() => vis('vaelg'), 300); }
  }, 420);
}

function lukKiosk() {
  clearInterval(klokT); clearInterval(bootT);
  const k = $('#kiosk'); k.classList.add('ud');
  setTimeout(() => { k.classList.add('hidden'); k.classList.remove('ud'); kioskAaben = false; }, 420);
}

document.querySelectorAll('.card').forEach(k => k.addEventListener('click', async () => {
  if (valgt || k.dataset.lav) return;
  valgt = true; vis('behandler');
  const [res] = await Promise.all([post('vaelg', { metode: k.dataset.metode }), new Promise(r => setTimeout(r, 1000))]);
  if (res.ok) { $('#valgtMetode').textContent = metodeNavn(k.dataset.metode); trin(2); vis('faerdig'); }
  else { $('#fejlTekst').textContent = res.msg || 'Prøv igen.'; vis('fejl'); valgt = false; }
}));
$('#fejlTilbage').addEventListener('click', () => vis('vaelg'));
$('#annuller').addEventListener('click', () => post('luk'));
document.addEventListener('keydown', e => { if (e.key === 'Escape' && kioskAaben && !valgt) post('luk'); });

const tal = {};
function tael(el, til, format) {
  const id = el.id, fra = tal[id] ?? 0; tal[id] = til;
  const t0 = performance.now(), dur = 900;
  cancelAnimationFrame(el._r);
  const trin = t => { const k = Math.min(1, (t - t0) / dur); el.textContent = format(fra + (til - fra) * k); if (k < 1) el._r = requestAnimationFrame(trin); };
  el._r = requestAnimationFrame(trin);
}

function hud(d) {
  $('#hud').classList.toggle('hidden', d.vis === false);
  tael($('#hProcent'), d.fuel, v => Math.floor(v));
  $('#hud').classList.toggle('fuld', d.fuel >= 100);
  $('#ringFg').style.strokeDashoffset = 326.7 * (1 - d.fuel / 100);
  $('#batFyld').style.transform = `scaleX(${d.fuel / 100})`;
  $('#hTid').textContent = tid(d.tid);
  $('#hEta').textContent = d.fuel >= 100 ? 'Fuld' : tid(d.eta);
  tael($('#hKwh'), d.kwh, v => `${fmt(v)} kWh`);
  tael($('#hPris'), d.pris, v => kr(v));
  $('#hMetode').textContent = metodeNavn(d.metode);
}

const AARSAG = { fuld: 'Batteriet er fuldt opladet', manuel: 'Opladning afsluttet', saldo: 'Stoppet – utilstrækkelig saldo', bil: 'Køretøjet blev fjernet', afbrudt: 'Opladning afbrudt' };
let kvitT;
function kvittering(d) {
  $('#kAarsag').textContent = AARSAG[d.aarsag] || '';
  $('#kTid').textContent = tid(d.tid);
  $('#kProcent').textContent = `${Math.floor(d.fra)}% → ${Math.floor(d.til)}%`;
  $('#kKwh').textContent = `${fmt(d.kwh)} kWh`;
  $('#kMetode').textContent = metodeNavn(d.metode);
  tal.kPris = 0; tael($('#kPris'), d.pris, v => kr(v));
  $('#kBrand').textContent = brand || 'os';
  const k = $('#kvit'); k.classList.remove('hidden', 'ud');
  clearTimeout(kvitT);
  kvitT = setTimeout(() => { k.classList.add('ud'); setTimeout(() => k.classList.add('hidden'), 420); }, 10000);
}

function toast(d) {
  const t = document.createElement('div');
  t.className = `toast ${d.type}`; t.textContent = d.tekst;
  $('#toasts').appendChild(t);
  setTimeout(() => { t.classList.add('ud'); setTimeout(() => t.remove(), 300); }, 4200);
}

window.addEventListener('message', e => {
  const { action: a, data: d } = e.data;
  switch (a) {
    case 'kiosk': aabenKiosk(d); break;
    case 'lukKiosk': lukKiosk(); break;
    case 'hud': hud(d); break;
    case 'hudVis': $('#hud').classList.toggle('hidden', !d.vis); break;
    case 'hudSkjul': $('#hud').classList.add('hidden'); for (const k in tal) delete tal[k]; break;
    case 'kvittering': kvittering(d); break;
    case 'toast': toast(d); break;
    case 'prompt': $('#pTast').textContent = d.tast; $('#pTekst').textContent = d.tekst; $('#prompt').classList.remove('hidden'); break;
    case 'promptSkjul': $('#prompt').classList.add('hidden'); break;
    case 'progress': {
      $('#progLabel').textContent = d.label; $('#prompt').classList.add('hidden');
      const b = $('#progBar'); b.style.transition = 'none'; b.style.transform = 'scaleX(0)'; void b.offsetWidth;
      b.style.transition = `transform ${d.ms}ms linear`; b.style.transform = 'scaleX(1)';
      $('#prog').classList.remove('hidden'); break;
    }
    case 'progressSlut': $('#prog').classList.add('hidden'); break;
  }
});
