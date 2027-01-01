// Draws the TiggzTV artwork for Apple from one SVG glyph. Run: node art/make_art.js
const { chromium } = require('playwright');
const path = require('path');
const out = path.join(__dirname, 'png');
require('fs').mkdirSync(out, { recursive: true });
const NAVY = '#0B1020';
const glyph = (x, y, size) => `<svg x="${x}" y="${y}" width="${size}" height="${size}" viewBox="32 22 54 64">
 <defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#FFB020"/><stop offset="1" stop-color="#FF6A1A"/></linearGradient>
 <mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="108" height="108"><rect width="108" height="108" fill="#fff"/><path d="M38,39.5L63,46.5L40,50ZM38,54.2L70,58L40,64.6ZM38,69.7L58,68L40,75.8Z" fill="#000"/></mask></defs>
 <path d="M40,31Q40,25 45.5,28L79,49Q84,54 79,59L45.5,80Q40,83 40,77Z" fill="url(#g)" mask="url(#m)"/></svg>`;
const name = (x, y, h, anchor) => `<text x="${x}" y="${y}" font-family="Arial,Helvetica,sans-serif" font-weight="800" font-size="${h}" text-anchor="${anchor}" fill="#fff">Tiggz<tspan fill="#FF8A1A">TV</tspan></text>`;
const jobs = [];
const add = (file, w, h, body, clear) => jobs.push({ file, w, h, body, clear });
const centred = (w, h, s) => glyph((w - s) / 2, (h - s) / 2, s);
add('AppIcon.png', 1024, 1024, centred(1024, 1024, 700));
for (const [file, w, h] of [['tv-back', 400, 240], ['tv-back@2x', 800, 480], ['tv-back-store', 1280, 768]]) add(file + '.png', w, h, '');
for (const [file, w, h] of [['tv-front', 400, 240], ['tv-front@2x', 800, 480], ['tv-front-store', 1280, 768]]) add(file + '.png', w, h, centred(w, h, h * 0.78), true);
for (const [file, w, h] of [['shelf', 1920, 720], ['shelf@2x', 3840, 1440], ['shelf-wide', 2320, 720], ['shelf-wide@2x', 4640, 1440]])
  add(file + '.png', w, h, glyph(w / 2 - h * 0.62, h * 0.3, h * 0.4) + name(w / 2 - h * 0.18, h * 0.56, h * 0.17, 'start'));
add('wordmark.png', 900, 240, glyph(20, 20, 200) + name(230, 170, 150, 'start'), true);
add('mark.png', 512, 512, centred(512, 512, 500), true);
(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  for (const j of jobs) {
    await page.setViewportSize({ width: j.w, height: j.h });
    await page.setContent(`<body style="margin:0"><svg width="${j.w}" height="${j.h}" style="display:block">${j.clear ? '' : `<rect width="100%" height="100%" fill="${NAVY}"/>`}${j.body}</svg></body>`);
    await page.screenshot({ path: path.join(out, j.file), omitBackground: !!j.clear });
  }
  await browser.close();
})();
