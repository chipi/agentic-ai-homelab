#!/usr/bin/env node
// The hourly page-speed check (operator, 2026-11-29): a headless Chromium loads each page in pages.json
// twice, as a desktop and as a throttled phone, from a cold cache, and pushes what the browser measured
// to VictoriaMetrics:
//   pagespeed_lcp_seconds, pagespeed_fcp_seconds, pagespeed_ttfb_seconds, pagespeed_load_seconds,
//   pagespeed_cls, pagespeed_bytes, pagespeed_requests, pagespeed_success
//   {project, site, page, profile="desktop|mobile"}
// Analytics and error reporting are blocked (Umami's script and collect calls, GlitchTip's telemetry.*
// hosts, Cloudflare's beacon), so the loads are never counted as visitors and a headless-only error
// never files a prod issue. The user agent ends in "homelab-pagespeed-bot": Orrery's bot filter matches
// "bot" and switches its own Umami and GlitchTip off too (the orrery session, 2026-11-29). INP needs a real person's taps,
// so it is not measured here (real-user Web Vitals are a separate, per-app change).
//   node pagespeed.js            measure and push
//   node pagespeed.js --print    measure and print, push nothing
'use strict';
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const VM = process.env.PAGESPEED_VM_URL || 'http://localhost:8428/api/v1/import/prometheus';
const PAGES = JSON.parse(fs.readFileSync(path.join(__dirname, 'pages.json'), 'utf8')).pages;
// The phone profile is Lighthouse's mobile default: 4x CPU slowdown, 150 ms RTT, 1.6 Mbit/s down, 750 kbit/s up.
const PROFILES = {
  desktop: { viewport: { width: 1350, height: 940 }, mobile: false, cpu: 1, net: null },
  mobile: { viewport: { width: 412, height: 823 }, mobile: true, scale: 1.75, cpu: 4,
    net: { offline: false, latency: 150, downloadThroughput: 1.6e6 / 8, uploadThroughput: 750e3 / 8 } },
};
const BLOCK = /(^|\.)(analytics|telemetry)\.|umami|cloudflareinsights\.com|\/cdn-cgi\/rum/;
const SETTLE_MS = 3000;   // after load: late layout shifts and a late LCP candidate still count

// Runs in the page before any of its own script: the buffered observers keep what the browser reports.
const OBSERVE = () => {
  window.__ps = { lcp: null, cls: 0 };
  try { new PerformanceObserver(l => { for (const e of l.getEntries()) window.__ps.lcp = e.startTime; }).observe({ type: 'largest-contentful-paint', buffered: true }); } catch (e) {}
  try { new PerformanceObserver(l => { for (const e of l.getEntries()) if (!e.hadRecentInput) window.__ps.cls += e.value; }).observe({ type: 'layout-shift', buffered: true }); } catch (e) {}
};
const COLLECT = () => {
  const nav = performance.getEntriesByType('navigation')[0] || {};
  const fcp = (performance.getEntriesByName('first-contentful-paint')[0] || {}).startTime;
  const res = performance.getEntriesByType('resource');
  return { lcp: window.__ps.lcp, cls: window.__ps.cls, fcp: fcp == null ? null : fcp, ttfb: nav.responseStart || null,
    load: nav.loadEventEnd || null, bytes: (nav.transferSize || 0) + res.reduce((a, r) => a + (r.transferSize || 0), 0), requests: res.length + 1 };
};

async function baseUA(browser) {
  const c = await browser.newContext(), pg = await c.newPage(), ua = await pg.evaluate(() => navigator.userAgent);
  await c.close();
  return ua.replace('HeadlessChrome', 'Chrome');
}

async function measure(browser, ua, p, name) {
  const prof = PROFILES[name];
  const ctx = await browser.newContext({ viewport: prof.viewport, isMobile: prof.mobile, hasTouch: prof.mobile, deviceScaleFactor: prof.scale || 1,
    userAgent: ua + (prof.mobile ? ' Mobile' : '') + ' homelab-pagespeed-bot' });
  try {
    await ctx.route(u => BLOCK.test(u.hostname + u.pathname), r => r.abort());
    const page = await ctx.newPage();
    const cdp = await ctx.newCDPSession(page);
    if (prof.cpu > 1) await cdp.send('Emulation.setCPUThrottlingRate', { rate: prof.cpu });
    if (prof.net) { await cdp.send('Network.enable'); await cdp.send('Network.emulateNetworkConditions', prof.net); }
    await page.addInitScript(OBSERVE);
    const resp = await page.goto(p.url, { waitUntil: 'load', timeout: 90000 });
    await page.waitForTimeout(SETTLE_MS);
    const m = await page.evaluate(COLLECT);
    return Object.assign({ ok: !!resp && resp.status() < 400, status: resp ? resp.status() : 0 }, m);
  } catch (e) {
    return { ok: false, error: e.message.split('\n')[0] };
  } finally {
    await ctx.close();
  }
}

const esc = s => String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"');
function lines(p, profile, m) {
  const lab = 'project="' + esc(p.project) + '",site="' + esc(p.site) + '",page="' + esc(p.page) + '",profile="' + profile + '",service="pagespeed",environment="operations"';
  const out = ['pagespeed_success{' + lab + '} ' + (m.ok ? 1 : 0)];
  if (!m.ok) return out;
  const ms = { lcp: 'pagespeed_lcp_seconds', fcp: 'pagespeed_fcp_seconds', ttfb: 'pagespeed_ttfb_seconds', load: 'pagespeed_load_seconds' };
  for (const [k, n] of Object.entries(ms)) if (m[k] != null && isFinite(m[k])) out.push(n + '{' + lab + '} ' + (m[k] / 1000).toFixed(3));
  if (m.cls != null && isFinite(m.cls)) out.push('pagespeed_cls{' + lab + '} ' + m.cls.toFixed(4));
  out.push('pagespeed_bytes{' + lab + '} ' + Math.round(m.bytes || 0), 'pagespeed_requests{' + lab + '} ' + (m.requests || 0));
  return out;
}

async function main() {
  const print = process.argv.includes('--print');
  const browser = await chromium.launch();
  const out = [];
  try {
    const ua = await baseUA(browser);
    for (const p of PAGES) for (const name of Object.keys(PROFILES)) {
      const m = await measure(browser, ua, p, name);
      if (print || !m.ok) console.error(p.site + ' ' + p.page + ' ' + name + ': ' + (m.ok ? 'lcp ' + Math.round(m.lcp) + ' ms, cls ' + (m.cls || 0).toFixed(3) + ', ' + Math.round(m.bytes / 1024) + ' kB, ' + m.requests + ' req' : 'FAIL ' + (m.error || 'HTTP ' + m.status)));
      out.push(...lines(p, name, m));
    }
  } finally {
    await browser.close();
  }
  if (print) { console.log(out.join('\n')); return; }
  const r = await fetch(VM, { method: 'POST', body: out.join('\n') + '\n' });
  console.error('pagespeed: pushed ' + out.length + ' samples, VM ' + r.status);
}

if (require.main === module) main().catch(e => { console.error('pagespeed FAIL: ' + e.message); process.exit(1); });
module.exports = { lines, PROFILES, BLOCK };
