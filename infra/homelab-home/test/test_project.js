#!/usr/bin/env node
// Deterministic tests of hub-project.js (the Projects tab): windows, comparison shifts, alignment,
// the card numbers (current vs comparison over the same stretch of time), what limits a comparison
// (retention, a metric's first event, the app's start), the audience filter, hourly gauges, nightly
// runs from container lifetimes, and a full render against stub sources. No deps.
// Run: node infra/homelab-home/test_project.js (exit 0 = PASS)
'use strict';
const assert = require('assert');
const P = require('../src/hub-project.js');
const { DAY, HOUR } = P;
let n = 0;
const t = (name, f) => Promise.resolve().then(f).then(() => { n++; console.log('ok', name); }, e => { console.error('FAIL', name, '\n', e); process.exit(1); });

// 2026-11-06 18:30Z
const NOW = Date.UTC(2026, 10, 6, 18, 30) / 1000, D0 = Date.UTC(2026, 10, 6) / 1000;
const OP = '00000000-0000-4000-8000-000000000001';   // a made-up operator id

// Stub sources that record what they were asked and answer from fixtures.
function stubSrc(opt) {
  opt = opt || {};
  const calls = { vmAt: [], vmRange: [], vmVec: [], sql: [], vl: [] };
  return {
    calls, now: () => NOW,
    async vmAt(e, tt) { calls.vmAt.push([e, tt]); return tt === NOW ? 120 : 100; },
    async vmRange(e, s, en, st) { calls.vmRange.push([e, s, en, st]); const out = []; for (let x = s; x <= Math.min(en, NOW); x += st) out.push([x, opt.rangeValue || 10]); return out; },
    async vmVec(e, tt) {
      calls.vmVec.push([e, tt]);
      // nightly containers: 11-06 00:00 4 h, the enrichment after it 04:00 0.1 h, a hand run 11-05 17:00 3 h,
      // 11-01 00:00 1 h with its enrichment at 01:21 (inside 00:00-02:00Z, like the real 11-01), 10-30 00:00 2 h
      const C = { a: [D0, 4], b: [D0 + 4 * HOUR, 0.1], hand: [D0 - DAY + 17 * HOUR, 3], n1: [D0 - 5 * DAY, 1], e1: [D0 - 5 * DAY + 81 * 60, 0.1], c: [D0 - 7 * DAY, 2] };
      if (/timestamp\(/.test(e)) return Object.entries(C).map(([k, [, h]]) => ({ metric: { name: k }, value: [tt, String(h * HOUR)] }));
      return Object.entries(C).map(([k, [s]]) => ({ metric: { name: k }, value: [tt, String(s)] }));
    },
    async sql(q) {
      calls.sql.push(q);
      if (/min\(created_at\)/.test(q)) return [{ visitors: String(opt.firstEvent || D0 - 400 * DAY) }];
      if (/group by 1/.test(q)) return [{ t: String(D0), visitors: '3' }, { t: String(D0 - 7 * DAY), visitors: '1' }];
      return [{ visitors_0: '5', visitors_1: '2' }];
    },
    async vl(q) { calls.vl.push(q); return []; },
  };
}
const usage = { title: 'Usage', metrics: [{ id: 'visitors', label: 'Visitors', agg: 'count(distinct session_id)', cond: 'true', chart: true }] };
const app = P.resolve({ id: 'x', umamiDomains: ['closelistening.app'], identifies: true, bands: [usage] },
  [['closelistening.app', 'cd384a3e-fd25-476e-affa-08985b73d4da'], ['other.app', 'a5a60c25-a555-4c2d-b096-c9814c21d25c'], ['closelistening.app', "x'; drop"]],
  [OP, "x') or true --"]);
const jobs = P.APPS.cl.bands.find(x => x.title === 'Jobs');

(async () => {
  await t('windows: today is the UTC day in hours, 7d/30d whole days ending today', () => {
    assert.deepStrictEqual(P.windowFor('today', NOW), { start: D0, end: D0 + DAY, step: HOUR, n: 24, len: DAY });
    assert.deepStrictEqual(P.windowFor('7d', NOW), { start: D0 - 6 * DAY, end: D0 + DAY, step: DAY, n: 7, len: 7 * DAY });
    assert.strictEqual(P.windowFor('30d', NOW).n, 30);
    assert.strictEqual(P.windowFor('today', NOW, true).step, DAY, 'a daily band never uses hours');
  });

  await t('shifts: previous, same day last week, average of earlier periods', () => {
    const w = P.windowFor('7d', NOW);
    assert.deepStrictEqual(P.shifts('7d', 'prev', w), [7 * DAY]);
    assert.deepStrictEqual(P.shifts('today', 'week', P.windowFor('today', NOW)), [7 * DAY]);
    assert.deepStrictEqual(P.shifts('today', 'avg', P.windowFor('today', NOW)), [1, 2, 3, 4, 5, 6, 7].map(k => k * DAY));
    assert.deepStrictEqual(P.shifts('7d', 'avg', w), [1, 2, 3, 4].map(k => k * 7 * DAY));
    assert.deepStrictEqual(P.shifts('30d', 'avg', P.windowFor('30d', NOW)), [1, 2, 3].map(k => k * 30 * DAY));
  });

  await t('align: bucket starts land in their slot, shifted points too, outside points dropped', () => {
    const w = P.windowFor('7d', NOW);
    assert.deepStrictEqual(P.align([[w.start, 2], [w.start + DAY + 5, 3], [w.start - DAY, 9]], w, 0), [2, 3, null, null, null, null, null]);
    assert.deepStrictEqual(P.align([[w.start - 7 * DAY, 4]], w, 7 * DAY), [4, null, null, null, null, null, null]);
    assert.deepStrictEqual(P.combine([[1, null, 3], [3, null, null]]), [2, null, 3]);
  });

  await t('delta: absolute difference, direction coloured by what is better', () => {
    assert.strictEqual(P.delta(5, 3).cls, 'good');
    assert.ok(P.delta(5, 3).text.includes('2 vs 3'));
    assert.strictEqual(P.delta(0.4, 0.2, 's', false).cls, 'bad', 'slower is bad');
    assert.strictEqual(P.delta(2, 2).cls, 'flat');
    assert.strictEqual(P.delta(2, null).text, 'no comparison');
    assert.strictEqual(P.fmt(0.039, 's'), '39 ms');
    assert.strictEqual(P.fmt(0, '%'), '0.00%');
    assert.strictEqual(P.fmt(0.366, 'ms'), '0.37 ms', 'a statement time keeps two decimals under 10 ms');
    assert.strictEqual(P.fmt(19895999, 'B'), '19.9 MB');
    assert.strictEqual(P.fmt(2.5e9, 'B'), '2.50 GB');
    assert.strictEqual(P.fmt(0.0172, 'cls'), '0.017', 'a layout shift keeps three decimals');
    assert.strictEqual(P.delta(0.40, 0.36, 'ms', false).cls, 'bad', 'a slower statement is bad');
    assert.ok(P.delta(21e6, 20e6, 'B', false).text.includes('1.0 MB vs 20.0 MB'));
  });

  await t('database band: the prod Postgres, every query on closelistening at prod-podcast', () => {
    const b = P.APPS.cl.bands.find(x => x.title === 'Database');
    assert.ok(b, 'Close Listening has a Database band');
    assert.deepStrictEqual(b.metrics.map(m => m.id), ['db_tx', 'db_rb', 'db_hit', 'db_calls', 'db_mean', 'db_conn', 'db_dl', 'db_tmp', 'db_size']);
    for (const m of b.metrics) for (const e of [m.expr, m.num, m.den].filter(Boolean)) {
      assert.ok(e.includes('$W'), m.id + ': windowed');
      assert.ok(/instance="prod-podcast",job="postgres",datname="closelistening"/.test(e), m.id + ': prod closelistening only');
    }
  });

  await t('resolve: only the app\'s Umami sites, only real uuids; operator ids only for an app that identifies users', () => {
    assert.deepStrictEqual(app.umamiIds, ['cd384a3e-fd25-476e-affa-08985b73d4da']);
    assert.deepStrictEqual(app.operatorIds, [OP]);
    assert.deepStrictEqual(P.resolve(P.APPS.orrery, [], [OP]).operatorIds, [], 'Orrery has no user identity: no Beta switch');
    for (const a of Object.values(P.APPS)) assert.ok(!(a.operatorIds || []).length, a.id + ': no operator identity in the public config');
  });

  await t('umami: card = this period so far vs the same stretch of the comparison; chart aligned', async () => {
    const src = stubSrc(), [r] = await P.band(src, app, usage, '7d', 'prev', 'all');
    assert.strictEqual(r.value, 5); assert.strictEqual(r.cmpValue, 2);
    const q = src.calls.sql[0], w = P.windowFor('7d', NOW);
    assert.ok(q.includes('created_at >= to_timestamp(' + w.start + ') and created_at < to_timestamp(' + NOW + ')'), 'current range ends now');
    assert.ok(q.includes('to_timestamp(' + (NOW - 7 * DAY) + ')'), 'comparison range ends at the same point a week earlier');
    assert.ok(!q.includes('distinct_id'), 'Everyone: no session filter');
    assert.strictEqual(r.cur[6], 3); assert.strictEqual(r.cmp[6], 1);
  });

  await t('audience: Beta users leaves out the operator\'s sessions, only by a real uuid', async () => {
    const src = stubSrc();
    await P.band(src, app, usage, '7d', 'prev', 'beta');
    for (const q of src.calls.sql.filter(q => !/min\(created_at\)/.test(q)))
      assert.ok(q.includes("session_id not in (select session_id from session where distinct_id in ('" + OP + "'))"), 'filter in ' + q.slice(0, 60));
    assert.ok(!src.calls.sql.some(q => q.includes('or true')), 'a non-uuid operator id never reaches the SQL');
    const src2 = stubSrc(), withSite = Object.assign({}, app, { operatorSiteIds: ['a5a60c25-a555-4c2d-b096-c9814c21d25c'] });
    await P.band(src2, withSite, usage, '7d', 'prev', 'beta');
    assert.ok(src2.calls.sql.filter(q => !/min\(created_at\)/.test(q)).every(q => q.includes("website_id not in ('a5a60c25-a555-4c2d-b096-c9814c21d25c')")), 'the operator site is left out');
    const src3 = stubSrc();
    await P.band(src3, withSite, usage, '7d', 'prev', 'all');
    assert.ok(!src3.calls.sql.some(q => q.includes('website_id not in')), 'Everyone keeps the operator site');
  });

  await t('first event: comparison windows before a metric was first tracked are left out', async () => {
    const [r] = await P.band(stubSrc({ firstEvent: D0 - 10 * DAY }), app, usage, '7d', 'prev', 'all');
    assert.strictEqual(r.cmpValue, null, 'the 7 days before start 13 days ago, before the first event 10 days ago');
    assert.ok(r.cmp.every(x => x == null));
    const [r2] = await P.band(stubSrc({ firstEvent: D0 - 20 * DAY }), app, usage, '7d', 'prev', 'all');
    assert.strictEqual(r2.cmpValue, 2, 'a comparison after the first event stays');
  });

  await t('zero fill: a past bucket with no events is 0 for a count, empty for a mean, future stays empty', async () => {
    const [r] = await P.band(stubSrc(), app, usage, '7d', 'prev', 'all');
    assert.deepStrictEqual(r.cur, [0, 0, 0, 0, 0, 0, 3]);
    assert.deepStrictEqual(r.cmp, [0, 0, 0, 0, 0, 0, 1]);
    const nightly = (await P.band(stubSrc(), app, jobs, '7d', 'prev', 'all')).find(x => x.m.id === 'nightly');
    assert.strictEqual(nightly.cur[5], null, 'a night with no run has no run time');
    const [h] = await P.band(stubSrc(), app, usage, 'today', 'prev', 'all');
    assert.strictEqual(h.cur[18], 0); assert.strictEqual(h.cur[19], null, '19:00 has not started at 18:30');
  });

  await t('vm metric: cards are instant queries over the elapsed window, at now and at now - shift', async () => {
    const src = stubSrc(), b = { title: 'Delivery', metrics: [{ id: 'r', label: 'Requests', expr: 'sum(increase(x[$W]))', chart: true }] };
    const [r] = await P.band(src, app, b, 'today', 'week', 'all');
    assert.deepStrictEqual(src.calls.vmAt.map(c => c[1]), [NOW, NOW - 7 * DAY]);
    assert.ok(src.calls.vmAt[0][0].includes('[' + (NOW - D0) + 's]'));
    assert.strictEqual(r.value, 120); assert.strictEqual(r.cmpValue, 100);
    assert.ok(r.cur.slice(19).every(x => x == null), 'future hours stay empty');
    assert.ok(src.calls.vmRange[0][0].includes('[3600s]'), 'chart buckets use the step as the window');
  });

  await t('vm series: a comparison window the series only partly covers is left out', async () => {
    const src = stubSrc(), b = { title: 'Probes', metrics: [{ id: 'rt', label: 'Response time', unit: 's', expr: 'avg(avg_over_time(p[$W]))', chart: true }] };
    const late = D0 - 9 * DAY;   // the series starts inside the 7 days before (13..6 days ago)
    const vr = src.vmRange; src.vmRange = async (e, s, en, st) => (await vr(e, s, en, st)).filter(([x]) => x - DAY >= late);
    const [r] = await P.band(src, app, b, '7d', 'prev', 'all');
    assert.strictEqual(r.cmpValue, null);
    const [r2] = await P.band(stubSrc(), app, b, '7d', 'prev', 'all');
    assert.strictEqual(r2.cmpValue, 100, 'a fully covered comparison stays');
  });

  await t('hourly gauge: complete hours summed, the same hours in the comparison', async () => {
    const src = stubSrc({ rangeValue: 2 }), b = { title: 'Edge', metrics: [{ id: 'e', label: 'Edge', kind: 'hourly', expr: 'edge' }] };
    const [r] = await P.band(src, app, b, 'today', 'prev', 'all');
    assert.strictEqual(r.value, 18 * 2, '00:00-18:00 are complete at 18:30');
    assert.strictEqual(r.cmpValue, 18 * 2);
    assert.strictEqual(src.calls.vmRange[0][3], HOUR);
  });

  await t('hourly gauge: a comparison before the gauge\'s first sample is left out', async () => {
    const src = stubSrc({ rangeValue: 2 }), b = { title: 'Edge', metrics: [{ id: 'e', label: 'Edge', kind: 'hourly', expr: 'edge' }] };
    const late = D0 - 10 * DAY;  // the gauge starts in the middle of the 7 days before (13..6 days ago)
    const vr = src.vmRange; src.vmRange = async (e, s, en, st) => (await vr(e, s, en, st)).filter(([x]) => x - HOUR >= late);
    const [r] = await P.band(src, app, b, '7d', 'prev', 'all');
    assert.strictEqual(r.cmpValue, null);
    assert.ok(r.value > 0);
  });

  await t('jobs: the nightly is the first container of the day 00:00-02:00Z; hand runs and enrichment out', async () => {
    const rs = await P.band(stubSrc(), app, jobs, 'today', 'prev', 'all'), r = rs.find(x => x.m.id === 'nightly');
    assert.strictEqual(r.w.n, 7, 'Today reads as the last 7 nights');
    assert.strictEqual(r.value, 2.5, 'mean of the 11-06 nightly (4 h) and 11-01 (1 h); not the enrichments (04:00, 01:21) or the 11-05 17:00 hand run');
    assert.strictEqual(r.cmpValue, 2, 'the 7 nights before: the 10-30 run, 2 h');
  });

  await t('retention: a comparison older than the source keeps is left out, not read as zero', async () => {
    const r = (await P.band(stubSrc(), app, jobs, '30d', 'prev', 'all')).find(x => x.m.id === 'processed');
    assert.strictEqual(r.cmpValue, null);
    assert.strictEqual(P.delta(r.value, r.cmpValue).text, 'no comparison');
    const nightly = (await P.band(stubSrc(), app, jobs, '30d', 'prev', 'all')).find(x => x.m.id === 'nightly');
    assert.notStrictEqual(nightly.cmpValue, undefined, 'run time (6 months) keeps its 30-day comparison');
  });

  await t('render: period, comparison and audience links; cards and charts', async () => {
    const el = { innerHTML: '', querySelector: () => null };
    await P.render(el, app, 'today', 'week', stubSrc(), 'beta');
    for (const s of ['#projects/x/7d/prev/beta', '#projects/x/today/avg/beta', '#projects/x/today/week/all', 'class=on>Same day last week', 'class=on title="Usage without your own sessions">Beta users', 'Visitors', 'class=pchart', 'leaves out your own sessions'])
      assert.ok(el.innerHTML.includes(s), 'missing ' + s);
    const el2 = { innerHTML: '', querySelector: () => null };
    await P.render(el2, Object.assign({}, app, { operatorIds: [] }), '7d', 'prev', stubSrc(), 'beta');
    assert.ok(!el2.innerHTML.includes('Same day last week'), '"same day last week" is offered for Today only');
    assert.ok(!el2.innerHTML.includes('Beta users'), 'no audience switch for an app without an operator id');
  });

  await t('app p95: from the access log, background paths left out, card per range and chart per bucket', async () => {
    const src = stubSrc(), b = P.APPS.cl.bands.find(x => x.title === 'Delivery'), m = b.metrics.find(x => x.id === 'app_p95');
    src.vl = async q => {
      src.calls.vl.push(q);
      const [, a, b] = /_time:\[(\d+), (\d+)\]/.exec(q).map(Number);
      if (/by \(_time:1d\)/.test(q)) return [{ _time: new Date(a * 1000).toISOString(), p: '700' }].concat(b >= D0 ? [{ _time: new Date(D0 * 1000).toISOString(), p: '850' }] : []);
      return [{ p: b === NOW ? '900' : '450' }];
    };
    const [r] = await P.band(src, app, { title: 'D', metrics: [m] }, '7d', 'prev', 'all');
    assert.strictEqual(r.value, 0.9); assert.strictEqual(r.cmpValue, 0.45);
    assert.strictEqual(r.cur[6], 0.85);
    assert.ok(src.calls.vl.every(q => q.includes('filter -path:~"^(/internal/|/api/health|/metrics|/api/app/auth/status|/api/app/version)"')), 'background paths left out');
    assert.ok(src.calls.vl.some(q => q.includes('quantile(0.95, ms)')));
  });

  await t('links: Umami numbers open Umami for the period, Grafana numbers their panel or Explore', () => {
    const cl = P.resolve(P.APPS.cl, [['closelistening.app', 'cd384a3e-fd25-476e-affa-08985b73d4da'], ['closelistening.app', 'a5a60c25-a555-4c2d-b096-c9814c21d25c']]);
    const m = id => cl.bands.flatMap(b => b.metrics).find(x => x.id === id);
    assert.strictEqual(P.linkFor(m('visitors'), cl, '7d'), 'https://umami.tail6d0ed4.ts.net/websites/cd384a3e-fd25-476e-affa-08985b73d4da?date=7day');
    assert.strictEqual(P.linkFor(m('episodes'), cl, 'today'), 'https://umami.tail6d0ed4.ts.net/websites/cd384a3e-fd25-476e-affa-08985b73d4da/events?date=0day');
    assert.strictEqual(P.linkFor(m('app_p95'), cl, '30d'), 'https://grafana.tail6d0ed4.ts.net/d/podcast-performance?viewPanel=panel-7&from=now-30d&to=now');
    assert.strictEqual(P.linkFor(m('nightly'), cl, 'today'), 'https://grafana.tail6d0ed4.ts.net/d/podcast-jobs?viewPanel=panel-4&from=now%2Fd&to=now');
    const bg = P.linkFor(m('bg_req'), cl, '7d');
    assert.ok(bg.startsWith('https://grafana.tail6d0ed4.ts.net/explore?') && decodeURIComponent(bg).includes('/api/health') && decodeURIComponent(bg).includes('[1d]'), 'no panel: Explore on its own query');
    const web = P.resolve(P.APPS.web, [['www.humancopilot.eu', '5f4eb50a-4831-43b7-874c-5ff29f253a6d'], ['devwhateverops.com', '4bd6a4f9-aaf2-400b-9f26-8e9282561615']]);
    assert.strictEqual(P.linkFor(web.bands[0].metrics[0], web, '30d'), 'https://umami.tail6d0ed4.ts.net/websites?date=30day', 'several sites: the websites list');
    for (const a of Object.values(P.APPS)) for (const b of a.bands) for (const x of b.metrics)
      assert.ok(/^https:\/\//.test(P.linkFor(x, P.resolve(a, [['closelistening.app', 'cd384a3e-fd25-476e-affa-08985b73d4da']]), '7d', b.link)), a.id + '/' + x.id + ' has no link');
  });

  await t('every app: bands with metrics, each metric a label and a query in the right form', () => {
    for (const a of Object.values(P.APPS)) {
      assert.ok(a.bands.length && (a.umamiDomains.length || !a.bands.some(b => b.metrics.some(m => m.agg))), a.id);
      for (const b of a.bands) {
        assert.ok(b.metrics.length, a.id + '/' + b.title);
        for (const m of b.metrics) {
          assert.ok(m.label && m.id, a.id + ' metric');
          assert.ok((m.agg && m.cond) || m.expr || (m.num && m.den) || m.rows || m.fetch, a.id + '/' + m.id + ' has no query');
          if (m.expr && m.kind !== 'hourly') assert.ok(m.expr.includes('$W'), a.id + '/' + m.id + ' must carry the $W window');
          if (m.kind === 'hourly') assert.ok(!m.expr.includes('$W') && m.expr.includes('window="1h"'), a.id + '/' + m.id + ' samples the 1 h gauge');
        }
        assert.strictEqual(new Set(b.metrics.map(m => m.id)).size, b.metrics.length, a.id + ': metric ids unique in a band');
      }
    }
  });

  // the performance tables: run each band's tables against a stub that answers by query shape
  const tableSrc = () => {
    const seen = { vmVec: [], vt: [] };
    return { seen, now: () => NOW,
      async vmAt() { return 1; }, async vmRange() { return []; }, async sql() { return []; }, async vl() { return []; },
      async vmVec(e, tt) {
        seen.vmVec.push([e, tt]);
        const cur = tt === NOW;
        if (/pagespeed_/.test(e)) {
          const pg = p => ({ site: 'www.orrerylearn.com', page: 'home', profile: p });
          const v = /success/.test(e) ? [1, 0.5] : /lcp/.test(e) ? (cur ? [2.7, 0.33] : [2.0, 0.3]) : /cls/.test(e) ? [0.017, 0.02] : /ttfb/.test(e) ? [0.14, 0.05] : [414000, 477000];
          return [{ metric: pg('mobile'), value: [tt, String(v[0])] }, { metric: pg('desktop'), value: [tt, String(v[1])] }];
        }
        if (/langfuse_generation/.test(e)) {
          const kg = { stage: 'kg', model: 'hosted_vllm/NVFP4/Qwen3-30B' }, cl = { stage: 'cleaning', model: 'hosted_vllm/NVFP4/Qwen3-30B' };
          if (/langfuse_generation_calls/.test(e)) return [{ metric: kg, value: [tt, '100'] }, { metric: cl, value: [tt, '50'] }];
          const v = /quantile="0.5"/.test(e) ? [20, 37] : (cur ? [27, 46] : [30, 40]);
          return [{ metric: kg, value: [tt, String(v[0])] }, { metric: cl, value: [tt, String(v[1])] }];
        }
        if (/container_start_time_seconds/.test(e)) return [{ metric: { name: 'player-api-1', id: 'x' }, value: [tt, String(NOW - 2 * DAY)] }, { metric: { name: 'compose-api-1', id: 'y' }, value: [tt, String(NOW - 30 * DAY)] }];
        const routes = [{ service: 'player-api', handler: '/api/app/slow' }, { service: 'podcast-api', handler: '/api/search' }];
        const tools = [{ job: 'player_mcp', tool: 'search_corpus' }, { job: 'player_obs', tool: 'obs_metrics' }];
        const orr = [{ service: 'orrery-mcp', route: '/mcp' }];
        if (/tool, le\) \(increase\(/.test(e) && !/histogram_quantile/.test(e)) {
          const b = (m, le, n) => ({ metric: Object.assign({ le }, m), value: [tt, String(n)] });
          return [b(tools[0], '0.5', 2), b(tools[0], '1.0', 4), b(tools[0], '+Inf', 4), b(tools[1], '10.0', 1), b(tools[1], '+Inf', 3)];
        }
        const set = /route=~/.test(e) ? orr : /tool/.test(e) ? tools : routes;
        const v = /histogram_quantile/.test(e) ? (cur ? [2.5, 70] : [1.0, 0.2]) : /_sum/.test(e) ? [40, 6] : [20, 3];
        return set.map((m, i) => ({ metric: m, value: [tt, String(v[i] != null ? v[i] : v[0])] }));
      },
      async vt(q) {
        seen.vt.push(q);
        if (/:=";" \| stats count\(\)/.test(q)) return [{ n: '1000', d: String(1.5e9) }];
        if (/join by \(trace_id\)/.test(q)) return [{ 'resource_attr:service.name': 'player-api', 'span_attr:http.route': '/metrics', n: '100', t: String(8e9), db: String(2e9) }];
        return [{ 'resource_attr:service.name': 'player-api', 'span_attr:db.statement': 'SELECT a\n  FROM <b>', n: '200', d: String(9e9), p: String(55e6) }];
      } };
  };
  const tables = async (appId, bandTitle) => {
    const b = P.APPS[appId].bands.find(x => x.title === bandTitle), src = tableSrc(), el = { innerHTML: '' };
    await P.render(el, Object.assign({}, P.APPS[appId], { bands: [b] }), '7d', 'prev', src, 'all');
    return { html: el.innerHTML, seen: src.seen };
  };

  await t('slowest routes: by total time, mean, p95 against the comparison, over-60 s capped, deploys in the period', async () => {
    const { html, seen } = await tables('cl', 'Delivery');
    assert.ok(/<h3 class=ptab>Slowest routes<\/h3>/.test(html));
    const rows = html.split('<tbody>').pop().split('<tr>').slice(1);
    assert.ok(/player <code>\/api\/app\/slow<\/code><\/td><td class=u>20<\/td><td class=u>40\.0 s<\/td><td class=u>2\.00 s<\/td><td class=u>2\.50 s<\/td><td class=u><span class="pdelta bad">1\.00 s/.test(rows[0]), rows[0]);
    assert.ok(/podcast <code>\/api\/search<\/code>.*&gt; 60\.0 s/.test(rows[1]), 'a p95 past the last bucket reads over 60 s: ' + rows[1]);
    assert.ok(/API deploys in the period: player-api /.test(html) && !/compose-api 1/.test(html), 'only the deploys inside the window');
    assert.ok(seen.vmVec.every(([e]) => !/http_request_duration/.test(e) || /handler!~"\/internal/.test(e)), 'background calls left out of every route query');
  });

  await t('slowest SQL from traces: the pre-ping left out and summed under the table; statements escaped, full text on hover', async () => {
    const { html, seen } = await tables('cl', 'Database');
    assert.ok(seen.vt.some(q => /-"span_attr:db\.statement":=";" \| stats by/.test(q)), 'the bare ; is excluded from the top statements');
    assert.ok(/Connection checks \(the pool's pre-ping, a bare ";"\): 1000 calls, 1\.50 s in all/.test(html), html);
    assert.ok(/<code title="SELECT a FROM &lt;b&gt;">SELECT a FROM &lt;b&gt;<\/code><\/td><td class=u>200<\/td><td class=u>9\.00 s<\/td><td class=u>45 ms<\/td><td class=u>55 ms/.test(html), 'escaped, whitespace folded');
    assert.ok(/<code>\/metrics<\/code><\/td><td class=u>100<\/td><td class=u>8\.00 s<\/td><td class=u>80 ms<\/td><td class=u>2\.00 s<\/td><td class=u>25\.0%/.test(html), 'route time and its SQL share');
    assert.ok(seen.vt.filter(q => /join by/.test(q)).every(q => /service\.name":in\("player-api","operator-public-api","podcast-api"\)/.test(q)), 'only the Close Listening APIs');
  });

  await t('MCP tools: per server and tool, the p95 capped at the histogram\'s last bucket (10 s)', async () => {
    const { html } = await tables('cl', 'Assistant tools (MCP)');
    assert.ok(/mcp <code>search_corpus<\/code>/.test(html) && /obs <code>obs_metrics<\/code>/.test(html), html);
    assert.ok(/obs <code>obs_metrics<\/code><\/td><td class=u>3<\/td><td class=u>&ge; 8\.33 s<\/td><td class=u>&gt; 10\.0 s/.test(html), 'over 10 s, not an interpolated number; the mean a floor');
  });

  await t('MCP tools: the mean from the buckets (bucket midpoints), not _sum, which VictoriaMetrics reads as 0 when a restart lands near the old total', async () => {
    const { html, seen } = await tables('cl', 'Assistant tools (MCP)');
    assert.ok(/mcp <code>search_corpus<\/code><\/td><td class=u>20<\/td><td class=u>500 ms<\/td>/.test(html), html);
    assert.ok(!seen.vmVec.some(([e]) => /_sum/.test(e) && /mcp/.test(e)), 'no _sum query');
  });

  await t('orrery: app requests leave out /ask, /health, discovery, /jwks and unknown paths; /ask has its own cards', () => {
    const b = P.APPS.orrery.bands.find(x => x.title === 'Delivery'), m = id => b.metrics.find(x => x.id === id);
    assert.ok(!/\/ask/.test(m('or_req').expr) && /\/mcp\|/.test(m('or_req').expr), m('or_req').expr);
    assert.ok(/route="\/ask"/.test(m('or_ask').expr) && m('or_ask_p95').cap === 60);
    for (const r of ['/health', '/jwks', '.well-known', 'other']) assert.ok(!m('or_req').expr.includes(r), r + ' is not an app request');
  });

  await t('LLM calls: the window that matches the period, the largest total time first, p95 against one window back', async () => {
    const { html, seen } = await tables('cl', 'LLM calls');
    const rows = html.split('<tbody>').pop().split('<tr>').slice(1);
    assert.ok(/<code>kg<\/code> Qwen3-30B<\/td><td class=u>100<\/td><td class=u>20\.0 s<\/td><td class=u>27\.0 s<\/td><td class=u><span class="pdelta good">30\.0 s/.test(rows[0]), rows[0]);
    assert.ok(/<code>cleaning<\/code>/.test(rows[1]), 'kg 100 x 20 s before cleaning 50 x 37 s');
    const lq = seen.vmVec.filter(([e]) => /langfuse_generation/.test(e));
    assert.ok(lq.every(([e]) => /window="7d"/.test(e)) && lq.some(([, tt]) => tt === NOW - 7 * DAY), 'a 7-day page reads the 7d window, its comparison 7 days back');
  });

  await t('page speed: per page and profile, medians of the period, loads that worked, LCP against the comparison', async () => {
    const { html, seen } = await tables('orrery', 'Page speed');
    const rows = html.split('<tbody>').pop().split('<tr>').slice(1);
    assert.ok(/www\.orrerylearn\.com <code>home<\/code> desktop<\/td><td class=u>330 ms<\/td><td class=u>0\.020<\/td><td class=u>50 ms<\/td><td class=u>477 kB<\/td><td class=u>50\.0%<\/td>/.test(rows[0]), rows[0]);
    assert.ok(/mobile<\/td><td class=u>2\.70 s<\/td>.*<span class="pdelta bad">2\.00 s/.test(rows[1]), 'a slower LCP than before is bad: ' + rows[1]);
    assert.ok(seen.vmVec.filter(([e]) => /pagespeed_/.test(e)).every(([e]) => /project="orrery"/.test(e)), 'only the project\'s pages');
    for (const id of ['cl', 'orrery', 'evals', 'web']) assert.ok(P.APPS[id].bands.some(b => b.title === 'Page speed'), id + ' has the band');
  });

  await t('jobs: the stage times are means of the per-feed averages (sum / count of the night)', () => {
    const b = P.APPS.cl.bands.find(x => x.title === 'Jobs'), s = b.metrics.find(x => x.id === 'st_tr');
    assert.strictEqual(s.kind, 'ratio');
    assert.ok(/podcast_pipeline_run_avg_transcribe_seconds_sum/.test(s.num) && /_count/.test(s.den) && /per feed per run/.test(s.help));
  });

  // Close Listening's stage (ADR-0017) writes the same jobs, services and container names as prod into the same stores,
  // labelled environment=stage. Every query the prod page makes on those signals must pin prod or leave stage out.
  await t('cl: no query on a signal the stage shares can read the stage', async () => {
    const q = [];
    const src = { now: () => NOW,
      async vmAt(e) { q.push(e); return 1; }, async vmRange(e) { q.push(e); return []; }, async vmVec(e) { q.push(e); return []; },
      async sql() { return []; }, async vl(e) { q.push(e); return []; }, async vt(e) { q.push(e); return []; } };
    await P.render({ innerHTML: '' }, P.APPS.cl, '7d', 'prev', src, 'all');
    const shared = /player_mcp|player_obs|player-api|operator-api|operator-public-api|compose-api|podcast-api|psycopg|job="postgres"|podcast_pipeline|podcast_digest/;
    const pinned = /instance="prod-podcast"|instance:prod-podcast|environment!="stage"|-environment:stage|deployment\.environment":!="stage"|deployment\.environment":="prod"/;
    const leaks = [...new Set(q.filter(e => shared.test(e) && !pinned.test(e)))];
    assert.deepStrictEqual(leaks, [], leaks.length + ' queries read the stage too:\n' + leaks.join('\n'));
  });

  // The refactor of the cl page into a per-environment factory must not move one prod query.
  const recorder = () => { const q = []; return { q, src: { now: () => NOW,
    async vmAt(e) { q.push(e); return 1; }, async vmRange(e) { q.push(e); return []; }, async vmVec(e) { q.push(e); return []; },
    async sql(e) { q.push(e); return []; }, async vl(e) { q.push(e); return []; }, async vt(e) { q.push(e); return []; } } }; };
  await t('cl: the prod page makes exactly the queries of test/fixtures-project/cl-queries.json', async () => {
    const r = recorder();
    await P.render({ innerHTML: '' }, P.APPS.cl, '7d', 'prev', r.src, 'all');
    const want = JSON.parse(require('fs').readFileSync(require('path').join(__dirname, 'fixtures-project', 'cl-queries.json'), 'utf8'));
    assert.deepStrictEqual([...new Set(r.q)].sort(), want);
  });

  await t('cl-stage: every Close Listening query pins the stage, none reads prod', async () => {
    const app = P.APPS['cl-stage'];
    assert.strictEqual(app.name, 'Close Listening stage');
    assert.deepStrictEqual(app.bands.map(b => b.title), ['Delivery', 'Database', 'LLM calls', 'Assistant tools (MCP)', 'Jobs']);
    assert.ok(app.bands.every(b => b.link === 'https://grafana.tail6d0ed4.ts.net/explore' && /^The stage on svc-1\./.test(b.note) && b.metrics.every(m => !m.panel)), 'a band links a prod dashboard, or lacks the "the stage on svc-1" note');
    for (const dom of [app.umamiDomains]) assert.deepStrictEqual(dom, []);
    const r = recorder();
    await P.render({ innerHTML: '' }, app, '7d', 'prev', r.src, 'all');
    const cl = /http_request|container_start|pg_stat|pg_database|mcp_tool|player_mcp|player_obs|podcast_pipeline|podcast_digest|player-api|operator-api|compose-api|psycopg|deployment\.environment|Multi-feed|enricher/;
    const pin = /instance="stage-cl"|environment="stage"|instance:stage-cl|environment:stage|"resource_attr:deployment\.environment":="stage"/;
    const seen = [...new Set(r.q)], mine = seen.filter(e => cl.test(e));
    assert.ok(mine.length > 30, 'only ' + mine.length + ' stage queries seen');
    assert.deepStrictEqual(mine.filter(e => !pin.test(e)), [], 'unpinned stage queries');
    assert.deepStrictEqual(seen.filter(e => /prod-podcast|="prod"|podcast-prod|!="stage"|-environment:stage/.test(e)), [], 'stage queries that name prod');
    assert.deepStrictEqual(seen.filter(e => /umami|cloudflare|pagespeed|probe_/.test(e)), [], 'queries on signals the stage has none of');
    const lf = seen.filter(e => /langfuse/.test(e));
    assert.ok(lf.length && lf.every(e => /project="closelistening-stage"/.test(e)), 'the stage\'s LLM calls read its own Langfuse project only');
  });

  await t('fintel-stage: every query pins fintel\'s stage or its slice, none reads prod or Close Listening', async () => {
    const app = P.APPS['fintel-stage'];
    assert.strictEqual(app.name, 'fintel stage');
    assert.deepStrictEqual(app.bands.map(b => b.title), ['Health', 'LLM calls']);
    assert.ok(app.bands.every(b => /^The stage on svc-1\./.test(b.note)), 'a band lacks the "the stage on svc-1" note');
    const r = recorder();
    await P.render({ innerHTML: '' }, app, '7d', 'prev', r.src, 'all');
    const seen = [...new Set(r.q)];
    assert.ok(seen.length >= 5, 'only ' + seen.length + ' queries seen');
    assert.deepStrictEqual(seen.filter(e => !/instance="stage-fintel"|instance:stage-fintel|user-995\.slice|project="fintel-stage"/.test(e)), [], 'unpinned queries');
    assert.deepStrictEqual(seen.filter(e => /prod|stage-cl|closelistening|user-999/.test(e)), [], 'queries that read prod or Close Listening\'s stage');
  });

  await t('bathys-stage: every query pins the Bathys stage or its slice, none reads another environment', async () => {
    const app = P.APPS['bathys-stage'];
    assert.deepStrictEqual(app.bands.map(b => b.title), ['Health']);
    const r = recorder();
    await P.render({ innerHTML: '' }, app, '7d', 'prev', r.src, 'all');
    const seen = [...new Set(r.q)];
    assert.ok(seen.length >= 4, 'only ' + seen.length + ' queries seen');
    assert.deepStrictEqual(seen.filter(e => !/instance="stage-bathys"|instance:stage-bathys|user-994\.slice/.test(e)), [], 'unpinned queries');
    assert.deepStrictEqual(seen.filter(e => /prod|stage-cl|stage-fintel|fintel|user-99[59]/.test(e)), [], 'queries that read another environment');
  });

  console.log('PASS', n, 'tests');
})();
