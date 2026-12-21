# pagespeed — 6-hourly page-load measurements of the public sites

`pagespeed.js` (Node, Playwright's headless Chromium) loads every page in `pages.json` twice, as a
desktop and as a throttled phone, from a cold cache, and pushes what the browser measured to
VictoriaMetrics: `pagespeed_lcp_seconds`, `pagespeed_fcp_seconds`, `pagespeed_ttfb_seconds`,
`pagespeed_load_seconds`, `pagespeed_cls`, `pagespeed_bytes`, `pagespeed_requests`,
`pagespeed_success`, labelled `{project, site, page, profile="desktop|mobile"}`.

- Analytics and error reporting are blocked during the loads, and the user agent ends in
  `homelab-pagespeed-bot`, so a measurement is never a visitor or a prod error.
- INP is not measured (it needs a real person's input).
- `node pagespeed.js --print` measures and prints without pushing.
- `com.homelab.pagespeed.plist` runs it every 6 hours on the mini (hourly until 2026-12-21: each cold load pulls ~250 files, ~48,000 requests a day for Orrery alone) (log `/tmp/com.homelab.pagespeed.log`).
- `pages.json`: public pages only; `project` is the hub's project id. Tests: `node test_pagespeed.js`.
