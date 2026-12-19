// Uji asap GeoStamp dengan Playwright (Chromium headless).
// Semua jaringan luar dipalsukan: tile PNG 256px dibuat di sini, Nominatim
// dibalas JSON lokal; service worker diblokir agar hasilnya deterministik.
//
// Jalankan: node tests/smoke.js
const http = require('http'), fs = require('fs'), path = require('path'), zlib = require('zlib');
const { chromium } = require('playwright');

const root = path.resolve(__dirname, '..');
const version = fs.readFileSync(path.join(root, 'VERSION'), 'utf8').trim();
const mime = { '.html':'text/html', '.js':'application/javascript', '.css':'text/css', '.png':'image/png', '.json':'application/json', '.jpg':'image/jpeg' };

const srv = http.createServer((req, res) => {
  let p = decodeURIComponent(req.url.split('?')[0]); if (p === '/') p = '/index.html';
  const f = path.join(root, p);
  if (!f.startsWith(root)) { res.writeHead(403); res.end(); return; }
  fs.readFile(f, (e, d) => {
    if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': mime[path.extname(f)] || 'application/octet-stream', 'Access-Control-Allow-Origin': '*' });
    res.end(d);
  });
});

// ---------- PNG tile uji: pola jalan + gradien, cukup bervariasi agar dianggap peta ----------
function crc32(buf) {
  let c, crc = 0xffffffff;
  for (let n = 0; n < buf.length; n++) {
    c = (crc ^ buf[n]) & 0xff;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    crc = (crc >>> 8) ^ c;
  }
  return (crc ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
  const td = Buffer.concat([Buffer.from(type), data]);
  const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(td));
  return Buffer.concat([len, td, crc]);
}
function makeTile() {
  const W = 256, H = 256, raw = Buffer.alloc((W * 3 + 1) * H);
  for (let y = 0; y < H; y++) {
    raw[y * (W * 3 + 1)] = 0;
    for (let x = 0; x < W; x++) {
      const o = y * (W * 3 + 1) + 1 + x * 3;
      const road = (x % 64 < 8 || y % 64 < 8);
      const base = 90 + ((x * 7 + y * 13) % 90);
      raw[o] = road ? 200 : base;
      raw[o + 1] = road ? 190 : base + 10;
      raw[o + 2] = road ? 170 : base - 10;
    }
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(W, 0); ihdr.writeUInt32BE(H, 4); ihdr[8] = 8; ihdr[9] = 2;
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))
  ]);
}
const tilePng = makeTile();

let failures = 0;
function check(name, cond, detail) {
  const ok = !!cond;
  if (!ok) failures++;
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (detail !== undefined ? '  ' + (typeof detail === 'string' ? detail : JSON.stringify(detail)) : ''));
}

(async () => {
  await new Promise(r => srv.listen(0, '127.0.0.1', r));
  const port = srv.address().port;
  const base = `http://127.0.0.1:${port}`;
  const browser = await chromium.launch({ args: ['--no-sandbox'] });

  async function newPage(geo) {
    const ctx = await browser.newContext({
      viewport: { width: 390, height: 844 },
      serviceWorkers: 'block',
      ...(geo ? { geolocation: geo, permissions: ['geolocation'] } : {})
    });
    const page = await ctx.newPage();
    const errs = [], warns = [];
    page.on('pageerror', e => errs.push(String(e)));
    page.on('console', m => { if (m.type() === 'error' && !/Failed to load resource/.test(m.text())) warns.push(m.text().slice(0, 200)); });
    const stats = { addrReverse: 0, addrSearch: 0, tiles: 0 };
    await page.route('**/*', route => {
      const u = new URL(route.request().url());
      if (u.hostname === '127.0.0.1') return route.continue();
      if (/tile\.openstreetmap\.org$|arcgisonline\.com$|opentopomap\.org$|cartocdn\.com$/.test(u.hostname)) {
        stats.tiles++;
        return route.fulfill({ status: 200, contentType: 'image/png', headers: { 'Access-Control-Allow-Origin': '*' }, body: tilePng });
      }
      if (u.hostname.includes('nominatim')) {
        if (u.pathname.includes('/reverse')) {
          stats.addrReverse++;
          return route.fulfill({ status: 200, contentType: 'application/json', headers: { 'Access-Control-Allow-Origin': '*' },
            body: JSON.stringify({ display_name: 'Jalan Uji, Kota Uji, Indonesia', address: { road: 'Jalan Uji', city: 'Kota Uji', state: 'Jawa Tengah', country: 'Indonesia' } }) });
        }
        stats.addrSearch++;
        return route.fulfill({ status: 200, contentType: 'application/json', headers: { 'Access-Control-Allow-Origin': '*' }, body: '[]' });
      }
      return route.abort();
    });
    await page.goto(base + '/index.html', { waitUntil: 'load' });
    await page.waitForTimeout(350);
    return { ctx, page, errs, warns, stats };
  }
  const payload = items => Buffer.from(JSON.stringify(items)).toString('base64');
  const photoUrl = base + '/contoh-foto-uji.jpg';

  // ---------- 1. versi, pil offline, lebar header ----------
  {
    const { ctx, page, errs } = await newPage();
    const shown = await page.evaluate(() => ({ ver: document.getElementById('ver').textContent, meta: document.querySelector('meta[name="app-version"]').content,
      viewport: document.querySelector('meta[name="viewport"]').content }));
    check('versi halaman sama dengan VERSION', shown.ver === version && shown.meta === version, { version, shown });
    check('pinch-zoom tidak diblokir', !/maximum-scale/.test(shown.viewport), shown.viewport);
    for (const w of [390, 360, 320]) {
      await page.setViewportSize({ width: w, height: 760 });
      await page.evaluate(() => { Object.defineProperty(navigator, 'onLine', { get: () => false, configurable: true }); window.dispatchEvent(new Event('offline')); });
      await page.waitForTimeout(60);
      const r = await page.evaluate(() => {
        const el = document.getElementById('netstat'), brand = document.querySelector('.brand');
        const er = el.getBoundingClientRect(), br = brand.getBoundingClientRect();
        return { text: el.textContent, netW: Math.round(er.width), netRight: Math.round(er.right), brandW: Math.round(br.width),
          docW: document.documentElement.scrollWidth, vw: innerWidth };
      });
      check(`pil offline ${w}px`, r.text === '● Offline' && r.netW <= 80 && r.netRight <= w && r.brandW >= 120 && r.docW <= w, r);
    }
    check('halaman tanpa error JS (1)', errs.length === 0, errs);
    await ctx.close();
  }

  // ---------- 2. kamera web: mode simple + render ----------
  {
    const { ctx, page, errs, warns } = await newPage({ latitude: -0.9471, longitude: 109.4002 });
    await page.setInputFiles('#cam', path.join(root, 'contoh-foto-uji.jpg'));
    await page.waitForFunction(() => getComputedStyle(document.getElementById('preview')).display === 'block');
    await page.waitForFunction(() => /-0\.947100/.test(document.getElementById('coordtext').textContent || ''), null, { timeout: 5000 });
    const ui = await page.evaluate(() => {
      const field = document.getElementById('segTimeMode').closest('.seg-field');
      const h3 = document.querySelector('#batchsimple h3');
      return { segDisplay: getComputedStyle(field).display, batchH3: getComputedStyle(h3).display,
        count: getComputedStyle(document.getElementById('photocount')).display,
        timeLabel: document.getElementById('jam').closest('label').querySelector('span')?.textContent,
        goText: document.getElementById('go').textContent, coord: document.getElementById('coordtext').textContent };
    });
    check('kamera web mode simple', ui.segDisplay === 'none' && ui.batchH3 === 'none' && ui.count === 'none' && ui.goText === 'Create Stamp', ui);
    await page.click('#go');
    await page.waitForFunction(() => /^EXIF: lat/.test(document.getElementById('exifinfo').textContent || ''), null, { timeout: 15000 });
    const res = await page.evaluate(() => ({ exif: document.getElementById('exifinfo').textContent, out: document.getElementById('outimg').src,
      err: document.getElementById('err').textContent, go: document.getElementById('go').textContent }));
    check('kamera web render EXIF+blob', /lat -0\.947100, long 109\.400200/.test(res.exif) && res.out.startsWith('blob:') && res.err === '', res);
    check('halaman tanpa error JS (2)', errs.length === 0 && warns.length === 0, { errs, warns });
    await ctx.close();
  }

  // ---------- 3. kamera single via jembatan native ----------
  {
    const { ctx, page, errs } = await newPage();
    await page.evaluate(({ u }) => window.geostampSetSingleUrl(u, 'kamera.jpg', -0.1, 109.4, Date.now(), 'camera'), { u: photoUrl });
    await page.waitForFunction(() => !document.getElementById('go').disabled && /-0\.100000/.test(document.getElementById('coordtext').textContent || ''));
    const ui = await page.evaluate(() => {
      const field = document.getElementById('segTimeMode').closest('.seg-field');
      const h3 = document.querySelector('#batchsimple h3');
      return { seg: getComputedStyle(field).display, h3: getComputedStyle(h3).display,
        count: getComputedStyle(document.getElementById('photocount')).display,
        go: document.getElementById('go').textContent, coord: document.getElementById('coordtext').textContent };
    });
    check('single kamera native mode simple', ui.seg === 'none' && ui.h3 === 'none' && ui.count === 'none' && ui.go === 'Create Stamp', ui);
    await page.evaluate(() => {
      const la = document.getElementById('batchLat'), lo = document.getElementById('batchLon');
      la.value = '-1.234567'; la.dispatchEvent(new Event('input', { bubbles: true }));
      lo.value = '110.123456'; lo.dispatchEvent(new Event('input', { bubbles: true }));
    });
    await page.waitForTimeout(150);
    await page.click('#go');
    await page.waitForFunction(() => /^EXIF: lat/.test(document.getElementById('exifinfo').textContent || ''), null, { timeout: 15000 });
    const out = await page.evaluate(() => ({ exif: document.getElementById('exifinfo').textContent, out: document.getElementById('outimg').src, err: document.getElementById('err').textContent }));
    check('single kamera native titik pengguna menang', /lat -1\.234567, long 110\.123456/.test(out.exif) && out.out.startsWith('blob:') && out.err === '', out);
    check('halaman tanpa error JS (3)', errs.length === 0, errs);
    await ctx.close();
  }

  // ---------- 4. single galeri native (foto GPS): titik pengguna tetap menang ----------
  {
    const { ctx, page, errs } = await newPage();
    await page.evaluate(({ u }) => window.geostampSetSingleUrl(u, 'galeri.jpg', -0.1, 109.4, Date.now(), 'library'), { u: photoUrl });
    await page.waitForFunction(() => !document.getElementById('go').disabled && /-0\.100000/.test(document.getElementById('coordtext').textContent || ''));
    await page.evaluate(() => {
      const la = document.getElementById('batchLat'), lo = document.getElementById('batchLon');
      la.value = '-2.345678'; la.dispatchEvent(new Event('input', { bubbles: true }));
      lo.value = '111.234567'; lo.dispatchEvent(new Event('input', { bubbles: true }));
    });
    await page.waitForTimeout(150);
    await page.click('#go');
    await page.waitForFunction(() => /^EXIF: lat/.test(document.getElementById('exifinfo').textContent || ''), null, { timeout: 15000 });
    const out = await page.evaluate(() => ({ exif: document.getElementById('exifinfo').textContent, out: document.getElementById('outimg').src, err: document.getElementById('err').textContent,
      tab: document.querySelector('[data-tabpanel].active')?.dataset.tabpanel, go: document.getElementById('go').textContent }));
    check('single galeri GPS ikut titik pengguna', /lat -2\.345678, long 111\.234567/.test(out.exif) && out.out.startsWith('blob:') && out.err === '', out);
    check('tab hasil aktif setelah render', out.tab === 'results' && /Save photo/.test(out.go), out);
    check('halaman tanpa error JS (4)', errs.length === 0, errs);
    await ctx.close();
  }

  // ---------- 5. batch 2 foto tanpa GPS: blob URL, Save all, viewer, edit ----------
  {
    const { ctx, page, errs } = await newPage();
    await page.evaluate(b => window.geostampSetBatch(b), payload([
      { url: photoUrl, name: 'a.jpg', source: 'library', lat: null, lon: null },
      { url: photoUrl, name: 'b.jpg', source: 'library', lat: null, lon: null }
    ]));
    await page.waitForFunction(() => /2 photos selected/.test(document.getElementById('photocount').textContent || '') && !document.getElementById('go').disabled);
    await page.evaluate(() => {
      const la = document.getElementById('batchLat'), lo = document.getElementById('batchLon');
      la.value = '-6.200000'; la.dispatchEvent(new Event('input', { bubbles: true }));
      lo.value = '106.800000'; lo.dispatchEvent(new Event('input', { bubbles: true }));
    });
    await page.click('[data-tab="create"]');
    await page.waitForFunction(() => !document.getElementById('actionbar').hidden && document.getElementById('go').getBoundingClientRect().height > 0);
    await page.waitForTimeout(100);
    await page.click('#go');
    await page.waitForFunction(() => document.querySelectorAll('#batch-results img').length === 2 && getComputedStyle(document.getElementById('batch-results')).display !== 'none', null, { timeout: 40000 });
    await page.waitForTimeout(400);
    const b = await page.evaluate(() => {
      const imgs = [...document.querySelectorAll('#batch-results img')];
      const sa = document.getElementById('saveall');
      return {
        srcs: imgs.map(i => i.src.slice(0, 5)), loaded: imgs.map(i => i.naturalWidth > 0),
        saveallDisplay: getComputedStyle(sa).display, saveallVisible: !!(sa.offsetWidth || sa.offsetHeight),
        cards: document.querySelectorAll('#batch-results .batch-card').length,
        labels: [...document.querySelectorAll('#thumbstrip .thumb-main')].map(x => x.getAttribute('aria-label')),
        buttons: [...document.querySelectorAll('#batch-results button')].map(x => x.textContent),
        goText: document.getElementById('go').textContent, tab: document.querySelector('[data-tabpanel].active')?.dataset.tabpanel,
        exifInfo: getComputedStyle(document.getElementById('exifinfo')).display, err: document.getElementById('err').textContent
      };
    });
    check('batch 2 hasil blob + termuat', b.srcs.every(s => s === 'blob:') && b.loaded.every(Boolean) && b.cards === 2, b);
    check('Save semua terlihat di tab hasil', b.saveallDisplay === 'block' && b.saveallVisible && b.goText === 'Save all 2 photos' && b.tab === 'results', b);
    check('tombol per kartu ada', b.buttons.filter(x => x === 'Save photo').length === 2 && b.buttons.filter(x => x === 'Edit this photo').length === 2, b.buttons);
    check('label thumbnail sesuai aksi pratinjau', b.labels.length === 2 && b.labels.every(x => /^Preview /.test(x || '')), b.labels);
    check('batch 2 tanpa error', b.err === '' && errs.length === 0, { err: b.err, errs });

    const oldSrcs = await page.evaluate(() => [...document.querySelectorAll('#batch-results img')].map(i => i.src));
    await page.click('#batch-results img');
    await page.waitForTimeout(200);
    const v = await page.evaluate(() => ({ display: getComputedStyle(document.getElementById('viewer')).display, src: document.getElementById('viewerImg').src,
      title: document.getElementById('viewerTitle').textContent }));
    check('viewer batch pakai blob URL', v.display !== 'none' && v.src.startsWith('blob:') && /a\.jpg/.test(v.title), v);
    await page.keyboard.press('Escape');
    await page.waitForTimeout(120);

    await page.locator('#batch-results .batch-card').first().getByText('Edit this photo').click();
    await page.waitForFunction(() => document.querySelector('[data-tabpanel].active')?.dataset.tabpanel === 'create');
    await page.evaluate(() => {
      const la = document.getElementById('batchLat'), lo = document.getElementById('batchLon');
      la.value = '-7.111111'; lo.value = '107.222222';
      la.dispatchEvent(new Event('input', { bubbles: true }));
      lo.dispatchEvent(new Event('input', { bubbles: true }));
    });
    await page.click('#go');
    await page.waitForFunction(() => document.querySelector('[data-tabpanel].active')?.dataset.tabpanel === 'results' && document.querySelectorAll('#batch-results img').length === 2, null, { timeout: 20000 });
    await page.waitForTimeout(350);
    const afterEdit = await page.evaluate(() => [...document.querySelectorAll('#batch-results img')].map(i => i.src));
    check('edit hasil memperbarui blob+batch', afterEdit[0] !== oldSrcs[0] && afterEdit[0].startsWith('blob:') && afterEdit[1] === oldSrcs[1] && afterEdit.length === 2, { before: oldSrcs, after: afterEdit });
    await ctx.close();
  }

  // ---------- 6. batch 3 foto GPS: cache alamat + cache tile ----------
  {
    const { ctx, page, errs, stats } = await newPage();
    await page.evaluate(b => window.geostampSetBatch(b), payload([
      { url: photoUrl, name: 'g1.jpg', source: 'library', lat: -0.9471, lon: 109.4000 },
      { url: photoUrl, name: 'g2.jpg', source: 'library', lat: -6.2000, lon: 106.8000 },
      { url: photoUrl, name: 'g3.jpg', source: 'library', lat: -6.2001, lon: 106.8001 }
    ]));
    await page.waitForFunction(() => /3 photos selected/.test(document.getElementById('photocount').textContent || '') && !document.getElementById('go').disabled);
    await page.waitForFunction(() => /Jalan Uji/.test(document.getElementById('addr').textContent || ''), null, { timeout: 5000 });
    const before = stats.addrReverse;
    await page.click('#go');
    await page.waitForFunction(() => document.querySelectorAll('#batch-results img').length === 3, null, { timeout: 60000 });
    await page.waitForTimeout(800);
    const delta = stats.addrReverse - before;
    const b = await page.evaluate(() => ({
      cards: document.querySelectorAll('#batch-results .batch-card').length,
      loaded: [...document.querySelectorAll('#batch-results img')].every(i => i.src.startsWith('blob:') && i.naturalWidth > 0),
      err: document.getElementById('err').textContent
    }));
    check('batch GPS alamat cache (1 panggilan tambahan untuk 3 lokasi)', delta === 1, { delta, before, after: stats.addrReverse });
    check('batch 3 GPS hasil lengkap', b.cards === 3 && b.loaded && b.err === '', b);
    await page.waitForFunction(async () => {
      if (!('caches' in window)) return false;
      const keys = await (await caches.open('geostamp-tiles-cors')).keys();
      return keys.length >= 75;
    }, null, { timeout: 15000 }).catch(() => {});
    const cacheInfo = await page.evaluate(async () => {
      if (!('caches' in window)) return { n: -1, by: {} };
      const keys = await (await caches.open('geostamp-tiles-cors')).keys();
      const by = {};
      for (const k of keys) {
        const m = new URL(k.url).pathname.match(/\/(\d+)\/(\d+)\/(\d+)/) ||
                  new URL(k.url).pathname.match(/\/(\d+)\/(\d+)\/(\d+)/);
        const z = m ? m[1] : '?';
        by[z] = (by[z] || 0) + 1;
      }
      return { n: keys.length, by };
    });
    check('cache tile terisi 3 zoom (19/18/17 = 75)', cacheInfo.n === 75 && cacheInfo.by[19] === 25 && cacheInfo.by[18] === 25 && cacheInfo.by[17] === 25, cacheInfo);
    check('halaman tanpa error JS (6)', errs.length === 0, errs);
    await ctx.close();
  }

  await browser.close();
  srv.close();
  console.log(failures ? `\n${failures} GAGAL` : '\nSEMUA LULUS');
  process.exit(failures ? 1 : 0);
})().catch(e => { console.error(e); try { srv.close(); } catch (_) {} process.exit(1); });
