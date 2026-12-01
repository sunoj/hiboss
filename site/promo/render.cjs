// Render the promo composition to an H.264 video and a poster, one seeked frame at a time.
// Usage: node render.cjs <en|zh> [--frames-at 1,5.5,…  --out-dir DIR]
// Needs playwright-core on NODE_PATH, a Chromium (PROMO_CHROME or Google Chrome) and ffmpeg.
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { chromium } = require('playwright-core');

const FPS = 30;
const SECONDS = 24.5;
const POSTER_AT = 6;
const SIZE = { width: 1920, height: 1080 };
const CHROME = process.env.PROMO_CHROME
  || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

function option(name) {
  const index = process.argv.indexOf(name);
  return index === -1 ? undefined : process.argv[index + 1];
}

async function openComposition(browser, language) {
  const page = await browser.newPage({ viewport: SIZE, deviceScaleFactor: 1 });
  const url = pathToFileURL(path.join(__dirname, 'composition.html'));
  await page.goto(`${url}?lang=${language}&render`);
  await page.evaluate(async () => {
    await document.fonts.ready;
    await Promise.all([...document.images].map((image) => image.decode()));
  });
  return page;
}

async function frame(page, seconds, type) {
  await page.evaluate((time) => {
    for (const animation of document.getAnimations()) {
      animation.pause();
      animation.currentTime = time;
    }
  }, seconds * 1000);
  return page.screenshot({ type, quality: type === 'jpeg' ? 88 : undefined });
}

async function encode(page, target) {
  const ffmpeg = spawn('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'image2pipe', '-framerate', String(FPS),
    '-c:v', 'png', '-i', '-', '-an', '-c:v', 'libx264', '-preset', 'slow', '-crf', '23',
    '-pix_fmt', 'yuv420p', '-movflags', '+faststart', target], { stdio: ['pipe', 'inherit', 'inherit'] });
  for (let index = 0; index < Math.round(FPS * SECONDS); index += 1) {
    if (!ffmpeg.stdin.write(await frame(page, index / FPS, 'png'))) await once(ffmpeg.stdin, 'drain');
  }
  ffmpeg.stdin.end();
  const [code] = await once(ffmpeg, 'close');
  if (code !== 0) throw new Error(`ffmpeg exited with ${code}`);
}

async function main() {
  const language = process.argv[2];
  if (language !== 'en' && language !== 'zh') throw new Error('usage: render.cjs <en|zh>');
  const outDir = path.resolve(option('--out-dir') || path.join(__dirname, '..', 'assets'));
  const browser = await chromium.launch({ executablePath: CHROME });
  try {
    const page = await openComposition(browser, language);
    const stills = option('--frames-at');
    if (stills) {
      for (const seconds of stills.split(',').map(Number)) {
        fs.writeFileSync(path.join(outDir, `frame-${language}-${seconds}.jpg`), await frame(page, seconds, 'jpeg'));
      }
      return;
    }
    await encode(page, path.join(outDir, `promo-${language}.mp4`));
    fs.writeFileSync(path.join(outDir, `promo-${language}.jpg`), await frame(page, POSTER_AT, 'jpeg'));
  } finally {
    await browser.close();
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
