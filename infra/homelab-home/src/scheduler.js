#!/usr/bin/env node
// The hub's jobs in one container (Dockerfile, docker-compose.svc-1.yml hub-jobs; ADR-0016 wave 3), at the times the
// mini's launchd ran them: status-job.js every 5 minutes (:00, :05, ...), ci-job.js every 5 minutes two minutes later,
// briefing-job.js at 07:00 Amsterdam time. A job still running at its next slot is not started twice; one running
// past 15 minutes is killed. Each job's own output goes to the container log.
//   node scheduler.js            run the schedule
//   node scheduler.js <job>      run one job now (status, ci or briefing), then exit with its code
'use strict';
const { spawn } = require('child_process');
const path = require('path');

const JOBS = [
  { name: 'status', file: 'status-job.js', due: t => t.minute % 5 === 0 },
  { name: 'ci', file: 'ci-job.js', due: t => t.minute % 5 === 2 },
  { name: 'briefing', file: 'briefing-job.js', due: t => t.hour === 7 && t.minute === 0 },
];
const LIMIT_MS = 15 * 60 * 1000;
const running = new Map();
const log = msg => console.log(`${new Date().toISOString()} hub-jobs ${msg}`);

// Amsterdam's wall clock: the briefing follows it through summer time, as launchd did.
function amsterdam(d) {
  const p = {};
  for (const x of new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Amsterdam', hour: 'numeric', minute: 'numeric', hourCycle: 'h23' }).formatToParts(d)) p[x.type] = x.value;
  return { hour: +p.hour, minute: +p.minute };
}

function run(job, done) {
  if (running.has(job.name)) { log(`${job.name}: still running, this slot skipped`); return; }
  const child = spawn(process.execPath, [path.join(__dirname, job.file)], { stdio: 'inherit' });
  const timer = setTimeout(() => { log(`${job.name}: past ${LIMIT_MS / 60000} min, killed`); child.kill('SIGKILL'); }, LIMIT_MS);
  running.set(job.name, child);
  child.on('exit', (code, signal) => {
    clearTimeout(timer); running.delete(job.name);
    log(`${job.name}: ${code === 0 ? 'ok' : 'FAIL'} (${code === null ? signal : 'exit ' + code})`);
    if (done) done(code === null ? 1 : code);
  });
}

let lastMinute = -1;
function tick() {
  const now = new Date(), minute = Math.floor(now.getTime() / 60000);
  if (minute !== lastMinute) {
    lastMinute = minute;
    const t = amsterdam(now);
    for (const job of JOBS) if (job.due(t)) run(job);
  }
  setTimeout(tick, 60000 - (now.getTime() % 60000) + 50);
}

if (require.main === module) {
  const one = process.argv[2];
  if (one) {
    const job = JOBS.find(j => j.name === one);
    if (!job) { console.error(`unknown job ${one}: ${JOBS.map(j => j.name).join(', ')}`); process.exit(2); }
    run(job, code => process.exit(code));
  } else {
    log(`started: ${JOBS.map(j => j.name).join(', ')}`);
    tick();
  }
}

module.exports = { JOBS, amsterdam };
