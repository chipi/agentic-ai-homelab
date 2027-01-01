#!/usr/bin/env node
// Deterministic test of hub-status.js: each area's verdict from fixture VictoriaMetrics series and a
// fixture alert list, no page involved. Run: node infra/homelab-home/test_status.js (exit 0 = PASS)
'use strict';
const HS = require('../src/hub-status.js');

const NOW = 1788047143;
const vec = (value, labels = {}, ts = NOW) => ({ metric: labels, value: [ts, String(value)] });
const src = (fixtures, alerts = []) => ({
  now: NOW,
  q: async e => { for (const [needle, r] of fixtures) if (e.includes(needle)) return typeof r === 'function' ? r(e) : r; return []; },
  alerts: async () => { if (alerts instanceof Error) throw alerts; return alerts; },
});

let failed = 0;
const check = (name, cond, got) => { if (cond) console.log('ok   ' + name); else { failed++; console.error('FAIL ' + name + (got !== undefined ? ' (got ' + JSON.stringify(got) + ')' : '')); } };

(async () => {
  // sites
  const probes = (cur, d1) => [
    ['[24h:1m]', Object.entries(d1).map(([h, v]) => vec(v, { host: h }))],
    ['last_over_time(probe_success', Object.entries(cur).map(([h, v]) => vec(v, { host: h }))],
    ['mini_vm_egress_ok', [vec(1)]],
  ];
  let s = await HS.sites(src(probes({ a: 1, b: 1 }, { a: 1, b: 1 })));
  check('sites: all up and 24h >= 99.9% is up', s.state === 'up' && s.up === 2 && s.total === 2, s);
  s = await HS.sites(src(probes({ a: 1, b: 0 }, { a: 1, b: 1 })));
  check('sites: a host down now is down, named', s.state === 'down' && s.down.join() === 'b', s);
  s = await HS.sites(src(probes({ a: 1, b: 1 }, { a: 1, b: 0.995 })));
  check('sites: 24h under 99.9% is mid, lowest named', s.state === 'mid' && s.lowest.host === 'b', s);
  s = await HS.sites(src([...probes({ a: 0 }, { a: 1 }).slice(0, 2), ['mini_vm_egress_ok', [vec(0)]]]));
  check('sites: mini offline is stale, not down', s.state === 'stale' && s.offline, s);
  s = await HS.sites(src([]));
  check('sites: no probe data is stale', s.state === 'stale' && s.total === 0, s);

  // boxes
  const b = await HS.boxes(src([['mini_cpu_used_percent', [vec(5, {}, NOW - 30)]], ['DCGM_FI_DEV_GPU_TEMP', [vec(40, {}, NOW - 400)]], ['node_load1{instance="x3"}', [vec(1, {}, NOW - 60)]], ['node_load1{instance="ci-1"}', [vec(1, {}, NOW - 90)]]]));
  check('boxes: 30 s old is up, 400 s old is stale, none is down', b.mini.state === 'up' && b.dgx.state === 'stale' && b.prod.state === 'down', b);
  check('boxes: the X3 reads its own collector', b.x3.state === 'up' && b.x3.ageSeconds === 60, b.x3);
  {
    const bx = await HS.boxes(src([['node_load1{instance="prod-apps-2"}', [vec(1, {}, NOW - 45)]]]));
    check('boxes: the three prod app boxes each read their own node_load1; one sending is up, the silent ones down',
      HS.APP_BOXES.join() === 'prod-apps-1,prod-apps-2,prod-apps-3' && bx['prod-apps-2'].state === 'up' && bx['prod-apps-2'].ageSeconds === 45 && bx['prod-apps-1'].state === 'down' && bx['prod-apps-3'].state === 'down', bx);
  }
  check('boxes: ci-1 reads its own node_load1, and is down when it sends none', b['ci-1'].state === 'up' && b['ci-1'].ageSeconds === 90 && (await HS.boxes(src([])))['ci-1'].state === 'down', b['ci-1']);

  // podcast
  const ph = (tsAgo, agg, checks) => [
    ['prod_ops_health_last_run_timestamp', tsAgo == null ? [] : [vec(NOW - tsAgo)]],
    ['prod_ops_health_aggregate', agg == null ? [] : [vec(agg)]],
    ['prod_ops_health_check', Object.entries(checks).map(([c, v]) => vec(v, { check: c }))],
  ];
  let p = await HS.podcast(src(ph(3600, 1, { gateway: 1, o11y_logs: 0.5 })));
  check('podcast: fresh green is up; orange check is mid; missing expected check is null',
    p.state === 'up' && p.checks.o11y_logs === 'mid' && p.checks.o11y_traces === null && p.ageHours === 1, p);
  p = await HS.podcast(src(ph(27 * 3600, 1, { gateway: 1 })));
  check('podcast: older than 26 h is stale even when green', p.state === 'stale' && p.stale && p.checks.gateway === 'stale', p);
  p = await HS.podcast(src(ph(3600, 0, {})));
  check('podcast: aggregate 0 is down', p.state === 'down', p);

  // alerts
  const act = (name, sev, extra = {}) => ({ status: { state: 'active' }, labels: Object.assign({ alertname: name, severity: sev }, extra), annotations: { summary: name + ' summary' } });
  const a = await HS.alerts(src([], [act('disk-low', 'critical', { instance: 'mini' }), act('disk-low', 'critical', { instance: 'mini' }),
    act('slow', 'warning'), act('DatasourceNoData', 'critical'), { status: { state: 'suppressed' }, labels: { alertname: 'muted', severity: 'critical' } }]));
  check('alerts: critical deduped, warning kept, plumbing counted apart, inactive dropped',
    a.ok && a.critical.length === 1 && a.critical[0].instance === 'mini' && a.warning.length === 1 && a.plumbing === 1, a);
  const am = await HS.alerts(src([], [act('Cloudflare incident on a component we use', 'warning'), act('Home internet down (3m)', 'critical'), act('slow', 'warning')]));
  check('alerts: muted (good to know) names leave the warning and critical bars for info',
    am.critical.length === 0 && am.warning.length === 1 && am.info.length === 2, am);
  {
    // the hub's list is policies.yaml's: every muted route matched by one exact alertname
    const fs = require('fs'), path = require('path');
    const pol = fs.readFileSync(path.join(__dirname, '../../observability/backend/grafana/provisioning/alerting/policies.yaml'), 'utf8');
    const names = [...pol.matchAll(/matchers: \['alertname = "([^"]+)"'\]\s*\n\s*mute_time_intervals: \[always\]/g)].map(m => m[1]).sort();
    const hub = [...HS.MUTED].sort();
    check('alerts: MUTED equals policies.yaml\'s muted alertnames', names.length > 0 && JSON.stringify(names) === JSON.stringify(hub), { names, hub });
  }
  {
    // alert noise: per rule, firings, self-cleared within 30 min, median, still firing, muted, the bars
    const M = 60e3, ch = (name, change, at, extra = {}) => Object.assign({ name, change, at, instance: null, host: null, detail: null, severity: 'warning' }, extra);
    const flap = [0, 1, 2, 3, 4].flatMap(i => [ch('flappy', 'fired', i * 100 * M), ch('flappy', 'resolved', i * 100 * M + 10 * M)]);
    const n = HS.alertNoise(flap.concat([
      ch('slow', 'fired', 0), ch('slow', 'resolved', 300 * M),
      ch('bouncy', 'fired', 0, { instance: 'a' }), ch('bouncy', 'resolved', 5 * M, { instance: 'a' }),
      ch('bouncy', 'fired', 0, { instance: 'b' }), ch('bouncy', 'resolved', 6 * M, { instance: 'b' }),
      ch('bouncy', 'fired', 50 * M, { instance: 'a' }), ch('bouncy', 'resolved', 52 * M, { instance: 'a' }),
      ch('stuck', 'fired', 0), ch('orphan', 'resolved', 10 * M),
      ch('Cloudflare incident on a component we use', 'fired', 0)]));
    const by = Object.fromEntries(n.rules.map(r => [r.name, r]));
    check('noise: 5 firings is noisy, with self-cleared count and median', by.flappy.noisy && by.flappy.fired === 5 && by.flappy.selfCleared === 5 && by.flappy.medianMin === 10, by.flappy);
    check('noise: 3 self-cleared across instances is noisy at 3 firings', by.bouncy.noisy && by.bouncy.fired === 3 && by.bouncy.selfCleared === 3, by.bouncy);
    check('noise: one long firing is not noisy', !by.slow.noisy && by.slow.selfCleared === 0 && by.slow.medianMin === 300, by.slow);
    check('noise: an open firing counts as firing now, a resolve without its fire is ignored', by.stuck.firingNow === 1 && by.stuck.medianMin === null && by.orphan.fired === 0, n);
    check('noise: muted rules are counted and marked', by['Cloudflare incident on a component we use'].muted === true, n);
    check('noise: noisy rules first, count matches', n.noisy === 2 && n.rules[0].noisy && n.rules[1].noisy && !n.rules[2].noisy, n.rules.map(r => r.name));
    const runners = HS.alertNoise([ch('runner', 'fired', 0, { series: 'runner=a' }), ch('runner', 'fired', 1 * M, { series: 'runner=b' }),
      ch('runner', 'resolved', 5 * M, { series: 'runner=a' }), ch('runner', 'resolved', 7 * M, { series: 'runner=b' })]).rules[0];
    check('noise: overlapping series of one rule pair by their own labels', runners.fired === 2 && runners.selfCleared === 2 && runners.firingNow === 0 && runners.medianMin === 5, runners);
    check('noise: one line names the counts', HS.noiseLine(by.flappy) === 'flappy: fired 5×, 5 cleared by itself within 30 min, median 10 min', HS.noiseLine(by.flappy));
  }
  const ae = await HS.alerts(src([], new Error('401')));
  check('alerts: a failing alertmanager is ok:false, not an empty all-clear', ae.ok === false, ae);

  // needs you
  let n = await HS.needsYou(src([['queue_depth{service="triage-fleet",kind="bug"}', [vec(3)]], ['escalations_7d{service="triage-fleet"}', [vec(2)]]]));
  check('needsYou: bug queue + escalations', n.total === 5, n);
  n = await HS.needsYou(src([]));
  check('needsYou: no data is null, not 0', n.total === null, n);

  // delivery
  let d = await HS.delivery(src([['count(up{job="delivery"})', [vec(3)]], ['sum(up{job="delivery"})', [vec(3)]]]));
  check('delivery: all workers up, nothing wrong is up', d.state === 'up' && d.reasons.length === 0, d);
  d = await HS.delivery(src([['count(up{job="delivery"})', [vec(3)]], ['sum(up{job="delivery"})', [vec(2)]]]));
  check('delivery: a worker down is down', d.state === 'down', d);
  d = await HS.delivery(src([['count(up{job="delivery"})', [vec(3)]], ['sum(up{job="delivery"})', [vec(3)]], ['dead_lettered"}[1h]', [vec(1)]]]));
  check('delivery: a dead letter in the last hour is mid, with the reason', d.state === 'mid' && /dead-lettered/.test(d.reasons[0]), d);
  d = await HS.delivery(src([]));
  check('delivery: no workers is stale', d.state === 'stale', d);

  // credit
  let c = await HS.credit(src([['openrouter_account_usd', [vec(4.24)]]]));
  check('credit: $4.24 is not low (auto top-up refills it; operator, 2026-11-23)', c.low === false && c.leftUsd === 4.24, c);
  c = await HS.credit(src([['openrouter_account_usd', [vec(0.5)]]]));
  check('credit: under $1 is low', c.low === true && c.leftUsd === 0.5, c);
  c = await HS.credit(src([]));
  check('credit: no data is null and not low', c.leftUsd === null && c.low === false, c);

  // vendor balances (DeepSeek, Kimi: their own balance APIs; Z and Qwen have none)
  let vb = await HS.vendorBalances(src([['vendor_balance_amount', [vec(49.59, { vendor: 'moonshotai', currency: 'USD' }), vec(110, { vendor: 'deepseek', currency: 'CNY' })]]]));
  check('vendorBalances: one row per vendor and currency, sorted, in the vendor currency',
    vb.length === 2 && vb[0].vendor === 'deepseek' && vb[0].currency === 'CNY' && vb[0].left === 110 && vb[1].vendor === 'moonshotai' && vb[1].left === 49.59, vb);
  vb = await HS.vendorBalances(src([]));
  check('vendorBalances: no data is an empty list', Array.isArray(vb) && vb.length === 0, vb);

  // errors: GlitchTip issues first seen in the last 24 h, newest first; the page (no source) gets ok:false
  const iso = sec => new Date(sec * 1000).toISOString();
  const issues = [
    { id: 3, shortId: 'NEW-2', title: 'b', count: '4', firstSeen: iso(NOW - 600), status: 'unresolved', project: { slug: 'p2' } },
    { id: 2, shortId: 'NEW-1', title: 'a', count: '1', firstSeen: iso(NOW - 86000), status: 'resolved', project: { slug: 'p1' } },
    { id: 1, shortId: 'OLD-1', title: 'z', count: '9', firstSeen: iso(NOW - 90000), status: 'unresolved', project: { slug: 'p1' } },
  ];
  let asked = '';
  const er = await HS.errors(Object.assign(src([]), { glitchtip: async p => { asked = p; return issues; } }));
  check('errors: open issues first seen in 24 h are listed, with project and count', er.ok && er.newCount === 1 &&
    er.new.map(x => x.id).join() === 'NEW-2' && er.new[0].project === 'p2' && er.new[0].count === 4, er);
  check('errors: new issues already resolved are counted, not listed', er.resolvedCount === 1 && !er.new.some(x => x.status === 'resolved'), er);
  check('isOpen: unresolved is open; resolved and ignored are not', HS.isOpen({ status: 'unresolved' }) && !HS.isOpen({ status: 'resolved' }) && !HS.isOpen({ status: 'ignored' }));
  check('errors: asks newest-first, all statuses, up to 100', asked.includes('sort=-first_seen') && asked.includes('limit=100') && asked.includes('query=&'), asked);
  const nosrc = await HS.errors(src([]));
  check('errors: without a GlitchTip source (the page) it says so, no throw', nosrc.ok === false && nosrc.reason, nosrc);
  const win = await HS.newIssues({ glitchtip: async () => issues }, NOW - 700);
  check('newIssues: the window is the caller\'s (the briefing\'s overnight)', win.map(x => x.id).join() === 'NEW-2', win);
  // ADR-0017: the stage's GlitchTip projects are <prod project>-stage; the hub's lists and the briefing are prod's
  const withStage = issues.concat([{ id: '9', shortId: 'STAGE-1', title: 'stage boom', count: '3', status: 'unresolved', firstSeen: new Date((NOW - 600) * 1000).toISOString(), project: { slug: 'player-api-stage' } }]);
  const ws = await HS.newIssues({ glitchtip: async () => withStage }, NOW - 700);
  check('newIssues: issues in a -stage project are left out', !ws.some(x => x.project === 'player-api-stage') && ws.map(x => x.id).join() === 'NEW-2', ws);

  // alertChanges + timeline (H7): every event carries its source and a reference; a failing source is named
  const ms = sec => sec * 1000;
  const ann = [
    { id: 11, time: ms(NOW - 3000), alertName: 'Cloudflare origin', newState: 'Alerting', prevState: 'Pending', text: 'Cloudflare origin {alertname=Cloudflare origin, instance=prod, severity=critical} - q=1' },
    { id: 12, time: ms(NOW - 2000), alertName: 'Cloudflare origin', newState: 'Normal', prevState: 'Alerting', text: 'Cloudflare origin {alertname=Cloudflare origin, grafana_instance=x, instance=prod, severity=critical}' },
    { id: 13, time: ms(NOW - 2500), alertName: 'Scrape down', newState: 'Pending', prevState: 'Normal', text: '' },
    { id: 14, time: ms(NOW - 2400), alertName: 'DatasourceNoData', newState: 'Alerting', prevState: 'Normal', text: '' },
  ];
  const ch = await HS.alertChanges({ annotations: async () => ann }, 0, ms(NOW));
  check('alertChanges: fired and resolved only, plumbing and pending left out, oldest first', ch.map(c => c.change + c.annotationId).join() === 'fired11,resolved12', ch);
  check('alertChanges: instance and severity from the labels (not grafana_instance)', ch[1].instance === 'prod' && ch[1].severity === 'critical', ch[1]);
  const logsAsked = [];
  const tsrc = Object.assign(src([['container_uptime_seconds', [{ metric: { box: 'prod', name: 'caddy' }, value: [NOW, '1500'] }]]]), {
    annotations: async () => ann,
    logs: async qq => { logsAsked.push(qq); return [{ _time: iso(NOW - 2800), _msg: 'prod deploy success sha-1', event_type: 'deploy', status: 'success', app: 'podcast_scraper', env: 'prod' },
                                                 { _time: iso(NOW - 999999), _msg: 'too old', event_type: 'deploy' }]; },
    glitchtip: async () => issues,
  });
  const flat = t => Object.values(t.byKind).flat();
  // a line is '<local> — <what> — <ref>'; what may itself hold ' — ' ("DR drill — exercise"), a ref never does
  const SEP = ' — ', LOC = e => e.line.slice(0, e.line.indexOf(SEP)), REF = e => e.line.slice(e.line.lastIndexOf(SEP) + 3), WHAT = e => e.line.slice(e.line.indexOf(SEP) + 3, e.line.lastIndexOf(SEP));
  const tl = await HS.timeline(tsrc, ms(NOW - 3600), ms(NOW));
  check('timeline: grouped by kind, each kind oldest first, every kind present', Object.keys(tl.byKind).join() === 'alert,deploy,backup,drill,drift,ci_failure,error,container_start' &&
    tl.byKind.alert.map(REF).join() === 'Grafana annotation 11,Grafana annotation 12' && tl.byKind.deploy.length === 1 && tl.byKind.error.length === 1 && tl.byKind.container_start.length === 1 && tl.byKind.backup.length === 0, tl.byKind);
  check('timeline: counts per kind match the lists', Object.entries(tl.counts).every(([k, n]) => tl.byKind[k].length === n) && tl.count === flat(tl).length, tl.counts);
  check('timeline: every event is one line with a time, what and a ref, and no UTC at', flat(tl).every(e => !('at' in e) && LOC(e) && WHAT(e) && REF(e) && e.line.split(SEP).length >= 3), flat(tl));
  check('timeline: events outside the window are left out', !flat(tl).some(e => /too old/.test(WHAT(e))), flat(tl));
  check('timeline: the container start is now minus its uptime', LOC(tl.byKind.container_start[0]) === new Date((NOW - 1500) * 1000).toLocaleString('en-GB', { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }), tl.byKind.container_start);
  check('timeline: only failed CI runs are asked for', /event_type:ci_run status:failure/.test(logsAsked[0]) && /deploy OR backup OR drill OR drift/.test(logsAsked[0]), logsAsked);
  const prov = await HS.alertChanges({ annotations: async () => [{ id: 21, time: ms(NOW - 100), alertName: 'Cloudflare incident on a component we use', newState: 'Alerting', prevState: 'Pending',
    text: 'Cloudflare incident on a component we use {alertname=Cloudflare incident on a component we use, host=homelab, impact=minor, link=https://www.cloudflarestatus.com/incidents/x, name=Network Performance Issues in APJC, severity=warning, status=identified} - q=1' }] }, 0, ms(NOW));
  check('alertChanges: a provider incident keeps its name, stage, impact and page; alert names with ", " survive',
    prov[0].detail === 'Network Performance Issues in APJC, identified, impact minor' && prov[0].link === 'https://www.cloudflarestatus.com/incidents/x' && prov[0].host === 'homelab', prov[0]);
  const tlProv = await HS.timeline(Object.assign({}, tsrc, { annotations: async () => [{ id: 22, time: ms(NOW - 100), alertName: 'Cloudflare cannot reach the prod origin, sustained across hosts', newState: 'Alerting', prevState: 'Normal',
    text: 'x {alertname=Cloudflare cannot reach the prod origin, sustained across hosts, host=prod-podcast, instance=homelab, link=https://e.x/1, severity=warning}' }] }), ms(NOW - 3600), ms(NOW));
  const pe = tlProv.byKind.alert[0];
  check('timeline: an alert names its host before the collector instance, and its ref carries the annotation id and link',
    /on prod-podcast$/.test(WHAT(pe)) && REF(pe) === 'Grafana annotation 22, https://e.x/1', pe);
  check('timeline: every event has a local time', flat(tlProv).every(e => /^\w{3} \d{1,2} \w{3}, \d\d:\d\d$/.test(LOC(e))), flat(tlProv).map(LOC));
  const tlBad = await HS.timeline(Object.assign({}, tsrc, { logs: async () => { throw new Error('vlogs down'); } }), ms(NOW - 3600), ms(NOW));
  check('timeline: a failing source is named in missing, the rest still there', tlBad.missing.length === 1 && /ops events.*vlogs down/.test(tlBad.missing[0]) && tlBad.byKind.alert.length === 2, tlBad.missing);

  // last night: 19:00 to 07:00 local, the night that ended at the latest 07:00 (built in local time, so any TZ works)
  const L = (d, h, m = 0) => new Date(2026, 10, d, h, m).getTime();
  const nightSrc = at => ({ now: at / 1000, q: async () => [], logs: async () => [{ _time: new Date(L(3, 22)).toISOString(), _msg: 'night deploy', event_type: 'deploy', status: 'success' }], glitchtip: async () => [],
    annotations: async () => [[L(3, 18, 59), 31], [L(3, 19, 0), 32], [L(4, 6, 59), 33], [L(4, 7, 0), 34]].map(([t, id]) => ({ id, time: t, alertName: 'a', newState: 'Alerting', prevState: 'Normal', text: '' })) });
  let tn = await HS.timeline(nightSrc(L(4, 11)), L(2, 11), L(4, 11));
  check('timeline: at 11:00 last night is yesterday 19:00 to today 07:00, its events flagged',
    tn.lastNight.from === new Date(L(3, 19)).toISOString() && tn.lastNight.to === new Date(L(4, 7)).toISOString() &&
    tn.byKind.alert.filter(e => e.lastNight).map(REF).join() === 'Grafana annotation 32,Grafana annotation 33', tn);
  check('timeline: lastNightLines hold every kind of the night in time order', tn.lastNightLines.map(l => l.slice(l.lastIndexOf(' — ') + 3).replace(/ _time .*/, '')).join() === 'Grafana annotation 32,VictoriaLogs ops_event deploy,Grafana annotation 33', tn.lastNightLines);
  check('timeline: a line holds one clock time, its own (an ISO time in a ref was copied as the time, 2026-11-04)', tn.lastNightLines.every(l => (l.match(/\b\d\d:\d\d\b/g) || []).length === 1) && /_time \d+ \(unix\)$/.test(tn.lastNightLines[1]), tn.lastNightLines);
  tn = await HS.timeline(nightSrc(L(4, 6)), L(2, 6), L(4, 6));
  check('timeline: at 06:00 the night still running is not "last night"; the one before is', tn.lastNight.to === new Date(L(3, 7)).toISOString() && !tn.byKind.alert.some(e => e.lastNight), tn.lastNight);
  check('timeline: lastNight has its local label', /^\w{3} \d{1,2} \w{3}, 19:00 to \w{3} \d{1,2} \w{3}, 07:00$/.test(tn.lastNight.local), tn.lastNight.local);

  // analytics (Umami): local-day periods, dev sites left out, one failing site reported, not dropped
  const asked2 = [];
  const usrc = { now: L(4, 11) / 1000, umami: async p => { asked2.push(p);
    // as Umami does: the sites a team owns come back only with includeTeams=true (the real ones all belong to teams)
    if (p.startsWith('/api/websites?')) return { data: [...(/[?&]includeTeams=true/.test(p) ? [{ id: 'a', name: 'site A', domain: 'a.eu' }, { id: 'b', name: 'site B', domain: 'b.com' }] : []), { id: 'd', name: 'A (dev)', domain: 'localhost' }] };
    if (p.startsWith('/api/websites/b/')) throw new Error('boom');
    if (p.includes('/stats?')) return { visitors: 5, pageviews: 9, visits: 6, bounces: 3 };
    if (p.includes('/active')) return { visitors: 1 };
    if (p.includes('type=referrer')) return [{ x: '', y: 4 }, { x: 'google.com', y: 2 }];
    return [{ x: '/', y: 7 }];
  } };
  const an = await HS.analytics(usrc);
  check('analytics: dev (localhost) sites left out, a failing site reported with its error', an.ok && an.sites.map(x => x.site).join() === 'site A,site B' && an.sites[1].error === 'boom', an.sites);
  check('analytics: today, yesterday, 7 days and the 7 before, with bounce %', an.sites[0].today.visitors === 5 && an.sites[0].yesterday.pageviews === 9 && an.sites[0].last7d.bouncePct === 50 && an.sites[0].previous7d, an.sites[0]);
  check('analytics: today starts at local midnight, yesterday is the local day before', asked2.some(p => p.includes('/a/stats?startAt=' + L(4, 0) + '&endAt=' + L(4, 11))) && asked2.some(p => p.includes('/a/stats?startAt=' + L(3, 0) + '&endAt=' + L(4, 0))), asked2.filter(p => p.includes('/a/stats')));
  check('analytics: direct traffic is not listed as a referrer; pages, countries, events, active kept', an.sites[0].top7d.referrers.map(r => r.name).join() === 'google.com' && an.sites[0].top7d.pages[0].name === '/' && an.sites[0].activeNow === 1 && /^\w{3} \d{1,2} \w{3}, 00:00 to now$/.test(an.periods.today), an.sites[0]);
  check('analytics: without an Umami source (the page) it says so', (await HS.analytics({ now: NOW })).ok === false);
  let inFlight = 0, maxInFlight = 0;
  await HS.analytics({ now: usrc.now, umami: async p => { inFlight++; maxInFlight = Math.max(maxInFlight, inFlight);
    await new Promise(r => setTimeout(r, 1)); try { return await usrc.umami(p); } finally { inFlight--; } } });
  check('analytics: one Umami request at a time (a burst of ~60 preceded the 2026-11-04 forward break)', maxInFlight === 1, maxInFlight);

  // fleetQueue (H6): the fleet's published inbox (fleet_inbox/v1), plus the open escalated backlog from GitHub.
  // Which escalations count (7 days, open issue, unreadable kept) is the fleet's: signal-fleet/mvp/test_units.py.
  const issueOf = (n, state, title, extra) => Object.assign({ repo: 'chipi/a', number: n, url: 'https://github.com/chipi/a/issues/' + n, state, title }, extra);
  const inboxDoc = { schema: 'fleet_inbox/v1', fleet: 'triage', generated_at: iso(NOW - 120), needs_you: 4,
    escalations_7d: [  // not in time order: the Hub sorts
      { ts: iso(NOW - 300), alertname: 'never filed', reason: 'r', fingerprint: 'grafana:zz', issue: null },
      { ts: iso(NOW - 3600), alertname: 'boom', reason: 'gate: no corroboration', fingerprint: 'glitchtip:X-1', issue: issueOf(9, 'open', 'boom issue') },
      { ts: iso(NOW - 100), alertname: 'unreadable one', reason: 'r', fingerprint: 'glitchtip:X-5', issue: issueOf(12, null, null, { error: 'HTTP 502' }) }],
    bug_queue: [{ title: 'a bug', fingerprint: 'glitchtip:Y-1', queued_at: iso(NOW - 100) }], queue_depth: { bug: 1, cleanup: 1 } };
  const fsrc = { now: NOW, fleetRepos: ['chipi/a', 'chipi/b'],
    fleetInbox: async () => inboxDoc,
    github: async p => {
      if (p.startsWith('/repos/chipi/a/issues?')) return [{ number: 9, title: 'boom issue', html_url: 'https://github.com/chipi/a/issues/9', created_at: iso(NOW - 2 * 86400) },
                                                       { number: 3, title: 'a PR', pull_request: {}, html_url: 'x', created_at: iso(NOW) }];
      if (p.startsWith('/repos/chipi/b/')) throw new Error('HTTP 404');
      throw new Error('unexpected ' + p);
    } };
  const fq = await HS.fleetQueue(fsrc);
  check('fleetQueue: the fleet\'s escalations in time order, plus its bug-queue proposals; the count is the fleet\'s',
    fq.ok && fq.escalations7d.map(e => e.signal).join() === 'boom,never filed,unreadable one' && fq.bugQueue.map(b => b.title).join() === 'a bug' && fq.needsYou === 4 && fq.needsYou === inboxDoc.needs_you, fq);
  check('fleetQueue: an issue the fleet could not read keeps state null and its error', fq.escalations7d[2].issue.state === null && fq.escalations7d[2].issue.error === 'HTTP 502', fq.escalations7d);
  check('fleetQueue: an escalation carries its filed issue, with state and title',
    fq.escalations7d[0].issue.number === 9 && fq.escalations7d[0].issue.url === 'https://github.com/chipi/a/issues/9' && fq.escalations7d[0].issue.state === 'open' && fq.escalations7d[0].issue.title === 'boom issue', fq.escalations7d[0]);
  check('fleetQueue: an escalation the fleet never filed has issue null, not a guess', fq.escalations7d[1].issue === null, fq.escalations7d[1]);
  check('fleetQueue: open escalated backlog without pull requests; a refused repo named in unreadable',
    fq.openEscalated.map(i => i.number).join() === '9' && fq.openEscalated[0].ageDays === 2 && fq.unreadable.length === 1 && /chipi\/b: HTTP 404/.test(fq.unreadable[0]), fq);
  check('fleetQueue: a fresh inbox is not stale and says when it was made', fq.stale === false && fq.generatedAt === inboxDoc.generated_at, fq);
  const old = await HS.fleetQueue(Object.assign({}, fsrc, { fleetInbox: async () => Object.assign({}, inboxDoc, { generated_at: iso(NOW - 3700) }) }));
  check('fleetQueue: an inbox older than an hour is still shown, marked stale', old.ok && old.stale === true && old.needsYou === 4, old);
  const noTime = await HS.fleetQueue(Object.assign({}, fsrc, { fleetInbox: async () => Object.assign({}, inboxDoc, { generated_at: 'garbage' }) }));
  check('fleetQueue: an inbox with no readable time is stale, not fresh', noTime.stale === true, noTime);
  const wrong = await HS.fleetQueue(Object.assign({}, fsrc, { fleetInbox: async () => Object.assign({}, inboxDoc, { schema: 'fleet_inbox/v2' }) }));
  check('fleetQueue: another schema version is refused with the reason, not misread', wrong.ok === false && /fleet_inbox\/v2/.test(wrong.reason), wrong);
  const missing = await HS.fleetQueue(Object.assign({}, fsrc, { fleetInbox: async () => { throw new Error('ENOENT inbox.json'); } }));
  check('fleetQueue: a missing inbox file is reported, not thrown', missing.ok === false && /ENOENT/.test(missing.reason), missing);
  check('fleetQueue: without a fleet source (the page) it says so', (await HS.fleetQueue({ now: NOW })).ok === false);
  check('fleetQueue: exactly one needs-you line per counted item, each saying its issue state or "no issue filed"',
    fq.needsYouLines.length === fq.needsYou && /chipi\/a#9 \(open\) https:\/\/github.com\/chipi\/a\/issues\/9$/.test(fq.needsYouLines[0]) &&
    /no issue filed$/.test(fq.needsYouLines[1]) && /\(state unknown\) https/.test(fq.needsYouLines[2]) && /^bug proposal waiting for your yes: a bug$/.test(fq.needsYouLines[fq.needsYouLines.length - 1]), fq.needsYouLines);
  check('fleetQueue: one open-escalated line per open issue, with its age and link', fq.openEscalatedLines.length === fq.openEscalatedCount &&
    fq.openEscalatedLines[0] === 'chipi/a#9 — boom issue — open 2 days — https://github.com/chipi/a/issues/9', fq.openEscalatedLines);

  // capacity: every host, the X3 included (2026-11-04), from node metrics with its instance label
  const capAsked = [];
  const cap = await HS.capacity({ now: NOW, q: async e => { capAsked.push(e); return [vec(42)]; } });
  check('capacity: mini, dgx, prod, x3, ci-1 and svc-1, each with disk free and memory used', ['mini', 'dgx', 'prod', 'x3', 'ci-1', 'svc-1'].every(b => cap[b] && cap[b].diskFreePct === 42 && cap[b].memUsedPct === 42), cap);
  check('capacity: the X3 reads its own instance', capAsked.some(e => /instance="x3",mountpoint="\/"/.test(e)) && capAsked.some(e => /MemAvailable_bytes\{instance="x3"\}/.test(e)), capAsked.filter(e => /x3/.test(e)));
  check('capacity: ci-1 reads its own instance', capAsked.some(e => /instance="ci-1",mountpoint="\/"/.test(e)) && capAsked.some(e => /MemAvailable_bytes\{instance="ci-1"\}/.test(e)), capAsked.filter(e => /ci-1/.test(e)));
  check('capacity: each prod app box, with disk free and memory used from its own instance',
    HS.APP_BOXES.every(b => cap[b] && cap[b].diskFreePct === 42 && cap[b].memUsedPct === 42 && capAsked.some(e => e.includes('instance="' + b + '",mountpoint="/"')) && capAsked.some(e => e.includes('MemAvailable_bytes{instance="' + b + '"}'))), capAsked.filter(e => /prod-apps/.test(e)));
  check('capacity: svc-1 reads its own instance', capAsked.some(e => /instance="svc-1",mountpoint="\/"/.test(e)) && capAsked.some(e => /MemAvailable_bytes\{instance="svc-1"\}/.test(e)), capAsked.filter(e => /svc-1/.test(e)));

  // assistantSpend: the Spend tab's windows (completed UTC days), the chat route split by api_base
  const sqls = [];
  const asrc = { now: Date.UTC(2026, 10, 4, 13) / 1000, litellmSql: async s => { sqls.push(s); return ['x3|10|0|5000', 'dgx|4|0|900', 'alibaba|4|0.0011|700', 'openrouter|2|0.0042|800']; } };
  const as = await HS.assistantSpend(asrc);
  check('assistantSpend: month, 30d, 7d, yesterday, each split x3 / dgx / alibaba / openrouter with local and homelab shares',
    as.ok && ['month', '30d', '7d', 'yesterday'].every(w => { const v = as.windows[w];
      return v.x3.calls === 10 && v.x3.tokens === 5000 && v.dgx.calls === 4 && v.alibaba.usd === 0.0011 && v.openrouter.usd === 0.0042 && v.localShare === 0.5 && v.homelabShare === 0.7; }), as.windows);
  check('assistantSpend: windows end at UTC midnight today; 7d starts 7 days before; backends told apart by address',
    sqls.some(s => s.includes('to_timestamp(' + Date.UTC(2026, 10, 4) / 1000 + ')') && s.includes('to_timestamp(' + Date.UTC(2026, 9, 28) / 1000 + ')')) &&
    sqls.every(s => s.includes("api_base ilike '%100.92.54.65%'") && s.includes("api_base ilike '%100.69.49.126%'") && s.includes("api_base ilike '%aliyuncs.com%'")), sqls[2]);
  check('assistantSpend: every model group of the chat route, the image reader included',
    sqls.every(s => s.includes("model_group in ('assistant','assistant-cloud','second-brain','vision','vision-cloud')")), sqls[2]);
  const as1 = await HS.assistantSpend({ now: Date.UTC(2026, 10, 1, 9) / 1000, litellmSql: async s => { sqls.push(s); return []; } });
  check('assistantSpend: on the 1st, "this month" has no completed day: zero, no query, no share', as1.windows.month.days === 0 && as1.windows.month.localShare === null, as1.windows.month);
  check('assistantSpend: without a LiteLLM source (the page) it says so', (await HS.assistantSpend({ now: NOW })).ok === false);

  // planUsage: the Alibaba token plan's tokens by purpose (key alias, or the model group where it says it)
  const pp = HS.planPurpose;
  check('planPurpose: ali-tryout is coding, assistant-ui-eval chat, chat-bakeoff grading, any other key other',
    pp('ali-tryout', 'ali-glm-54') === 'coding' && pp('assistant-ui-eval', 'ali-auto') === 'chat' && pp('chat-bakeoff', 'ali-qwen4-max') === 'grading' && pp('eval-harness', 'ali-glm-54') === 'other' && pp('', 'ali-glm-54') === 'other');
  check('planPurpose: the chat route\'s cloud groups are chat whatever key calls them',
    pp('', 'assistant-cloud') === 'chat' && pp('ali-tryout', 'vision-cloud') === 'chat' && pp('assistant-ui-eval', 'assistant-cloud') === 'chat');
  check('planPurpose: bakeoff-* is the coding bake-off and chatbake-grader-* grading, whatever key calls them',
    pp('harness-bakeoff', 'bakeoff-qwen4-max') === 'bakeoff' && pp('', 'bakeoff-qwen38-flash') === 'bakeoff' && pp('chat-bakeoff', 'chatbake-grader-glm') === 'grading' && pp('ali-tryout', 'chatbake-grader-dspro') === 'grading');
  const planCalls = [];
  const pu = await HS.planUsage({ now: Date.UTC(2026, 11, 4, 13) / 1000, litellmSql: async s => { planCalls.push(s); return [
    'ali-tryout|ali-glm-54|3|1000|200', '|ali-glm-54|1|50|5', 'assistant-ui-eval|ali-auto|2|400|100', '|assistant-cloud|4|800|80',
    'harness-bakeoff|bakeoff-qwen4-max|5|2000|500', 'chat-bakeoff|chatbake-grader-glm|6|600|60']; } });
  const pt = pu.windows.today;
  check('planUsage: calls, prompt and completion tokens per purpose; every purpose present',
    pu.ok && JSON.stringify(Object.keys(pt.purposes)) === JSON.stringify(HS.PLAN_PURPOSES) &&
    JSON.stringify(pt.purposes.coding) === '{"calls":3,"prompt":1000,"completion":200}' && JSON.stringify(pt.purposes.chat) === '{"calls":6,"prompt":1200,"completion":180}' &&
    pt.purposes.bakeoff.calls === 5 && pt.purposes.grading.prompt === 600 && pt.purposes.other.calls === 1 && pt.purposes.other.prompt === 50, pt.purposes);
  check('planUsage: per-model breakdown, biggest first, a model on two purposes listed under each',
    pt.models[0].model === 'bakeoff-qwen4-max' && pt.models.filter(m => m.model === 'ali-glm-54').map(m => m.purpose).sort().join() === 'coding,other', pt.models);
  check('planUsage: today since UTC midnight, 7d a rolling week; both end now; only calls to the token plan\'s api_base',
    pu.windows['7d'].purposes.coding.calls === 3 && planCalls.length === 2 && planCalls[0].includes('to_timestamp(' + Date.UTC(2026, 11, 4) / 1000 + ')') &&
    planCalls[1].includes('to_timestamp(' + (Date.UTC(2026, 11, 4, 13) - 7 * 86400e3) / 1000 + ')') && planCalls.every(s => s.includes('to_timestamp(' + Date.UTC(2026, 11, 4, 13) / 1000 + ')') &&
    s.includes("api_base ilike '%token-plan%'") && s.includes('"LiteLLM_VerificationToken"')), planCalls);
  check('planUsage: no calls is zeros, not a crash; without a LiteLLM source it says so',
    (await HS.planUsage({ now: NOW, litellmSql: async () => [] })).windows['7d'].purposes.chat.calls === 0 && (await HS.planUsage({ now: NOW })).ok === false);

  // anthropicUsage: the two Anthropic API accounts' spend against their monthly credit
  check('anthropicAccount: claude-auto-* is automation, every other Anthropic group evals',
    HS.anthropicAccount('claude-auto-sonnet') === 'automation' && HS.anthropicAccount('claude-eval-opus') === 'evals' &&
    HS.anthropicAccount('eval-claude-haiku') === 'evals' && HS.anthropicAccount('chatbake-grader-claude') === 'evals');
  const anCalls = [];
  const anu = await HS.anthropicUsage({ now: Date.UTC(2026, 11, 14, 13) / 1000, litellmSql: async s => { anCalls.push(s); return [
    'claude-automation|claude-auto-sonnet|4|0.5|1000|200', 'claude-automation|claude-auto-haiku|10|0.01|5000|500',
    'eval-harness|eval-claude-opus|2|1.25|3000|300', '|visionbake-claude-fable|1|0.75|400|100']; } });
  const at = anu.windows.today;
  check('anthropicUsage: dollars, calls and tokens per account; both accounts present; the credit is $200',
    anu.ok && anu.credit === 200 && JSON.stringify(Object.keys(at.accounts)) === JSON.stringify(HS.ANTHROPIC_ACCOUNTS) &&
    Math.abs(at.accounts.automation.usd - 0.51) < 1e-9 && at.accounts.automation.calls === 14 && at.accounts.automation.prompt === 6000 &&
    Math.abs(at.accounts.evals.usd - 2.0) < 1e-9 && at.accounts.evals.calls === 3 && at.accounts.evals.completion === 400, at.accounts);
  check('anthropicUsage: per model and key, dearest first; a master-key call has an empty key',
    at.models[0].model === 'eval-claude-opus' && at.models[0].key === 'eval-harness' && at.models[0].account === 'evals' &&
    at.models.find(m => m.model === 'visionbake-claude-fable').key === '', at.models);
  check('anthropicUsage: today, 7d and 30d windows, all ending now; only calls to Anthropic\'s own API',
    anCalls.length === 3 && anCalls[0].includes('to_timestamp(' + Date.UTC(2026, 11, 14) / 1000 + ')') &&
    anCalls[2].includes('to_timestamp(' + (Date.UTC(2026, 11, 14, 13) - 30 * 86400e3) / 1000 + ')') &&
    anCalls.every(s => s.includes("api_base ilike '%api.anthropic.com%'") && s.includes('to_timestamp(' + Date.UTC(2026, 11, 14, 13) / 1000 + ')')), anCalls);
  check('anthropicUsage: no calls is zeros, not a crash; without a LiteLLM source it says so',
    (await HS.anthropicUsage({ now: NOW, litellmSql: async () => [] })).windows['30d'].accounts.evals.usd === 0 && (await HS.anthropicUsage({ now: NOW })).ok === false);
  // the groups on the plan, from the LiteLLM config: each is told apart as the operator's mapping says, so a new
  // plan alias that needs a purpose of its own fails here
  const cfg = require('fs').readFileSync(require('path').join(__dirname, '../../litellm/config.yaml'), 'utf8');
  const planGroups = cfg.split(/\n(?=  - model_name: )/).filter(b => /api_base: https:\/\/token-plan\./.test(b)).map(b => b.match(/model_name: (\S+)/)[1]);
  const expectOther = g => /^ali-/.test(g) ? 'other' : /^(bakeoff|visionbake|transbake|recce-bench)-/.test(g) ? 'bakeoff' : /^chatbake-grader-/.test(g) ? 'grading' : /^(assistant|vision|translate)-cloud$/.test(g) ? 'chat' : null;
  check('plan groups in litellm/config.yaml: every one is an ali-*, bake-off (bakeoff-*, visionbake-*, transbake-*, recce-bench-*), chatbake-grader-* or a service -cloud fallback, and maps to its purpose',
    planGroups.length >= 20 && planGroups.every(g => expectOther(g) && pp('', g) === expectOther(g)), planGroups.filter(g => !expectOther(g)));
  check('plan groups in litellm/config.yaml: the ones named for the card are all there',
    ['assistant-cloud', 'vision-cloud', 'bakeoff-qwen38-flash', 'bakeoff-qwen37-plus', 'bakeoff-qwen4-max', 'chatbake-grader-dsflash', 'chatbake-grader-glm', 'chatbake-grader-dspro', 'ali-auto'].every(g => planGroups.includes(g)), planGroups);

  // reminders: shown from warn_days before the date, overdue after it, the soonest first, bad entries reported
  const T = Date.UTC(2026, 10, 14, 15, 30);   // 2026-11-14 15:30Z
  const R = HS.reminders([
    { text: 'far', due: '2026-12-30', warn_days: 14 },
    { text: 'soon', due: '2026-11-20', warn_days: 14, link: 'https://x' },
    { text: 'edge', due: '2026-11-28', warn_days: 14 },
    { text: 'past edge', due: '2026-11-29', warn_days: 14 },
    { text: 'today', due: '2026-11-14', warn_days: 0 },
    { text: 'late', due: '2026-11-10', warn_days: 3 },
    { text: 'no date', warn_days: 3 }, { text: 'bad date', due: '14.11.2026', warn_days: 3 },
    { text: 'no warn', due: '2026-11-20' }, { due: '2026-11-20', warn_days: 1 },
  ], T);
  check('reminders: inside the window and overdue shown, soonest first; outside it not',
    R.items.map(r => r.text + ':' + r.days + ':' + r.state).join() === 'late:-4:overdue,today:0:soon,soon:6:soon,edge:14:soon', R.items);
  check('reminders: the link is kept', R.items.find(r => r.text === 'soon').link === 'https://x', R.items);
  check('reminders: a bad entry makes ok false and is named, not dropped silently',
    R.ok === false && R.bad.length === 4 && R.bad.includes('no date') && R.bad.includes('bad date') && R.bad.includes('no warn'), R.bad);
  check('reminders: days count calendar days in UTC, not 24 h from now',
    HS.reminders([{ text: 'x', due: '2026-11-15', warn_days: 1 }], Date.UTC(2026, 10, 14, 23, 59)).items[0].days === 1);
  const repo = HS.reminders(JSON.parse(require('fs').readFileSync(require('path').join(__dirname, '../config/reminders.json'), 'utf8')), T);
  check('reminders: the repo\'s reminders.json is understood, every entry', repo.ok && repo.bad.length === 0, repo.bad);
  check('reminders: not a list is nothing, not a crash', HS.reminders(null, T).items.length === 0 && HS.reminders(null, T).ok);

  // all: one failing area does not hide the rest
  const all = await HS.all({ now: NOW, q: async e => { if (e.includes('delivery')) throw new Error('boom'); return []; }, alerts: async () => [] });
  check('all: a throwing area is reported as an error, the others still present', all.delivery.error === 'boom' && all.sites.state === 'stale' && all.takenAt, all.delivery);

  console.log(failed ? 'TEST_STATUS FAIL (' + failed + ')' : 'TEST_STATUS PASS');
  process.exit(failed ? 1 : 0);
})();
