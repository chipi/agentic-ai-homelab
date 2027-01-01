#!/usr/bin/env node
// The CI view for the hub (RFC-0011, phase A and the drill-down): reads, only reading, the self-hosted runners
// and the workflow runs and jobs of the repos that use them, and writes www/ci.json (served at /ci.json, drawn
// by the CI tab through hub-ci.js), one www/ci-runs/<repo>/<run_id>.json per run (header, jobs, steps: the run
// page), one www/ci-logs/<repo>/<job_id>.txt per finished job (the trimmed log), and the gh_* gauges (Grafana
// alerts). Run every 5 minutes by launchd (com.homelab.hub-ci); one run, then exit.
//
// Token: the assistant's read-only GitHub token, read from HUB_CI_TOKEN_FILE (default ~/assistant-github-readonly.env,
// variable GITHUB_TOKEN, hub-sources.js FILES.github); never logged. Repos: HUB_CI_REPOS (comma list). Output: HUB_CI_OUT (default www/ci.json);
// the state file ci-state.json, ci-runs/ and ci-logs/ sit next to it. HUB_CI_FIXTURES=<dir> reads saved API answers
// (fixtures-ci/) instead of GitHub, with HUB_CI_NOW (unix s) as the clock. VictoriaMetrics: HUB_VM (hub-sources.js).
//
// API use is bounded: the jobs of a finished run are fetched once (kept in the state file for 30 days; at most
// JOBS_PER_REPO such runs per repo per collection, so a first run backfills the 30 days over a few collections);
// a run that is queued or running is read again every time; a job's log is fetched once, for the newest
// LOG_JOBS finished jobs, at most LOG_FETCH_PER_RUN per collection.
'use strict';
const fs = require('fs');
const path = require('path');
const https = require('https');
const crypto = require('crypto');
const S = require('./hub-sources.js');

const E = process.env;
// Every repo of chipi's that runs GitHub Actions (15 on 2026-11-27, operator: "go for 15 repos"); runners are read only
// on the repos that have the X3's (the token holds Administration: Read on those alone).
const list = (v, d) => (v || d).split(',').map(s => s.trim()).filter(Boolean);
const RUNNER_REPOS = list(E.HUB_CI_RUNNER_REPOS, 'chipi/closelistening-studio,chipi/closelistening-common,chipi/closelistening-player,chipi/closelistening-integration,chipi/infra,chipi/fintel');
const REPOS = list(E.HUB_CI_REPOS, RUNNER_REPOS.join(',') + ',chipi/bathys,chipi/podcast_scraper,chipi/orrery,chipi/eval-harness,chipi/flotilla,chipi/agentic-ai-homelab,chipi/outpost,chipi/recce,chipi/humancopilot.eu,chipi/home-automation,chipi/eu-tech-reg');
const TOKEN_FILE = E.HUB_CI_TOKEN_FILE || S.FILES.github;
const OUT = E.HUB_CI_OUT || path.join(__dirname, '../www/ci.json');
const STATE = path.join(path.dirname(OUT), 'ci-state.json');
const DAY = 86400, RECENT = 50, KEEP_DAYS = 30;
const RUNS_PAGE = 100, RUNS_PAGES = 30;      // runs read per repo: up to 3,000 of the newest, while they are in the 30 days and not all known
const JOBS_PER_REPO = 100;                   // runs whose jobs are read for the first time, per repo and per collection
const JOBS_PER_COLLECTION = +E.HUB_CI_JOBS_BUDGET || 150;             // the same over all repos: 12 collections an hour stay well under the token's 5,000 requests
const RUNS_IN_DOC = 3000;                    // runs listed in ci.json (the Past runs table pages over them); the page says when it is the cap
const LOG_JOBS = 200, LOG_FETCH_PER_RUN = 40, LOG_TAIL = 600, LOG_MAX_ERR = 50, LINE_MAX = 2000, LOG_MAX_BYTES = 64 << 20;
const GH_RATE_USD_PER_MIN = 0.008;           // GitHub's list price for a Linux 2-core hosted runner minute
const CONCLUSIONS = ['success', 'failure', 'cancelled', 'timed_out'];
const GENERIC = ['self-hosted', 'linux', 'x64'];

const ts = iso => iso ? Date.parse(iso) / 1000 : null;
const iso = s => new Date(s * 1000).toISOString().replace(/\.\d+Z$/, 'Z');
const lower = a => (a || []).map(x => String(typeof x === 'string' ? x : x.name).toLowerCase());
// The runner name is `<machine>-<repo>-<n>`: a shared label (linux-x64) is on more than one box, so it cannot name the machine
const MACHINE_PREFIX = /^(ci-\d+|x3)-/;
const machineOf = (labels, name) => (MACHINE_PREFIX.exec(String(name || '').toLowerCase()) || [])[1] || lower(labels).find(l => !GENERIC.includes(l)) || 'unknown';
const short = repo => String(repo).split('/').pop();
const round1 = x => Math.round(x * 10) / 10;
const firstLine = s => String(s || '').split('\n')[0].slice(0, 120);

// api(path) -> parsed JSON; now: unix seconds; state: what the last run left (see emptyState)
const emptyState = () => ({ runs: {}, ledger: {}, offline: {}, logged: {}, partial: {} });

// ---- the numbers of the cards -------------------------------------------------------------------------------
// ledger rows (finished jobs): [done, durS, where, repo, conclusion, queueS, runId, runner, name, attempt]; runs: state.runs.
// name and attempt are missing on rows written before 2026-11-28: those take no part in the flaky count.
const median = xs => { if (!xs.length) return null; const a = xs.slice().sort((x, y) => x - y), m = a.length >> 1; return Math.round(a.length % 2 ? a[m] : (a[m - 1] + a[m]) / 2); };
const newWindow = () => ({ runs: 0, runsOk: 0, runsFailed: 0, runsCancelled: 0, jobs: 0, jobsOk: 0, jobsFailed: 0, jobsCancelled: 0,
  jobsBy: { 'self-hosted': 0, hosted: 0 }, min: { 'self-hosted': 0, hosted: 0 }, q: { all: [], 'self-hosted': [], hosted: [] },
  minBox: {}, flaky: 0, fl: {}, lost: { failed: { 'self-hosted': 0, hosted: 0 }, cancelled: { 'self-hosted': 0, hosted: 0 }, queueX3: 0 } });
function closeWindow(w) {
  const q = w.q, fl = w.fl;
  delete w.q; delete w.fl;
  w.flakyTop = Object.entries(fl).sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1)).slice(0, FLAKY_TOP).map(([k, n]) => ({ repo: k.split('\n')[0], job: k.split('\n')[1], n }));
  for (const k of ['failed', 'cancelled']) for (const x of Object.keys(w.lost[k])) w.lost[k][x] = round1(w.lost[k][x]);
  w.lost.queueX3 = round1(w.lost.queueX3);
  w.min = { 'self-hosted': round1(w.min['self-hosted']), hosted: round1(w.min.hosted) };
  w.queueMedianS = { all: median(q.all), 'self-hosted': median(q['self-hosted']), hosted: median(q.hosted) };
  for (const b of Object.keys(w.minBox)) w.minBox[b] = round1(w.minBox[b]);
  w.savedUsd = Math.round(w.min['self-hosted'] * GH_RATE_USD_PER_MIN * 100) / 100;
  return w;
}
const FAILED = ['failure', 'timed_out'];
const FLAKY_TOP = 5;              // job names kept per window by flaky count
const QUEUE_FREE_S = 60;          // a wait on the X3 up to this long is not counted as time lost

// When a run ended, how long it took, how long its first job waited: from its jobs, else from updated_at
function runTimes(rec) {
  const js = (rec.jobs || []).filter(j => j.started);
  const done = Math.max.apply(0, [rec.status === 'completed' ? ts(rec.u) : 0].concat((rec.jobs || []).filter(j => j.completed).map(j => ts(j.completed))));
  const start = ts(rec.started || rec.created);
  const q = js.length ? Math.max(0, Math.min.apply(0, js.map(j => ts(j.started))) - Math.min.apply(0, js.map(j => ts(j.created)))) : null;
  return { done: rec.status === 'completed' ? done : null, durS: rec.status === 'completed' && start != null ? Math.max(0, done - start) : null, queueS: q };
}

// The Spend tab's periods (gen.sh spendRange): completed UTC days ending at 00:00 today, each with the period of the
// same length just before it (<p>Prev); "today" is the one live window.
const PERIODS = ['month', '30d', '7d', 'yesterday'];
function periodWindows(now) {
  const mid = Math.floor(now / DAY) * DAY, d = new Date(mid * 1000), m0 = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1) / 1000;
  const days = { month: Math.round((mid - m0) / DAY), '30d': 30, '7d': 7, yesterday: 1 };
  const W = { today: [mid, now + 1] };
  for (const p of PERIODS) { const a = mid - days[p] * DAY; W[p] = [a, mid]; W[p + 'Prev'] = [a - days[p] * DAY, a]; }
  return { W, days, mid };
}

function computeStats(ledger, runs, repos, now) {
  const { W: WIN, days, mid } = periodWindows(now);
  const mk = () => Object.fromEntries(Object.keys(WIN).map(k => [k, newWindow()]));
  const total = mk(), per = Object.fromEntries(repos.map(r => [r, mk()]));
  // the oldest finished job or run held: a period that starts before it is not complete, and is not compared
  let since = Infinity;
  const daily = Array.from({ length: 14 }, (_, i) => ({ day: iso(mid - (13 - i) * DAY).slice(0, 10), runs: 0, jobs: 0, failed: 0, 'self-hosted': 0, hosted: 0 }));
  const dayOf = t => { if (t > now) return null; const i = 13 - Math.floor((mid + DAY - 1 - t) / DAY); return i >= 0 && i < 14 ? daily[i] : null; };
  const into = (repo, t, fn) => {
    for (const [k, [a, b]] of Object.entries(WIN)) if (t >= a && t < b) { fn(total[k]); if (per[repo] && per[repo][k]) fn(per[repo][k]); }
  };
  // the attempts of one job (repo, run, name): one that failed on an earlier attempt and succeeded on a later one is flaky,
  // counted when the later attempt finished; a run whose retry failed too has no success and is not
  const tries = new Map();
  for (const [done, durS, where, repo, conclusion, queueS, runId, runner, name, attempt] of Object.values(ledger)) {
    if (!(repos.includes(repo))) continue;
    since = Math.min(since, done);
    const box = where === 'self-hosted' ? (MACHINE_PREFIX.exec(String(runner || '')) || [])[1] : null;
    into(repo, done, w => {
      w.jobs++; w.jobsBy[where]++; w.min[where] += durS / 60; if (box) w.minBox[box] = (w.minBox[box] || 0) + durS / 60;
      if (conclusion === 'success') w.jobsOk++; else if (FAILED.includes(conclusion)) { w.jobsFailed++; w.lost.failed[where] += durS / 60; } else if (conclusion === 'cancelled') { w.jobsCancelled++; w.lost.cancelled[where] += durS / 60; }
      if (queueS != null) { w.q.all.push(queueS); w.q[where].push(queueS); if (where === 'self-hosted') w.lost.queueX3 += Math.max(0, queueS - QUEUE_FREE_S) / 60; }
    });
    const d = dayOf(done); if (d) { d.jobs++; d[where] += durS / 60; }
    if (name != null && attempt != null) { const k = repo + '\n' + runId + '\n' + name; if (!tries.has(k)) tries.set(k, []); tries.get(k).push({ repo, name, done, conclusion, attempt }); }
  }
  for (const list of tries.values()) {
    const win = list.filter(t => t.conclusion === 'success').sort((a, b) => b.attempt - a.attempt)[0];
    if (!win || !list.some(t => FAILED.includes(t.conclusion) && t.attempt < win.attempt)) continue;
    into(win.repo, win.done, w => { w.flaky++; const k = win.repo + '\n' + win.name; w.fl[k] = (w.fl[k] || 0) + 1; });
  }
  for (const rec of Object.values(runs)) {
    if (rec.status !== 'completed' || !repos.includes(rec.repo)) continue;
    const t = runTimes(rec).done; if (!t) continue;
    since = Math.min(since, t);
    into(rec.repo, t, w => { w.runs++; if (rec.conclusion === 'success') w.runsOk++; else if (FAILED.includes(rec.conclusion)) w.runsFailed++; else if (rec.conclusion === 'cancelled') w.runsCancelled++; });
    const d = dayOf(t); if (d) { d.runs++; if (FAILED.includes(rec.conclusion)) d.failed++; }
  }
  Object.values(total).forEach(closeWindow);
  Object.values(per).forEach(p => Object.values(p).forEach(closeWindow));
  daily.forEach(d => { d['self-hosted'] = round1(d['self-hosted']); d.hosted = round1(d.hosted); });
  return { rate: GH_RATE_USD_PER_MIN, windows: Object.fromEntries(Object.entries(WIN).map(([k, [a, b]]) => [k, [iso(a), iso(Math.min(b, now))]])), days,
    since: since === Infinity ? null : iso(since), total, repos: per, daily };
}

// Slowest steps on the X3 against GitHub: the successful steps of successful jobs, per (repo, job, step), in each period's
// window and the one before it. Ranked by the time the X3 loses: (X3 median - GitHub median) x the X3 runs of the step; a
// step GitHub never ran is ranked by its whole X3 time and has gh null. Steps are read from the run files (the state keeps
// jobs, not steps): only runs holding a job in the windows are opened, so the cost follows the 30 days held, not the repo count.
// A row is one (repo, workflow, job, step name); its id, a hash of those, is what readers that compare snapshots match on
// (flotilla's performance watch, RFC-0017), so a renamed step starts a new row. `windows` gives each period's [from, to),
// the window before it, and whether that one is held whole (prevHeld), as ISO times.
const STEPS_TOP = 15;
// the step table's `x3` side is every self-hosted box (x3 and ci-1): its field names are the snapshot's contract
const onX3 = j => MACHINE_PREFIX.test(j.runner || '');
function computeSteps({ runs, detailOf, repos, now, since }) {
  const { W } = periodWindows(now);
  const wins = [];
  for (const p of PERIODS) wins.push([p, W[p]], [p + 'Prev', W[p + 'Prev']]);
  const lo = Math.min.apply(0, wins.map(w => w[1][0]));
  const side = j => onX3(j) ? 'x3' : j.where === 'hosted' ? 'gh' : null;
  const usable = j => j.conclusion === 'success' && j.completed && side(j) && ts(j.completed) >= lo && ts(j.completed) < now;
  const agg = Object.fromEntries(wins.map(w => [w[0], new Map()]));
  for (const [id, rec] of Object.entries(runs)) {
    if (rec.status !== 'completed' || !repos.includes(rec.repo) || !(rec.jobs || []).some(usable)) continue;
    const d = detailOf(rec.repo, id);
    if (!d) continue;
    for (const j of (d.jobs || []).filter(usable)) {
      const t = ts(j.completed), inWin = wins.filter(w => t >= w[1][0] && t < w[1][1]);
      if (!inWin.length) continue;
      for (const s of j.steps || []) {
        if (s.conclusion !== 'success' || !s.started || !s.completed) continue;
        const secs = Math.max(0, ts(s.completed) - ts(s.started)), key = [rec.repo, j.workflow || '', j.name, s.name].join('\n');
        for (const [name] of inWin) {
          const m = agg[name];
          if (!m.has(key)) m.set(key, { repo: rec.repo, workflow: j.workflow || '', job: j.name, step: s.name, x3: [], gh: [] });
          m.get(key)[side(j)].push(secs);
        }
      }
    }
  }
  // med, min and max: a median alone hid that a step had both 6-minute and 0-second runs (2026-12-21)
  const stat = xs => xs.length ? { med: median(xs), min: Math.min.apply(0, xs), max: Math.max.apply(0, xs), n: xs.length } : null;
  const week = agg['7d'];
  const out = {};
  for (const p of PERIODS) {
    // the previous window is compared only when the collector holds all of it, as the cards do
    const held = since != null && W[p + 'Prev'][0] >= since;
    out[p] = Array.from(agg[p].entries()).filter(([, e]) => e.x3.length).map(([key, e]) => {
      const x3 = stat(e.x3), gh = stat(e.gh), pv = held ? agg[p + 'Prev'].get(key) : null;
      return { id: crypto.createHash('sha1').update(key).digest('hex').slice(0, 12), repo: e.repo, workflow: e.workflow, job: e.job, step: e.step, x3, gh, lost: gh ? Math.max(0, x3.med - gh.med) * x3.n : x3.med * x3.n, x3Prev: pv ? stat(pv.x3) : null,
        x3Week: week && week.get(key) ? stat(week.get(key).x3) : null, ghWeek: week && week.get(key) ? stat(week.get(key).gh) : null, key };
    }).sort((a, b) => b.lost - a.lost || b.x3.n - a.x3.n || (a.key < b.key ? -1 : 1)).slice(0, STEPS_TOP).map(({ key, ...r }) => r);
  }
  out.windows = Object.fromEntries(PERIODS.map(p => [p, { from: iso(W[p][0]), to: iso(W[p][1]), prevFrom: iso(W[p + 'Prev'][0]), prevTo: iso(W[p + 'Prev'][1]), prevHeld: since != null && W[p + 'Prev'][0] >= since }]));
  return out;
}

// ---- the logs -----------------------------------------------------------------------------------------------
// ANSI colour and cursor codes out; the last LOG_TAIL lines kept; every ##[error] line from before them kept too,
// with its line number, so the cause is not lost in a long log. The page marks any line holding ##[error].
const ANSI = /\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b/g;
function trimLog(text, { tail = LOG_TAIL, maxErr = LOG_MAX_ERR, lineMax = LINE_MAX } = {}) {
  const lines = String(text).replace(/^﻿/, '').replace(ANSI, '').split(/\r?\n/);
  if (lines.length && lines[lines.length - 1] === '') lines.pop();
  const total = lines.length, cut = Math.max(0, total - tail);
  const clip = l => l.length > lineMax ? l.slice(0, lineMax) + ' [line cut]' : l;
  const errs = [];
  for (let i = 0; i < cut && errs.length < maxErr; i++) if (lines[i].includes('##[error]')) errs.push('[L' + (i + 1) + '] ' + clip(lines[i]));
  const out = ['# ci-log: ' + total + ' lines in the full log' + (cut ? '; kept the last ' + tail + (errs.length ? ' and ' + errs.length + ' ##[error] line(s) from before them' : '') : '; all kept')];
  if (cut) out.push.apply(out, errs.concat(['# ... ' + cut + ' earlier lines left out ...']));
  for (let i = cut; i < total; i++) out.push(clip(lines[i]));
  return out.join('\n') + '\n';
}

const logFile = (dir, repo, id) => path.join(dir, 'ci-logs', short(repo), id + '.txt');
const runFile = (dir, repo, id) => path.join(dir, 'ci-runs', short(repo), id + '.json');

// Remove what is not kept: keep(repoShort, idString) says which files stay; empty directories go too.
function pruneTree(root, keep) {
  let n = 0;
  if (!fs.existsSync(root)) return n;
  for (const d of fs.readdirSync(root)) {
    const sub = path.join(root, d);
    if (!fs.statSync(sub).isDirectory()) continue;
    for (const f of fs.readdirSync(sub)) if (!keep(d, f.replace(/\.(json|txt)$/, '')) || /\.tmp$/.test(f)) { fs.unlinkSync(path.join(sub, f)); n++; }
    if (!fs.readdirSync(sub).length) fs.rmdirSync(sub);
  }
  return n;
}

// One log fetch per finished job, once: want = [{repo, id, done}] newest first (collect's logJobs); logged = the
// state's record of the jobs already fetched (or given up on). A 404/410 within an hour of the job ending is
// retried (the log may not be ready); later it is recorded as gone. Other errors are retried next time.
async function syncLogs({ fetchLog, dir, want, logged, now, perRun = LOG_FETCH_PER_RUN, tail = LOG_TAIL }) {
  const keep = new Set(want.map(j => short(j.repo) + '/' + j.id)), errors = [];
  const next = {};
  for (const j of want) { const l = logged[j.id]; if (l && (l.gone || fs.existsSync(logFile(dir, j.repo, j.id)))) next[j.id] = l; }
  let fetched = 0;
  for (const j of want) {
    if (next[j.id]) continue;
    if (fetched >= perRun) break;
    try {
      const text = await fetchLog(j.repo, j.id);
      S.writeAtomic(logFile(dir, j.repo, j.id), trimLog(text, { tail }));
      next[j.id] = { repo: j.repo, t: now }; fetched++;
    } catch (e) {
      const m = String(e && e.message || e);
      if (/HTTP (404|410)/.test(m) && now - j.done > 3600) next[j.id] = { repo: j.repo, gone: 1 };
      else if (!/HTTP (404|410)/.test(m)) errors.push(short(j.repo) + ' job ' + j.id + ': ' + m.slice(0, 120));
    }
  }
  const pruned = pruneTree(path.join(dir, 'ci-logs'), (r, id) => keep.has(r + '/' + id));
  return { logged: next, fetched, pruned, errors, kept: Object.values(next).filter(l => !l.gone).length };
}

// ---- the collection -------------------------------------------------------------------------------------------
const mapJob = (x, run) => ({ id: x.id, workflow: x.workflow_name || run.name, name: x.name, runner: x.runner_name || null, labels: lower(x.labels), status: x.status, conclusion: x.conclusion,
  created: x.created_at, started: x.started_at, completed: x.completed_at, url: x.html_url, where: lower(x.labels).includes('self-hosted') ? 'self-hosted' : 'hosted', attempt: x.run_attempt || run.run_attempt || 1 });
const stepsOf = x => (x.steps || []).map(s => ({ n: s.number, name: s.name, status: s.status, conclusion: s.conclusion, started: s.started_at, completed: s.completed_at }));
const runRec = (repo, run, jobs) => ({ repo, u: run.updated_at, wf: run.name, br: run.head_branch, sha: run.head_sha || null, msg: firstLine((run.head_commit || {}).message || run.display_title),
  ev: run.event, ac: (run.actor || {}).login || null, at: run.run_attempt || 1, created: run.created_at, started: run.run_started_at || run.created_at, status: run.status, conclusion: run.conclusion, url: run.html_url, jobs });

async function collect({ api, now, repos, state, hasDetail = () => true, readDetail = () => null, runnerRepos = repos, jobsBudget = Infinity }) {
  const budget = { left: jobsBudget };
  const errors = [], runners = [], queued = [], recent = [], running = [], details = {};
  const st = { runs: {}, ledger: Object.assign({}, state.ledger), offline: {}, logged: state.logged || {}, partial: {}, vis: Object.assign({}, state.vis) };
  // the 30 days of runs the last collection kept; a repo that fails to read keeps its entries as they were
  const old = {};
  for (const [id, r] of Object.entries(state.runs || {})) if (r.repo && ts(r.u) >= now - KEEP_DAYS * DAY) old[id] = r;
  Object.assign(st.runs, old);

  await Promise.all(repos.map(async repo => {
    try {
      const pageOf = n => api('/repos/' + repo + '/actions/runs?per_page=' + RUNS_PAGE + (n > 1 ? '&page=' + n : ''));
      const [rn, first] = await Promise.all([runnerRepos.includes(repo) ? api('/repos/' + repo + '/actions/runners?per_page=100') : { runners: [] }, pageOf(1),
        // public or private: a public repo's hosted minutes are free; a failed read keeps the last answer
        api('/repos/' + repo).then(r => { st.vis[repo] = r.private ? 'private' : 'public'; }, () => {})]);
      for (const r of rn.runners || []) {
        const key = repo + '|' + r.name, up = r.status === 'online';
        if (!up) st.offline[key] = (state.offline || {})[key] != null ? state.offline[key] : now;
        runners.push({ repo, name: r.name, status: r.status, busy: !!r.busy, labels: (r.labels || []).map(l => l.name), machine: machineOf(r.labels, r.name),
          offlineSince: up ? null : st.offline[key], now: null, jobs24: 0, min24: 0 });
      }
      const known = run => { const c = old[run.id]; return run.status === 'completed' && c && c.u === run.updated_at && c.jobs && hasDetail(repo, run.id); };
      const seen = new Set(); let filled = 0, page = first;
      for (let n = 1; ; n++) {
        const list = page.workflow_runs || [];
        const wanted = list.filter(run => run.status !== 'completed' || ts(run.updated_at) >= now - KEEP_DAYS * DAY);
        for (const run of wanted) {
          seen.add(String(run.id));
          let jobs;
          if (known(run)) jobs = old[run.id].jobs;
          else if (run.status === 'completed' && (filled >= JOBS_PER_REPO || budget.left <= 0)) { st.partial[repo] = true; if (old[run.id]) st.runs[run.id] = old[run.id]; continue; }
          else {
            if (run.status === 'completed') { filled++; budget.left--; }
            const j = await api('/repos/' + repo + '/actions/runs/' + run.id + '/jobs?per_page=100');
            jobs = (j.jobs || []).map(x => mapJob(x, run));
            const rec = runRec(repo, run, jobs);
            details[repo + '|' + run.id] = { repo, id: run.id, workflow: rec.wf, branch: rec.br, sha: rec.sha, msg: rec.msg, event: rec.ev, actor: rec.ac, attempt: rec.at, status: rec.status, conclusion: rec.conclusion,
              created: rec.created, started: rec.started, updated: rec.u, url: rec.url, takenAt: iso(now), jobs: (j.jobs || []).map((x, i) => Object.assign({}, jobs[i], { steps: stepsOf(x) })) };
          }
          st.runs[run.id] = runRec(repo, run, jobs);
          for (const j of jobs) {
            if (j.status === 'queued') { queued.push({ repo, runId: run.id, workflow: j.workflow, name: j.name, url: j.url, createdAt: j.created }); continue; }
            if (j.status === 'in_progress' && j.runner) running.push({ repo, runner: j.runner, runId: run.id, job: j.name, workflow: j.workflow, startedAt: j.started });
            if (j.status !== 'completed' || j.conclusion === 'skipped' || !j.started || !j.completed) continue;
            const done = ts(j.completed), durS = Math.max(0, done - ts(j.started)), queueS = Math.max(0, ts(j.started) - ts(j.created));
            st.ledger[j.id] = [done, durS, j.where, repo, j.conclusion, queueS, run.id, j.runner, j.name, j.attempt];
            if (done >= now - DAY) recent.push({ repo, runId: run.id, workflow: j.workflow, job: j.name, runner: j.runner, where: j.where, conclusion: j.conclusion, queueS, durS, url: j.url, completedAt: j.completed });
          }
        }
        // the next page only while this one was full, entirely inside the 30 days, and held a run not yet known (or the last collection left runs unread for the cap)
        if (n >= RUNS_PAGES || list.length < RUNS_PAGE || list.some(run => ts(run.updated_at) < now - KEEP_DAYS * DAY) || (list.every(known) && !(state.partial || {})[repo])) break;
        page = await pageOf(n + 1);
      }
      // a run that was open and is no longer listed has left the newest runs: drop it rather than show it open for 30 days
      for (const [id, r] of Object.entries(old)) if (r.repo === repo && r.status !== 'completed' && !seen.has(id)) delete st.runs[id];
    } catch (e) { errors.push(repo + ': ' + (e && e.message || e)); }
  }));

  // a repo that failed to read keeps its ledger entries; the others are pruned past the 30 days
  for (const [id, l] of Object.entries(st.ledger)) if (l[0] < now - KEEP_DAYS * DAY) delete st.ledger[id];
  recent.sort((a, b) => b.completedAt < a.completedAt ? -1 : 1);
  runners.sort((a, b) => a.repo + a.name < b.repo + b.name ? -1 : 1);
  const rkey = {}; runners.forEach(r => rkey[r.repo + '|' + r.name] = r);
  for (const j of running) { const r = rkey[j.repo + '|' + j.runner]; if (r) r.now = { runId: j.runId, job: j.job, workflow: j.workflow, startedAt: j.startedAt }; }

  const failures = {}, finished24 = {}, minutes = { '24h': { 'self-hosted': 0, hosted: 0 }, '30d': { 'self-hosted': 0, hosted: 0 } };
  const perRepo24 = {}, mins24 = {};
  for (const r of repos) { failures[r] = { failed: 0, finished: 0 }; perRepo24[r] = {}; mins24[r] = { 'self-hosted': 0, hosted: 0 }; }
  let oldest = null;
  for (const [done, durS, where, repo, conclusion, , , runner] of Object.values(st.ledger)) {
    minutes['30d'][where] += durS / 60;
    oldest = oldest == null || done < oldest ? done : oldest;
    if (done < now - DAY || !failures[repo]) continue;
    minutes['24h'][where] += durS / 60; mins24[repo][where] += durS / 60;
    failures[repo].finished++;
    if (conclusion === 'failure' || conclusion === 'timed_out') failures[repo].failed++;
    perRepo24[repo][conclusion] = (perRepo24[repo][conclusion] || 0) + 1;
    const rr = rkey[repo + '|' + runner]; if (rr) { rr.jobs24++; rr.min24 += durS / 60; }
  }
  runners.forEach(r => r.min24 = round1(r.min24));
  for (const w of ['24h', '30d']) for (const k of Object.keys(minutes[w])) minutes[w][k] = Math.round(minutes[w][k] * 10) / 10;
  minutes.since30d = oldest == null ? null : iso(oldest);

  const stats = computeStats(st.ledger, st.runs, repos, now);
  const steps = computeSteps({ runs: st.runs, detailOf: (repo, id) => details[repo + '|' + id] || readDetail(repo, id), repos, now, since: stats.since ? ts(stats.since) : null });
  const runsDoc = Object.entries(st.runs).filter(([, r]) => repos.includes(r.repo)).map(([id, r]) => {
    const t = runTimes(r);
    return { repo: r.repo, id: +id, workflow: r.wf, branch: r.br, event: r.ev, actor: r.ac, attempt: r.at, title: r.msg, created: r.created, finishedAt: t.done ? iso(t.done) : null,
      status: r.status, conclusion: r.conclusion, durS: t.durS, queueS: t.queueS, jobs: r.jobs.length, selfHosted: r.jobs.filter(j => j.where === 'self-hosted').length, url: r.url };
  }).sort((a, b) => (b.finishedAt || b.created) < (a.finishedAt || a.created) ? -1 : 1).slice(0, RUNS_IN_DOC);
  const logJobs = [];
  for (const r of Object.values(st.runs)) for (const j of r.jobs) if (j.status === 'completed' && j.started && j.completed && j.conclusion !== 'skipped') logJobs.push({ repo: r.repo, id: j.id, done: ts(j.completed) });
  logJobs.sort((a, b) => b.done - a.done);

  for (const r of repos) if (errors.some(e => e.startsWith(r + ':'))) delete failures[r];
  const allRuns = Object.values(st.runs).filter(r => repos.includes(r.repo)).length;
  const doc = { takenAt: iso(now), repos, runnerRepos, visibility: Object.fromEntries(repos.map(r => [r, st.vis[r] || null])), runners, queued, recent: recent.slice(0, RECENT), runs: runsDoc,
    runsHeld: allRuns, runsCap: RUNS_IN_DOC, failures, minutes, stats, steps, errors };
  const failedRepos = new Set(errors.map(e => e.split(':')[0]));
  const gauges = [];
  for (const r of runners) { const l = { repo: r.repo, runner: r.name, machine: r.machine }; gauges.push(['gh_runner_up', r.status === 'online' ? 1 : 0, l], ['gh_runner_busy', r.busy ? 1 : 0, l]); }
  for (const repo of repos) {
    if (failedRepos.has(repo)) continue;
    const q = queued.filter(j => j.repo === repo);
    // the queue alert (gh-job-queued-long) is about the X3's capacity: GitHub's own queue is not ours to fix
    if (runnerRepos.includes(repo)) gauges.push(['gh_jobs_queued', q.length, { repo }], ['gh_job_queue_seconds_max', q.reduce((m, j) => Math.max(m, now - ts(j.createdAt)), 0), { repo }]);
    for (const c of CONCLUSIONS) gauges.push(['gh_jobs_finished_24h', perRepo24[repo][c] || 0, { repo, conclusion: c }]);
    for (const w of ['self-hosted', 'hosted']) gauges.push(['gh_minutes_24h', Math.round(mins24[repo][w] * 10) / 10, { repo, where: w }]);
  }
  return { doc, gauges, state: st, errors, details, logJobs: logJobs.slice(0, LOG_JOBS) };
}

function fixtureApi(dir) {
  return async p => {
    const vm = p.match(/^\/repos\/[^/]+\/([^/?]+)$/);
    if (vm) { const vf = path.join(dir, 'repo-' + vm[1] + '.json'); return fs.existsSync(vf) ? JSON.parse(fs.readFileSync(vf, 'utf8')) : { private: true }; }
    const m = p.match(/^\/repos\/[^/]+\/([^/]+)\/actions\/(runners|runs)(?:\/(\d+)\/jobs)?/);
    if (!m) throw new Error('fixture: no route for ' + p);
    const f = path.join(dir, m[3] ? 'jobs-' + m[1] + '-' + m[3] + '.json' : m[2] + '-' + m[1] + '.json');
    if (!m[3] && m[2] === 'runs' && /[?&]page=([2-9])/.test(p)) return { workflow_runs: [] };
    if (!fs.existsSync(f)) { if (m[3]) return { jobs: [] }; throw new Error('HTTP 404 (' + path.basename(f) + ')'); }
    return JSON.parse(fs.readFileSync(f, 'utf8'));
  };
}
function fixtureLog(dir) {
  return async (repo, id) => {
    const f = path.join(dir, 'log-' + short(repo) + '-' + id + '.txt');
    if (!fs.existsSync(f)) throw new Error('HTTP 404 (' + path.basename(f) + ')');
    return fs.readFileSync(f, 'utf8');
  };
}

// The runner version the X3 image pins (infra/x3/ci-runner/Dockerfile) against GitHub's releases. Runners registered
// with --disableupdate must move within 63 days of a newer version, or GitHub stops giving them jobs (docs.github.com,
// autoscaling with self-hosted runners; RFC-0011 open question 4). The days count from the first release newer than
// the pin; 0 while the pin is the newest. Read hourly: the releases change a few times a month.
const DOCKERFILE = path.join(__dirname, '../../x3/ci-runner/Dockerfile');
const RUNNER_RELEASES_EVERY_S = 3600;
const semver = v => String(v || '').replace(/^v/, '').split('.').map(n => parseInt(n, 10) || 0);
const newer = (a, b) => { const x = semver(a), y = semver(b); for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] > y[i]; return false; };
function runnerVersionGauge(pinned, releases, now) {
  const rel = (releases || []).filter(r => !r.draft && !r.prerelease && r.tag_name && r.published_at);
  const ahead = rel.filter(r => newer(r.tag_name, pinned)).sort((a, b) => Date.parse(a.published_at) - Date.parse(b.published_at));
  const latest = rel.slice().sort((a, b) => newer(a.tag_name, b.tag_name) ? -1 : newer(b.tag_name, a.tag_name) ? 1 : 0)[0];
  const days = ahead.length ? Math.floor((now - Date.parse(ahead[0].published_at) / 1000) / 86400) : 0;
  return ['gh_runner_pinned_behind_days', days, { pinned: String(pinned).replace(/^v/, ''), latest: latest ? latest.tag_name.replace(/^v/, '') : '' }];
}
async function runnerVersion(api, state, now) {
  const pinned = (fs.readFileSync(DOCKERFILE, 'utf8').match(/^FROM\s+\S*actions-runner:(\S+)/m) || [])[1];
  if (!pinned) throw new Error('no actions-runner tag in ' + DOCKERFILE);
  if (!state.releases || now - state.releases.t >= RUNNER_RELEASES_EVERY_S) state.releases = { t: now, list: (await api('/repos/actions/runner/releases?per_page=30')).map(r => ({ tag_name: r.tag_name, published_at: r.published_at, draft: r.draft, prerelease: r.prerelease })) };
  return runnerVersionGauge(pinned, state.releases.list, now);
}

function githubApi(token) {
  return p => S.getJson('https://api.github.com' + p, { headers: { Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'homelab-hub' } });
}
// The logs endpoint answers with a redirect to a signed download URL; that URL is followed without the token.
function githubLog(token) {
  const get = (url, headers, hops) => new Promise((ok, no) => {
    const req = https.get(url, { headers }, res => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location && hops < 3) { res.resume(); return ok(get(res.headers.location, { 'User-Agent': 'homelab-hub' }, hops + 1)); }
      if (res.statusCode !== 200) { res.resume(); return no(new Error('HTTP ' + res.statusCode)); }
      const chunks = []; let n = 0;
      res.on('data', c => { n += c.length; if (n > LOG_MAX_BYTES) req.destroy(new Error('log over ' + (LOG_MAX_BYTES >> 20) + ' MB')); else chunks.push(c); });
      res.on('end', () => ok(Buffer.concat(chunks).toString('utf8')));
      res.on('error', no);
    });
    req.on('error', no); req.setTimeout(60000, () => req.destroy(new Error('timeout')));
  });
  return (repo, id) => get('https://api.github.com/repos/' + repo + '/actions/jobs/' + id + '/logs', { Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'homelab-hub' }, 0);
}

async function main() {
  let api, fetchLog, now = Math.floor(Date.now() / 1000);
  const dir = path.dirname(OUT);
  if (E.HUB_CI_FIXTURES) { api = fixtureApi(E.HUB_CI_FIXTURES); fetchLog = fixtureLog(E.HUB_CI_FIXTURES); if (E.HUB_CI_NOW) now = +E.HUB_CI_NOW; }
  else {
    const tok = S.secret(TOKEN_FILE, 'GITHUB_TOKEN');
    if (!tok) { console.error('ci-job: no GITHUB_TOKEN in ' + TOKEN_FILE); process.exit(2); }
    api = githubApi(tok); fetchLog = githubLog(tok);
  }
  let prev = emptyState();
  try { prev = Object.assign(prev, JSON.parse(fs.readFileSync(STATE, 'utf8'))); } catch (e) { /* first run */ }
  const r = await collect({ api, now, repos: REPOS, runnerRepos: RUNNER_REPOS, jobsBudget: JOBS_PER_COLLECTION, state: prev, hasDetail: (repo, id) => fs.existsSync(runFile(dir, repo, id)),
    readDetail: (repo, id) => { try { return JSON.parse(fs.readFileSync(runFile(dir, repo, id), 'utf8')); } catch (e) { return null; } } });
  for (const d of Object.values(r.details)) S.writeAtomic(runFile(dir, d.repo, d.id), JSON.stringify(d));
  const runKeep = new Set(Object.entries(r.state.runs).map(([id, x]) => short(x.repo) + '/' + id));
  const prunedRuns = pruneTree(path.join(dir, 'ci-runs'), (rp, id) => runKeep.has(rp + '/' + id));
  const lg = await syncLogs({ fetchLog, dir, want: r.logJobs, logged: r.state.logged, now });
  r.state.logged = lg.logged;
  r.doc.logs = { kept: lg.kept, fetched: lg.fetched, jobsMax: LOG_JOBS, tail: LOG_TAIL, errors: lg.errors };
  S.writeAtomic(OUT, JSON.stringify(r.doc, null, 1));
  if (!E.HUB_CI_FIXTURES) { try { r.gauges.push(await runnerVersion(api, r.state, now)); } catch (e) { r.errors.push('runner releases: ' + e.message); } }
  S.writeAtomic(STATE, JSON.stringify(r.state));
  let pushed = 'pushed ' + r.gauges.length + ' gauges';
  try {
    await S.pushGauges(r.gauges);
    // the heartbeat the gh-ci-collector-stale alert reads: only when every repo was read, so a revoked token
    // or a missing permission goes stale instead of looking healthy
    if (!r.errors.length) await S.pushGauge('gh_ci_collector_last_success_timestamp', now);
  } catch (e) { pushed = 'push failed: ' + e.message; r.errors.push('metrics: ' + e.message); }
  console.log(r.doc.takenAt + ' wrote ' + OUT + ': ' + r.doc.runners.length + ' runners, ' + r.doc.queued.length + ' queued, ' + r.doc.runs.length + ' runs (' + Object.keys(r.details).length + ' read, ' + prunedRuns + ' pruned), '
    + lg.fetched + ' logs fetched, ' + lg.kept + ' kept, ' + lg.pruned + ' pruned; ' + pushed + (lg.errors.length ? '; log errors: ' + lg.errors.join('; ') : '')
    + (r.errors.length ? '; errors: ' + r.errors.join('; ') : ''));
  process.exit(r.errors.length ? 1 : 0);
}

if (require.main === module) main().catch(e => { console.error('ci-job failed: ' + (e && e.message || e)); process.exit(2); });
module.exports = { collect, runnerVersionGauge, fixtureApi, fixtureLog, machineOf, emptyState, computeStats, computeSteps, periodWindows, PERIODS, trimLog, syncLogs, pruneTree, runFile, logFile, LOG_TAIL, LOG_JOBS, GH_RATE_USD_PER_MIN };
