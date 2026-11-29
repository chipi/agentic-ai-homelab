#!/usr/bin/env node
// Tests of pagespeed.js's push lines and its analytics block list (no browser).
// Run: node infra/pagespeed/test_pagespeed.js (exit 0 = PASS). Needs the playwright package installed.
'use strict';
const assert = require('assert');
const { lines, BLOCK } = require('./pagespeed.js');
const P = { project: 'orrery', site: 'www.orrerylearn.com', page: 'home' };

const ok = lines(P, 'mobile', { ok: true, lcp: 2534.6, fcp: 812, ttfb: 140.2, load: 3010, cls: 0.04213, bytes: 1048576.4, requests: 31 });
const lab = 'project="orrery",site="www.orrerylearn.com",page="home",profile="mobile",service="pagespeed",environment="operations"';
assert.deepStrictEqual(ok, [
  'pagespeed_success{' + lab + '} 1', 'pagespeed_lcp_seconds{' + lab + '} 2.535', 'pagespeed_fcp_seconds{' + lab + '} 0.812',
  'pagespeed_ttfb_seconds{' + lab + '} 0.140', 'pagespeed_load_seconds{' + lab + '} 3.010', 'pagespeed_cls{' + lab + '} 0.0421',
  'pagespeed_bytes{' + lab + '} 1048576', 'pagespeed_requests{' + lab + '} 31']);
console.log('ok lines: seconds, CLS, bytes, one success sample');

assert.deepStrictEqual(lines(P, 'desktop', { ok: false, error: 'timeout' }), ['pagespeed_success{' + lab.replace('mobile', 'desktop') + '} 0']);
console.log('ok a failed load pushes only success 0 (no stale-looking numbers)');

assert.ok(!lines(P, 'desktop', { ok: true, lcp: null, cls: 0, bytes: 10, requests: 1 }).some(l => /lcp/.test(l)));
console.log('ok a page with no LCP entry pushes none');

for (const u of ['analytics.orrerylearn.com/script.js', 'analytics.closelistening.app/api/send', 'telemetry.orrerylearn.com/api/1/envelope/', 'static.cloudflareinsights.com/beacon.min.js', 'www.humancopilot.eu/cdn-cgi/rum'])
  assert.ok(BLOCK.test(u), u);
for (const u of ['www.orrerylearn.com/assets/app.js', 'closelistening.app/', 'fonts.gstatic.com/x.woff2'])
  assert.ok(!BLOCK.test(u), u);
console.log('ok analytics blocked, the page\'s own assets not');
console.log('PASS');
