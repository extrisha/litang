#!/usr/bin/env node
/**
 * Reusable visual & text-geometry verification tool for site/ (follows de-slop + prove-it measure-text).
 * Zero external dependencies: uses local Chrome/Edge CDP + Node built-in WebSocket.
 *
 * Usage:
 *   node tools/site/measure_text.mjs --url http://127.0.0.1:4173/ --out <dir> [--self-test]
 */
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const CHROME_CANDIDATES = [
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
];

function parseArgs(argv) {
  const opts = { url: 'http://127.0.0.1:4173/', out: '', selfTest: false };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--url' && argv[i + 1]) opts.url = argv[++i];
    else if (argv[i] === '--out' && argv[i + 1]) opts.out = argv[++i];
    else if (argv[i] === '--self-test') opts.selfTest = true;
  }
  return opts;
}

function findBrowser() {
  for (const p of CHROME_CANDIDATES) {
    if (fs.existsSync(p)) return p;
  }
  throw new Error('No Chrome/Edge executable found');
}

async function waitForWsUrl(port, timeoutMs = 10000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/json/list`);
      if (res.ok) {
        const list = await res.json();
        const page = list.find((t) => t.type === 'page' && t.webSocketDebuggerUrl);
        if (page) return page.webSocketDebuggerUrl;
      }
    } catch {}
    await new Promise((r) => setTimeout(r, 150));
  }
  throw new Error('Timed out waiting for CDP target');
}

class CDPClient {
  constructor(ws) {
    this.ws = ws;
    this.id = 0;
    this.pending = new Map();
    ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(ev.data);
      if (msg.id && this.pending.has(msg.id)) {
        const { resolve, reject } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.error) reject(new Error(msg.error.message));
        else resolve(msg.result);
      }
    });
  }
  send(method, params = {}) {
    return new Promise((resolve, reject) => {
      const id = ++this.id;
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }
  async eval(expr) {
    const res = await this.send('Runtime.evaluate', {
      expression: expr,
      returnByValue: true,
      awaitPromise: true,
    });
    if (res.exceptionDetails) {
      throw new Error(res.exceptionDetails.text || JSON.stringify(res.exceptionDetails));
    }
    return res.result ? res.result.value : undefined;
  }
  close() {
    try { this.ws.close(); } catch {}
  }
}

const AUDIT_FN = `(function () {
  function vis(el) {
    if (!el) return false;
    if (typeof el.checkVisibility === 'function') {
      try { return el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true }); } catch {}
    }
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  }

  function boxesOverlap(a, b, pad = 0) {
    return !(a.right - pad <= b.left || b.right - pad <= a.left || a.bottom - pad <= b.top || b.bottom - pad <= a.top);
  }

  // 1. Measure script-drawn SVG text labels inside #map-overlay-svg against #map-viewport
  const svg = document.getElementById('map-overlay-svg');
  const vp = document.getElementById('map-viewport');
  const svgTexts = svg ? Array.from(svg.querySelectorAll('text')).filter(vis) : [];
  const vpRect = vp ? vp.getBoundingClientRect() : null;
  const svgBoxes = svgTexts.map((el) => ({
    text: (el.textContent || '').trim(),
    rect: el.getBoundingClientRect(),
  }));

  const svgOutOfBounds = [];
  const svgOverlaps = [];
  if (vpRect) {
    for (const item of svgBoxes) {
      const r = item.rect;
      if (r.left < vpRect.left - 1 || r.right > vpRect.right + 1 || r.top < vpRect.top - 1 || r.bottom > vpRect.bottom + 1) {
        svgOutOfBounds.push({ text: item.text, rect: { l: Math.round(r.left), r: Math.round(r.right), t: Math.round(r.top), b: Math.round(r.bottom) } });
      }
    }
  }
  for (let i = 0; i < svgBoxes.length; i++) {
    for (let j = i + 1; j < svgBoxes.length; j++) {
      if (boxesOverlap(svgBoxes[i].rect, svgBoxes[j].rect, 1)) {
        svgOverlaps.push([svgBoxes[i].text, svgBoxes[j].text]);
      }
    }
  }

  // 2. Measure visible HTML text overflow inside clipped non-scrolling containers (and self-test markers)
  const textOverflow = [];
  const fontSizeCounts = {};
  let sub12Count = 0;
  const sub12Samples = [];
  let blurCount = 0;
  let gradientCount = 0;
  const allEls = Array.from(document.querySelectorAll('body *'));
  let measuredTextEls = 0;

  for (const el of allEls) {
    if (!vis(el) || el.closest('svg')) continue;
    const cs = getComputedStyle(el);
    if (cs.backdropFilter && cs.backdropFilter !== 'none') blurCount++;
    if (cs.backgroundImage && cs.backgroundImage.includes('gradient(')) gradientCount++;

    const hasDirectText = Array.from(el.childNodes).some((n) => n.nodeType === 3 && n.textContent.trim().length > 0);
    if (!hasDirectText) continue;
    if (el.classList.contains('sr-only')) continue;

    measuredTextEls++;
    const fsPx = Math.round(parseFloat(cs.fontSize) * 10) / 10;
    const key = fsPx + 'px';
    fontSizeCounts[key] = (fontSizeCounts[key] || 0) + 1;
    if (fsPx < 11.95) {
      sub12Count++;
      if (sub12Samples.length < 8) sub12Samples.push({ tag: el.tagName, cls: el.className, fs: key, text: el.textContent.trim().slice(0, 20) });
    }

    // Check explicit overflow on non-ellipsis non-scrollable leaf text blocks
    if (cs.overflowX === 'hidden' && cs.textOverflow !== 'ellipsis' && el.scrollWidth > el.clientWidth + 2) {
      textOverflow.push({ tag: el.tagName, cls: el.className, text: el.textContent.trim().slice(0, 24), scrollW: el.scrollWidth, clientW: el.clientWidth });
    }
  }

  return {
    viewport: { w: window.innerWidth, h: window.innerHeight },
    overflowX: Math.max(0, document.documentElement.scrollWidth - window.innerWidth),
    measuredSvgTexts: svgBoxes.length,
    svgOutOfBounds,
    svgOverlaps,
    measuredTextEls,
    distinctFontSizes: Object.keys(fontSizeCounts).sort((a, b) => parseFloat(a) - parseFloat(b)),
    fontSizeCounts,
    sub12Count,
    sub12Samples,
    textOverflow,
    blurCount,
    gradientCount,
  };
})()`;

async function run() {
  const opts = parseArgs(process.argv.slice(2));
  const browserPath = findBrowser();
  const port = 9300 + Math.floor(Math.random() * 400);
  const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'litang-cdp-'));

  const proc = spawn(
    browserPath,
    [
      '--headless=new',
      `--remote-debugging-port=${port}`,
      `--user-data-dir=${userDataDir}`,
      '--disable-gpu',
      '--no-first-run',
      '--no-default-browser-check',
      'about:blank',
    ],
    { stdio: 'ignore' },
  );

  let cdp = null;
  try {
    const wsUrl = await waitForWsUrl(port);
    const ws = new WebSocket(wsUrl);
    await new Promise((resolve, reject) => {
      ws.addEventListener('open', resolve, { once: true });
      ws.addEventListener('error', reject, { once: true });
    });
    cdp = new CDPClient(ws);
    await cdp.send('Page.enable');
    await cdp.send('Network.enable');
    await cdp.send('Network.setCacheDisabled', { cacheDisabled: true });

    async function loadAt(w, h) {
      await cdp.send('Emulation.setDeviceMetricsOverride', {
        width: w,
        height: h,
        deviceScaleFactor: 1,
        mobile: w <= 480,
      });
      await cdp.send('Page.navigate', { url: opts.url });
      for (let i = 0; i < 40; i++) {
        await new Promise((r) => setTimeout(r, 150));
        const ready = await cdp.eval(`document.readyState === 'complete' && Boolean(document.querySelector('#lt-grid .lt-course')) && Boolean(document.querySelector('#map-overlay-svg text'))`);
        if (ready) break;
      }
      await new Promise((r) => setTimeout(r, 250));
    }

    async function snap(filename, fullPage = false) {
      if (!opts.out) return;
      fs.mkdirSync(opts.out, { recursive: true });
      const res = await cdp.send('Page.captureScreenshot', {
        format: 'png',
        captureBeyondViewport: fullPage,
      });
      fs.writeFileSync(path.join(opts.out, filename), Buffer.from(res.data, 'base64'));
    }

    // Desktop 1440x900
    await loadAt(1440, 900);
    const desktopAudit = await cdp.eval(AUDIT_FN);
    await snap('desktop_hero.png');

    // Scroll to notices & services for band captures
    await cdp.eval(`document.getElementById('notices')?.scrollIntoView({ behavior: 'instant', block: 'start' })`);
    await new Promise((r) => setTimeout(r, 250));
    await snap('desktop_notices.png');

    await cdp.eval(`document.getElementById('services')?.scrollIntoView({ behavior: 'instant', block: 'start' })`);
    await new Promise((r) => setTimeout(r, 250));
    await snap('desktop_services.png');

    await cdp.eval(`document.getElementById('extensions')?.scrollIntoView({ behavior: 'instant', block: 'start' })`);
    await new Promise((r) => setTimeout(r, 250));
    await snap('desktop_bottom.png');

    await cdp.eval(`window.scrollTo({ top: 0, behavior: 'instant' })`);
    await new Promise((r) => setTimeout(r, 200));

    // Self-test proving measure-text catches 3 injected faults (per prove-it/measure-text.md)
    let selfTestResult = null;
    if (opts.selfTest) {
      await cdp.eval(`(function(){
        const svg = document.getElementById('map-overlay-svg');
        const ns = 'http://www.w3.org/2000/svg';
        const mk = (id, x, y, txt) => {
          const t = document.createElementNS(ns, 'text');
          t.setAttribute('id', id); t.setAttribute('x', x); t.setAttribute('y', y);
          t.setAttribute('class', 'map-pin-label-text'); t.textContent = txt;
          svg.appendChild(t);
        };
        mk('__st_oob', -400, -200, '越界标签');
        mk('__st_ov1', 500, 500, '重叠标签甲');
        mk('__st_ov2', 505, 502, '重叠标签乙');
        const div = document.createElement('div');
        div.id = '__st_overflow';
        div.style.cssText = 'position:fixed;left:10px;top:10px;width:40px;overflow:hidden;white-space:nowrap;font-size:14px;';
        div.textContent = '这是一段必然溢出容器的测试文本';
        document.body.appendChild(div);
      })()`);
      const injected = await cdp.eval(AUDIT_FN);
      await cdp.eval(`['__st_oob','__st_ov1','__st_ov2','__st_overflow'].forEach(id => document.getElementById(id)?.remove())`);
      const cleaned = await cdp.eval(AUDIT_FN);
      selfTestResult = {
        caughtOob: injected.svgOutOfBounds.length >= 1,
        caughtOverlap: injected.svgOverlaps.length >= 1,
        caughtOverflow: injected.textOverflow.length >= 1,
        cleanAfterRemove: cleaned.svgOutOfBounds.length === 0 && cleaned.svgOverlaps.length === 0 && cleaned.textOverflow.length === 0,
      };
    }

    // Mobile 390x844
    await loadAt(390, 844);
    const mobileAudit = await cdp.eval(AUDIT_FN);
    await snap('mobile_hero.png');

    console.log(JSON.stringify({ desktop: desktopAudit, mobile: mobileAudit, selfTest: selfTestResult }, null, 2));
  } finally {
    if (cdp) cdp.close();
    try { proc.kill(); } catch {}
    setTimeout(() => { try { fs.rmSync(userDataDir, { recursive: true, force: true }); } catch {} }, 300);
  }
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
