// scheduler.js: which job is due at which Amsterdam wall-clock minute, across summer time.
//   node test/test_scheduler.js
'use strict';
const assert = require('assert');
const { JOBS, amsterdam } = require('../src/scheduler.js');
const due = iso => JOBS.filter(j => j.due(amsterdam(new Date(iso)))).map(j => j.name).sort().join(',');

assert.strictEqual(due('2026-12-24T12:40:00Z'), 'status');
assert.strictEqual(due('2026-12-24T12:42:00Z'), 'ci');
assert.strictEqual(due('2026-12-24T12:43:00Z'), '');
// 07:00 Amsterdam is 06:00Z in winter (CET) and 05:00Z in summer (CEST); 07:00 is also a status minute.
assert.strictEqual(due('2026-12-24T06:00:00Z'), 'briefing,status');
assert.strictEqual(due('2026-12-24T07:00:00Z'), 'status');
assert.strictEqual(due('2026-07-01T05:00:00Z'), 'briefing,status');
assert.strictEqual(due('2026-07-01T06:00:00Z'), 'status');
console.log('scheduler: ok');
