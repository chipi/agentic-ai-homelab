#!/usr/bin/env node
// The hub's status, written for everything that is not the page (RFC-0008, section 0): runs the same
// hub-status.js the page runs, against the mini's localhost services, and writes www/status.json
// (served by the hub at /status.json) and www/timeline.json, the last 48 h of events for incident
// write-ups (use case H7, served at /timeline.json) and www/analytics.json, the Umami sites' numbers for
// the assistant (served at /analytics.json) and www/slo.json, the service levels (RFC-0009, served at
// /slo.json). Each snapshot also goes to VictoriaLogs (job=hub-status), so any past hour can be checked
// against what the briefing said. Run every 5 minutes by launchd (com.homelab.hub-status); one run, then
// exit; `--slo-only` runs just the service levels. Sources and env overrides: hub-sources.js.
'use strict';
const fs = require('fs');
const path = require('path');
const HS = require('./hub-status.js');
const HSLO = require('./hub-slo.js');
const S = require('./hub-sources.js');

const OUT = process.env.HUB_OUT || path.join(__dirname, '../www/status.json');
const TIMELINE = path.join(path.dirname(OUT), 'timeline.json'), TIMELINE_DIR = path.join(path.dirname(OUT), 'timeline');
const TIMELINE_HOURS = 48;
const ANALYTICS = path.join(path.dirname(OUT), 'analytics.json');
// www/alert-noise.json: each rule's firings over 7 days, noisy ones first (served at /alert-noise.json)
const NOISE = path.join(path.dirname(OUT), 'alert-noise.json'), NOISE_DAYS = 7;
const FLEET = path.join(path.dirname(OUT), 'fleet.json'), FLEET_DIR = path.join(path.dirname(OUT), 'fleet');
const SLO_CATALOGUE = path.join(__dirname, '../config/slo-catalogue.json'), SLO = path.join(path.dirname(OUT), 'slo.json');

// The service levels: slo.json for the page and hub_slo_* gauges for Grafana, from the same numbers. Last,
// and on its own, so a failure here never touches the rest of the job; it records its own last success.
async function serviceLevels(src) {
  const doc = await HSLO.all(Object.assign({}, src, { now: Date.now() / 1000 }), JSON.parse(fs.readFileSync(SLO_CATALOGUE, 'utf8')));
  S.writeAtomic(SLO, JSON.stringify(doc, null, 1));
  const gauges = [];
  for (const r of doc.rows) {
    const l = { service: r.service, sli: r.sli };
    for (const w of Object.keys(r.ratio)) if (r.ratio[w] != null) gauges.push(['hub_slo_ratio', r.ratio[w], Object.assign({ window: w }, l)]);
    gauges.push(['hub_slo_objective', r.objective, l]);
    if (r.left != null) gauges.push(['hub_slo_budget_left', r.left, l]);
  }
  await S.pushGauges(gauges);
  await S.pushGauge('hub_slo_last_success_timestamp', Math.round(Date.now() / 1000));
  const c = doc.summary;
  return c.meeting + ' of ' + c.total + ' meeting, ' + c.atRisk + ' at risk, ' + c.breached + ' breached, ' + c.stale + ' stale';
}

async function main() {
  const src = S.statusSource();
  if (process.argv.includes('--slo-only')) { console.log('service levels: ' + await serviceLevels(src)); return; }
  const status = await HS.all(src);
  // the assistant's local / OpenRouter split (job only: it reads LiteLLM's database), in status.json for the
  // assistant and the briefing, and as gauges for the Spend tab (window = the tab's period)
  try { status.assistantSpend = await HS.assistantSpend(src); } catch (e) { status.assistantSpend = { error: String(e && e.message || e) }; }
  if (status.assistantSpend && status.assistantSpend.ok) {
    for (const [w, v] of Object.entries(status.assistantSpend.windows)) {
      for (const b of ['x3', 'dgx', 'alibaba', 'openrouter']) {
        try { await S.pushGauge('hub_assistant_calls', v[b].calls, { backend: b, window: w });
              await S.pushGauge('hub_assistant_usd', v[b].usd, { backend: b, window: w }); } catch (e) { console.error('assistant gauges: ' + e.message); }
      }
    }
  }
  // the Alibaba token plan's tokens by purpose, as gauges for the Spend tab's "Alibaba plan usage by purpose"
  // card (window = today / 7d)
  try { status.planUsage = await HS.planUsage(src); } catch (e) { status.planUsage = { error: String(e && e.message || e) }; }
  if (status.planUsage && status.planUsage.ok) {
    const g = [];
    for (const [window, v] of Object.entries(status.planUsage.windows)) {
      for (const [purpose, o] of Object.entries(v.purposes)) {
        g.push(['hub_plan_calls', o.calls, { purpose, window }], ['hub_plan_prompt_tokens', o.prompt, { purpose, window }], ['hub_plan_completion_tokens', o.completion, { purpose, window }]);
      }
      for (const m of v.models) {
        const l = { purpose: m.purpose, model: m.model, window };
        g.push(['hub_plan_model_calls', m.calls, l], ['hub_plan_model_tokens', m.prompt + m.completion, l]);
      }
    }
    try { await S.pushGauges(g); } catch (e) { console.error('plan gauges: ' + e.message); }
  }
  // the two Anthropic API accounts' dollars against their monthly credit, as gauges for the Spend tab's
  // "Anthropic API credits" card (window = today / 7d / 30d)
  try { status.anthropicUsage = await HS.anthropicUsage(src); } catch (e) { status.anthropicUsage = { error: String(e && e.message || e) }; }
  if (status.anthropicUsage && status.anthropicUsage.ok) {
    const g = [];
    for (const [window, v] of Object.entries(status.anthropicUsage.windows)) {
      for (const [account, o] of Object.entries(v.accounts)) {
        g.push(['hub_anthropic_usd', o.usd, { account, window }], ['hub_anthropic_calls', o.calls, { account, window }],
          ['hub_anthropic_tokens', o.prompt + o.completion, { account, window }]);
      }
      for (const m of v.models) {
        const l = { account: m.account, model: m.model, key: m.key || 'master', window };
        g.push(['hub_anthropic_model_usd', m.usd, l], ['hub_anthropic_model_calls', m.calls, l]);
      }
    }
    try { await S.pushGauges(g); } catch (e) { console.error('anthropic gauges: ' + e.message); }
  }
  const body = JSON.stringify(status, null, 1);
  S.writeAtomic(OUT, body);
  const to = Math.round(src.now * 1000);
  const tl = await HS.timeline(src, to - TIMELINE_HOURS * 3600e3, to);
  tl.timezone = Intl.DateTimeFormat().resolvedOptions().timeZone;
  S.writeAtomic(TIMELINE, JSON.stringify(tl, null, 1));
  // the assistant reads one short list at a time (www/timeline/<kind>.json, last-night.json): copying from
  // the whole 30 KB timeline it changed times and took the wrong kind (2026-11-04, four runs)
  const head = { from: tl.from, to: tl.to, timezone: tl.timezone, missing: tl.missing };
  for (const [k, evs] of Object.entries(tl.byKind)) S.writeAtomic(path.join(TIMELINE_DIR, k + '.json'), JSON.stringify(Object.assign({ kind: k, count: evs.length }, head, { lines: evs.map(e => e.line) }), null, 1));
  S.writeAtomic(path.join(TIMELINE_DIR, 'last-night.json'), JSON.stringify(Object.assign({ kind: 'last-night', window: tl.lastNight.local, count: tl.lastNightLines.length }, head, { lines: tl.lastNightLines }), null, 1));
  let noise;
  try { noise = Object.assign({ takenAt: status.takenAt, days: NOISE_DAYS }, HS.alertNoise(await HS.alertChanges(src, to - NOISE_DAYS * 86400e3, to))); }
  catch (e) { noise = { takenAt: status.takenAt, days: NOISE_DAYS, error: String(e && e.message || e) }; }
  S.writeAtomic(NOISE, JSON.stringify(noise, null, 1));
  let an; try { an = await HS.analytics(src); } catch (e) { an = { ok: false, reason: String(e && e.message || e) }; }
  S.writeAtomic(ANALYTICS, JSON.stringify(an, null, 1));
  let fq; try { fq = await HS.fleetQueue(src); } catch (e) { fq = { ok: false, reason: String(e && e.message || e) }; }
  S.writeAtomic(FLEET, JSON.stringify(fq, null, 1));
  // what the assistant reads (fleet.json is for scoring): one short list per question
  if (fq.ok) {
    const fh = { unreadable: fq.unreadable, repos: fq.repos };
    S.writeAtomic(path.join(FLEET_DIR, 'needs-you.json'), JSON.stringify(Object.assign({ list: 'needs-you', count: fq.needsYou,
      about: 'what the triage fleet wants from the operator: its escalations of the last 7 days and bug proposals; count is the number to give' }, fh, { lines: fq.needsYouLines }), null, 1));
    S.writeAtomic(path.join(FLEET_DIR, 'open-escalated.json'), JSON.stringify(Object.assign({ list: 'open-escalated', count: fq.openEscalatedCount,
      about: 'every escalated issue still open on GitHub, any age, newest first: the backlog' }, fh, { lines: fq.openEscalatedLines }), null, 1));
  }
  const logged = await S.logLine('hub-status', 'hub status snapshot', { snapshot: JSON.stringify(status) });
  const bad = Object.entries(status).filter(([, v]) => v && v.error).map(([k, v]) => k + ': ' + v.error);
  // the heartbeat the hub-status-stale alert reads (written even when an area failed: the file was)
  try { await S.pushGauge('hub_status_last_success_timestamp', Math.round(Date.now() / 1000)); } catch (e) { console.error('heartbeat: ' + e.message); }
  let slo; try { slo = await serviceLevels(src); } catch (e) { slo = 'failed: ' + (e && e.message || e); }
  console.log(status.takenAt + ' wrote ' + OUT + ' (' + body.length + ' bytes), ' + logged
    + '; timeline ' + tl.count + ' events' + (tl.missing.length ? ' (missing: ' + tl.missing.join('; ') + ')' : '')
    + '; alert noise ' + (noise.error ? 'failed: ' + noise.error : noise.noisy + ' noisy of ' + noise.rules.length)
    + '; fleet ' + (fq.ok ? fq.needsYou + ' need you, ' + fq.openEscalatedCount + ' open escalated' + (fq.unreadable.length ? ' (unreadable: ' + fq.unreadable.join('; ') + ')' : '') : 'failed: ' + fq.reason)
    + '; analytics ' + (an.ok ? an.sites.length + ' sites' + (an.sites.some(x => x.error) ? ' (errors: ' + an.sites.filter(x => x.error).map(x => x.site).join(', ') + ')' : '') : 'failed: ' + an.reason)
    + '; service levels ' + slo
    + (bad.length ? '; area errors: ' + bad.join('; ') : ''));
  process.exit(bad.length ? 1 : 0);
}

main().catch(e => { console.error('status-job failed: ' + (e && e.stack || e)); process.exit(2); });
