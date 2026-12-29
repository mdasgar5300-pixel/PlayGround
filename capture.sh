#!/usr/bin/env bash
set -euo pipefail

CAPTURE_URL="${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
CAPTURE_DIR="${CAPTURE_DIR:?Set CAPTURE_DIR for screenshot evidence}"
export CAPTURE_URL CAPTURE_DIR

/usr/bin/time -p node <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');

const output = path.resolve(process.env.CAPTURE_DIR);
const url = process.env.CAPTURE_URL;
let parsed;
try { parsed = new URL(url); }
catch { console.error('CAPTURE_URL must be an absolute HTTP(S) URL.'); process.exit(1); }
if (!['http:', 'https:'].includes(parsed.protocol)) {
  console.error('CAPTURE_URL must use HTTP or HTTPS.'); process.exit(1);
}

const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright');
const runtimeRequire = createRequire(path.join(runtime, 'package.json'));
let chromium, config;
try {
  ({ chromium } = runtimeRequire('playwright'));
  config = JSON.parse(fs.readFileSync(path.join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'));
} catch (error) {
  console.error(`Browser automation setup unavailable: ${error.message}`);
  process.exit(75);
}
if (process.platform === 'linux') {
  try { process.env.DISPLAY ||= ':' + fs.readFileSync(path.join(runtime, 'display'), 'utf8').trim(); }
  catch (error) { console.error(`Browser display unavailable: ${error.message}`); process.exit(75); }
}

const transient = error => Object.assign(error, { exitCode: 75 });
const origin = parsed.origin;
let browser;
(async () => {
  fs.mkdirSync(output, { recursive: true });
  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(transient);
  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height } }).catch(transient);
    const failures = [];
    page.setDefaultTimeout(30000);
    page.on('pageerror', error => failures.push(`JavaScript error: ${error.message}`));
    page.on('response', response => {
      try {
        if (new URL(response.url()).origin === origin && response.status() >= 400) {
          failures.push(`HTTP ${response.status()} for ${response.url()}`);
        }
      } catch {}
    });

    let response;
    try { response = await page.goto(url, { waitUntil: 'load', timeout: 45000 }); }
    catch (error) { throw transient(error); }
    if (!response) throw transient(new Error(`No navigation response for ${url}`));
    if (!response.ok()) {
      const status = response.status();
      const temporary = status === 408 || status === 429 || status >= 500;
      throw Object.assign(new Error(`Preview returned HTTP ${status}: ${url}`), { exitCode: temporary ? 75 : 1 });
    }

    try {
      await page.waitForFunction(() => {
        const title = document.querySelector('title')?.textContent?.trim();
        const start = document.querySelector('#start');
        const menu = document.querySelector('#menu');
        return title === 'Last Zone' && start && menu && !menu.classList.contains('hidden') &&
          start.getBoundingClientRect().width > 0 && document.body.innerText.trim().length > 0;
      }, { timeout: 20000 });
      await page.waitForFunction(() => document.fonts.status === 'loaded', { timeout: 10000 });
    } catch (error) {
      throw new Error(`Rendered game content was not ready in ${name} view: ${error.message}`);
    }
    await page.waitForTimeout(300);
    if (failures.length) throw new Error(`${name} view reported rendering errors: ${failures.join('; ')}`);

    const file = path.join(output, `final-${name}.png`);
    try { await page.screenshot({ path: file, fullPage: false, timeout: 30000 }); }
    catch (error) {
      if (error.name === 'TimeoutError' || !browser.isConnected()) throw transient(error);
      throw error;
    }
    if (!fs.statSync(file).size) throw new Error(`Screenshot is empty: ${file}`);
    console.log(`Captured ${name}: ${file}`);
    await page.close();
  }
})().catch(error => {
  console.error(error);
  process.exitCode = error.exitCode || 1;
}).finally(async () => {
  if (browser) {
    try { await browser.close(); }
    catch (error) { console.error(`Could not close capture browser: ${error.message}`); process.exitCode ||= 75; }
  }
});
NODE
