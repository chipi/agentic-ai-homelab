// The Projects tab: one page per app (#projects/<app>/<period>/<compare>/<audience>), in bands —
// usage (Umami), delivery (the app's request metrics, the Cloudflare edge, the uptime probes) and
// jobs (its scheduled work) — each a row of cards and a set of charts, every number set against a
// comparison (the previous period, the same day last week, or the average of earlier periods).
// gen.sh inlines this file; test_project.js runs it.
//
// The page code supplies the data access as `src` (same-origin proxies only):
//   src.vmRange(expr, start, end, step) -> [[t, v], ...]   VictoriaMetrics query_range (/vm/)
//   src.vmAt(expr, t)                   -> number | null     VictoriaMetrics instant query (/vm/)
//   src.vmVec(expr, t)                  -> [{metric, value}] VictoriaMetrics instant vector (/vm/)
//   src.sql(sql)                        -> [{col: value}]    Umami Postgres through Grafana (umami-pg)
//   src.vl(query)                       -> [{field: value}]  VictoriaLogs (/vl/select/)
//   src.now()                           -> seconds
'use strict';
(function (root) {
  const DAY = 86400, HOUR = 3600;
  const PERIODS = { today: 'Today', '7d': '7 days', '30d': '30 days' };
  const COMPARES = { prev: 'Previous period', week: 'Same day last week', avg: 'Average' };
  const AUDIENCES = { all: 'Everyone', beta: 'Beta users' };

  // The period's window. Today: the UTC day in hours. 7d / 30d: whole UTC days ending with today.
  // A band with `daily: true` (jobs) always uses days, and at least 7 of them.
  function windowFor(period, nowS, daily) {
    const today = Math.floor(nowS / DAY) * DAY;
    if (period === 'today' && !daily) return { start: today, end: today + DAY, step: HOUR, n: 24, len: DAY };
    const n = period === '30d' ? 30 : 7;
    return { start: today + DAY - n * DAY, end: today + DAY, step: DAY, n, len: n * DAY };
  }
  // How far back each comparison window sits. "Same day last week" only differs from the previous
  // period for Today; "Average" is the mean of the earlier periods (7 days, 4 weeks, 3 months).
  function shifts(period, compare, w) {
    if (compare === 'week') return [7 * DAY];
    if (compare === 'avg') {
      const k = period === 'today' ? 7 : period === '7d' ? 4 : 3, unit = period === 'today' ? DAY : w.len;
      return Array.from({ length: k }, (_, i) => (i + 1) * unit);
    }
    return [w.len];
  }
  function compareLabel(period, compare) {
    if (compare === 'week') return 'same day last week';
    if (compare === 'avg') return period === 'today' ? 'average of the last 7 days' : period === '7d' ? 'average of the last 4 weeks' : 'average of the last 3 months';
    return period === 'today' ? 'yesterday' : period === '7d' ? 'the 7 days before' : 'the 30 days before';
  }
  // Points [t, v] (t = bucket start) into the window's n slots, moved forward by `shift`.
  function align(points, w, shift) {
    const out = Array(w.n).fill(null);
    for (const [t, v] of points || []) {
      const i = Math.floor((+t + shift - w.start) / w.step);
      if (i >= 0 && i < w.n && v != null && isFinite(v)) out[i] = (out[i] || 0) + +v;
    }
    return out;
  }
  const mean = xs => { const ys = xs.filter(x => x != null && isFinite(x)); return ys.length ? ys.reduce((a, b) => a + b, 0) / ys.length : null; };
  // Element-wise mean of several aligned series (the "Average" comparison).
  function combine(series) {
    if (!series.length) return [];
    return series[0].map((_, i) => mean(series.map(s => s[i])));
  }

  // Numbers: counts stay whole; the change is shown as a difference, not a percentage, because
  // the counts are small (a handful of sessions a day) and a percentage of 2 means little.
  function fmt(v, unit) {
    if (v == null || !isFinite(v)) return '&mdash;';
    if (unit === 's') return v < 1 ? Math.round(v * 1000) + ' ms' : v.toFixed(v < 10 ? 2 : 1) + ' s';
    if (unit === 'h') return v.toFixed(1) + ' h';
    if (unit === 'ms') return v.toFixed(v < 10 ? 2 : 0) + ' ms';
    if (unit === 'cls') return v.toFixed(3);
    if (unit === 'B') return v >= 1e9 ? (v / 1e9).toFixed(2) + ' GB' : v >= 1e6 ? (v / 1e6).toFixed(1) + ' MB' : Math.round(v / 1e3) + ' kB';
    if (unit === '%') return (v * 100).toFixed(v < 0.001 || v > 0.999 ? 2 : 1) + '%';
    return v >= 1e6 ? (v / 1e6).toFixed(1) + 'M' : v >= 1e4 ? (v / 1e3).toFixed(1) + 'k' : String(Math.round(v * 10) / 10);
  }
  function delta(cur, cmp, unit, up) {
    if (cur == null || cmp == null) return { text: 'no comparison', cls: 'flat' };
    const d = cur - cmp, eps = unit === 's' ? 0.005 : unit === '%' ? 0.0005 : unit === 'h' ? 0.05 : unit === 'B' ? 1e5 : unit === 'ms' ? 0.005 : unit === 'cls' ? 0.0005 : 0.5;
    if (Math.abs(d) < eps) return { text: '= ' + fmt(cmp, unit), cls: 'flat' };
    const better = up === false ? d < 0 : d > 0;
    const mag = unit === 's' || unit === 'h' || unit === '%' || unit === 'B' || unit === 'ms' || unit === 'cls' ? fmt(Math.abs(d), unit) : fmt(Math.abs(d));
    return { text: (d > 0 ? '&#9650; ' : '&#9660; ') + mag + ' vs ' + fmt(cmp, unit), cls: better ? 'good' : 'bad' };
  }
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

  // A small line for a card: the current period only.
  function sparkline(cur) {
    const xs = cur.filter(x => x != null);
    if (xs.length < 2) return '';
    const w = 64, h = 18, mx = Math.max(...xs) || 1;
    const pts = cur.map((x, i) => x == null ? null : (i * (w - 2) / (cur.length - 1) + 1).toFixed(1) + ',' + (h - 1 - x / mx * (h - 2)).toFixed(1)).filter(Boolean).join(' ');
    return '<svg width=' + w + ' height=' + h + ' viewBox="0 0 ' + w + ' ' + h + '" class=sl><polyline points="' + pts + '" fill=none stroke=#7aa2ff stroke-width=1.5 /></svg>';
  }
  // The chart: the current period (solid) over the comparison (dashed), same axes, with each
  // point's value in its tooltip.
  function chart(m, cur, cmp, w, cmpText) {
    const W = 600, H = 150, L = 46, B = 20, T = 8, all = cur.concat(cmp).filter(x => x != null);
    const mx = (Math.max(...all, 0) || 1) * 1.1;     // an all-zero chart labels its top 1, not 0.9
    const X = i => L + (w.n === 1 ? 0 : i * (W - L - 6) / (w.n - 1)), Y = v => T + (H - T - B) * (1 - v / mx);
    const line = (s, cls) => {
      let d = '', pen = false;
      s.forEach((v, i) => { if (v == null) { pen = false; return; } d += (pen ? 'L' : 'M') + X(i).toFixed(1) + ' ' + Y(v).toFixed(1); pen = true; });
      return d ? '<path d="' + d + '" class=' + cls + ' />' : '';
    };
    const lab = i => { const t = w.start + i * w.step, dt = new Date(t * 1000); return w.step === HOUR ? String(dt.getUTCHours()).padStart(2, '0') + ':00' : (dt.getUTCMonth() + 1) + '-' + String(dt.getUTCDate()).padStart(2, '0'); };
    const ticks = [0, Math.floor((w.n - 1) / 2), w.n - 1].filter((x, i, a) => a.indexOf(x) === i);
    const dots = cur.map((v, i) => v == null ? '' : '<circle cx=' + X(i).toFixed(1) + ' cy=' + Y(v).toFixed(1) + ' r=2.5 class=pc><title>' + lab(i) + ': ' + fmt(v, m.unit).replace('&mdash;', '-') + (cmp[i] != null ? ' (' + cmpText + ': ' + fmt(cmp[i], m.unit) + ')' : '') + '</title></circle>').join('');
    return '<svg viewBox="0 0 ' + W + ' ' + H + '" class=pchart role=img aria-label="' + esc(m.label) + '">'
      + '<line x1=' + L + ' y1=' + Y(0) + ' x2=' + W + ' y2=' + Y(0) + ' class=pax />'
      + '<text x=' + (L - 6) + ' y=' + (T + 8) + ' class=pyl>' + (m.unit === '%' ? Math.round(mx / 1.1 * 100) + '%' : fmt(mx / 1.1, m.unit)) + '</text>'
      + '<text x=' + (L - 6) + ' y=' + Y(0) + ' class=pyl>0</text>'
      // the first and last dates sit inside the chart's edges, not centred on them (clipped otherwise)
      + ticks.map(i => '<text x=' + X(i).toFixed(1) + ' y=' + (H - 4) + ' class=pxl' + (i === 0 && w.n > 1 ? ' style="text-anchor:start"' : i === w.n - 1 && w.n > 1 ? ' style="text-anchor:end"' : '') + '>' + lab(i) + '</text>').join('')
      + line(cmp, 'pcmp') + line(cur, 'pcur') + dots + '</svg>';
  }

  // ---- data ----------------------------------------------------------------------------------
  const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
  const ts = s => 'to_timestamp(' + Math.floor(s) + ')';
  const inList = ids => '(' + ids.map(i => "'" + i + "'").join(',') + ')';
  // An Umami metric is an aggregate over the events matching its condition, e.g.
  // { agg: 'count(distinct session_id)', cond: 'true' } or { agg: 'count(*)', cond: "event_name = 'x'" }.
  const msql = (m, range) => m.agg + ' filter (where (' + m.cond + ')' + (range ? ' and ' + range : '') + ')';
  // The Umami part of a band: card values for each range, chart points per bucket, and each
  // metric's first event (when it started being tracked), in three queries. Beta users only: the
  // app's own sessions (its operatorIds, Umami distinct_id) are left out.
  async function umamiPart(src, ms, app, audience, ranges, w, lo) {
    const ids = app.umamiIds || [];
    if (!ids.length || !ms.length) return {};
    let where = 'website_id in ' + inList(ids);
    const ops = (app.operatorIds || []).filter(i => UUID.test(i));
    if (audience === 'beta' && ops.length) {
      where += ' and session_id not in (select session_id from session where distinct_id in ' + inList(ops) + ')';
      const sites = (app.operatorSiteIds || []).filter(i => UUID.test(i));
      if (sites.length) where += ' and website_id not in ' + inList(sites);
    }
    const cols = [];
    ms.forEach(m => ranges.forEach(([a, b], j) => cols.push(msql(m, 'created_at >= ' + ts(a) + ' and created_at < ' + ts(b)) + ' as ' + m.id + '_' + j)));
    const card = (await src.sql('select ' + cols.join(', ') + ' from website_event where ' + where + ' and created_at >= ' + ts(lo)))[0] || {};
    const rows = await src.sql('select floor(extract(epoch from created_at) / ' + w.step + ') * ' + w.step + ' as t, ' + ms.map(m => msql(m) + ' as ' + m.id).join(', ')
      + ' from website_event where ' + where + ' and created_at >= ' + ts(lo) + ' group by 1 order by 1');
    const first = (await src.sql('select ' + ms.map(m => 'extract(epoch from min(created_at) filter (where ' + m.cond + ')) as ' + m.id).join(', ') + ' from website_event where website_id in ' + inList(ids)))[0] || {};
    const out = {};
    for (const m of ms) out[m.id] = { ranges: ranges.map((_, j) => card[m.id + '_' + j] == null ? null : +card[m.id + '_' + j]), points: rows.map(r => [+r.t, +r[m.id]]), first: first[m.id] == null ? Infinity : +first[m.id] };
    return out;
  }
  // VictoriaMetrics. Default: a card is one instant query over the elapsed part of the window (and
  // the same stretch of each comparison window); a chart is a range query at the window's step.
  // 'ratio': num / den the same way. 'hourly': the expression is a count per hour (a rolling 1 h
  // gauge such as Cloudflare's), sampled at each hour's end and summed.
  async function vmMetric(src, m, ranges, w, spans) {
    if (m.kind === 'hourly') {
      const pts = [];
      for (const [a, b] of spans) (await src.vmRange(m.expr, a + HOUR, Math.min(b, src.now()), HOUR)).forEach(([t, v]) => pts.push([+t - HOUR, +v]));
      const uniq = {}; pts.forEach(([t, v]) => uniq[t] = v);
      const P = Object.entries(uniq).map(([t, v]) => [+t, v]);
      // the gauge's first sample is where its comparisons can start (Cloudflare's 1 h window began
      // 2026-10-29 18:00; a week that only half has it would read as half the traffic)
      const first = P.length ? Math.min(...P.map(p => p[0])) : Infinity;
      return { ranges: ranges.map(([a, b]) => { const xs = P.filter(([t]) => t >= a && t + HOUR <= b + 1).map(x => x[1]); return xs.length ? xs.reduce((s, x) => s + x, 0) : null; }), points: P, first };
    }
    const at = (e, a, b) => src.vmAt(e.split('$W').join(Math.max(60, Math.round(b - a)) + 's'), b);
    const val = async (a, b) => {
      if (m.kind === 'ratio') { const n = await at(m.num, a, b), d = await at(m.den, a, b); return d ? (n || 0) / d : null; }
      return at(m.expr, a, b);
    };
    const rangesV = [];
    for (const [a, b] of ranges) rangesV.push(await val(a, b));
    const step = w.step + 's', pts = [];
    for (const [a, b] of spans) {
      if (m.kind === 'ratio') {
        const n = await src.vmRange(m.num.split('$W').join(step), a + w.step, b, w.step), d = await src.vmRange(m.den.split('$W').join(step), a + w.step, b, w.step);
        const nm = {}; n.forEach(([t, v]) => nm[t] = +v);
        d.forEach(([t, v]) => { if (+v) pts.push([+t - w.step, (nm[t] || 0) / +v]); });
      } else (await src.vmRange(m.expr.split('$W').join(step), a + w.step, b, w.step)).forEach(([t, v]) => pts.push([+t - w.step, +v]));
    }
    return { ranges: rangesV, points: pts };
  }
  // A metric with its own `rows(src, lo, hi)` -> [[t, value]] (log events, container lifetimes),
  // reduced in the page: a sum per range, or a mean ('mean').
  async function rowsMetric(src, m, ranges, w, lo) {
    const r = await m.rows(src, lo, src.now()), pick = (a, b) => r.filter(([t]) => t >= a && t < b).map(x => x[1]);
    return { ranges: ranges.map(([a, b]) => { const xs = pick(a, b); return m.kind === 'mean' ? mean(xs) : xs.reduce((s, x) => s + x, 0); }), points: r.map(([t, v]) => [Math.floor(t / w.step) * w.step, v]) };
  }

  // One band: its window, its card ranges ([start, now) and the same stretch of each comparison
  // window) and chart spans, fetched, then reduced to card values and aligned chart series.
  // A band's card ranges: [start, now) and the same stretch of each comparison window.
  function bandRanges(b, period, compare, nowS) {
    if (b.daily && period === 'today') { period = '7d'; if (compare === 'week') compare = 'prev'; }
    const w = windowFor(period, nowS, b.daily), sh = shifts(period, compare, w), upto = Math.min(nowS, w.end);
    return { period, compare, w, sh, upto, ranges: [[w.start, upto]].concat(sh.map(s => [w.start - s, upto - s])) };
  }
  async function band(src, app, b, period, compare, audience) {
    // a daily band (jobs) reads Today as the last 7 nights: one night is not a trend
    const nowS = src.now(), br = bandRanges(b, period, compare, nowS);
    period = br.period; compare = br.compare;
    const w = br.w, sh = br.sh, ranges = br.ranges;
    const spans = [[w.start, w.end]].concat(sh.map(s => [w.start - s, w.end - s]));
    const lo = Math.min(...spans.map(s => s[0]));
    let data = {};
    try {
      data = await umamiPart(src, b.metrics.filter(m => m.agg), app, audience, ranges, w, lo);
    } catch (e) { data = {}; }
    for (const m of b.metrics) {
      if (m.agg) continue;
      try { data[m.id] = m.fetch ? await m.fetch(src, ranges, w, spans) : m.rows ? await rowsMetric(src, m, ranges, w, lo) : await vmMetric(src, m, ranges, w, spans); } catch (e) { /* no data for this card */ }
    }
    return b.metrics.map(m => {
      const d = data[m.id] || { ranges: [], points: [] };
      // A comparison window that starts before this metric has data — older than the source keeps
      // (VictoriaLogs: 30 days), before its tracking began (an Umami event's first occurrence), or
      // before the app's `since` — is left out: a count there reads 0 and would drag the comparison down.
      const first = Math.max(m.retention ? nowS - m.retention : -Infinity, d.first != null ? d.first : -Infinity, m.since || -Infinity, app.since || -Infinity);
      const counted = m.agg || m.rows || m.kind === 'hourly';
      // A VictoriaMetrics series (not a count of events) that has no point in a comparison window's
      // first bucket started inside that window: its value there covers only part of it (the probes'
      // response time read "vs 212 ms" from the last two days of a week).
      const covers = s => counted || d.points.some(([t]) => t >= w.start - s && t < w.start - s + w.step);
      const ok = sh.map(s => w.start - s >= first && covers(s));
      const series = s => {
        const pts = d.points.filter(([t]) => t >= w.start - s && t < w.end - s);
        const a = align(pts, w, s);
        if (m.kind === 'mean') { const cnt = align(pts.map(([t]) => [t, 1]), w, s); return a.map((v, i) => v == null ? null : v / cnt[i]); }
        // a count with no rows in a past bucket is 0 (Umami, log events and hourly samples only exist
        // where something happened); a mean with no rows stays empty
        if (counted) a.forEach((v, i) => { const t = w.start - s + i * w.step; if (v == null && t <= nowS && t >= first) a[i] = 0; });
        return a;
      };
      const cur = series(0), cmp = combine(sh.filter((_, j) => ok[j]).map(series));
      cur.forEach((_, i) => { if (w.start + i * w.step > nowS) cur[i] = null; });   // future buckets stay empty
      const cmpValue = mean(d.ranges.slice(1).filter((_, j) => ok[j]));
      return { m, w, period, compare, cur, cmp, value: d.ranges[0] == null ? null : d.ranges[0], cmpValue };
    });
  }

  // Where a card or chart opens, for the page's period: an Umami number opens the app's site in Umami
  // (its events page for an event count); a metric with a `panel` opens that Grafana panel; any other
  // metric opens Grafana Explore on its own query; else the band's dashboard.
  const UM = 'https://umami.tail6d0ed4.ts.net', GF = 'https://grafana.tail6d0ed4.ts.net';
  const UMDATE = { today: '0day', '7d': '7day', '30d': '30day' }, GFROM = { today: 'now/d', '7d': 'now-7d', '30d': 'now-30d' };
  function linkFor(m, app, period, bandLink) {
    if (typeof m.link === 'string') return m.link;
    if (m.agg) {
      const id = app.umamiLinkId || ((app.umamiIds || []).length === 1 ? app.umamiIds[0] : null);
      return UM + (id ? '/websites/' + id + (m.cond !== 'true' && m.cond !== 'event_type = 1' ? '/events' : '') : '/websites') + '?date=' + UMDATE[period];
    }
    if (m.panel) return GF + '/d/' + m.panel[0] + '?viewPanel=panel-' + m.panel[1] + '&from=' + encodeURIComponent(GFROM[period]) + '&to=now' + (m.panel[2] || '');
    const expr = m.expr || m.num;
    if (expr) {
      const e = expr.split('$W').join(period === 'today' ? '1h' : '1d');
      return GF + '/explore?schemaVersion=1&orgId=1&panes=' + encodeURIComponent(JSON.stringify({ a: { datasource: 'victoriametrics',
        queries: [{ refId: 'A', datasource: { type: 'prometheus', uid: 'victoriametrics' }, expr: e, range: true }], range: { from: GFROM[period], to: 'now' } } }));
    }
    return bandLink || '#';
  }

  function cardHtml(r, link, app) {
    const d = delta(r.value, r.cmpValue, r.m.unit, r.m.up);
    if (r.cmpValue != null) d.text += ' <span class=muted>(' + esc(compareLabel(r.period, r.compare)) + ')</span>';
    return '<a class="card pcard" href="' + esc(linkFor(r.m, app, r.period, link)) + '" title="' + esc(r.m.help || '') + '"><h3>' + esc(r.m.label) + '</h3>'
      + '<div class=cv>' + (r.m.cap ? capped(r.value, r.m.cap, r.m.unit) : fmt(r.value, r.m.unit)) + sparkline(r.cur) + '</div>'
      + '<div class="pdelta ' + d.cls + '">' + d.text + '</div></a>';
  }
  // A band's table: { title, note, cols, rows(src, br) -> { rows: [[cell html]], foot } }, read over the
  // band's own window (br from bandRanges); cells come back escaped by the table's rows function.
  function tableHtml(t, res) {
    const body = res && res.rows && res.rows.length ? res.rows.map(r => '<tr>' + r.map((c, i) => '<td' + (i ? ' class=u' : '') + '>' + c + '</td>').join('') + '</tr>').join('')
      : '<tr><td class=muted colspan=' + t.cols.length + '>no data in the period</td></tr>';
    return '<h3 class=ptab>' + esc(t.title) + '</h3>' + (t.note ? '<p class=sec style="margin:-4px 0 6px">' + esc(t.note) + '</p>' : '')
      + '<table class="ctbl ptbl"><thead><tr>' + t.cols.map(c => '<th>' + esc(c) + '</th>').join('') + '</tr></thead><tbody>' + body + '</tbody></table>'
      + (res && res.foot ? '<p class=sec style="margin:4px 0 12px">' + res.foot + '</p>' : '');
  }
  // A value with a ceiling: a histogram's p95 above its last measured bucket is "over" that bucket, not a number.
  const capped = (v, cap, unit) => v == null || !isFinite(v) ? (v === Infinity && cap ? '&gt; ' + fmt(cap, unit) : '&mdash;') : cap && v >= cap ? '&gt; ' + fmt(cap, unit) : fmt(v, unit);
  const win = (a, b) => Math.max(60, Math.round(b - a)) + 's';
  const vecMap = (rs, key) => { const o = {}; (rs || []).forEach(r => { o[key(r.metric)] = +r.value[1]; }); return o; };
  // per key {v, over} from cumulative buckets: calls past the last finite bound count at that bound (over: v is a floor)
  const bucketMean = (rs, key) => {
    const g = {}, o = {};
    (rs || []).forEach(r => { (g[key(r.metric)] = g[key(r.metric)] || []).push([r.metric.le === '+Inf' ? Infinity : +r.metric.le, +r.value[1]]); });
    for (const [k, bs] of Object.entries(g)) {
      bs.sort((x, y) => x[0] - y[0]);
      let lo = 0, prev = 0, s = 0, n = 0, over = false;
      for (const [le, c] of bs) {
        const d = Math.max(0, c - prev);
        if (d) { s += d * (le === Infinity ? lo : (lo + le) / 2); n += d; if (le === Infinity) over = true; }
        prev = Math.max(prev, c); if (le !== Infinity) lo = le;
      }
      if (n >= 0.5) o[k] = { v: s / n, over };
    }
    return o;
  };
  // the mean of a per-key value over the comparison ranges (the "Average" compare has several)
  async function cmpMap(src, br, expr, key) {
    const ms = [];
    for (const [a, b] of br.ranges.slice(1)) ms.push(vecMap(await src.vmVec(expr.split('$W').join(win(a, b)), b), key));
    const out = {};
    for (const m of ms) for (const [k, v] of Object.entries(m)) if (isFinite(v)) (out[k] = out[k] || []).push(v);
    for (const k of Object.keys(out)) out[k] = mean(out[k]);
    return out;
  }
  const vsCell = (v, c, unit, cap) => {
    if (v == null || c == null || !isFinite(v) || !isFinite(c)) return '&mdash;';
    const d = delta(v, c, unit, false);
    return '<span class="pdelta ' + d.cls + '">' + (cap && c >= cap ? capped(c, cap, unit) : fmt(c, unit)) + '</span>';
  };

  function chartHtml(r, link, app) {
    const c = compareLabel(r.period, r.compare);
    return '<a class="card pchartcard" href="' + esc(linkFor(r.m, app, r.period, link)) + '"><h3>' + esc(r.m.label) + (r.w.step === HOUR ? ' per hour' : ' per day') + '</h3>'
      + chart(r.m, r.cur, r.cmp, r.w, c)
      + '<div class=plegend><span class=lcur></span>' + (r.w.step === HOUR ? 'today' : 'this period') + ' <span class=lcmp></span>' + esc(c) + '</div></a>';
  }

  // Render one app's page into `el`. Bands render as they arrive, so a slow source does not hold
  // the others back.
  async function render(el, app, period, compare, src, audience) {
    audience = audience === 'beta' && (app.operatorIds || []).length ? 'beta' : 'all';
    const href = (p, c, a) => '#projects/' + app.id + '/' + p + '/' + c + '/' + a;
    const head = '<nav class="subtabs pctl">' + Object.entries(PERIODS).map(([k, v]) => '<a href="' + href(k, compare === 'week' && k !== 'today' ? 'prev' : compare, audience) + '" target=_self' + (k === period ? ' class=on' : '') + '>' + v + '</a>').join('')
      + '<span style="flex:1"></span>' + Object.entries(COMPARES).filter(([k]) => k !== 'week' || period === 'today').map(([k, v]) => '<a href="' + href(period, k, audience) + '" target=_self' + (k === compare ? ' class=on' : '') + '>' + v + '</a>').join('')
      + ((app.operatorIds || []).length ? '<span style="width:12px"></span>' + Object.entries(AUDIENCES).map(([k, v]) => '<a href="' + href(period, compare, k) + '" target=_self' + (k === audience ? ' class=on' : '') + ' title="' + (k === 'beta' ? 'Usage without your own sessions' : 'Every session, yours included') + '">' + v + '</a>').join('') : '') + '</nav>'
      + '<p class=sec style="margin:-8px 0 14px">Each number is the ' + (period === 'today' ? 'day so far (UTC)' : 'last ' + PERIODS[period] + ' (UTC days, today so far)') + ' against ' + esc(compareLabel(period, compare)) + ', over the same stretch of time. Jobs count whole nights.'
      + (audience === 'beta' ? ' Usage leaves out your own sessions.' : '') + ' A comparison that reaches back before a number was tracked is left out.</p>';
    el.innerHTML = head + app.bands.map((b, i) => '<div class=pband id="pb_' + app.id + '_' + i + '"><h2>' + esc(b.title) + '</h2><p class=muted>loading&hellip;</p></div>').join('');
    await Promise.all(app.bands.map(async (b, i) => {
      const rs = await band(src, app, b, period, compare, audience);
      const br = bandRanges(b, period, compare, src.now());
      const tabs = [];
      for (const t of b.tables || []) { let res = null; try { res = await t.rows(src, br); } catch (e) { res = null; } tabs.push(tableHtml(t, res)); }
      const box = el.querySelector ? el.querySelector('#pb_' + app.id + '_' + i) : null;
      const html = '<h2>' + esc(b.title) + (b.link ? ' <a href="' + esc(b.link) + '">&rarr;</a>' : '') + '</h2>' + (b.note ? '<p class=sec style="margin:-4px 0 8px">' + esc(b.note) + '</p>' : '')
        + '<div class=charts>' + rs.map(r => cardHtml(r, b.link, app)).join('') + '</div>'
        + '<div class=pcharts>' + rs.filter(r => r.m.chart).map(r => chartHtml(r, b.link, app)).join('') + '</div>' + tabs.join('');
      if (box) box.innerHTML = html; else el.innerHTML += html;
    }));
  }

  // ---- the apps -----------------------------------------------------------------------------
  const G = 'https://grafana.tail6d0ed4.ts.net';
  const visitors = { id: 'visitors', label: 'Visitors', agg: 'count(distinct session_id)', cond: 'true', chart: true, help: 'Distinct Umami sessions' };
  const visits = { id: 'visits', label: 'Visits', agg: 'count(distinct visit_id)', cond: 'true', help: 'Distinct visits (a visitor can visit several times)' };
  const views = { id: 'views', label: 'Page views', agg: 'count(*)', cond: 'event_type = 1', chart: true };
  const ev = (id, label, cond, extra) => Object.assign({ id, label, agg: 'count(*)', cond }, extra || {});
  const is = name => "event_name = '" + name + "'";
  // Delivery from outside: Cloudflare's rolling 1 h request counts per host (summed per hour), and
  // the uptime probes from the mini (availability and response time).
  const hostRe = hosts => hosts.map(h => h.replace(/\./g, '\\\\.')).join('|');
  // by who sent it (cloudflare-edge's traffic_source): Cloudflare's verified-bot verdict, then the
  // user agent; "browser" still includes bots that pose as one
  const bySource = (hosts, source) => 'sum(last_over_time(cloudflare_edge_requests_by_source{instance="homelab",window="1h",source=~"' + source + '",host=~"' + hostRe(hosts) + '"}[15m]))';
  const edge = (hosts, extra) => [
    Object.assign({ id: 'edge', label: 'Edge requests', kind: 'hourly', panel: ['prod-uptime', 6], help: 'Every request Cloudflare answered for the hosts: browsers, bots, our own monitors and SDKs',
      expr: 'sum(last_over_time(cloudflare_edge_requests{instance="homelab",window="1h",host=~"' + hostRe(hosts) + '"}[15m]))' }, extra || {}),
    { id: 'edge_browser', label: 'Browser requests', kind: 'hourly', chart: true, panel: ['prod-uptime', 6], help: 'Requests from browsers and the apps (user agent), not bots, monitors or SDKs. Since 2026-11-06.',
      expr: bySource(hosts, 'browser') },
    { id: 'edge_bot', label: 'Bot requests', kind: 'hourly', up: false, panel: ['prod-uptime', 6], help: 'Crawlers, AI search, link previews and scanners: Cloudflare\'s verified bots and bot user agents. Since 2026-11-06.',
      expr: bySource(hosts, 'bot') },
    // 0 for an hour the gauge has requests but no 5xx; nothing before the gauge existed (a bare
    // `or vector(0)` read every hour before 2026-10-29 as a counted zero)
    { id: 'edge5xx', label: 'Edge 5xx', kind: 'hourly', up: false, panel: ['prod-uptime', 7], help: 'Cloudflare answered 5xx: the origin failed (5xx_server) or was unreachable (52x)',
      expr: 'sum(last_over_time(cloudflare_edge_requests{instance="homelab",window="1h",class=~"5xx_server|5xx_unreachable",host=~"' + hostRe(hosts) + '"}[15m]))'
        + ' or (0 * sum(last_over_time(cloudflare_edge_requests{instance="homelab",window="1h",host=~"' + hostRe(hosts) + '"}[15m])))' },
    { id: 'avail', label: 'Availability', unit: '%', chart: true, panel: ['prod-uptime', 1], help: 'Share of the minute-by-minute probes from the mini that succeeded (all the hosts)',
      expr: 'avg(avg_over_time(probe_success{job="site-probe",run_id="",host=~"' + hostRe(hosts) + '"}[$W]))' },
    { id: 'probe_s', label: 'Response time', unit: 's', up: false, chart: true, panel: ['prod-uptime', 4], help: 'Mean time of the probe request (DNS, TLS, first byte), all the hosts',
      expr: 'avg(avg_over_time(probe_duration_seconds{job="site-probe",run_id="",host=~"' + hostRe(hosts) + '"}[$W]))' }];

  // Background calls the apps make on their own (health checks, the outbox poll, auth and version
  // polls, internal MCP checks): left out of "App requests".
  const BG = 'handler!~"/internal/.*|/api/health|/metrics|/api/app/auth/status|/api/app/version"';
  const nightlyRows = o => async (src, lo, hi) => {
    // The nightly's run container (compose-pipeline-llm-run-*, cadvisor, VictoriaMetrics: 6 months):
    // per UTC day the first one started 00:00-02:00Z, its lifetime in hours. The enrichment
    // container that follows it is shorter and later, so it is never the first.
    const days = Math.max(1, Math.ceil((hi - lo) / DAY)), L = 'container_start_time_seconds{' + o.sel + ',name=~"compose-pipeline-llm-run-.*"}';
    const life = await src.vmVec('max by (name) (max_over_time(timestamp(' + L + ')[' + days + 'd:5m])) - max by (name) (max_over_time(' + L + '[' + days + 'd]))', hi);
    const start = await src.vmVec('max by (name) (max_over_time(' + L + '[' + days + 'd]))', hi);
    const st = {}; start.forEach(x => st[x.metric.name] = +x.value[1]);
    const byDay = {};
    life.forEach(x => { const s = st[x.metric.name]; if (s == null || s < lo || s % DAY >= 7200) return; const d = Math.floor(s / DAY); if (!byDay[d] || s < byDay[d][0]) byDay[d] = [s, +x.value[1] / 3600]; });
    return Object.values(byDay).sort((a, b) => a[0] - b[0]);
  };
  // p95 of what users wait for, from the APIs' access log lines ("-> 200 in 15.7ms trace=..."), which
  // carry the path, so the background calls can be left out (the route-less histogram cannot).
  const BG_PATH = '^(/internal/|/api/health|/metrics|/api/app/auth/status|/api/app/version)';
  // prod's logs are told from the stage's by -environment:stage; the stage's by its own labels
  const ACCESS = o => 'container:~"(player-api|operator-api|compose-api)-1" ' + (o.prod ? '-environment:stage' : 'environment:stage ' + o.logInst) + ' "trace=" | extract "] - <method> <path> -> <status> in <ms>ms trace=" | filter -path:~"' + BG_PATH + '"';
  const appP95 = o => async (src, ranges, w, spans) => {
    const q = async (a, b, by) => src.vl('_time:[' + Math.floor(a) + ', ' + Math.floor(b) + '] ' + ACCESS(o) + ' | stats ' + (by ? 'by (_time:' + (w.step === HOUR ? '1h' : '1d') + ') ' : '') + 'quantile(0.95, ms) as p');
    const rangesV = [];
    for (const [a, b] of ranges) { const r = (await q(a, b))[0]; rangesV.push(r && r.p !== '' && r.p != null && !isNaN(+r.p) ? +r.p / 1000 : null); }
    const pts = [];
    for (const [a, b] of spans) (await q(a, Math.min(b, src.now()), true)).forEach(r => { if (r.p !== '' && !isNaN(+r.p)) pts.push([Date.parse(r._time) / 1000, +r.p / 1000]); });
    return { ranges: rangesV, points: pts };
  };
  // ---- performance tables -------------------------------------------------------------------
  const API_SVC = { 'player-api': 'player', 'operator-public-api': 'operator', 'podcast-api': 'podcast' };
  const svcName = s => API_SVC[s] || s;
  // The slowest app routes of the period by total time (the per-route histogram, background calls left out),
  // with each route's p95 against the comparison, and the API deploys in the period (a route's change
  // across a deploy compares two codebases).
  const routeRows = o => async (src, br) => {
    const [a, b] = br.ranges[0], w = win(a, b), sel = o.sel + ',' + BG, key = m => m.service + '|' + m.handler;
    const P95 = 'histogram_quantile(0.95, sum by (service, handler, le) (increase(http_request_duration_seconds_bucket{' + sel + '}[$W])))';
    const calls = vecMap(await src.vmVec('sum by (service, handler) (increase(http_request_duration_seconds_count{' + sel + '}[' + w + ']))', b), key);
    const tot = vecMap(await src.vmVec('sum by (service, handler) (increase(http_request_duration_seconds_sum{' + sel + '}[' + w + ']))', b), key);
    const p95 = vecMap(await src.vmVec(P95.split('$W').join(w), b), key), cmp = await cmpMap(src, br, P95, key);
    const rows = Object.keys(tot).filter(k => calls[k] >= 1).sort((x, y) => tot[y] - tot[x]).slice(0, 10).map(k => {
      const [s, h] = k.split('|');
      return [esc(svcName(s)) + ' <code>' + esc(h) + '</code>', fmt(calls[k]), fmt(tot[k], 's'), fmt(tot[k] / calls[k], 's'), capped(p95[k], 60, 's'), vsCell(p95[k], cmp[k], 's', 60)];
    });
    const starts = await src.vmVec('max by (name, id) (max_over_time(container_start_time_seconds{' + o.sel + ',name=~"(player-api|operator-api|compose-api)-1"}[' + w + ']))', b);
    const dep = starts.map(r => [r.metric.name.replace(/-1$/, ''), +r.value[1]]).filter(([, t]) => t >= a && t < b).sort((x, y) => x[1] - y[1])
      .map(([n, t]) => esc(n) + ' ' + new Date(t * 1000).toISOString().slice(5, 16).replace('T', ' ') + 'Z');
    return { rows, foot: dep.length ? 'API deploys in the period: ' + dep.join(', ') + '. A route\'s change across one compares two builds.' : 'No API deploy in the period.' };
  };
  // VictoriaTraces (psycopg spans, the statement's parameterised text: no values are captured)
  const PSY = o => 'scope_name:"opentelemetry.instrumentation.psycopg" "resource_attr:deployment.environment":="' + o.traceEnv + '"';
  const tRange = (a, b) => '_time:[' + Math.floor(a) + ', ' + Math.floor(b) + '] ';
  const sqlRows = o => async (src, br) => {
    const [a, b] = br.ranges[0];
    // the bare ";" is SQLAlchemy's pool_pre_ping, one per connection checkout (the player session, 2026-11-29):
    // the most frequent statement by far, so it is a line under the table, not its top rows
    const r = await src.vt(tRange(a, b) + PSY(o) + ' -"span_attr:db.statement":=";" | stats by ("resource_attr:service.name", "span_attr:db.statement") count() n, sum(duration) d, quantile(0.95, duration) p | sort by (d desc) | limit 10');
    const ping = (await src.vt(tRange(a, b) + PSY(o) + ' "span_attr:db.statement":=";" | stats count() n, sum(duration) d'))[0];
    return { foot: ping && +ping.n ? 'Connection checks (the pool\'s pre-ping, a bare ";"): ' + fmt(+ping.n) + ' calls, ' + fmt(+ping.d / 1e9, 's') + ' in all, not in the table.' : '', rows: r.map(x => {
      const st = String(x['span_attr:db.statement'] || '').replace(/\s+/g, ' ').trim(), n = +x.n, d = +x.d / 1e9;
      return [esc(svcName(x['resource_attr:service.name'])) + ' <code title="' + esc(st) + '">' + esc(st.length > 110 ? st.slice(0, 110) + '…' : st) + '</code>', fmt(n), fmt(d, 's'), fmt(d / n * 1000, 'ms'), fmt(+x.p / 1e6, 'ms')];
    }) };
  };
  // Each route's time in the period and the part of it spent in SQL: the route's server span joined by
  // trace id to the sum of its psycopg spans.
  const dbShareRows = o => async (src, br) => {
    const [a, b] = br.ranges[0];
    const r = await src.vt(tRange(a, b) + 'kind:2 "resource_attr:deployment.environment":="' + o.traceEnv + '" "resource_attr:service.name":in("player-api","operator-public-api","podcast-api") "span_attr:http.route":* | fields trace_id, "resource_attr:service.name", "span_attr:http.route", duration'
      + ' | join by (trace_id) (' + tRange(a, b) + PSY(o) + ' | stats by (trace_id) sum(duration) db)'
      + ' | stats by ("resource_attr:service.name", "span_attr:http.route") count() n, sum(duration) t, sum(db) db | sort by (t desc) | limit 10');
    return { rows: r.map(x => {
      const n = +x.n, t = +x.t / 1e9, db = (+x.db || 0) / 1e9;
      return [esc(svcName(x['resource_attr:service.name'])) + ' <code>' + esc(x['span_attr:http.route']) + '</code>', fmt(n), fmt(t, 's'), fmt(t / n, 's'), fmt(db, 's'), t ? fmt(db / t, '%') : '&mdash;'];
    }) };
  };
  // Per tool: calls, mean and p95 of an MCP server's histogram, the p95 against the comparison.
  const toolRows = o => async (src, br) => {
    const [a, b] = br.ranges[0], w = win(a, b), key = m => (o.server ? o.server(m) + '|' : '|') + m.tool;
    const by = o.server ? 'job, tool' : 'tool';
    const P95 = 'histogram_quantile(0.95, sum by (' + by + ', le) (increase(' + o.dur + '_bucket{' + o.sel + '}[$W])))';
    const calls = vecMap(await src.vmVec('sum by (' + by + ') (increase(' + o.calls + '{' + o.sel + '}[' + w + ']))', b), key);
    // the mean from the buckets, each call at its bucket's midpoint: increase() on _sum read 0 for evals goal-list
    // (2026-11-29), whose total came back after each restart a little under the old one (25.0, 23.3, 22.8), and
    // VictoriaMetrics takes a drop that small for jitter, not a reset
    const mean = bucketMean(await src.vmVec('sum by (' + by + ', le) (increase(' + o.dur + '_bucket{' + o.sel + '}[' + w + ']))', b), key);
    const p95 = vecMap(await src.vmVec(P95.split('$W').join(w), b), key), cmp = await cmpMap(src, br, P95, key);
    const rows = Object.keys(calls).filter(k => Math.round(calls[k]) >= 1).sort((x, y) => calls[y] - calls[x]).slice(0, 15).map(k => {
      const [s, t] = k.split('|');
      return [(s ? esc(s) + ' ' : '') + '<code>' + esc(t) + '</code>', fmt(calls[k]), mean[k] ? (mean[k].over ? '&ge; ' : '') + fmt(mean[k].v, 's') : '&mdash;', capped(p95[k], o.cap, 's'), vsCell(p95[k], cmp[k], 's', o.cap)];
    });
    return { rows };
  };
  // Orrery (the orrery session, 2026-11-29): the route label is a fixed list, anything else is "other";
  // user traffic is /ask, /mcp and the OAuth flow
  const OR_U = '/ask|/mcp|/authorize|/authorize/consent|/auth/google/callback|/token|/register';
  const OR_USER = 'job="orrery",route=~"' + OR_U + '"', OR_APP = 'job="orrery",route=~"' + OR_U.replace('/ask|', '') + '"', OR_ASK = 'job="orrery",route="/ask"';
  const orreryRoutes = async (src, br) => {
    const [a, b] = br.ranges[0], w = win(a, b), key = m => m.service + '|' + m.route;
    const P95 = 'histogram_quantile(0.95, sum by (service, route, le) (increase(http_server_request_duration_seconds_bucket{' + OR_USER + '}[$W])))';
    const n = vecMap(await src.vmVec('sum by (service, route) (increase(http_server_request_duration_seconds_count{' + OR_USER + '}[' + w + ']))', b), key);
    const s = vecMap(await src.vmVec('sum by (service, route) (increase(http_server_request_duration_seconds_sum{' + OR_USER + '}[' + w + ']))', b), key);
    const p95 = vecMap(await src.vmVec(P95.split('$W').join(w), b), key), cmp = await cmpMap(src, br, P95, key);
    return { rows: Object.keys(n).filter(k => Math.round(n[k]) >= 1).sort((x, y) => n[y] - n[x]).map(k => {
      const [sv, r] = k.split('|');
      return [esc(sv.replace('orrery-', '')) + ' <code>' + esc(r) + '</code>', fmt(n[k]), fmt(s[k] / n[k], 's'), capped(p95[k], 60, 's'), vsCell(p95[k], cmp[k], 's', 60)];
    }) };
  };
  // A pipeline stage's time, from the api's histograms: one value per feed per run, that feed's average per
  // episode (read from the run's run.json; the database session, 2026-11-29), so a night is the mean over its
  // feeds. The source ends at the corpus cut-over (run.json goes; ingestion_runs.summary replaces it).
  const stage = o => (id, label, m, chart) => ({ id, label, unit: 's', up: false, kind: 'ratio', chart: !!chart,
    help: 'Mean over the night\'s feeds of each feed\'s average per episode (one value per feed per run). Empty after the corpus cut-over until the exporter reads ingestion_runs.summary.',
    num: 'sum(increase(' + m + '_sum{' + o.sel + '}[$W]))', den: 'sum(increase(' + m + '_count{' + o.sel + '}[$W]))' });
  // LLM calls per stage and model, from Langfuse (infra/mini-metrics/langfuse-latency.py, every 10 min):
  // gauges over fixed windows, so the page reads the window that matches its period (Today: the last
  // 24 h) and the comparison is the same window one period back.
  const LLM_WIN = { today: ['24h', DAY], '7d': ['7d', 7 * DAY], '30d': ['30d', 30 * DAY] };
  const llmRows = o => async (src, br) => {
    const [win_, len] = LLM_WIN[br.period] || LLM_WIN['7d'], b = Math.min(src.now(), br.w.end);
    const sel = 'project="' + o.langfuseProject + '",window="' + win_ + '"', key = m => m.stage + '|' + m.model;
    const at = (name, q, t) => src.vmVec('max by (stage, model) (last_over_time(' + name + '{' + sel + (q ? ',quantile="' + q + '"' : '') + '}[30m]))', t);
    const calls = vecMap(await at('langfuse_generation_calls', null, b), key);
    const p50 = vecMap(await at('langfuse_generation_latency_seconds', '0.5', b), key), p95 = vecMap(await at('langfuse_generation_latency_seconds', '0.95', b), key);
    const before = vecMap(await at('langfuse_generation_latency_seconds', '0.95', b - len), key);
    const short = m => m.replace(/^hosted_vllm\//, '').replace(/^NVFP4\//, '');
    return { foot: 'Langfuse, project ' + o.langfuseProject + ', the last ' + win_ + ' (not the page\'s UTC days); "p95 before" is the ' + win_ + ' before that. The /tokenize pass-throughs are not model calls and are left out.',
      rows: Object.keys(calls).filter(k => calls[k] >= 1).sort((x, y) => (calls[y] * (p50[y] || 0)) - (calls[x] * (p50[x] || 0))).slice(0, 15).map(k => {
        const [s, m] = k.split('|');
        return ['<code>' + esc(s) + '</code> ' + esc(short(m)), fmt(calls[k]), fmt(p50[k], 's'), fmt(p95[k], 's'), vsCell(p95[k], before[k], 's')];
      }) };
  };
  // Page speed: the 6-hourly synthetic loads from the mini (infra/pagespeed: headless Chromium, cold cache,
  // a desktop and a throttled phone, analytics blocked). A card is the median of the period's 6-hourly
  // samples, averaged over the project's pages; Google's "good" is LCP under 2.5 s and CLS under 0.1.
  const psSel = (pr, prof) => 'project="' + pr + '"' + (prof ? ',profile="' + prof + '"' : '');
  const psMed = (m, pr, prof) => 'avg(quantile_over_time(0.5, ' + m + '{' + psSel(pr, prof) + '}[$W]))';
  const psRows = pr => async (src, br) => {
    const [a, b] = br.ranges[0], w = win(a, b), key = m => m.site + '|' + m.page + '|' + m.profile;
    const med = m => 'max by (site, page, profile) (quantile_over_time(0.5, ' + m + '{' + psSel(pr) + '}[$W]))';
    const get = async m => vecMap(await src.vmVec(med(m).split('$W').join(w), b), key);
    const [lcp, cls, ttfb, bytes] = await Promise.all(['pagespeed_lcp_seconds', 'pagespeed_cls', 'pagespeed_ttfb_seconds', 'pagespeed_bytes'].map(get));
    const okr = vecMap(await src.vmVec('max by (site, page, profile) (avg_over_time(pagespeed_success{' + psSel(pr) + '}[' + w + ']))', b), key);
    const cmp = await cmpMap(src, br, med('pagespeed_lcp_seconds'), key);
    return { rows: Object.keys(okr).sort().map(k => {
      const [s, p, prof] = k.split('|');
      return [esc(s) + ' <code>' + esc(p) + '</code> ' + esc(prof), fmt(lcp[k], 's'), cls[k] == null ? '&mdash;' : cls[k].toFixed(3), fmt(ttfb[k], 's'), fmt(bytes[k], 'B'), fmt(okr[k], '%'), vsCell(lcp[k], cmp[k], 's')];
    }) };
  };
  const pageSpeed = pr => ({ title: 'Page speed', link: G + '/explore',
    note: 'Loads every 6 hours from the mini (headless Chromium, cold cache, analytics blocked): a desktop and a phone throttled like Lighthouse\'s mobile (4x CPU, 150 ms, 1.6 Mbit/s). Each number is the median of the period\'s loads. Good: LCP under 2.5 s, CLS under 0.1. Real visitors\' taps (INP) are not measured here.',
    metrics: [
      { id: 'ps_lcp_m', label: 'LCP, phone', unit: 's', up: false, chart: true, expr: psMed('pagespeed_lcp_seconds', pr, 'mobile') },
      { id: 'ps_lcp_d', label: 'LCP, desktop', unit: 's', up: false, expr: psMed('pagespeed_lcp_seconds', pr, 'desktop') },
      { id: 'ps_cls', label: 'Layout shift (CLS), phone', unit: 'cls', up: false, expr: psMed('pagespeed_cls', pr, 'mobile'), help: 'Good under 0.1, poor over 0.25' },
      { id: 'ps_ttfb', label: 'First byte, phone', unit: 's', up: false, expr: psMed('pagespeed_ttfb_seconds', pr, 'mobile') },
      { id: 'ps_bytes', label: 'Page weight', unit: 'B', up: false, chart: true, expr: psMed('pagespeed_bytes', pr, 'mobile') },
      { id: 'ps_ok', label: 'Loads that worked', unit: '%', expr: 'avg(avg_over_time(pagespeed_success{' + psSel(pr) + '}[$W]))' }],
    tables: [{ title: 'Pages', cols: ['Page', 'LCP', 'CLS', 'First byte', 'Weight', 'Loads OK', 'LCP before'], rows: psRows(pr) }] });
  const summaryRows = o => async (src, lo, hi) => (await src.vl('_time:[' + Math.floor(lo) + ', ' + Math.floor(hi) + '] ' + o.logInst + ' "Multi-feed run summary" | extract "episodes_processed=<n>" | fields _time, n'))
    .map(r => [Date.parse(r._time) / 1000, +r.n || 0]);
  const enrichFailRows = o => async (src, lo, hi) => (await src.vl('_time:[' + Math.floor(lo) + ', ' + Math.floor(hi) + '] ' + o.logInst + ' event_type:"enrichment.enricher.completed" -status:ok | fields _time'))
    .map(r => [Date.parse(r._time) / 1000, 1]);

  // Close Listening, prod or the stage (ADR-0017): both write the same jobs, services and container names into
  // the same stores, so every query pins its environment through o (sel: metric selector, logInst: log stream,
  // traceEnv, mcpEnv). The stage keeps the bands with stage data; it has no Umami, Cloudflare edge, page-speed
  // or probes. LLM calls read Langfuse project closelistening-stage (the stage-cl key's logging; the mini's pusher).
  // The Grafana dashboards are prod's, so the stage's cards carry no panel link and its bands open Grafana Explore.
  const clApp = o => {
    const CL = o.sel, PG = CL + ',job="postgres",datname="closelistening"', MCPJ = 'job=~"player_mcp|player_obs",' + o.mcpEnv;
    const st = stage(o);
    const own = b => o.prod ? b : Object.assign({}, b, { link: G + '/explore', note: 'The stage on svc-1. ' + b.note,
      metrics: b.metrics.map(m => Object.assign({}, m, { panel: undefined })) });
    return {
      id: o.id, name: o.name, umamiDomains: o.prod ? ['closelistening.app'] : [],
      // The Player identifies its users to Umami (distinct_id), so "Beta users" can leave out the
      // operator's own sessions. Which id is the operator's is not in git (this repo is public): the
      // page sets operatorIds from HUB_OPERATOR_UMAMI_IDS in ~/homelab-hub.env on the mini (gen.sh).
      identifies: true,
      // Usage cards open the Player's site in Umami (the operator viewer is the other closelistening.app site)
      umamiLinkId: 'cd384a3e-fd25-476e-affa-08985b73d4da',
      // The operator viewer is the operator's own UI (its sessions carry no distinct_id): "Beta users"
      // leaves the whole site out. A website id is public (each site's tracking script carries it).
      operatorSiteIds: ['a5a60c25-a555-4c2d-b096-c9814c21d25c'],
      bands: [
        o.prod && { title: 'Usage', link: G + '/d/podcast-player-beta-analytics', note: 'Umami: the player app and the operator viewer together.',
          metrics: [visitors, visits,
            ev('screens', 'Screens viewed', "event_type = 1 or event_name = 'screen_view'", { chart: true }),
            ev('episodes', 'Episodes opened', is('episode_open'), { chart: true }),
            ev('plays', 'Plays started', is('play_start')),
            ev('searches', 'Searches', is('search_submitted')),
            ev('assistant', 'Assistant tool calls', "event_name like 'mcp\\_tool:%'", { chart: true, help: 'Close Listening MCP tools called from an assistant (mcp_tool:* events)' })] },
        { title: 'Delivery', link: G + '/d/podcast-performance',
          note: 'The three APIs (player, operator, podcast). App requests leave out the apps\' own background calls (health checks, the outbox and auth polls); the p95 covers every request, background ones included (the route-less histogram).',
          metrics: [
            { id: 'app_req', label: 'App requests', chart: true, panel: ['podcast-performance', 2], expr: 'sum(increase(http_requests_total{' + CL + ',' + BG + '}[$W]))', help: 'Requests to the APIs, without health checks, the outbox poll and the auth/version polls' },
            { id: 'bg_req', label: 'Background calls', expr: 'sum(increase(http_requests_total{' + CL + ',handler=~"/internal/.*|/api/health|/metrics|/api/app/auth/status|/api/app/version"}[$W]))', help: 'Health checks, the outbox poll, auth and version polls' },
            { id: 'app_p95', label: 'App p95 latency', unit: 's', up: false, chart: true, panel: ['podcast-performance', 7], fetch: appP95(o), retention: 30 * DAY,
              help: 'p95 of the app requests (background calls left out), from the access log lines in VictoriaLogs (30 days)' },
            { id: 'p95', label: 'p95, all requests', unit: 's', up: false, panel: ['podcast-performance', 3],
              help: 'p95 of every request, background calls included (the route-less histogram, 6 months)',
              expr: 'histogram_quantile(0.95, sum by (le) (increase(http_request_duration_highr_seconds_bucket{' + CL + '}[$W])))' },
            { id: 'slow1', label: 'App requests over 1 s', up: false, chart: true, panel: ['podcast-performance', 4],
              expr: 'sum(increase(http_request_duration_seconds_count{' + CL + ',' + BG + '}[$W])) - sum(increase(http_request_duration_seconds_bucket{' + CL + ',' + BG + ',le="1.0"}[$W]))' },
            { id: 'slow', label: 'Requests over 10 s', up: false, panel: ['podcast-performance', 6],
              expr: 'sum(increase(http_request_duration_highr_seconds_count{' + CL + '}[$W])) - sum(increase(http_request_duration_highr_seconds_bucket{' + CL + ',le="10.0"}[$W]))' },
            { id: 'err', label: '5xx share', unit: '%', up: false, kind: 'ratio', panel: ['podcast-performance', 10],
              num: '(sum(increase(http_requests_total{' + CL + ',status=~"5.."}[$W])) or vector(0))', den: 'sum(increase(http_requests_total{' + CL + '}[$W]))' }],
          tables: [{ title: 'Slowest routes', cols: ['Route', 'Calls', 'Total', 'Mean', 'p95', 'p95 before'], rows: routeRows(o),
            note: 'App routes by total time in the period (background calls left out), from the per-route histogram (buckets to 60 s). "p95 before" is the comparison period\'s, green when it was slower.' }] },
        { title: 'Database', link: G + '/d/podcast-postgres',
          note: (o.prod ? 'The prod Postgres' : 'The stage\'s Postgres on svc-1') + ' (the closelistening database), from postgres-exporter. Statement counts and times come from pg_stat_statements, which keeps the top 100 statements: they are a floor, not every call.',
          metrics: [
            { id: 'db_tx', label: 'Transactions', chart: true,
              expr: 'sum(increase(pg_stat_database_xact_commit{' + PG + '}[$W])) + sum(increase(pg_stat_database_xact_rollback{' + PG + '}[$W]))' },
            { id: 'db_rb', label: 'Rollback share', unit: '%', up: false, kind: 'ratio', help: 'Rolled-back transactions of all transactions (an app error or a cancelled request ends in a rollback)',
              num: '(sum(increase(pg_stat_database_xact_rollback{' + PG + '}[$W])) or vector(0))',
              den: 'sum(increase(pg_stat_database_xact_commit{' + PG + '}[$W])) + sum(increase(pg_stat_database_xact_rollback{' + PG + '}[$W]))' },
            { id: 'db_hit', label: 'Cache hit ratio', unit: '%', kind: 'ratio', help: 'Blocks found in shared buffers of all blocks read; under ~99% the database is reading from disk',
              num: 'sum(increase(pg_stat_database_blks_hit{' + PG + '}[$W]))',
              den: 'sum(increase(pg_stat_database_blks_hit{' + PG + '}[$W])) + sum(increase(pg_stat_database_blks_read{' + PG + '}[$W]))' },
            { id: 'db_calls', label: 'Statements run', chart: true, expr: 'sum(increase(pg_stat_statements_calls_total{' + PG + '}[$W]))' },
            { id: 'db_mean', label: 'Mean statement time', unit: 'ms', up: false, chart: true, kind: 'ratio', help: 'Time in the statements pg_stat_statements keeps, per call',
              num: '1000 * sum(increase(pg_stat_statements_seconds_total{' + PG + '}[$W]))', den: 'sum(increase(pg_stat_statements_calls_total{' + PG + '}[$W]))' },
            { id: 'db_conn', label: 'Peak connections', up: false, chart: true, help: 'Most backends connected at once (sampled every minute); max_connections is on the Hosts tab card',
              expr: 'max_over_time(sum(pg_stat_database_numbackends{' + PG + '})[$W:1m])' },
            { id: 'db_dl', label: 'Deadlocks', up: false, expr: 'sum(increase(pg_stat_database_deadlocks{' + PG + '}[$W])) or vector(0)' },
            { id: 'db_tmp', label: 'Temp files', up: false, help: 'Queries that spilled to disk (work_mem too small for them)',
              expr: 'sum(increase(pg_stat_database_temp_files{' + PG + '}[$W])) or vector(0)' },
            { id: 'db_size', label: 'Database size', unit: 'B', up: false, chart: true, help: 'The largest size seen in the period',
              expr: 'max(max_over_time(pg_database_size_bytes{' + PG + '}[$W]))' }],
          tables: [
            { title: 'Slowest SQL (traces)', cols: ['Statement', 'Calls', 'Total', 'Mean', 'p95'], rows: sqlRows(o),
              note: 'From the APIs\' own traces (psycopg spans in VictoriaTraces): the statement\'s parameterised text, never its values. Hover a statement for all of it.' },
            { title: 'Time in SQL per route (traces)', cols: ['Route', 'Requests', 'Total', 'Mean', 'In SQL', 'SQL share'], rows: dbShareRows(o),
              note: 'Each route\'s requests with the SQL they ran (by trace id). A low share means the time goes elsewhere: Python, outbound calls, rendering. Background routes such as /metrics included: they cost the same.' }] },
        o.langfuseProject && { title: 'LLM calls', link: 'https://langfuse.tail6d0ed4.ts.net',
          note: 'Every model call ' + (o.prod ? 'the prod gateway made' : 'the stage made through the svc-1 gateway (key stage-cl)') + ' (the pipeline\'s stages, the Player\'s summaries), traced in Langfuse: how many and how long, per stage and model, the largest total time first.',
          metrics: [
            { id: 'llm_calls', label: 'LLM calls, last 24 h', link: 'https://langfuse.tail6d0ed4.ts.net', help: 'Langfuse generations in the 24 h before the end of the period (a rolling gauge); the comparison is the same 24 h one period back',
              fetch: async (src, ranges) => ({ points: [], ranges: await Promise.all(ranges.map(([, b]) => src.vmAt('sum(max by (stage, model) (last_over_time(langfuse_generation_calls{project="' + o.langfuseProject + '",window="24h"}[30m])))', b))) }) }],
          tables: [{ title: 'Stages', cols: ['Stage and model', 'Calls', 'p50', 'p95', 'p95 before'], rows: llmRows(o) }] },
        { title: 'Assistant tools (MCP)', link: G + '/d/podcast-player-overview',
          note: 'Tool calls to the Close Listening MCP (corpus tools) and the Obs MCP (observability tools), from their own histograms (buckets to 10 s).',
          metrics: [
            { id: 'mcp_calls', label: 'Tool calls', chart: true, expr: 'sum(increase(mcp_tool_calls_total{' + MCPJ + '}[$W]))' },
            { id: 'mcp_p95', label: 'Tool p95', unit: 's', up: false, cap: 10, chart: true,
              expr: 'histogram_quantile(0.95, sum by (le) (increase(mcp_tool_duration_seconds_bucket{' + MCPJ + '}[$W])))' },
            { id: 'mcp_slow', label: 'Calls over 5 s', up: false,
              expr: '(sum(increase(mcp_tool_duration_seconds_count{' + MCPJ + '}[$W])) - sum(increase(mcp_tool_duration_seconds_bucket{' + MCPJ + ',le="5.0"}[$W]))) or vector(0)' }],
          tables: [{ title: 'Tools', cols: ['Tool', 'Calls', 'Mean', 'p95', 'p95 before'], rows: toolRows({ sel: MCPJ, calls: 'mcp_tool_calls_total', dur: 'mcp_tool_duration_seconds', cap: 10, server: m => m.job === 'player_obs' ? 'obs' : 'mcp' }),
            note: 'Per tool, the most called first. With a few calls a week a p95 is the slowest call or close to it.' }] },
        o.prod && pageSpeed('cl'),
        o.prod && { title: 'Edge and uptime', link: G + '/d/prod-uptime', note: 'From outside: Cloudflare for closelistening.app and its subdomains, and the uptime probes from the mini.',
          metrics: edge(['closelistening.app', 'mcp.closelistening.app', 'obs.closelistening.app', 'operator.closelistening.app']) },
        { title: 'Jobs', daily: true, link: G + '/d/podcast-jobs',
          note: 'The nightly pipeline (starts 00:00Z) and the enrichment after it, per night. Run time is the nightly container\'s lifetime (cadvisor, 6 months); episodes and enricher failures come from VictoriaLogs, which keeps 30 days.',
          metrics: [
            // since 2026-10-14: the nightly has started at 00:00Z from then on; before it ran on another
            // schedule, and the 00:00-02:00Z rule would pick other containers (0.4 h "nights")
            { id: 'nightly', label: 'Nightly run time', unit: 'h', up: false, kind: 'mean', chart: true, panel: ['podcast-jobs', 4], rows: nightlyRows(o), since: Date.UTC(2026, 9, 14) / 1000 },
            { id: 'processed', label: 'Episodes processed', chart: true, panel: ['podcast-jobs', 5], rows: summaryRows(o), retention: 30 * DAY, help: 'episodes_processed of every run summary (nightly and hand runs)' },
            { id: 'enrich_fail', label: 'Enricher failures', up: false, panel: ['podcast-jobs', 11], rows: enrichFailRows(o), retention: 30 * DAY, help: 'enricher runs that ended in a status other than ok' },
            st('st_tr', 'Transcription per episode', 'podcast_pipeline_run_avg_transcribe_seconds', true),
            st('st_sum', 'Summary per episode', 'podcast_pipeline_run_avg_summarize_seconds', true),
            st('st_gi', 'Insights (GI) per episode', 'podcast_pipeline_run_avg_gi_seconds'),
            st('st_kg', 'Graph (KG) per episode', 'podcast_pipeline_run_avg_kg_seconds'),
            st('st_wt', 'Waiting for transcription', 'podcast_pipeline_run_time_transcription_wait_seconds'),
            st('st_ws', 'Waiting for summaries', 'podcast_pipeline_run_time_summarization_wait_seconds')] }].filter(Boolean).map(own) };
  };

  const CL_PROD = { id: 'cl', name: 'Close Listening', prod: true, sel: 'instance="prod-podcast"', logInst: 'instance:prod-podcast', traceEnv: 'prod', mcpEnv: 'environment!="stage"', langfuseProject: 'podcast-prod' };
  const CL_STAGE = { id: 'cl-stage', name: 'Close Listening stage', prod: false, sel: 'instance="stage-cl"', logInst: 'instance:stage-cl', traceEnv: 'stage', mcpEnv: 'environment="stage"', langfuseProject: 'closelistening-stage' };
  // The svc-1 stages with their own platform (ADR-0017): fintel (user stage-fintel, uid 995, ports 28400-28499) and Bathys
  // (stage-bathys, uid 994, 28500-28599). Each page reads what svc-1 has for it: its scrape targets (instance stage-<app>),
  // its slice's memory and CPU (cAdvisor), its error log lines, and, for an app that calls models, its Langfuse project.
  const stageApp = o => {
    const SL = 'instance="svc-1",job="cadvisor",id="/user.slice/user-' + o.uid + '.slice"';
    const errRows = async (src, lo, hi) => (await src.vl('_time:[' + Math.floor(lo) + ', ' + Math.floor(hi) + '] instance:' + o.inst + ' level:error | fields _time'))
      .map(r => [Date.parse(r._time) / 1000, 1]);
    return {
      id: o.id, name: o.name, umamiDomains: [],
      bands: [
        { title: 'Health', link: G + '/explore',
          note: 'The stage on svc-1. Its scrape targets (instance ' + o.inst + '), the memory of its slice (capped at ' + o.cap + ') and the error lines its containers log.',
          metrics: [
            { id: 'fs_up', label: 'Scrape targets up', help: 'Targets whose last scrape in the period succeeded (instance="' + o.inst + '")',
              expr: 'sum(last_over_time(up{instance="' + o.inst + '"}[$W])) or vector(0)' },
            { id: 'fs_mem', label: 'Peak memory', unit: 'B', up: false, chart: true, help: 'The most the ' + o.inst + ' slice used in the period; the cap is ' + o.cap,
              expr: 'max(max_over_time(container_memory_usage_bytes{' + SL + '}[$W]))' },
            { id: 'fs_cpu', label: 'CPU used', unit: 's', up: false, help: 'CPU seconds the slice used in the period (its cap is ' + o.cpus + ' CPUs)',
              expr: 'sum(increase(container_cpu_usage_seconds_total{' + SL + '}[$W]))' },
            { id: 'fs_err', label: 'Error log lines', up: false, chart: true, rows: errRows, retention: 30 * DAY, help: 'Lines at level error from instance ' + o.inst + ' in VictoriaLogs (30 days)' }] },
        o.langfuse && { title: 'LLM calls', link: 'https://langfuse.tail6d0ed4.ts.net',
          note: 'The stage on svc-1. Its model calls, traced in Langfuse project ' + o.langfuse + ' (the mini\'s pusher, every 10 minutes).',
          metrics: [
            { id: 'llm_calls', label: 'LLM calls, last 24 h', link: 'https://langfuse.tail6d0ed4.ts.net', help: 'Langfuse generations in the 24 h before the end of the period (a rolling gauge)',
              fetch: async (src, ranges) => ({ points: [], ranges: await Promise.all(ranges.map(([, b]) => src.vmAt('sum(max by (stage, model) (last_over_time(langfuse_generation_calls{project="' + o.langfuse + '",window="24h"}[30m])))', b))) }) }] }].filter(Boolean) };
  };
  const FINTEL_STAGE = stageApp({ id: 'fintel-stage', name: 'fintel stage', inst: 'stage-fintel', uid: 995, cap: '12 GB', cpus: 6, langfuse: 'fintel-stage' });
  const BATHYS_STAGE = stageApp({ id: 'bathys-stage', name: 'Bathys stage', inst: 'stage-bathys', uid: 994, cap: '8 GB', cpus: 4 });
  const APPS = {
    cl: clApp(CL_PROD),
    'cl-stage': clApp(CL_STAGE),
    'fintel-stage': FINTEL_STAGE,
    'bathys-stage': BATHYS_STAGE,
    orrery: {
      id: 'orrery', name: 'Orrery', umamiDomains: ['orrerylearn.com'],
      bands: [
        { title: 'Usage', note: 'Umami: orrerylearn.com.',
          metrics: [visitors, visits, views,
            ev('missions', 'Missions viewed', is('mission-view'), { chart: true }),
            ev('science', 'Science sections read', is('science-section-view')),
            ev('plans', 'Plans run', is('plan-run')),
            ev('tools', 'Assistant tool calls', is('tool-call'), { chart: true })] },
        { title: 'Delivery',
          note: 'The lab API and the MCP server, from their own histograms (buckets to 60 s). App requests are the user routes: /mcp and the OAuth flow; /ask (an LLM loop, slow by design) has its own cards. Left out: /health, the discovery and key routes (/.well-known/*, /jwks: mcp reads /jwks from lab-api) and unknown paths ("other"). The static site exports no request metrics. A busy MCP tool is an MCP error, not a 5xx.',
          metrics: [
            { id: 'or_req', label: 'App requests', chart: true, expr: 'sum(increase(http_server_requests_total{' + OR_APP + '}[$W])) or vector(0)' },
            { id: 'or_p95', label: 'App p95', unit: 's', up: false, chart: true, cap: 60,
              expr: 'histogram_quantile(0.95, sum by (le) (increase(http_server_request_duration_seconds_bucket{' + OR_APP + '}[$W])))' },
            { id: 'or_ask', label: 'Ask requests', expr: 'sum(increase(http_server_requests_total{' + OR_ASK + '}[$W])) or vector(0)' },
            { id: 'or_ask_p95', label: 'Ask p95', unit: 's', up: false, cap: 60, help: 'Asks past 60 s land in the last bucket: shown as over 60 s',
              expr: 'histogram_quantile(0.95, sum by (le) (increase(http_server_request_duration_seconds_bucket{' + OR_ASK + '}[$W])))' },
            { id: 'or_5xx', label: '5xx share', unit: '%', up: false, kind: 'ratio',
              num: '(sum(increase(http_server_requests_total{' + OR_USER + ',status=~"5.."}[$W])) or vector(0))', den: 'sum(increase(http_server_requests_total{' + OR_USER + '}[$W]))' },
            { id: 'or_other', label: 'Unknown paths', up: false, help: 'Requests to a path neither service serves (route "other"): scanners, mostly 404s',
              expr: 'sum(increase(http_server_requests_total{job="orrery",route="other"}[$W])) or vector(0)' }],
          tables: [{ title: 'Routes', cols: ['Route', 'Requests', 'Mean', 'p95', 'p95 before'], rows: orreryRoutes,
            note: 'User routes of both services, the most requested first.' }] },
        pageSpeed('orrery'),
        { title: 'Edge and uptime', link: G + '/d/prod-uptime', note: 'Cloudflare for orrerylearn.com, the lab API and the MCP host, and the uptime probes.',
          metrics: edge(['orrerylearn.com', 'www.orrerylearn.com', 'lab-api.orrerylearn.com', 'mcp.orrerylearn.com']) }] },
    evals: {
      id: 'evals', name: 'Evals', umamiDomains: ['evals.humancopilot.eu'],
      bands: [
        { title: 'Usage', note: 'Umami: evals.humancopilot.eu.',
          metrics: [visitors, visits, views,
            ev('mcp', 'MCP calls (Umami)', "event_name like 'mcp:%'", { chart: true }),
            ev('outbound', 'Outbound clicks', "event_name like 'outbound%'")] },
        { title: 'Delivery', note: 'The inspector and its MCP server, from their own counters. Requests leave out health checks and /metrics.',
          metrics: [
            { id: 'req', label: 'Inspector requests', chart: true, panel: ['evals-humancopilot-eu', 23], expr: 'sum(increase(evals_inspector_requests_total{route!~"/api/health|/metrics"}[$W]))' },
            { id: 'ierr', label: 'Inspector errors', up: false, panel: ['evals-humancopilot-eu', 27], expr: 'sum(increase(evals_inspector_errors_total[$W])) or vector(0)' },
            { id: 'mcpc', label: 'MCP tool calls', chart: true, expr: 'sum(increase(evals_mcp_calls_total[$W]))' },
            { id: 'merr', label: 'MCP errors', up: false, expr: 'sum(increase(evals_mcp_errors_total[$W])) or vector(0)' },
            // the eval-harness session (2026-11-29): buckets jump 10 -> 30 s, so past 10 s the p95 is shown as
            // "over 10 s"; refused calls (rate limit, busy, bad argument) are timed too and pull it down
            { id: 'mp95', label: 'MCP p95', unit: 's', up: false, cap: 10, help: 'Refused calls (rate limit, busy, a bad argument) are timed too and pull the p95 down; past 10 s the buckets jump to 30 s, so it reads "over 10 s"',
              expr: 'histogram_quantile(0.95, sum by (le) (increase(evals_mcp_call_seconds_bucket[$W])))' },
            { id: 'mslow', label: 'MCP calls over 10 s', up: false,
              expr: '(sum(increase(evals_mcp_call_seconds_count[$W])) - sum(increase(evals_mcp_call_seconds_bucket{le="10.0"}[$W]))) or vector(0)' },
            // /api/compare is most of it, and slow by its nature (2 of 8 under 1 s, 4 of 8 at 10-30 s,
            // 2026-10-31..11-06). The histogram jumps from 10 s to 30 s, so the p95 is an interpolation
            // on few requests; the count over 10 s says the same thing exactly.
            { id: 'islow', label: 'Inspector requests over 10 s', up: false, chart: true, panel: ['evals-humancopilot-eu', 24],
              expr: 'sum(increase(evals_inspector_request_seconds_count{route!~"/api/health|/metrics"}[$W])) - sum(increase(evals_inspector_request_seconds_bucket{route!~"/api/health|/metrics",le="10.0"}[$W]))' },
            { id: 'ip95', label: 'Inspector p95', unit: 's', up: false, panel: ['evals-humancopilot-eu', 24], help: 'Interpolated within the 10-30 s bucket on few requests: read with the count over 10 s',
              expr: 'histogram_quantile(0.95, sum by (le) (increase(evals_inspector_request_seconds_bucket{route!~"/api/health|/metrics"}[$W])))' }],
          tables: [{ title: 'MCP tools', cols: ['Tool', 'Calls', 'Mean', 'p95', 'p95 before'], rows: toolRows({ sel: 'job="evals-mcp"', calls: 'evals_mcp_calls_total', dur: 'evals_mcp_call_seconds', cap: 10 }),
            note: 'Per tool, the most called first (no fixed list of slow tools: the statistics reads are slow by design). Refused calls are in the times.' }] },
        pageSpeed('evals'),
        { title: 'Edge and uptime', link: G + '/d/prod-uptime', metrics: edge(['evals.humancopilot.eu']) }] },
    web: {
      id: 'web', name: 'Websites', umamiDomains: ['humancopilot.eu', 'markodragoljevic.com', 'airandspacehistory.com', 'devwhateverops.com'],
      bands: [
        { title: 'Usage', note: 'Umami: humancopilot.eu, markodragoljevic.com, airandspacehistory.com and devwhateverops.com together.',
          metrics: [visitors, visits, views,
            ev('outbound', 'Outbound clicks', "event_name like 'outbound%'"),
            ev('cta', 'Email clicks', "event_name like 'cta-email%'")] },
        pageSpeed('web'),
        { title: 'Edge and uptime', link: G + '/d/prod-uptime',
          metrics: edge(['humancopilot.eu', 'www.humancopilot.eu', 'markodragoljevic.com', 'www.markodragoljevic.com', 'airandspacehistory.com', 'devwhateverops.com', 'www.devwhateverops.com']) }] },
  };

  // The app with its Umami site ids, and the operator's own ids when the app identifies its users.
  function resolve(app, umamiSites, operatorIds) {
    const ops = app.identifies ? (operatorIds || []).filter(i => UUID.test(i)) : (app.operatorIds || []);
    return Object.assign({}, app, { operatorIds: ops, umamiIds: (umamiSites || []).filter(([dom, id]) => app.umamiDomains.includes(dom.replace(/^www\./, '')) && UUID.test(id)).map(x => x[1]) });
  }

  const api = { DAY, HOUR, PERIODS, COMPARES, AUDIENCES, APPS, windowFor, shifts, compareLabel, align, combine, fmt, delta, chart, sparkline, band, render, resolve, linkFor };
  if (typeof module === 'object' && module.exports) module.exports = api; else root.HubProject = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
