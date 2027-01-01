#!/usr/bin/env node
// Deterministic test of the home page's podcastHealth() traffic lights.
// No deps: extracts the function from gen.sh's generated HTML (or gen.sh itself),
// runs it against a stub DOM + fixture VM responses, asserts the rendered state.
// Run: node infra/homelab-home/test_page.js   (exit 0 = PASS)
'use strict';
const fs = require('fs');
const path = require('path');
const HubStatus = require('../src/hub-status.js'); // the page's status semantics (gen.sh inlines the same file)
const HubSlo = require('../src/hub-slo.js');       // the service levels the page draws (gen.sh inlines it too)

const src = fs.readFileSync(path.join(__dirname, '../src/gen.sh'), 'utf8');
const m = src.match(/async function podcastHealth\(\)\{[\s\S]*?\n\}/);
if (!m) { console.error('FAIL: podcastHealth() not found in gen.sh'); process.exit(1); }
const mSloFetch = src.match(/async function sloLevels\(\)\{[\s\S]*?\n\}/), mSloPaint = src.match(/function sloPaint\(\)\{[\s\S]*?\n\}/);
if (!mSloFetch || !mSloPaint) { console.error('FAIL: sloLevels() / sloPaint() not found in gen.sh'); process.exit(1); }

// --- minimal DOM stub -------------------------------------------------------
function makeDom() {
  const byId = {};
  const mkEl = (tag) => {
    const el = {
      tag, className: '', href: '', textContent: '', _html: '', h3: null,
      get innerHTML() { return this._html; },
      set innerHTML(v) {
        this._html = v;
        const idm = v.match(/id="([^"]+)"/);         // grow() injects <div id="...">
        if (idm) { const d = mkEl('div'); d.id = idm[1]; byId[idm[1]] = d; }
        if (/<h3>/.test(v)) this.h3 = mkEl('h3');
      },
      querySelector(sel) { return sel === 'h3' ? this.h3 : null; },
      closest() { return this._card || this; },
    };
    return el;
  };
  const chartsRow = {
    cards: [],
    insertBefore(a, before) {
      const i = this.cards.indexOf(before);
      this.cards.splice(i < 0 ? this.cards.length : i, 0, a);
    },
  };
  for (const id of ['ph_agg', 'ph_overall', 'ph_gateway', 'ph_o11y_logs', 'ph_o11y_metrics',
    'ph_o11y_traces', 'ph_o11y_glitchtip', 'ph_age']) {
    byId[id] = mkEl('div'); byId[id].id = id; byId[id]._html = '…';
  }
  const ageCard = mkEl('a'); ageCard.className = 'card';
  byId['ph_age']._card = ageCard;                     // ph_age.closest('a.card')
  chartsRow.cards.push(ageCard);
  const document = {
    getElementById: (id) => byId[id] || null,
    querySelector: (sel) => (sel === '#podcast_prod .charts' ? chartsRow : null),
    createElement: (tag) => mkEl(tag),
  };
  return { byId, chartsRow, document };
}

// --- fixture plumbing -------------------------------------------------------
const NOW = 1788047143; // frozen "now" (s); fixtures are offsets from it
const vec = (name, extraLabels, value, tsOffsetH = 0) =>
  ({ metric: Object.assign({ __name__: name }, extraLabels),
     value: [NOW, String(value)], _tsOffsetH: tsOffsetH });

function runScenario(fixtures) {
  const { byId, chartsRow, document } = makeDom();
  const q = async (query) => {
    for (const [needle, result] of fixtures) if (query.includes(needle)) return result;
    return [];
  };
  const g1 = async (mq) => { const r = await q(mq); return r.length ? r[0].value : null; };
  const FrozenDate = { now: () => NOW * 1000 };
  const fn = new Function('q', 'g1', 'document', 'Date', 'HubStatus', 'HS',
    m[0] + '\nreturn podcastHealth();');
  return fn(q, g1, document, FrozenDate, HubStatus, { q, now: NOW, alerts: async () => [] }).then(() => ({ byId, chartsRow }));
}

const CHECKS = ['gateway', 'o11y_logs', 'o11y_metrics', 'o11y_traces', 'o11y_glitchtip', 'selftest'];
const checksResult = (vals) => CHECKS.map((c, i) =>
  ({ metric: { __name__: 'prod_ops_health_check', app: 'podcast', check: c }, value: [NOW, String(vals[i])] }));
const tsResult = (ageSec) =>
  [{ metric: { __name__: 'prod_ops_health_last_run_timestamp', app: 'podcast' }, value: [NOW, String(NOW - ageSec)] }];
const aggResult = (v) =>
  [{ metric: { __name__: 'prod_ops_health_aggregate', app: 'podcast' }, value: [NOW, String(v)] }];

let failures = 0;
// Printed as '## [': the Actions runner reads '##[error]' in a step's output as an error annotation.
const check = (name, cond, detail) => {
  name = name.replace(/##\[/g, '## [');
  if (cond) console.log('  ok  ' + name);
  else { failures++; console.log('  FAIL ' + name + (detail ? ' — ' + detail : '')); }
};

(async () => {
  // 1. all green, fresh run 46 min ago (mirrors the real 2026-08-29 VM state,
  //    incl. the 6th check "selftest" the static HTML has no card for)
  {
    console.log('scenario: all green, 46m old, 6th check present');
    const { byId, chartsRow } = await runScenario([
      ['prod_ops_health_last_run_timestamp', tsResult(46 * 60)],
      ['prod_ops_health_aggregate', aggResult(1)],
      ['prod_ops_health_check', checksResult([1, 1, 1, 1, 1, 1])],
    ]);
    check('aggregate dot green', byId.ph_agg.className === 'dot up', byId.ph_agg.className);
    check('overall GREEN', /dot up/.test(byId.ph_overall.innerHTML) && /GREEN/.test(byId.ph_overall.innerHTML), byId.ph_overall.innerHTML);
    for (const c of CHECKS.slice(0, 5))
      check(c + ' GREEN', /GREEN/.test(byId['ph_' + c].innerHTML), byId['ph_' + c].innerHTML);
    check('unknown check grows a card', !!byId.ph_selftest && /GREEN/.test(byId.ph_selftest.innerHTML), String(byId.ph_selftest && byId.ph_selftest.innerHTML));
    check('grown card sits before Last check', chartsRow.cards.length === 2 && chartsRow.cards[1].className === 'card' && chartsRow.cards[0].h3 && chartsRow.cards[0].h3.textContent === 'selftest', JSON.stringify(chartsRow.cards.map(c => c.h3 && c.h3.textContent)));
    check('age <1h (floor, not round)', /&lt;1h ago/.test(byId.ph_age.innerHTML), byId.ph_age.innerHTML);
    check('no STALE note when fresh', !/STALE/.test(byId.ph_age.innerHTML), byId.ph_age.innerHTML);
  }
  // 2. one degraded check → ORANGE, aggregate 0.5 → ORANGE
  {
    console.log('scenario: degraded (0.5) → ORANGE');
    const { byId } = await runScenario([
      ['prod_ops_health_last_run_timestamp', tsResult(3600)],
      ['prod_ops_health_aggregate', aggResult(0.5)],
      ['prod_ops_health_check', checksResult([1, 0.5, 1, 1, 1, 1])],
    ]);
    check('aggregate dot mid', byId.ph_agg.className === 'dot mid', byId.ph_agg.className);
    check('o11y_logs ORANGE', /dot mid/.test(byId.ph_o11y_logs.innerHTML) && /ORANGE/.test(byId.ph_o11y_logs.innerHTML), byId.ph_o11y_logs.innerHTML);
    check('gateway stays GREEN', /GREEN/.test(byId.ph_gateway.innerHTML), byId.ph_gateway.innerHTML);
  }
  // 3. hard failure → RED
  {
    console.log('scenario: failed (0) → RED');
    const { byId } = await runScenario([
      ['prod_ops_health_last_run_timestamp', tsResult(3600)],
      ['prod_ops_health_aggregate', aggResult(0)],
      ['prod_ops_health_check', checksResult([0, 1, 1, 1, 1, 1])],
    ]);
    check('aggregate dot red', byId.ph_agg.className === 'dot down', byId.ph_agg.className);
    check('gateway RED', /RED/.test(byId.ph_gateway.innerHTML), byId.ph_gateway.innerHTML);
  }
  // 4. staleness overrides green: last run 27h ago, values all 1
  {
    console.log('scenario: 27h old → STALE overrides green');
    const { byId } = await runScenario([
      ['prod_ops_health_last_run_timestamp', tsResult(27 * 3600)],
      ['prod_ops_health_aggregate', aggResult(1)],
      ['prod_ops_health_check', checksResult([1, 1, 1, 1, 1, 1])],
    ]);
    check('aggregate dot grey', byId.ph_agg.className === 'dot stale', byId.ph_agg.className);
    check('overall STALE not GREEN', /STALE/.test(byId.ph_overall.innerHTML) && !/GREEN/.test(byId.ph_overall.innerHTML), byId.ph_overall.innerHTML);
    check('gateway STALE', /STALE/.test(byId.ph_gateway.innerHTML), byId.ph_gateway.innerHTML);
    check('age shows 27h + STALE note', /27h ago/.test(byId.ph_age.innerHTML) && /check not running/.test(byId.ph_age.innerHTML), byId.ph_age.innerHTML);
  }
  // 5. nothing in VM (never ran, or >28h → last_over_time window empty)
  {
    console.log('scenario: no samples in 28h');
    const { byId } = await runScenario([]);
    check('aggregate dot grey', byId.ph_agg.className === 'dot stale', byId.ph_agg.className);
    check('overall grey dash', /dot stale/.test(byId.ph_overall.innerHTML) && /&mdash;/.test(byId.ph_overall.innerHTML), byId.ph_overall.innerHTML);
    for (const c of CHECKS.slice(0, 5))
      check(c + ' grey dash, not stuck ellipsis', /&mdash;/.test(byId['ph_' + c].innerHTML), byId['ph_' + c].innerHTML);
    check('age says no run in 28h', /no run in 28h/.test(byId.ph_age.innerHTML), byId.ph_age.innerHTML);
  }
  // 6. second refresh must not duplicate the grown card
  {
    console.log('scenario: refresh twice → grown card not duplicated');
    const { byId, chartsRow, document } = makeDom();
    const fixtures = [
      ['prod_ops_health_last_run_timestamp', tsResult(3600)],
      ['prod_ops_health_aggregate', aggResult(1)],
      ['prod_ops_health_check', checksResult([1, 1, 1, 1, 1, 1])],
    ];
    const q = async (query) => { for (const [n, r] of fixtures) if (query.includes(n)) return r; return []; };
    const g1 = async (mq) => { const r = await q(mq); return r.length ? r[0].value : null; };
    const fn = new Function('q', 'g1', 'document', 'Date', 'HubStatus', 'HS', m[0] + '\nreturn podcastHealth;');
    const ph = fn(q, g1, document, { now: () => NOW * 1000 }, HubStatus, { q, now: NOW, alerts: async () => [] });
    await ph(); await ph();
    check('one selftest card after two refreshes', chartsRow.cards.length === 2, String(chartsRow.cards.length));
    check('selftest still GREEN', /GREEN/.test(byId.ph_selftest.innerHTML), byId.ph_selftest.innerHTML);
  }

  // 7. Service levels: the page draws the status job's slo.json, grey when it is old, never green without numbers
  {
    console.log('scenario: service levels (Levels tab, Overview card, Projects band)');
    const row = (service, group, state, left, app) => ({ service, group, sli: 'availability', objective: 0.995, state, left, leftSeconds: left == null ? null : Math.round(left * 12096), budgetSeconds: 12096,
      ratio: { '28d': left == null ? null : 0.995 + left * 0.005, '7d': null, '1d': null }, daily: Array(28).fill(0.999), link: '#projects/' + (app || 'cl'), app: app || null });
    const rows = [row('Orrery www', 'Public sites and apps', 'meeting', 0.9, 'orrery'), row('analytics.closelistening.app', 'Telemetry intake', 'breached', -4.8, 'cl'), row('Hub status job', 'Platform', 'meeting', 1)];
    const takenAt = ago => new Date((NOW - ago) * 1000).toISOString();
    const run = async (doc, hash) => {
      const els = {};
      const document = { getElementById: id => els[id] || (els[id] = { innerHTML: '' }) };
      const fetchStub = async () => doc === null ? { ok: false, json: async () => ({}) } : doc instanceof Error ? (() => { throw doc; })() : { ok: true, json: async () => doc };
      const body = 'let SLO_DOC=null;' + mSloFetch[0] + '\n' + mSloPaint[0] + '\nreturn sloLevels();';
      await new Function('document', 'fetch', 'location', 'Date', 'HubSlo', 'HubProject', body)(document, fetchStub, { hash }, { now: () => NOW * 1000 }, HubSlo, require('../src/hub-project.js'));
      return els;
    };
    let e = await run({ takenAt: takenAt(60), rows }, '#overview');
    check('levels tab: breached row first in its group, groups as headings', /Telemetry intake/.test(e.slo_tab.innerHTML) && /dot down/.test(e.slo_tab.innerHTML) && /BREACHED|breached/.test(e.slo_tab.innerHTML), e.slo_tab.innerHTML.slice(0, 200));
    check('overview card: "2 of 3 meeting", red because one is breached', />2 of 3</.test(e.ov_slo.innerHTML) && /meeting/.test(e.ov_slo.innerHTML) && /color:#f85149/.test(e.ov_slo.innerHTML), e.ov_slo.innerHTML);
    check('projects band: empty off the Projects tab', e.pj_slo.innerHTML === '', e.pj_slo.innerHTML);
    e = await run({ takenAt: takenAt(60), rows }, '#projects/orrery/7d/prev/all');
    check('projects band: Orrery page shows Orrery rows only', /Orrery www/.test(e.pj_slo.innerHTML) && !/analytics\.closelistening/.test(e.pj_slo.innerHTML), e.pj_slo.innerHTML.slice(0, 200));
    e = await run({ takenAt: takenAt(60), rows }, '#projects');
    check('projects band: no app in the hash is Close Listening', /analytics\.closelistening/.test(e.pj_slo.innerHTML) && !/Orrery www/.test(e.pj_slo.innerHTML));
    e = await run({ takenAt: takenAt(20 * 60), rows }, '#overview');
    check('stale slo.json (20 min): every row grey, no green or red dot', /dot stale/.test(e.slo_tab.innerHTML) && !/dot up|dot down|dot mid/.test(e.slo_tab.innerHTML), e.slo_tab.innerHTML.slice(0, 200));
    check('stale slo.json: the card is grey, not red or green', /color:#7a7a8c/.test(e.ov_slo.innerHTML) && !/f85149/.test(e.ov_slo.innerHTML) && /old/.test(e.ov_slo.innerHTML), e.ov_slo.innerHTML);
    for (const [name, doc] of [['missing (404)', null], ['unreachable', new Error('offline')], ['not a snapshot', { rows: 'x' }]]) {
      e = await run(doc, '#overview');
      check('slo.json ' + name + ': says so, grey dash, nothing green', /missing or unreadable/.test(e.slo_tab.innerHTML) && /7a7a8c/.test(e.ov_slo.innerHTML) && !/dot up/.test(e.slo_tab.innerHTML + e.ov_slo.innerHTML), e.slo_tab.innerHTML);
    }
    // gen.sh wiring: the tab between Sites and Hosts, the card, the Projects slot, the module inlined, the refresh
    check('gen.sh: Levels tab sits between Sites and CI, CI before Hosts, in TABS too', /<a href="#sites"[^>]*>Sites<\/a><a href="#levels"[^>]*>Levels<\/a><a href="#ci"[^>]*>CI<\/a><a href="#hosts"/.test(src) && /TABS=\['overview','projects','sites','levels','ci','hosts'/.test(src));
    check('gen.sh: the CI section, hub-ci.js inlined, ci.json fetched and refreshed with the page', /<section class=tab id=t-ci>/.test(src) && /id=ci_tab/.test(src) && /cat .*\/hub-ci\.js"/.test(src) && /fetch\('\/ci\.json'/.test(src) && /sloLevels\(\);ciTab\(\);/.test(src));
    check('gen.sh: the section, the Overview card and the Projects slot exist', /<section class=tab id=t-levels>/.test(src) && /id=slo_tab/.test(src) && /id=ov_slo/.test(src) && /id=pj_slo/.test(src));
    check('gen.sh: hub-slo.js is inlined and refreshed with the page', /cat .*\/hub-slo\.js"/.test(src) && /function refresh\(\)\{sloLevels\(\);/.test(src));
    check('gen.sh: mobile first (a row stacks by default, one line from 641 px)', /\.slo-row\{[^}]*flex-direction:column/.test(src) && /@media\(min-width:641px\)\{\s*\.slo-row\{display:grid/.test(src));
  }

  // 8. CI tab: the page's own code (routes, the run page's fetches, the 30 s refresh) over a stub DOM and fetch
  {
    console.log('scenario: CI tab (list, run page, logs, refresh, filters)');
    const HubCi = require('../src/hub-ci.js'), JOB = require('../src/ci-job.js');
    const FX = path.join(__dirname, 'fixtures-ci'), CNOW = Date.parse('2026-11-26T22:03:00Z') / 1000;
    const repos = ['chipi/closelistening-studio', 'chipi/closelistening-common', 'chipi/closelistening-player', 'chipi/closelistening-integration', 'chipi/infra'];
    const col = await JOB.collect({ api: JOB.fixtureApi(FX), now: CNOW, repos, state: JOB.emptyState() });
    const rid = 45889548679, det = Object.values(col.details).find(d => d.repo.endsWith('closelistening-common') && d.id === rid) || Object.values(col.details).find(d => d.repo.endsWith('closelistening-common'));
    const jid = det.jobs[0].id, logText = '# ci-log: 3 lines in the full log; all kept\nok\n##[error]<b>bad</b>\n';
    const mCi = src.match(/let CI_DOC=null,CI_LOADED[\s\S]*?location\.hash=HubCi\.listHref\(\{[^\n]*\}\);\}\);/);
    check('gen.sh: the CI page code is in the page', !!mCi);
    const mk = (hash, o) => {
      o = o || {};
      const els = {}, calls = [], handlers = {}, loc = { hash };
      const el = id => els[id] || (els[id] = { id, innerHTML: '', value: '', addEventListener: (t, f) => { handlers[t] = f; }, querySelectorAll: () => [], scrollIntoView: () => calls.push('into:' + id) });
      const document = { getElementById: el };
      const fetchStub = async u => {
        calls.push(u);
        if (u === '/ci.json') return { ok: true, json: async () => col.doc };
        if (u === '/ci-runs/' + det.repo.split('/').pop() + '/' + det.id + '.json') return o.noRun ? { ok: false, status: 404 } : { ok: true, json: async () => det };
        const lm = u.match(/^\/ci-logs\/[^/]+\/(\d+)\.txt$/);
        if (lm) return +lm[1] === jid ? { ok: true, text: async () => logText } : { ok: false, status: 404 };
        if (/^\/vm\/api\/v1\/query\?/.test(u)) { if (o.vmDown) throw new Error('vm down'); return { ok: true, json: async () => ({ data: { result: [{ value: [0, '0.25'] }] } }) }; }
        throw new Error('unexpected ' + u);
      };
      const win = { scrollTo: () => calls.push('scrollTo') };
      const ctx = new Function('document', 'fetch', 'location', 'Date', 'HubCi', 'window', mCi[0] + '\nreturn {ciTab,ciRoute,ciPaint};')(document, fetchStub, loc, { now: () => CNOW * 1000 + 60000, parse: Date.parse }, HubCi, win);
      return { els, calls, handlers, loc, ctx };
    };
    let t = mk('#ci/run/' + det.repo.split('/').pop() + '/' + det.id);
    t.ctx.ciPaint();
    check('ci page: nothing is drawn before ci.json has been read (no flash of "missing")', t.els.ci_tab === undefined || t.els.ci_tab.innerHTML === '');
    await t.ctx.ciTab();
    const h1 = t.els.ci_tab.innerHTML;
    check('ci page: the run page opens from the hash, fetches its file and the finished jobs\' logs once each', t.calls.filter(c => /^\/ci-runs\//.test(c)).length === 1 && t.calls.filter(c => /^\/ci-logs\//.test(c)).length === det.jobs.filter(j => j.status === 'completed' && j.conclusion !== 'skipped').length, t.calls);
    check('ci page: the run page shows the job, its steps, the log with the ##[error] line marked and escaped, and the job without a log says so', /All runs/.test(h1) && />Steps</.test(h1) && /class="ln err">##\[error\]&lt;b&gt;bad&lt;\/b&gt;/.test(h1) && !/<b>bad<\/b>/.test(h1) && (det.jobs.length === 1 || /not fetched yet/.test(h1)), h1.slice(0, 200));
    check('ci page: the route scrolls to the top once', t.calls.filter(c => c === 'scrollTo').length === 1);
    const before = t.calls.length;
    await t.ctx.ciTab(); await t.ctx.ciTab();
    check('ci page: the refresh re-reads ci.json only: a finished run and its logs are not fetched again, and the page is unchanged', t.calls.slice(before).every(c => c === '/ci.json' || c === 'scrollTo') && t.els.ci_tab.innerHTML === h1, t.calls.slice(before));
    check('ci page: the refresh does not scroll the page again', t.calls.filter(c => c === 'scrollTo').length === 1);
    t = mk('#ci/run/' + det.repo.split('/').pop() + '/' + det.id, { noRun: true });
    await t.ctx.ciTab();
    check('ci page: a run with no detail file says so and links to GitHub, no log is asked for', /No detail for run/.test(t.els.ci_tab.innerHTML) && /Open it on GitHub/.test(t.els.ci_tab.innerHTML) && !t.calls.some(c => /^\/ci-logs\//.test(c)));
    t = mk('#ci/runs/2/infra/failure');
    await t.ctx.ciTab();
    check('ci page: a filtered, paged list route is drawn from the hash, with no run or log fetch', /<option value="infra" selected>/.test(t.els.ci_tab.innerHTML) && /<option value="failure" selected>/.test(t.els.ci_tab.innerHTML) && !t.calls.some(c => /^\/ci-(runs|logs)\//.test(c)), t.calls);
    check('ci page: a filtered list opens at the past runs, not at the top', t.calls.includes('into:ci_runs') && !t.calls.includes('scrollTo'), t.calls);
    t.els.ci_f_repo = { id: 'ci_f_repo', value: 'closelistening-player' }; t.els.ci_f_concl = { id: 'ci_f_concl', value: 'cancelled' }; t.els.ci_f_when = { id: 'ci_f_when', value: 'any' };
    t.handlers.change({ target: t.els.ci_f_concl });
    check('ci page: changing a filter puts the page, repo and result in the hash (page 1), so reload and back keep them', t.loc.hash === '#ci/runs/1/closelistening-player/cancelled', t.loc.hash);
    t.loc.hash = '#ci/runs/1/infra/all/7d'; t.els.ci_f_when.value = 'period'; t.els.ci_f_repo.value = 'infra'; t.els.ci_f_concl.value = 'all';
    t.handlers.change({ target: t.els.ci_f_when });
    check('ci page: "when" keeps the chosen period in the hash', t.loc.hash === '#ci/runs/1/infra/all/7d/period', t.loc.hash);
    t = mk('#ci', { vmDown: true });
    await t.ctx.ciTab();
    await new Promise(r => setImmediate(r));
    check('ci page: with VictoriaMetrics down the Slot pressure card says so and the other cards are drawn', /VictoriaMetrics did not answer/.test(t.els.ci_tab.innerHTML) && /Median queue wait/.test(t.els.ci_tab.innerHTML));
    t = mk('#ci');
    await t.ctx.ciTab();
    const nScroll = t.calls.filter(c => c === 'scrollTo' || /^into:/.test(c)).length;
    check('ci page: the period row is drawn, the last 30 days chosen', /id=ci_period/.test(t.els.ci_tab.innerHTML) && /data-p=30d target=_self class=on/.test(t.els.ci_tab.innerHTML));
    t.loc.hash = '#ci/7d'; t.ctx.ciPaint(); await t.ctx.ciRoute();
    check('ci page: choosing a period redraws the cards for it and does not move the page', /data-p=7d target=_self class=on/.test(t.els.ci_tab.innerHTML) && /vs the 7 days before/.test(t.els.ci_tab.innerHTML) && t.calls.filter(c => c === 'scrollTo' || /^into:/.test(c)).length === nScroll, t.calls);
    await new Promise(r => setImmediate(r));
    const vmCalls = t.calls.filter(c => /^\/vm\//.test(c));
    check('ci page: the Slot pressure cards read the x3 and ci-1 gauges from /vm once per period (12 queries each per box: the period, the one before, today), 30 days then 7, and show the answer', vmCalls.length === 48 && vmCalls.filter(c => /box%3D%22x3%22|box="x3"/.test(decodeURIComponent(c))).length === 24 && vmCalls.filter(c => /box="ci-1"/.test(decodeURIComponent(c))).length === 24 && vmCalls.every(c => /x3_ci_/.test(decodeURIComponent(c)) && /&time=\d+$/.test(c)) && /Slot pressure \(X3\)<\/h3><div class=cv>25%</.test(t.els.ci_tab.innerHTML), vmCalls.length);
    t.loc.hash = '#ci/runs/1/all/all/7d/period'; t.ctx.ciPaint(); await t.ctx.ciRoute();
    check('ci page: a card\'s link (the runs of the period) opens at the past runs', t.calls[t.calls.length - 1] === 'into:ci_runs' && /finished in the period/.test(t.els.ci_tab.innerHTML), t.calls.slice(-3));
    t.loc.hash = '#ci';
    t.handlers.change({ target: { id: 'something_else' } });
    check('ci page: other changes in the tab are ignored', t.loc.hash === '#ci');
    check('gen.sh: the run page and log fetches, the hash routes, the select handler and the tab hook', /fetch\('\/ci-runs\/'/.test(src) && /fetch\('\/ci-logs\/'/.test(src) && /if\(t==='ci'\)\{ciPaint\(\);ciRoute\(\);\}/.test(src) && /div\.card\.ci\{/.test(src) && /pre\.ci-log\{[^}]*overflow:auto/.test(src) && /@media\(max-width:640px\)\{[^]*div\.card\.ci\{flex:0 0 calc\(50% - 4px\)/.test(src));
  }

  // ci-1 (2026-12-21): a host view beside the X3's, without the GPU cards
  {
    const ci1 = src.slice(src.indexOf('<div class="col sub" data-sub=ci-1>'), src.indexOf('<div class="col sub" data-sub=svc-1>'));
    check('gen.sh: ci-1 has a nav link and an overview link, a sub-tab, a host column with its own cards and service group, and no GPU or Docker-disk card',
      (src.match(/href="#hosts\/ci-1"/g) || []).length === 2 && /SUBS=\['prod','apps','mini','dgx','x3','ci-1','svc-1','delivery'\]/.test(src) && /data-dot=st_ci-1/.test(src) && /id=svc_ci-1 class=svcs/.test(ci1) && /id=ci1_cpu/.test(ci1) && /id=ci1_disk/.test(ci1)
      && !/GPU busy|GPU memory|eng_ci-1|Docker disk/.test(ci1) && /var-node=ci-1/.test(src), ci1.slice(0, 200));
    check('gen.sh: ci-1 reads its node metrics by instance, its units by service_up{box="ci-1"}, its freshness by HubStatus.boxes, and is refreshed with the page',
      /async function ci1\(\)\{\s*const X='\{instance="ci-1"\}'/.test(src) && !/x_gpu|node_drm/.test(src.slice(src.indexOf('async function ci1()'), src.indexOf('async function ci1()') + 2000).split('async function prod')[0]) && /service_up\{box="ci-1"\}/.test(src) && /'ci-1':\[\s*\['Runners','CI runner sync',\[\],\[\],'ci-runner-sync'\]/.test(src)
      && /\['st_ci-1',B\['ci-1'\]\]/.test(src) && /x3\(\);ci1\(\);svc1\(\);apps\(\);prod\(\)/.test(src) && /for\(const box of \['prod','mini','dgx','x3','ci-1','svc-1',\.\.\.HubStatus\.APP_BOXES\]\)/.test(src));
  }

  {
    const s1 = src.slice(src.indexOf('<div class="col sub" data-sub=svc-1>'), src.indexOf('<div class="col sub" data-sub=prod>'));
    check('gen.sh: svc-1 has a nav link and an overview link, a sub-tab, a host column with its own cards and service group, and no GPU or Docker-disk card',
      (src.match(/href="#hosts\/svc-1"/g) || []).length === 2 && /data-dot=st_svc-1/.test(src) && /id=svc_svc-1 class=svcs/.test(s1) && /id=svc1_cpu/.test(s1) && /id=svc1_disk/.test(s1)
      && !/GPU busy|GPU memory|eng_svc-1|Docker disk/.test(s1) && /var-node=svc-1/.test(src), s1.slice(0, 200));
    check('gen.sh: svc-1 reads its node metrics by instance, its units by service_up{box="svc-1"}, its freshness by HubStatus.boxes',
      /async function svc1\(\)\{\s*const X='\{instance="svc-1"\}'/.test(src) && /service_up\{box="svc-1"\}/.test(src) && /\['st_svc-1',B\['svc-1'\]\]/.test(src));
  }

  // the prod app boxes (chipi/infra IADR-012, 2027-01-01): one sub-tab, a row per box, one lamp for the three
  {
    const ap = src.slice(src.indexOf('<div class="col sub" data-sub=apps>'), src.indexOf('<div class="col sub" data-sub=prod>'));
    const fn = src.slice(src.indexOf('async function apps()'), src.indexOf('async function prod()'));
    check('gen.sh: the prod app boxes have a nav link and an overview link, a sub-tab with a row table, and a host-board link',
      (src.match(/href="#hosts\/apps"/g) || []).length === 2 && /data-dot=st_apps/.test(src) && /id=st_apps/.test(ap) && /id=apps_rows/.test(ap) && /var-node=prod-apps-1/.test(src), ap.slice(0, 200));
    check('gen.sh: apps() reads each box by its instance from HubStatus.APP_BOXES, and fresh() lamps the worst of the three',
      /for\(const b of HubStatus\.APP_BOXES\)/.test(fn) && /'\{instance="'\+b\+'"\}'/.test(fn) && /container_last_seen\{instance="'\+b\+'"/.test(fn)
      && /\['st_apps',worstBox\(HubStatus\.APP_BOXES\.map\(b=>B\[b\]\)\)\]/.test(src), fn.slice(0, 200));
  }

  // the prod app boxes' service cards (2027-01-01): the websites moved to prod-apps-2; cAdvisor stands in for the inventory
  {
    const sv = src.slice(src.indexOf('const SVCS={'), src.indexOf(' mini:['));
    const prodPart = sv.slice(0, sv.indexOf("'prod-apps-1':["));
    check('gen.sh: the Websites card sits under prod-apps-2, not prod-podcast, and each app box has a collectors card and a section',
      /'prod-apps-2':\[\s*\['Websites','Static sites',\['websites-nginx'\]/.test(sv) && !/websites-nginx/.test(prodPart)
      && ['prod-apps-1', 'prod-apps-2', 'prod-apps-3'].every(b => sv.includes("['Collectors · " + b + "','Alloy and cAdvisor',['alloy','cadvisor'],[]]") && src.includes('<div id=svc_' + b + ' class=svcs></div>')), sv.slice(0, 300));
    check('gen.sh: the service loop covers HubStatus.APP_BOXES and reads their containers from cAdvisor (cadvisorState)',
      /for\(const box of \['prod','mini','dgx','x3','ci-1','svc-1',\.\.\.HubStatus\.APP_BOXES\]\)/.test(src) && /const st=appBox\?await cadvisorState\(box\)/.test(src)
      && /async function cadvisorState\(b\)\{/.test(src) && /time\(\)-container_last_seen\{/.test(src));
  }

  // prod service cards: the Database card (postgres-exporter), the Background jobs freshness and the
  // in-place restarts, run against stub VM answers
  {
    console.log('scenario: prod service cards (database, jobs, restarts)');
    const mS = src.match(/const DGXMODE=[\s\S]*?\nasync function services\(\)\{[\s\S]*?\n\}\n/);
    check('gen.sh: services() and its Postgres/jobs helpers found', !!mS);
    const run = async (o) => {
      const prodBlock = mS[0].match(/ prod:\[([\s\S]*?)\n mini:/)[1];
      const prodCtrs = [...prodBlock.matchAll(/\['[^']*','[^']*',\[([^\]]*)\]/g)].flatMap(x => x[1].match(/'[^']+'/g) || []).map(s => s.slice(1, -1));
      const r = (v, metric) => [{ metric: metric || {}, value: [0, String(v)] }];
      const qStub = async (e) => {
        if (/container_uptime_seconds\{box="prod"\}/.test(e)) return prodCtrs.map(n => ({ metric: { name: n, state: 'running' }, value: [0, '86400'] }));
        if (/pg_up/.test(e)) return o.pgUp == null ? [] : r(o.pgUp);
        if (/numbackends/.test(e)) return r(o.conn == null ? 18 : o.conn);
        if (/max_connections/.test(e)) return r(100);
        if (/blks_hit/.test(e)) return r(1);
        if (/pg_database_size_bytes/.test(e)) return r(2e7);
        if (/max_tx_duration/.test(e)) return r(0);
        if (/deadlocks/.test(e)) return r(0);
        if (/podcast_pipeline_last_success_age_seconds/.test(e)) return [{ metric: { command_type: 'full_incremental_pipeline' }, value: [0, String(o.pipe || 13600)] }, { metric: { command_type: 'corpus_enrichment' }, value: [0, '12500'] }];
        if (/podcast_digest_last_success_age_seconds/.test(e)) return [{ metric: { cadence: 'recommendations' }, value: [0, String(o.rec || 2405012)] }, { metric: { cadence: 'daily_recap' }, value: [0, '131941'] }];
        if (/prod_oom_kill\{instance="prod-podcast"\}\[7d\]/.test(e)) return o.oom ? r(o.oom, { container: 'player-api-1' }) : [];
        if (/changes_prometheus\(container_start_time_seconds\{instance="prod-podcast",name!=""\}\[7d\]/.test(e)) return o.r7 ? r(o.r7, { name: 'player-api-1' }) : [];
        if (/changes_prometheus\(container_start_time_seconds\{instance="prod-podcast",name!=""\}\[24h\]/.test(e)) return o.r1 ? r(o.r1, { name: 'player-api-1' }) : [];
        return [];
      };
      const el = { innerHTML: '' };
      const doc = { getElementById: id => id === 'svc_prod' ? el : null };
      const f = new Function('q', 'document', 'uptime', 'fmtUp', 'G', 'DGXDASH', 'X3DASH', 'HubStatus', mS[0] + '\nreturn services;');
      await f(qStub, doc, { c: {} }, s => Math.round(s / 3600) + 'h', 'https://g', 'https://g', 'https://g', require('../src/hub-status.js'))();
      const card = title => (el.innerHTML.split('<a class=card').find(c => c.includes('</span>' + title + '</h3>')) || '');
      return { card, lamp: title => ((card(title).match(/class="dot ([a-z]+)"/) || [])[1]) };
    };
    let v = await run({ pgUp: 1 });
    check('database card: green with connections, cache hit, size, longest tx and deadlocks', v.lamp('Database') === 'up' && /conn 18 \/ 100 &middot; cache hit 1h 100\.00%/.test(v.card('Database')) && /size 20 MB &middot; longest tx 0m &middot; deadlocks 24h 0/.test(v.card('Database')), v.card('Database'));
    check('background jobs card: pipeline and digest ages, quiet daily_recap is not amber', v.lamp('Background jobs') === 'up' && /pipeline ok 3\.8h ago &middot; enrichment 3\.5h ago/.test(v.card('Background jobs')) && /digests ok: daily recap 36\.7h, recommendations 27\.8d/.test(v.card('Background jobs')), v.card('Background jobs'));
    v = await run({ pgUp: 0 });
    check('database card: red when pg_up is 0', v.lamp('Database') === 'down' && /pg_up 0/.test(v.card('Database')));
    // the prod app boxes: no inventory, so cadvisorState() turns cAdvisor's last-seen and start times into rows
    const runApp = async (lastSeenAgo) => {
      const qStub = async (e) => {
        if (/time\(\)-container_last_seen\{instance="prod-apps-2"/.test(e)) return ['websites-nginx', 'alloy', 'cadvisor'].map(n => ({ metric: { name: n }, value: [0, String(lastSeenAgo)] }));
        if (/time\(\)-container_start_time_seconds\{instance="prod-apps-2"/.test(e)) return ['websites-nginx', 'alloy', 'cadvisor'].map(n => ({ metric: { name: n }, value: [0, '7200'] }));
        return [];
      };
      const el = { innerHTML: '' };
      const doc = { getElementById: id => id === 'svc_prod-apps-2' ? el : null };
      const f = new Function('q', 'document', 'uptime', 'fmtUp', 'G', 'DGXDASH', 'X3DASH', 'HubStatus', mS[0] + '\nreturn services;');
      await f(qStub, doc, { c: {} }, s => Math.round(s / 3600) + 'h', 'https://g', 'https://g', 'https://g', require('../src/hub-status.js'))();
      const card = title => (el.innerHTML.split('<a class=card').find(c => c.includes('</span>' + title + '</h3>')) || '');
      return { card, lamp: title => ((card(title).match(/class="dot ([a-z]+)"/) || [])[1]) };
    };
    let a = await runApp(20);
    check('prod-apps-2: the Static sites card is green from cAdvisor, with uptime, and links the box\'s host board',
      a.lamp('Static sites') === 'up' && /up 2h/.test(a.card('Static sites')) && /var-node=prod-apps-2/.test(a.card('Static sites')), a.card('Static sites'));
    check('gen.sh: prod-apps-1 has Bathys\'s cards, the site card with bathys.org\'s probe',
      /'prod-apps-1':\[\s*\['Bathys','Site and API',\['bathys-prod-web-1','bathys-prod-api-1'\],\['bathys\.org'\]\]/.test(src)
      && ['Database', 'Feeds worker', 'Telemetry'].every(t => src.includes("['Bathys','" + t + "',")));
    a = await runApp(600);
    check('prod-apps-2: a container cAdvisor has not seen for 10 min reads not running (red)', a.lamp('Static sites') === 'down' && /0\/1 running/.test(a.card('Static sites')), a.card('Static sites'));
    v = await run({ pgUp: 1, conn: 85 });
    check('database card: amber over 80% of max_connections', v.lamp('Database') === 'mid' && /connections over 80%/.test(v.card('Database')));
    v = await run({ pgUp: 1, rec: 40 * 86400, pipe: 30 * 3600 });
    check('background jobs card: amber when the nightly is over 26 h old', v.lamp('Background jobs') === 'mid' && /pipeline last ok 30\.0h ago/.test(v.card('Background jobs')), v.card('Background jobs'));
    v = await run({ pgUp: 1, rec: 41 * 86400 });
    check('background jobs card: amber when the monthly recommendations digest is over 40 days old (its alert\'s threshold)', v.lamp('Background jobs') === 'mid' && /recommendations digest last sent 41\.0d ago/.test(v.card('Background jobs')), v.card('Background jobs'));
    v = await run({ pgUp: 1, r7: 2, r1: 1 });
    check('restarts: counted on the card over 7 days, amber after one in 24 h', v.lamp('Player app') === 'mid' && /restarts 7d 2/.test(v.card('Player app')) && /restarted in 24h/.test(v.card('Player app')), v.card('Player app'));
    v = await run({ pgUp: 1, oom: 3 });
    check('OOM kills: the classifier\'s named kills on the card, amber for the week', v.lamp('Player app') === 'mid' && /OOM kills 7d 3/.test(v.card('Player app')) && /OOM kill this week/.test(v.card('Player app')), v.card('Player app'));
    v = await run({ pgUp: 1, r7: 2 });
    check('restarts: older than 24 h only counted, the lamp stays green', v.lamp('Player app') === 'up' && /restarts 7d 2/.test(v.card('Player app')), v.card('Player app'));

    // the statements table: the apps' statements only, the exporter's (role monitor) on one line
    const seen = [];
    const qT = async (e) => {
      seen.push(e);
      if (/user="monitor"/.test(e)) return [{ metric: {}, value: [0, '33.2'] }];
      if (/topk\(5/.test(e)) return [{ metric: { queryid: '11', user: 'player_rw' }, value: [0, '2.5'] }, { metric: { queryid: '12', user: 'operator_rw' }, value: [0, '4.0'] }];
      if (/calls_total/.test(e)) return [{ metric: { queryid: '11', user: 'player_rw' }, value: [0, '1000'] }, { metric: { queryid: '12', user: 'operator_rw' }, value: [0, '2000'] }];
      if (/seconds_total/.test(e)) return [{ metric: {}, value: [0, '46.1'] }];
      return [];
    };
    const tEl = { innerHTML: '' };
    const fT = new Function('q', 'document', mS[0] + '\nreturn pgTop;');
    await fT(qT, { getElementById: id => id === 'pgtop' ? tEl : null })();
    const rows = tEl.innerHTML.split('<tr>').slice(1);
    check('statements table: the monitor role left out of the top 5, sorted by total time, mean per call', seen.filter(e => /topk|calls_total/.test(e)).every(e => /user!="monitor"/.test(e)) && /operator_rw<\/td><td><code>12<\/code><\/td><td class=u>2000<\/td><td class=u>4\.0 s<\/td><td class=u>2\.00 ms/.test(rows[0]) && /player_rw/.test(rows[1]), tEl.innerHTML);
    check('statements table: the exporter\'s share on the last line', /role monitor\): 33\.2 s of 46\.1 s/.test(rows[2]), rows[2]);
  }

  // the Overview's Speed column: p95 against the week before, a capped slowest route
  {
    const mP = src.match(/function perfCell\(r\)\{[\s\S]*?\n\}/);
    check('gen.sh: perfCell() found', !!mP);
    const perfCell = new Function(mP[0] + '\nreturn perfCell;')();
    check('speed: slower by more than 20% is red with the week before', /p95 1\.17 s <span style=color:#f85149>&#9650; vs 868 ms<\/span>/.test(perfCell({ cur: 1.168, prev: 0.868, worst: null, cap: 60 })));
    check('speed: within 20% reads equal', /p95 46 ms <span class=s>= 49 ms<\/span>/.test(perfCell({ cur: 0.046, prev: 0.049, worst: null, cap: 60 })));
    check('speed: a slowest route past the last bucket reads over the cap, its name escaped', /slowest <code>\/a\/&lt;b&gt;<\/code> &gt; 60 s/.test(perfCell({ cur: 1, prev: null, worst: { name: '/a/<b>', v: 60 }, cap: 60 })));
    check('speed: no metrics for a static site', /no request metrics/.test(perfCell(null)));
  }

  if (failures) { console.log('TEST_PAGE FAIL (' + failures + ')'); process.exit(1); }
  console.log('TEST_PAGE PASS');
})();
