// Draws the logo at every size the app needs: node brand/build.js
// The mark is the letter zay, and its dot is a chat bubble.
const { chromium } = require('playwright'), fs = require('fs'), path = require('path');
const root = path.join(__dirname, '..'), res = path.join(root, 'android/app/src/main/res');
const zay = (c) => `<path d="M328 224H380C380 340 296 400 146 400V348C262 348 328 312 328 224Z" fill="${c}" stroke="${c}" stroke-width="28" stroke-linejoin="round"/>`;
const dot = (c) => `<path d="M248 94a60 60 0 1 1 0 120H200a12 12 0 0 1-12-12V154a60 60 0 0 1 60-60Z" fill="${c}"/>`;
const mark = (c = '#fff', d = '#FF6A3D') => zay(c) + dot(d);
const gradient = '<defs><linearGradient id="g" x1="1" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3158F0"/><stop offset="1" stop-color="#131E5C"/></linearGradient></defs>';
const svg = (inside, box = '0 0 512 512') => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${box}">${inside}</svg>`;
const tile = (rx) => gradient + `<rect width="512" height="512" rx="${rx}" fill="url(#g)"/>`;
const icon = svg(tile(116) + mark());
const store = svg(tile(0) + mark());
const tight = '118 80 290 348'; // the mark and little else
(async () => {
  const b = await chromium.launch(), p = await b.newPage();
  const shot = async (html, w, h, file) => {
    await p.setViewportSize({ width: w, height: h });
    await p.setContent(`<style>*{margin:0}svg{display:block}</style>${html}`);
    await p.evaluate(() => document.fonts.ready);
    await p.screenshot({ path: path.join(root, file), omitBackground: true });
  };
  const square = (s, n, file) => shot(s.replace('<svg', `<svg width="${n}" height="${n}"`), n, n, file);
  fs.writeFileSync(path.join(__dirname, 'icon.svg'), icon);
  fs.writeFileSync(path.join(__dirname, 'mark.svg'), svg(mark('#2447D8'), tight));
  await square(store, 1024, 'brand/icon-1024.png');
  await square(store, 512, 'brand/icon-512.png');
  await square(svg(mark(), tight), 256, 'assets/brand/mark.png');
  const dir = path.relative(root, res);
  for (const [d, k] of [['mdpi', 1], ['hdpi', 1.5], ['xhdpi', 2], ['xxhdpi', 3], ['xxxhdpi', 4]]) {
    await square(icon, 48 * k, `${dir}/mipmap-${d}/ic_launcher.png`);
    // Launchers crop the foreground to its middle two thirds.
    await square(svg(mark(), '-128 -128 768 768'), 108 * k, `${dir}/mipmap-${d}/ic_launcher_foreground.png`);
    await square(svg(mark('#fff', '#fff'), '76 67 374 374'), 24 * k, `${dir}/drawable-${d}/ic_notification.png`);
  }
  const font = fs.readFileSync(path.join(root, 'assets/fonts/Cairo_700Bold.ttf')).toString('base64');
  for (const [name, ink] of [['light', '#131E5C'], ['dark', '#FFFFFF']]) {
    await shot(`<style>@font-face{font-family:C;src:url(data:font/ttf;base64,${font})}
      div{display:flex;align-items:center;justify-content:center;gap:44px;height:400px;direction:rtl;font:700 230px/1 C;color:${ink}}
      span{margin-top:-50px}</style><div>${icon.replace('<svg', '<svg width="280"')}<span>زبونك</span></div>`, 1100, 400, `brand/logo-${name}.png`);
  }
  await b.close();
})();
