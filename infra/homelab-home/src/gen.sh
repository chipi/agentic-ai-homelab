#!/bin/bash
# Write the generated page next to this script (run-in-place from the repo).
OUT="$(cd "$(dirname "$0")/.." && pwd)/www/index.html"
mkdir -p "$(dirname "$OUT")"
# The assistant's tools: OpenAPI descriptions of /status.json and of GlitchTip's read API (the chat UIs call them).
for f in openapi.json glitchtip-openapi.json; do cp "$(dirname "$OUT")/../config/$f" "$(dirname "$OUT")/$f"; done
get(){ [ -f "$1" ] && grep -E "^$2=" "$1" | head -1 | cut -d= -f2- || echo "?"; }
REPO="$(cd "$(dirname "$0")/../.." && pwd)"   # infra/ of the checkout this runs from (the mini's, or svc-1's /srv/deploy)
GF_U=$(get "$REPO/observability/backend/.env" GRAFANA_ADMIN_USER); GF_P=$(get "$REPO/observability/backend/.env" GRAFANA_ADMIN_PASSWORD)
# GlitchTip, Langfuse, umami and n8n run on svc-1 (ADR-0016 wave 2), where their .env files are; the mini keeps only
# their UI logins, under the same names, in one mode-600 file for this page (README "Credentials").
HUBC=~/hub-credentials.env
GT_U=$(get $HUBC DJANGO_SUPERUSER_EMAIL); GT_P=$(get $HUBC DJANGO_SUPERUSER_PASSWORD)
LF_U=$(get $HUBC LANGFUSE_INIT_USER_EMAIL); LF_P=$(get $HUBC LANGFUSE_INIT_USER_PASSWORD)
UM_U=admin; UM_P=$(get $HUBC UMAMI_ADMIN_PASSWORD)
N8_U=$(get $HUBC N8N_OWNER_EMAIL); N8_P=$(get $HUBC N8N_OWNER_PASSWORD)
LL_K=$(get "$REPO/litellm/.env" LITELLM_MASTER_KEY)
# the RFC-0008 chat UI evaluation on the X3 (both UIs, one login; mode-600 file on the mini)
AE_U=$(get ~/assistant-ui-eval-accounts.env ASSISTANT_EVAL_USER); AE_P=$(get ~/assistant-ui-eval-accounts.env ASSISTANT_EVAL_PASSWORD)
# Grafana VIEWER service-account token (read-only) — powers the alert banner.
# Embedding follows the page's existing trust model (admin creds are already
# on it; the page itself is tailnet-only, no basic auth since 2026-10-24).
GF_VIEW=$(get ~/signal-fleet/fleet-gateway.env GRAFANA_TOKEN)
H=https://homelab.tail6d0ed4.ts.net   # legacy node (GlitchTip still fronted here until Level 3)
# Per-service caddy-tailscale nodes — each <name>.tail6d0ed4.ts.net with its own
# Tailscale cert (infra/reverse-proxy; ADR-0006).
TS=tail6d0ed4.ts.net
G=https://grafana.$TS
LF=https://langfuse.$TS; UM=https://umami.$TS; LL=https://litellm.$TS
VM=https://vm.$TS; VL=https://vlogs.$TS; VT=https://vtraces.$TS
DASH_MINI=$G/d/homelab-mini/homelab-e28094-mac-mini
DASH_GPU=$G/d/gpu-dcgm/gpu-e28094-dcgm
DASH_DGX=$G/d/dgx-services/dgx-e28094-services
# GPU dashboards have no host CPU/disk/IO/net panels; Node Exporter Full does, pinned to the DGX.
DASH_DGXHOST="$G/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-nodename=spark-2c14&var-node=dgx-llm-1"
DASH_X3="$G/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node=x3"
DASH_CI1="$G/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node=ci-1"
DASH_SVC1="$G/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node=svc-1"
DASH_APPS="$G/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node=prod-apps-1"
DASH_CAD=$G/d/containers-cadvisor/containers-e28094-cadvisor
DASH_PROD=$G/d/prod-infra-host-overview/host-overview
DASH_PCON=$G/d/prod-infra-containers/containers
DASH_PEDGE=$G/d/prod-infra-edge-security/edge-security
DASH_OPER=$G/d/podcast-operator-overview/overview
DASH_PLAYER=$G/d/podcast-player-overview/overview
DASH_FLEET=$G/d/signal-fleet-disp
DASH_INBOX=$G/d/sf-inbox
DASH_BUGFIX=$G/d/bugfix-fleet-work
DASH_DELIVERY=$G/d/delivery-worker/delivery-worker
DASH_UPTIME=$G/d/prod-uptime
row(){ printf '<tr><td><a href="%s">%s</a></td><td><code>:%s</code></td><td><code>%s</code></td><td><code>%s</code></td></tr>\n' "$2" "$1" "$5" "$3" "$4"; }
ssvc(){ printf '<tr><td><a href="%s">%s</a></td><td class=muted>%s</td></tr>\n' "$2" "$1" "$3"; }
dsvc(){ printf '<tr><td><a href="%s">%s</a></td><td><code>:%s</code></td><td class=muted>%s</td></tr>\n' "$4" "$1" "$2" "$3"; }
# Automation tab, n8n: the flows kept in the repo (infra/n8n/flows, each an n8n import file) and the hosts its
# egress proxy lets through (infra/n8n/egress/acl.yaml), as they are in this checkout when the page is built.
FLOT=https://flotilla.$TS; N8N=https://n8n.$TS
N8N_FLOWS=$(for f in "$REPO"/n8n/flows/*.json; do [ -f "$f" ] || continue
  awk -v base="$N8N" '/^  "id":/ && !id { id = $2; gsub(/[",]/, "", id) } /^  "name":/ && !nm { nm = $0; sub(/^  "name": "/, "", nm); sub(/",?$/, "", nm) }
    END { if (id) printf "<a href=\"%s/workflow/%s\">%s</a><br>", base, id, nm }' "$f"; done)
N8N_HOSTS=$(awk '/^ *- [a-z0-9.-]+$/ { printf "<code style=\"display:block;overflow-wrap:normal\">%s</code>", $2 }' "$REPO/n8n/egress/acl.yaml" 2>/dev/null)
{
cat <<HDR
<!doctype html><html><head><meta charset=utf-8><title>homelab</title>
<meta name=viewport content="width=device-width, initial-scale=1">
<base target="_blank">
<style>body{font:15px/1.55 system-ui,sans-serif;margin:32px;background:#0d0d16;color:#e6e6ef}
h1{font-weight:600;margin:0 0 18px}h2{font-size:16px;font-weight:600;margin:0 0 8px}
h2 a{color:#dcdcf0;text-decoration:none}h2 a:hover{color:#7aa2ff}
.cols{display:flex;gap:34px;flex-wrap:wrap}.col{flex:1;min-width:340px}
table{border-collapse:collapse;width:100%}
th{text-align:left;color:#9a9ac2;font-size:12px;text-transform:uppercase;letter-spacing:.04em;border-bottom:2px solid #34344e;padding:7px 12px}
td{padding:8px 12px;border-bottom:1px solid #22223a}.muted{color:#8888aa}
a{color:#7aa2ff}td a{text-decoration:none;font-weight:500}td a:hover{text-decoration:underline}
code{background:#1a1a2b;padding:2px 7px;border-radius:4px;font-size:13px}
.sec{color:#8888aa;font-size:12.5px;margin-top:6px}
.sysrow{color:#c8c8e0;font-size:13.5px;margin:8px 0 12px}.sysrow b{color:#e6e6ef}
.charts{display:flex;gap:10px;margin:0 0 14px;flex-wrap:wrap}
a.card{box-sizing:border-box;background:#14141f;border:1px solid #26263a;border-radius:8px;padding:10px 12px;flex:0 1 200px;min-width:110px;overflow-wrap:anywhere;display:block;text-decoration:none;color:inherit}
a.card:hover{border-color:#3d3d63}
div.card{box-sizing:border-box;background:#14141f;border:1px solid #26263a;border-radius:8px;padding:10px 12px;flex:0 1 200px;min-width:110px;overflow-wrap:anywhere}
.card h3{margin:0 0 3px;font-size:10px;color:#9a9ac2;text-transform:uppercase;letter-spacing:.05em}
.cv{font-size:19px;font-weight:600;margin-bottom:2px;display:flex;align-items:center;gap:6px;white-space:nowrap;min-height:26px}.subkv{display:grid;grid-template-columns:auto 1fr;gap:1px 12px;font-size:12px;line-height:1.55;margin-top:4px}.subkv span{color:#8888aa}.subkv b{color:#b8b8d0;font-weight:500;text-align:right;font-variant-numeric:tabular-nums}a.card[data-msrc]{cursor:pointer}.cv .tr{order:-1}.cv .sl{order:9;margin-left:auto;flex:none}a.card.site .cv svg.sl{display:block;width:56px;height:16px;margin-top:0}
.spark{width:100%;height:40px;display:block}.spark polyline{fill:none;stroke:#7aa2ff;stroke-width:2;vector-effect:non-scaling-stroke}
.health{display:flex;gap:14px;margin:0 0 12px;flex-wrap:wrap;font-size:13px}
a.svc{color:#c8c8e0;text-decoration:none}a.svc:hover{text-decoration:underline}
.dot{display:inline-block;width:9px;height:9px;border-radius:50%;margin-right:6px;vertical-align:middle}
.up{background:#3fb950}.down{background:#f85149}.stale{background:#7a7a8c}.mid{background:#d29922}
.dock{color:#c8c8e0;font-size:13.5px;margin:2px 0 4px}.dock b{color:#e6e6ef}
#alertbar{margin:0 0 18px}
.abar{display:block;border-radius:8px;padding:10px 14px;margin:0 0 8px;font-size:13.5px;text-decoration:none;color:#e6e6ef}
.abar b{font-weight:600}
.abar.crit{background:#3d1114;border:1px solid #f85149}
.abar.warn{background:#3a2d0e;border:1px solid #d29922}
.abar.plumb{background:#16161f;border:1px solid #26263a;color:#8888aa}
.abar .hz{font-size:11px;text-transform:uppercase;letter-spacing:.05em;opacity:.8;margin-right:6px}
h3.sectitle,summary.sectitle{display:block;font-size:11px;text-transform:uppercase;letter-spacing:.05em;color:#9a9ac2;font-weight:600;margin:16px 0 6px;border-bottom:1px solid #22223a;padding-bottom:4px}
table.ctbl td{padding:4px 10px;border-bottom:1px solid #1a1a2b;font-size:13px;vertical-align:middle}
table.ctbl td.u{color:#8888aa}table.ctbl code{font-size:12px}
.strip{display:flex;flex-wrap:wrap;gap:6px 16px;margin:0 0 12px;font-size:13.5px}
.strip a{color:#c8c8e0;text-decoration:none;white-space:nowrap}.strip a:hover{color:#7aa2ff}.strip b{color:#e6e6ef}
.tabs{display:flex;gap:2px;margin:0 0 18px;border-bottom:1px solid #26263a}
.tabs a{padding:8px 14px;color:#9a9ac2;text-decoration:none;border-bottom:2px solid transparent;margin-bottom:-1px;font-weight:500}
.tabs a.on{color:#e6e6ef;border-bottom-color:#7aa2ff}.tabs a:hover{color:#e6e6ef}
section.tab{display:none}section.tab.on{display:block}
table.proj td{vertical-align:middle}table.proj td .s{font-size:12px;color:#8888aa}table.proj td svg{vertical-align:middle}
.subtabs{display:flex;gap:6px;margin:0 0 16px;flex-wrap:wrap}
.subtabs a{padding:5px 12px;border:1px solid #26263a;border-radius:16px;color:#9a9ac2;text-decoration:none;font-size:13.5px}
.subtabs a.on{color:#e6e6ef;border-color:#7aa2ff;background:#16182b}.subtabs a:hover{color:#e6e6ef}
.sub{display:none}.sub.on{display:block}
.pband{margin:0 0 22px}.pdelta{font-size:12px;color:#9a9ac2}.pdelta.good{color:#3fb950}.pdelta.bad{color:#f0883e}.pdelta .muted{font-size:11px}
a.card.pcard{flex:0 1 180px}
.pcharts{display:grid;grid-template-columns:repeat(auto-fill,minmax(340px,1fr));gap:10px}a.card.pchartcard{flex:none;min-width:0}
h3.ptab{font-size:14px;margin:16px 0 6px;color:#c9c9e8}table.ptbl{width:100%;max-width:100%}table.ptbl td code{white-space:normal;overflow-wrap:anywhere;font-size:12px}table.ptbl td.u{white-space:nowrap}
svg.pchart{width:100%;height:auto;display:block}.pchart .pcur{fill:none;stroke:#7aa2ff;stroke-width:2;vector-effect:non-scaling-stroke}
.pchart .pcmp{fill:none;stroke:#8888aa;stroke-width:1.5;stroke-dasharray:5 4;vector-effect:non-scaling-stroke}.pchart .pc{fill:#7aa2ff}
.pchart .pax{stroke:#26263a}.pchart text{fill:#8888aa;font-size:11px}.pchart .pyl{text-anchor:end}.pchart .pxl{text-anchor:middle}
.plegend{font-size:11.5px;color:#8888aa;margin-top:2px}.plegend span{display:inline-block;width:16px;height:0;vertical-align:middle;margin:0 4px 0 8px}
.plegend .lcur{border-top:2px solid #7aa2ff}.plegend .lcmp{border-top:2px dashed #8888aa}
.svcs h4{font-size:11px;text-transform:uppercase;letter-spacing:.05em;color:#9a9ac2;font-weight:600;margin:14px 0 6px}
.svcs .charts{margin-bottom:6px}.svcs a.card{min-width:150px}.svcs .cv{font-size:15px}
.svcs .ln{font-size:12px;color:#8888aa;line-height:1.45}
a.card.site{flex:0 1 250px;min-width:230px;max-width:250px}
a.card.site h3{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
a.card.site .kv{display:grid;grid-template-columns:58px 1fr;gap:0 6px;font-size:12px;color:#8888aa;line-height:1.55}
a.card.site .kv b{color:#c8c8e0;font-weight:500;overflow-wrap:anywhere}
a.card.site svg{display:block;width:100%;height:18px;margin-top:6px}
details.sect summary{cursor:pointer;list-style:none}details.sect summary::-webkit-details-marker{display:none}
details.sect summary::before{content:"\25B8  "}details.sect[open] summary::before{content:"\25BE  "}
#notices{margin:0 0 12px}#notices .abar.crit{display:none}
#notices summary{cursor:pointer;font-size:13.5px;color:#d29922;list-style:none}
#notices summary::-webkit-details-marker{display:none}
#notices summary::before{content:'\25B8  '}#notices[open] summary::before{content:'\25BE  '}
#notices[open] summary{margin-bottom:8px}
table.models td{white-space:nowrap}table.models th,table.models td{padding-left:7px;padding-right:7px}table.models td.ven img{margin-right:6px}
.mstats{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,170px));gap:8px;margin:0 0 18px}.mstats div{background:#14141f;border:1px solid #26263a;border-radius:8px;padding:9px 11px}.mstats span{display:block;font-size:11px;color:#8888aa;text-transform:uppercase;letter-spacing:.04em}.mstats b{display:block;font-size:18px;font-weight:600;color:#e6e6ef;margin-top:2px}.mstats i{display:block;font-style:normal;font-size:11px;color:#8888aa}
.slo-list{display:flex;flex-direction:column;gap:8px;margin:0 0 14px}
.slo-row{box-sizing:border-box;min-width:0;background:#14141f;border:1px solid #26263a;border-radius:8px;padding:8px 10px;display:flex;flex-direction:column;gap:4px}
.slo-row.down{border-color:#f85149}
.slo-head{display:flex;align-items:center;gap:8px;min-width:0}.slo-head .dot{margin:0;flex:none}
.slo-id{flex:1 1 0;min-width:0;display:flex;flex-direction:column}
.slo-svc{font-weight:600;color:#e6e6ef;text-decoration:none;overflow-wrap:anywhere}.slo-svc:hover{text-decoration:underline}
.slo-sli{font-size:12px;color:#8888aa}
.slo-state{flex:none;font-size:11px;font-weight:600;text-transform:uppercase;letter-spacing:.05em;color:#8888aa}
.slo-row.up .slo-state{color:#3fb950}.slo-row.mid .slo-state{color:#d29922}.slo-row.down .slo-state{color:#f85149}
.slo-nums{display:flex;flex-wrap:wrap;gap:2px 14px;font-size:12.5px;font-variant-numeric:tabular-nums}
.slo-nums i{font-style:normal;color:#8888aa;margin-right:4px}.slo-nums b{font-weight:600;color:#e6e6ef}
.slo-left,.slo-days{flex-basis:100%;color:#8888aa;font-size:12px}
.slo-spark{display:block;width:100%;height:24px}
.slo-spark polyline{fill:none;stroke:#7aa2ff;stroke-width:1.5;vector-effect:non-scaling-stroke}.slo-spark circle{fill:#7aa2ff}
.slo-spark line{stroke:#5a5a78;stroke-width:1;stroke-dasharray:3 3;vector-effect:non-scaling-stroke}
.slo-spark.grey polyline{stroke:#7a7a8c}.slo-spark.grey circle{fill:#7a7a8c}
div.card.ci{flex:0 1 250px;min-width:210px}div.card.ci .subkv span{white-space:nowrap}div.card.ci .subkv b{white-space:normal;overflow-wrap:normal}div.card.ci .subkv b a{overflow-wrap:anywhere;white-space:normal}div.card.ci-wide{flex:1 1 100%;min-width:0}
.ci-bar{display:flex;gap:8px 16px;flex-wrap:wrap;align-items:center;margin:0 0 8px;font-size:13px}.ci-bar select{background:#14141f;color:#e6e6ef;border:1px solid #26263a;border-radius:6px;padding:4px 6px;font:inherit}
.ci-kv{grid-template-columns:120px 1fr;font-size:13px;overflow-wrap:anywhere}.ci-kv b{text-align:left;color:#e6e6ef}
.ci-job{margin:0 0 14px;min-width:0}.ci-h4{margin:8px 0 4px;font-size:11px;color:#8888aa;text-transform:uppercase;letter-spacing:.05em;font-weight:600}
pre.ci-log{margin:0;max-height:380px;overflow:auto;max-width:100%;box-sizing:border-box;background:#0a0a12;border:1px solid #26263a;border-radius:6px;padding:8px 0;font:12px/1.5 ui-monospace,SFMono-Regular,Menlo,monospace;color:#c8c8e0;white-space:pre}
pre.ci-log .ln{display:block;padding:0 10px;min-width:max-content}pre.ci-log .err{background:#3d1114;color:#ffb4ae}pre.ci-log .warn{background:#3a2d0e;color:#f0d28a}pre.ci-log .meta{color:#7aa2ff}pre.ci-log .grp{color:#8888aa}
@media(min-width:641px){
  .slo-row{display:grid;grid-template-columns:minmax(220px,1.3fr) minmax(330px,2fr) 130px;align-items:center;gap:14px}
  .slo-left,.slo-days{flex-basis:auto}
}
@media(max-width:640px){
  body{margin:14px}
  h1{font-size:20px;margin-bottom:14px}
  .cols{gap:18px}.col{min-width:0;flex-basis:100%}
  .charts{gap:8px}a.card,a.card.pcard{flex:0 0 calc(50% - 4px);min-width:calc(50% - 4px);padding:9px 10px;overflow-wrap:anywhere}
  .cv{font-size:17px}.spark{height:34px}.cv{gap:4px}.cv .sl,a.card.site .cv svg.sl{width:40px}.cv .tr{font-size:10px!important;margin:0!important}.cv>span.muted{min-width:0;overflow:hidden;text-overflow:ellipsis}
  table{font-size:13px}th,td{padding:6px 8px}
  table.uptime th:nth-child(n+5),table.uptime td:nth-child(n+5){display:none}
  table.uptime td:first-child{overflow-wrap:anywhere}
  table.models th:nth-child(n+6),table.models td:nth-child(n+6){display:none}table.models .vn{display:none}table.models td.mod{white-space:normal;overflow-wrap:anywhere}table.models td.ven img{margin-right:0}table.models td span[title]{display:none}table.mtbl th:nth-child(5),table.mtbl td:nth-child(5),table.mtbl th:nth-child(7),table.mtbl td:nth-child(7){display:none}
  a.card.site{min-width:calc(50% - 4px);flex:1 1 calc(50% - 4px);max-width:none}
  table.proj thead{display:none}table.proj tr{display:grid;grid-template-columns:1fr 1fr;gap:4px 10px;border:1px solid #26263a;border-radius:8px;padding:8px 10px;margin:0 0 8px;background:#14141f}
  table.proj td{border:none;padding:0}table.proj td:first-child{grid-column:1/-1;font-weight:600}
  table.proj td[data-l]::before{content:attr(data-l);display:block;font-size:10px;color:#9a9ac2;text-transform:uppercase;letter-spacing:.05em}
  .strip{gap:6px 12px;font-size:12.5px}
  .tabs{flex-wrap:wrap}.tabs a{flex:1 1 auto;text-align:center;padding:8px 3px;font-size:13.5px}
  .subtabs{flex-wrap:nowrap;gap:4px}
  .subtabs a{flex:1;text-align:center;white-space:nowrap;padding:5px 4px;font-size:12.5px}
  .subtabs.pctl{flex-wrap:wrap}.subtabs.pctl>span{display:none}
  table.ctbl:not(.proj){display:block;overflow-x:auto;max-width:100%}
  .subtabs .dot{width:7px;height:7px;margin-right:4px}
  code{word-break:break-all}
  .sysrow,.dock,.sec,.health{font-size:12.5px}
  div.card.ci{flex:0 0 calc(50% - 4px);min-width:0;padding:9px 10px;overflow-wrap:anywhere}div.card.ci-wide{flex:1 1 100%}.ci-kv{grid-template-columns:96px 1fr}
  pre.ci-log{max-height:300px;font-size:11.5px}.ci-bar select{max-width:46vw}
}</style></head><body>
<h1>homelab</h1>
<!-- Banners: critical ones are copied to #critbar and always shown; the rest fold into one
     line (#notices) so they never push the strip and tabs off a phone screen. The three bars
     are still filled by hetzner(), cloudflare(), providers() and alerts(); notices() only reads them. -->
<div id=critbar></div>
<!-- Always on top: one line per area. Each dot copies the state of that area's own dot in its
     tab (mirror() below), so there is one source of truth per signal. Green everywhere = done. -->
<div class=strip>
  <a href="#sites" target=_self><span class="dot stale" data-dot=up_agg></span>Sites</a>
  <a href="#overview" target=_self><span class="dot stale" data-dot=ph_agg></span>Podcast prod</a>
  <a href="#hosts/prod" target=_self><span class="dot stale" data-dot=st_prod></span>Prod box</a>
  <a href="#hosts/apps" target=_self><span class="dot stale" data-dot=st_apps></span>Prod apps</a>
  <a href="#hosts/mini" target=_self><span class="dot stale" data-dot=st_mini></span>Mac mini</a>
  <a href="#hosts/dgx" target=_self><span class="dot stale" data-dot=st_dgx></span>DGX</a>
  <a href="#hosts/x3" target=_self><span class="dot stale" data-dot=st_x3></span>X3</a>
  <a href="#hosts/ci-1" target=_self><span class="dot stale" data-dot=st_ci-1></span>ci-1</a>
  <a href="#hosts/svc-1" target=_self><span class="dot stale" data-dot=st_svc-1></span>svc-1</a>
  <a href="#hosts/delivery" target=_self><span class="dot stale" data-dot=st_delivery></span>Delivery</a>
  <a href="#automation" target=_self>Needs you <b data-text=f_inbox>&hellip;</b></a>
  <a href="#spend" target=_self>Credit left <b id=ov_credit_s>&hellip;</b></a>
  <a href="briefing/" target=_self>Briefing</a>
</div>
<details id=notices hidden><summary id=nsum></summary>
<div id=hetznerbar></div>
<div id=cfbar></div>
<div id=provbar></div>
<div id=alertbar></div>
<div id=remindbar></div>
</details>
<nav class=tabs>
  <a href="#overview" target=_self>Overview</a><a href="#projects" target=_self>Projects</a><a href="#sites" target=_self>Sites</a><a href="#levels" target=_self>Levels</a><a href="#ci" target=_self>CI</a><a href="#hosts" target=_self>Hosts</a><a href="#automation" target=_self>Automation</a><a href="#spend" target=_self>Spend</a>
</nav>
<section class=tab id=t-overview>
<div class=charts>
  <a class=card href="#sites" target=_self><h3>Sites up now</h3><div data-mirror=up_now>&hellip;</div></a>
  <a class=card href="#sites" target=_self><h3>Availability 24h</h3><div data-mirror=up_24h>&hellip;</div></a>
  <a class=card href="#levels" target=_self><h3>Service levels</h3><div id=ov_slo>&hellip;</div></a>
  <a class=card href="#automation" target=_self><h3>Triage needs you</h3><div data-mirror=f_inbox>&hellip;</div></a>
  <a class=card href="#spend" target=_self><h3>OpenRouter this month</h3><div id=ov_month>&hellip;</div></a>
  <a class=card href="#spend" target=_self><h3>OpenRouter credit left</h3><div id=ov_credit>&hellip;</div></a>
  <a class=card href="#hosts/delivery" target=_self><h3>Delivery workers</h3><div data-mirror=dl_up>&hellip;</div></a>
</div>
<!-- Production apps — the operator's FIRST impression of app health, above the fleets and
     machine columns. Fed by each app's prod-ops-health run (podcast_scraper #1876) pushing
     prod_ops_health_* gauges into this VM; per-app template — clone the block and swap the
     app="..." label for the next production app. Traffic lights: 1 green / 0.5 orange
     (degraded, not customer-impacting) / 0 red; STALENESS IS A STATE — no run for >26h renders
     grey/stale, because a dead health check must never look healthy. -->
<h2>Projects</h2>
<table class="ctbl proj"><thead><tr><th>Project</th><th>Health</th><th>Sites</th><th>Requests 24h</th><th>Visitors 24h</th><th>Edge 5xx 24h</th><th>Edge 4xx 24h</th><th>Speed 7d</th><th>LLM spend</th><th>LLM tokens</th></tr></thead><tbody id=projrows></tbody></table>
<p class=sec id=proj_llm_note></p>
<details class=sect><summary class=sectitle>Close Listening &middot; health checks</summary>
<div style="margin:0 0 22px" id=podcast_prod>
  <h2><span class="dot stale" id=ph_agg></span><a href="https://github.com/chipi/infra/actions/workflows/prod-ops-health.yml">Podcast &mdash; production &rarr;</a></h2>
  <div class=charts>
    <a class=card href="https://github.com/chipi/infra/actions/workflows/prod-ops-health.yml"><h3>App health</h3><div id=ph_overall>&hellip;</div></a>
    <a class=card href="https://github.com/chipi/infra/actions/workflows/prod-ops-health.yml"><h3>LLM gateway</h3><div id=ph_gateway>&hellip;</div></a>
    <a class=card href="$VL"><h3>Logs flowing</h3><div id=ph_o11y_logs>&hellip;</div></a>
    <a class=card href="$DASH_PROD"><h3>Metrics flowing</h3><div id=ph_o11y_metrics>&hellip;</div></a>
    <a class=card href="$VT"><h3>Traces flowing</h3><div id=ph_o11y_traces>&hellip;</div></a>
    <a class=card href="https://glitchtip.tail6d0ed4.ts.net"><h3>Error tracking</h3><div id=ph_o11y_glitchtip>&hellip;</div></a>
    <a class=card href="https://github.com/chipi/infra/actions/workflows/prod-ops-health.yml"><h3>Last check</h3><div id=ph_age>&hellip;</div></a>
  </div>
</div>
</details>
</section>
<!-- Projects: one page per app (hub-project.js), usage / delivery / jobs against a comparison.
     Orrery, Evals and the websites get their own entry in HubProject.APPS and a link here. -->
<section class=tab id=t-projects>
<nav class=subtabs id=pj_apps><a href="#projects/cl" target=_self data-app=cl>Close Listening</a><a href="#projects/cl-stage" target=_self data-app=cl-stage>Close Listening stage</a><a href="#projects/fintel-stage" target=_self data-app=fintel-stage>fintel stage</a><a href="#projects/bathys-stage" target=_self data-app=bathys-stage>Bathys stage</a><a href="#projects/orrery" target=_self data-app=orrery>Orrery</a><a href="#projects/evals" target=_self data-app=evals>Evals</a><a href="#projects/web" target=_self data-app=web>Websites</a></nav>
<div id=pj_page></div>
<div class=pband id=pj_slo></div>
</section>
<section class=tab id=t-levels>
<div id=slo_tab><p class=muted>loading&hellip;</p></div>
<h2 style="margin-top:28px">Alert noise, last 7 days</h2>
<div id=noise_tab><p class=muted>loading&hellip;</p></div>
</section>
<section class=tab id=t-ci>
<div id=ci_tab><p class=muted>loading&hellip;</p></div>
</section>
<section class=tab id=t-sites>
<!-- Uptime: outside-in probes from the mini (job site-probe, every minute through Cloudflare)
     plus Cloudflare's own count of errors for every visitor (infra/cloudflare-edge). -->
<div style="margin:0 0 22px" id=uptime>
  <h2><span class="dot stale" id=up_agg></span><a href="$DASH_UPTIME">Uptime &mdash; prod endpoints &rarr;</a></h2>
  <div class=charts>
    <a class=card href="$DASH_UPTIME"><h3>Up now</h3><div id=up_now>&hellip;</div></a>
    <a class=card href="$DASH_UPTIME"><h3>Availability 24h</h3><div id=up_24h>&hellip;</div></a>
    <a class=card href="$DASH_UPTIME"><h3>Availability 7d</h3><div id=up_7d>&hellip;</div></a>
    <a class=card href="$DASH_UPTIME"><h3>Availability 30d</h3><div id=up_30d>&hellip;</div></a>
    <a class=card href="$DASH_UPTIME"><h3>Edge 5xx 1h</h3><div id=up_edge>&hellip;</div></a>
    <a class=card href="$DASH_UPTIME"><h3>Security blocks 24h</h3><div id=up_sec>&hellip;</div></a>
  </div>
  <div id=site_groups></div>
  <details class=sect><summary class=sectitle>All endpoints (table)</summary>
  <table class="ctbl uptime"><thead><tr><th>Endpoint</th><th>Now</th><th>24h</th><th>7d</th><th>30d</th><th title="Cloudflare: 5xx answered to all visitors, 24h">Edge 5xx 24h</th><th>Check</th></tr></thead><tbody id=uptbl></tbody></table>
  </details>
  <p class=sec>Checked from the mini (home internet) through Cloudflare every minute; minutes when the mini itself was offline are left out. Edge 5xx = Cloudflare's count for every visitor (520-530: it could not reach our origin).</p>
</div>
</section>
<section class=tab id=t-automation>
<div style="margin:0 0 22px">
  <h2><span class="dot stale" id=au_fdot></span><a href="$FLOT">Flotilla &rarr;</a> <span class=muted id=au_fver style="font-size:13px;font-weight:400"></span></h2>
  <p class=sec style="margin:-6px 0 10px"><a href="$FLOT/fleets">Fleets</a> &middot; <a href="$FLOT/approvals">Approvals</a> &middot; <a href="$FLOT/cases">Cases</a> &middot; <a href="$FLOT/runs">Runs</a> &middot; <a href="$FLOT/brief">Brief</a> &middot; <a href="$G/d/flotilla">Grafana dashboard</a></p>
  <div class=charts id=au_fleets>&hellip;</div>
  <p class=sec>One card per fleet, one row per routine flotilla has reported, with its last 14 days as squares (red: a day with a failure, green: ok runs, grey: only skipped). The dot: green the last success is within the routine&#39;s freshness window (or, without one, the last run was ok). Red: the last run failed. Grey: nothing recent. Whether a routine is paused or stopped is not in the metrics; the fleet&#39;s page says.</p>
</div>
<div style="margin:0 0 22px">
  <h2><span class="dot stale" id=fl_tdot></span><a href="$DASH_FLEET">Triage fleet &rarr;</a> <a href="$FLOT/fleets/triage" class=muted style="font-size:13px;font-weight:400">in flotilla</a></h2>
  <div class=charts id=au_sh_triage>&hellip;</div>
  <div class=charts>
    <a class=card href="$DASH_INBOX"><h3>Needs you</h3><div id=f_inbox>&hellip;</div><div id=fl_backlog class=muted style="font-size:12px"></div></a>
    <a class=card href="$DASH_FLEET"><h3>Decisions 7d</h3><div id=fl_dec>&hellip;</div></a>
    <a class=card href="$DASH_INBOX"><h3>Escalations 7d</h3><div id=fl_esc>&hellip;</div></a>
    <a class=card href="$DASH_FLEET"><h3>Last cycle</h3><div id=fl_cycle>&hellip;</div></a>
    <a class=card href="$DASH_FLEET"><h3>Sources</h3><div id=fl_src>&hellip;</div></a>
  </div>
</div>
<div id=au_detail></div>
<div style="margin:0 0 22px">
  <h2><span class="dot stale" id=au_ndot></span><a href="$N8N">n8n &rarr;</a></h2>
  <div class=charts>
    <a class=card href="$N8N"><h3>Editor</h3><div id=au_n8n>&hellip;</div></a>
    <div class=card style="flex:0 1 330px"><h3><a href="$N8N/home/workflows" style="color:inherit">Flows in the repo</a></h3><div class=muted style="font-size:12px;line-height:1.7">${N8N_FLOWS:-none}</div></div>
    <a class=card href="https://github.com/chipi/agentic-ai-homelab/blob/main/infra/n8n/egress/acl.yaml"><h3>Internet it may reach</h3><div class=muted style="font-size:12px;line-height:1.7">${N8N_HOSTS:-nothing}</div></a>
    <a class=card href="https://vlogs.$TS/select/vmui/?#/?query=container%3A%3D%22n8n-egress%22" style="flex:0 1 300px"><h3>Egress 7d</h3><div id=au_egress>&hellip;</div></a>
  </div>
  <div class=charts id=au_cases>&hellip;</div>
  <p class=sec>n8n runs the flows flotilla calls and the ones that call flotilla (RFC-0010). It reaches the internet only through its egress proxy, and only the hosts listed here; flotilla it reaches directly. The flows and hosts are as in the repo when this page was built.</p>
</div>
</section>
<section class=tab id=t-spend>
  <nav class=subtabs id=sp_period>
    <a href="#spend/month" data-p=month target=_self>This month</a><a href="#spend/30d" data-p=30d target=_self>Last 30 days</a><a href="#spend/7d" data-p=7d target=_self>Last 7 days</a><a href="#spend/yesterday" data-p=yesterday target=_self>Yesterday</a>
  </nav>
  <p class=sec id=sp_range style="margin:-8px 0 12px"></p>
  <div id=sp_main>
  <h2>Totals</h2>
  <p class=sec style="margin:-6px 0 10px">Where these come from: <a href="$LL/ui/">LiteLLM on svc-1</a> (its UI) &middot; <a href="$G/d/llm-gateway">LLM Gateway dashboard</a> (both gateways; the VPS LiteLLM has no UI on the tailnet) &middot; <a href="https://openrouter.ai/activity">OpenRouter activity</a> &middot; vendor consoles: <a href="https://platform.deepseek.com/usage">DeepSeek</a>, <a href="https://platform.moonshot.ai/console">Kimi</a>, <a href="https://z.ai/manage-apikey/billing">Z</a>, <a href="https://modelstudio.console.alibabacloud.com/">Qwen (Alibaba)</a></p>
  <div class=charts id=sp_totals>&hellip;</div>
  <h2>Chat route: which backend answered</h2>
  <div class=charts id=sp_assistant>&hellip;</div>
  <h2>Alibaba plan usage by purpose</h2>
  <p class=sec style="margin:-6px 0 10px">The plan is a subscription ($0 a call), so tokens and calls, not dollars. Today (UTC) and the last 7 days, whatever period is selected above.</p>
  <div class=charts id=sp_plan>&hellip;</div>
  <h2>Anthropic API credits</h2>
  <p class=sec style="margin:-6px 0 10px">Two Ultra plans, \$200 of API credit each per billing cycle, unused credit expires; with no card on the Console orgs, calls stop when it runs out. Dollars are LiteLLM's list-price estimate. The last 30 days stand in for the cycle (the gateway does not know the billing day). Fixed windows, whatever period is selected above. <a href="https://platform.claude.com/spending/billing">Console billing</a></p>
  <div class=charts id=sp_anthropic>&hellip;</div>
  <h2>By caller</h2>
  <div class=charts id=sp_callers>&hellip;</div>
  <p class=sec id=sp_callers_note></p>
  <h2>By key (OpenRouter billing)</h2>
  <div class=charts id=sp_keys>&hellip;</div>
  <h2>By vendor</h2>
  <div class=charts id=sp_vendor>&hellip;</div>
  <h2>By model</h2>
  <div id=sp_mfilter style="display:flex;gap:8px;flex-wrap:wrap;margin:0 0 8px;font-size:13px">
    <span class=subtabs style="margin:0" id=sp_msrc><a data-v="" class=on>All</a><a data-v=OpenRouter>OpenRouter</a><a data-v=Direct>Direct</a><a data-v=vLLM>vLLM</a><a data-v=Ollama>Ollama</a><a data-v=Speech>Speech</a></span>
    <select id=sp_mw style="background:#14141f;color:#c8c8e0;border:1px solid #26263a;border-radius:6px;padding:4px 8px"><option value="">Open + proprietary</option><option value=open>Open weights</option><option value=proprietary>Proprietary</option><option value="?">Not known</option></select>
    <select id=sp_ma style="background:#14141f;color:#c8c8e0;border:1px solid #26263a;border-radius:6px;padding:4px 8px"><option value="">Any architecture</option><option value=moe>MoE</option><option value=dense>Dense</option><option value=none>Not published</option></select>
    <select id=sp_mven style="background:#14141f;color:#c8c8e0;border:1px solid #26263a;border-radius:6px;padding:4px 8px"><option value="">All vendors</option></select>
    <input id=sp_mq placeholder="Filter models" style="background:#14141f;color:#e6e6ef;border:1px solid #26263a;border-radius:6px;padding:4px 8px;min-width:140px">
  </div>
  <table class="ctbl models"><thead><tr><th data-k=ven>Vendor</th><th data-k=m>Model</th><th>14 days</th><th data-k=u>Spend</th><th data-k=t>Tokens</th><th data-k=i>In / out</th><th data-k=r>Requests</th><th data-k=src>Source</th><th data-k=w>Weights</th><th data-k=p title="Total parameters; for MoE also the active ones per token">Size</th><th data-k=a title="Dense: every parameter works on every token. MoE (mixture of experts): a router picks a few experts per token">Architecture</th><th data-k=c title="Context length in tokens">Context</th><th data-k=mem title="Weights only, to load the model at 4-bit / 8-bit; an MoE needs its total size. The KV cache for long context comes on top">Memory 4 / 8-bit</th></tr></thead><tbody id=sp_models></tbody>
  <tfoot><tr id=sp_mtotal style="font-weight:600;border-top:2px solid #34344e"></tr></tfoot></table>
  <details class=sect><summary class=sectitle>Local models by consumer (both gateways)</summary>
  <table class=ctbl><thead><tr><th>Gateway</th><th>Key</th><th>Model</th><th>Tokens in / out</th><th>Requests</th></tr></thead><tbody id=sp_consumers></tbody></table>
  </details>
  <p class=sec>Every number covers the same completed UTC days; only "Today so far" is live. Sources: OpenRouter (every key: prod, dev, evals, fleets; billed), Direct (calls the mini LiteLLM sent straight to DeepSeek, Qwen, Z or Kimi, read from its spend log; LiteLLM&#39;s own price estimate, not the vendor&#39;s bill), vLLM on the DGX (its own token counters, all callers, $0), Ollama on the DGX, X3 and MacBook (its per-request log lines, $0; the lines carry no model or key). Fleet spend is part of OpenRouter, not extra.</p>
  </div>
  <div id=sp_model style="display:none"></div>
</section>
<section class=tab id=t-hosts>
<nav class=subtabs>
  <a href="#hosts/prod" target=_self><span class="dot stale" data-dot=st_prod></span>Prod box</a><a href="#hosts/apps" target=_self><span class="dot stale" data-dot=st_apps></span>Prod apps</a><a href="#hosts/mini" target=_self><span class="dot stale" data-dot=st_mini></span>Mac mini</a><a href="#hosts/dgx" target=_self><span class="dot stale" data-dot=st_dgx></span>DGX</a><a href="#hosts/x3" target=_self><span class="dot stale" data-dot=st_x3></span>X3</a><a href="#hosts/ci-1" target=_self><span class="dot stale" data-dot=st_ci-1></span>ci-1</a><a href="#hosts/svc-1" target=_self><span class="dot stale" data-dot=st_svc-1></span>svc-1</a><a href="#hosts/delivery" target=_self><span class="dot stale" data-dot=st_delivery></span>Delivery</a>
</nav>
<div class=sub data-sub=delivery style="margin:0 0 22px">
  <h2><span class="dot stale" id=st_delivery></span><a href="$DASH_DELIVERY">Delivery &rarr;</a></h2>
  <div class=charts>
    <a class=card href="$DASH_DELIVERY"><h3>Workers up</h3><div id=dl_up>&hellip;</div></a>
    <a class=card href="$DASH_DELIVERY"><h3>Sent 24h</h3><div id=dl_sent>&hellip;</div></a>
    <a class=card href="$DASH_DELIVERY"><h3>Bounce/complaint 1h</h3><div id=dl_bounce>&hellip;</div></a>
    <a class=card href="$DASH_DELIVERY"><h3>Dead-letters 24h</h3><div id=dl_dead>&hellip;</div></a>
    <a class=card href="$DASH_DELIVERY"><h3>Pending</h3><div id=dl_pending>&hellip;</div></a>
    <a class=card href="$DASH_DELIVERY"><h3>Cursor age</h3><div id=dl_cursor>&hellip;</div></a>
  </div>

</div>
<div class=cols>
<div class="col sub" data-sub=mini>
  <h2><span class="dot stale" id=st_mini></span><a href="$DASH_MINI">Mac mini &rarr;</a></h2>
  <div id=sysrow class=sysrow>&hellip;</div>
  <div class=charts>
    <a class=card href="$DASH_MINI"><h3>CPU</h3><div id=c_cpu>&hellip;</div></a>
    <a class=card href="$DASH_MINI"><h3>CPU temp</h3><div id=c_temp>&hellip;</div></a>
    <a class=card href="$DASH_MINI"><h3>Memory</h3><div id=c_mem>&hellip;</div></a>
    <a class=card href="$DASH_MINI"><h3>Disk</h3><div id=c_disk>&hellip;</div></a>
    <a class=card href="$DASH_MINI"><h3>Disk IO</h3><div id=c_io>&hellip;</div></a>
    <a class=card href="$DASH_MINI"><h3>Network</h3><div id=c_net>&hellip;</div></a>
  </div>
  <div id=svc_mini class=svcs></div>
  <details class=sect><summary class=sectitle>Containers</summary>
  <table class=ctbl><tbody id=mctr></tbody></table>
  </details>
  <div class=dock><a href="$DASH_CAD" style=color:inherit;text-decoration:none><span id=mdocker>&hellip;</span></a></div>
  <details class=sect><summary class=sectitle id=engsum_mini>Docker disk</summary>
  <table class=ctbl><tbody id=eng_mini></tbody></table>
  </details>
  <details class=sect><summary class=sectitle>Services &amp; credentials</summary>
  <table><thead><tr><th>Service</th><th>Port</th><th>User</th><th>Password</th></tr></thead><tbody>
HDR
row "Grafana"         "$G"            "$GF_U" "$GF_P" "3000"
row "GlitchTip"       "https://glitchtip.$TS" "$GT_U" "$GT_P" "18060 (svc-1)"
row "Langfuse"        "$LF"           "$LF_U" "$LF_P" "18061 (svc-1)"
row "Umami"           "$UM"           "$UM_U" "$UM_P" "18062 (svc-1)"
row "LiteLLM"         "$LL/ui/"       "admin" "$LL_K" "4001"
row "VictoriaMetrics" "$VM/vmui"      "&mdash;" "tailnet" "8428"
row "VictoriaLogs"    "$VL"           "&mdash;" "tailnet" "9428"
row "VictoriaTraces"  "$VT"           "&mdash;" "tailnet" "10428"
row "LibreChat (evaluation, X3)"  "https://omarchy.$TS:8443" "$AE_U" "$AE_P" "8443"
row "Open WebUI (evaluation, X3)" "https://omarchy.$TS:8444" "$AE_U" "$AE_P" "8444"
row "Home Assistant"  "https://homeassistant.$TS" "own account" "&mdash;" "8123"
row "n8n"             "https://n8n.$TS" "$N8_U" "$N8_P" "18064 (svc-1)"
# infra/evh-serve: each eval project's catalog; its MCP server is the same name's /mcp
row "Fleet evals (MCP: /mcp)"    "https://fleet-evals.$TS"   "&mdash;" "tailnet" "&mdash;"
row "Podcast evals (MCP: /mcp)"  "https://podcast-evals.$TS" "&mdash;" "tailnet" "&mdash;"
row "Bake-off evals (MCP: /mcp)" "https://bakeoff-evals.$TS" "&mdash;" "tailnet" "&mdash;"
row "Robotics evals (MCP: /mcp)" "https://robotics-evals.$TS" "&mdash;" "tailnet" "&mdash;"
cat <<MID
  </tbody></table>
  </details>
</div>
<div class="col sub" data-sub=dgx>
  <h2><span class="dot stale" id=st_dgx></span><a href="$DASH_GPU">DGX &middot; dgx-llm-1 &rarr;</a></h2>
  <div id=dgxrow class=sysrow>&hellip;</div>
  <div class=charts>
    <a class=card href="$DASH_GPU"><h3>GPU temp</h3><div id=g_temp>&hellip;</div></a>
    <a class=card href="$DASH_GPU"><h3>GPU util</h3><div id=g_util>&hellip;</div></a>
    <a class=card href="$DASH_GPU"><h3>GPU power</h3><div id=g_pow>&hellip;</div></a>
    <a class=card href="$DASH_GPU"><h3>Mem temp</h3><div id=g_vram>&hellip;</div></a>
  </div>
  <div class=charts>
    <a class=card href="$DASH_DGXHOST"><h3>Host CPU</h3><div id=d_cpu>&hellip;</div></a>
    <a class=card href="$DASH_DGXHOST"><h3>Unified mem</h3><div id=d_mem>&hellip;</div></a>
    <a class=card href="$DASH_DGXHOST"><h3>Host disk</h3><div id=d_disk>&hellip;</div></a>
    <a class=card href="$DASH_DGXHOST"><h3>Disk IO</h3><div id=d_io>&hellip;</div></a>
    <a class=card href="$DASH_DGXHOST"><h3>Network</h3><div id=d_net>&hellip;</div></a>
  </div>
  <div id=svc_dgx class=svcs></div>
  <details class=sect><summary class=sectitle>Containers</summary>
  <table class=ctbl><tbody id=dgxctr></tbody></table>
  </details>
  <div class=dock><a href="$DASH_CAD" style=color:inherit;text-decoration:none><span id=ddocker>&hellip;</span></a></div>
  <details class=sect><summary class=sectitle id=engsum_dgx>Docker disk</summary>
  <table class=ctbl><tbody id=eng_dgx></tbody></table>
  </details>
  <details class=sect><summary class=sectitle>Services</summary>
  <table><thead><tr><th>Service</th><th>Port</th><th>Role</th></tr></thead><tbody>
MID
dsvc "ollama"         "11434" "LLM inference" "$DASH_DGX"
dsvc "speaches"       "8000"  "transcription" "$DASH_DGX"
dsvc "diarization"    "8001"  "speaker split" "$DASH_DGX"
dsvc "moss"           "8004"  "transcription" "$DASH_DGX"
dsvc "llama-vision"   "8006"  "image reader"  "$DASH_DGX"
dsvc "cadvisor"       "8080"  "containers"    "$DASH_CAD"
dsvc "dcgm"           "9400"  "GPU exporter"  "$DASH_GPU"
cat <<MID2
  </tbody></table>
  </details>
</div>
<div class="col sub" data-sub=x3>
  <h2><span class="dot stale" id=st_x3></span><a href="$DASH_X3">X3 &middot; omarchy (GMKtec EVO-X3) &rarr;</a></h2>
  <div id=x3row class=sysrow>&hellip;</div>
  <div class=charts>
    <a class=card href="$DASH_X3"><h3>CPU</h3><div id=x_cpu>&hellip;</div></a>
    <a class=card href="$DASH_X3"><h3>Memory</h3><div id=x_mem>&hellip;</div></a>
    <a class=card href="$DASH_X3"><h3>GPU busy</h3><div id=x_gpu>&hellip;</div></a>
    <a class=card href="$DASH_X3"><h3>GPU memory</h3><div id=x_gtt>&hellip;</div></a>
  </div>
  <div class=charts>
    <a class=card href="$DASH_X3"><h3>Disk</h3><div id=x_disk>&hellip;</div></a>
    <a class=card href="$DASH_X3"><h3>Disk IO</h3><div id=x_io>&hellip;</div></a>
    <a class=card href="$DASH_X3"><h3>Network</h3><div id=x_net>&hellip;</div></a>
  </div>
  <div id=svc_x3 class=svcs></div>
  <details class=sect><summary class=sectitle id=engsum_x3>Docker disk</summary>
  <table class=ctbl><tbody id=eng_x3></tbody></table>
  </details>
  <p class=sec>The operator's workstation; runs no models since 2026-12-07 (its GPU failed; Chat's assistant and the image reader moved to the DGX). Containers and unit health come from <code>infra/x3/x3-host.sh</code> (a user timer, every minute); no cAdvisor here, so the cards show state and uptime, not memory or CPU.</p>
</div>
<div class="col sub" data-sub=ci-1>
  <h2><span class="dot stale" id=st_ci-1></span><a href="$DASH_CI1">ci-1 &middot; CI runners (Ubuntu) &rarr;</a></h2>
  <div id=ci1row class=sysrow>&hellip;</div>
  <div class=charts>
    <a class=card href="$DASH_CI1"><h3>CPU</h3><div id=ci1_cpu>&hellip;</div></a>
    <a class=card href="$DASH_CI1"><h3>Memory</h3><div id=ci1_mem>&hellip;</div></a>
    <a class=card href="$DASH_CI1"><h3>Disk</h3><div id=ci1_disk>&hellip;</div></a>
  </div>
  <div class=charts>
    <a class=card href="$DASH_CI1"><h3>Disk IO</h3><div id=ci1_io>&hellip;</div></a>
    <a class=card href="$DASH_CI1"><h3>Network</h3><div id=ci1_net>&hellip;</div></a>
  </div>
  <div id=svc_ci-1 class=svcs></div>
  <p class=sec>The second CI box: 16 self-hosted GitHub Actions runners (<code>ci-1-&lt;repo&gt;-&lt;n&gt;</code>), no GPU and no models. Unit health comes from the box's own pusher (<code>service_up{box="ci-1"}</code>); the runners and their job slots are on the CI tab.</p>
</div>
<div class="col sub" data-sub=svc-1>
  <h2><span class="dot stale" id=st_svc-1></span><a href="$DASH_SVC1">svc-1 &middot; services (Ubuntu) &rarr;</a></h2>
  <div id=svc1row class=sysrow>&hellip;</div>
  <div class=charts>
    <a class=card href="$DASH_SVC1"><h3>CPU</h3><div id=svc1_cpu>&hellip;</div></a>
    <a class=card href="$DASH_SVC1"><h3>Memory</h3><div id=svc1_mem>&hellip;</div></a>
    <a class=card href="$DASH_SVC1"><h3>Disk</h3><div id=svc1_disk>&hellip;</div></a>
  </div>
  <div class=charts>
    <a class=card href="$DASH_SVC1"><h3>Disk IO</h3><div id=svc1_io>&hellip;</div></a>
    <a class=card href="$DASH_SVC1"><h3>Network</h3><div id=svc1_net>&hellip;</div></a>
  </div>
  <div id=svc_svc-1 class=svcs></div>
  <h3 class=sectitle>Close Listening stage</h3>
  <p class=ln id=stage_jobs>&hellip;</p>
  <table><thead><tr><th>Service</th><th>Role</th></tr></thead><tbody>
$(ssvc "learning app"    "https://stage-cl.$TS"         "the player app, as users see it")
$(ssvc "operator site"   "https://stage-cl-ops.$TS"     "read-only operator site")
$(ssvc "control"         "https://stage-cl-control.$TS" "control workbench")
$(ssvc "player MCP"      "https://stage-cl-mcp.$TS"     "assistant tools on the stage corpus")
$(ssvc "player obs MCP"  "https://stage-cl-obs.$TS"     "observability tools on the stage")
  </tbody></table>
  <h3 class=sectitle>fintel stage</h3>
  <p class=ln id=stage_jobs_fintel>&hellip;</p>
  <table><thead><tr><th>Service</th><th>Role</th></tr></thead><tbody>
$(ssvc "web app"         "https://stage-fintel.$TS"     "fintel V1 on the stage, for the operator (tailnet only)")
  </tbody></table>
  <h3 class=sectitle>Bathys stage</h3>
  <p class=ln id=stage_jobs_bathys>&hellip;</p>
  <table><thead><tr><th>Service</th><th>Role</th></tr></thead><tbody>
$(ssvc "website"         "https://stage-bathys.$TS"     "Bathys v1 on the stage (tailnet only)")
  </tbody></table>
  <p class=sec>The services box (ADR-0016): the homelab's services, moved here off the Mac mini, and Outpost's apps from the X3. No GPU and no models. Unit health comes from the box's own pusher (<code>service_up{box="svc-1"}</code>).</p>
</div>
<div class="col sub" data-sub=apps>
  <h2><span class="dot stale" id=st_apps></span><a href="$DASH_APPS">Production &middot; the app boxes &rarr;</a></h2>
  <table><thead><tr><th>Box</th><th>For</th><th>Collector</th><th>Load</th><th>CPU</th><th>Memory</th><th>Disk free</th><th>Swap used</th><th>Containers</th><th>Up</th></tr></thead><tbody id=apps_rows></tbody></table>
  <h3 class=sectitle>prod-apps-1 &middot; Bathys</h3>
  <div id=svc_prod-apps-1 class=svcs></div>
  <h3 class=sectitle>prod-apps-2 &middot; orrery and the websites</h3>
  <div id=svc_prod-apps-2 class=svcs></div>
  <h3 class=sectitle>prod-apps-3 &middot; fintel</h3>
  <div id=svc_prod-apps-3 class=svcs></div>
  <p class=sec>Three Hetzner ARM boxes beside prod-podcast (chipi/infra IADR-012): prod-apps-1 Bathys (nbg1), prod-apps-2 orrery and the websites (fsn1), prod-apps-3 fintel (hel1). The websites run on prod-apps-2 and Bathys on prod-apps-1 (both since 2027-01-01); fintel is still to come. Each box's Alloy and cAdvisor (compose project apps-observability) push host metrics, container metrics and the journal with <code>instance=prod-apps-N</code>, <code>environment=prod</code>. A box's name opens its host board. The lamp is the worst of the three collectors.</p>
</div>
<div class="col sub" data-sub=prod>
  <h2><span class="dot stale" id=st_prod></span><a href="$DASH_PROD">Production &middot; prod-podcast &rarr;</a></h2>
  <div id=prodrow class=sysrow>&hellip;</div>
  <div class=charts>
    <a class=card href="$DASH_PROD"><h3>CPU</h3><div id=p_cpu>&hellip;</div></a>
    <a class=card href="$DASH_PROD"><h3>Memory</h3><div id=p_mem>&hellip;</div></a>
    <a class=card href="$DASH_PROD"><h3>Disk</h3><div id=p_disk>&hellip;</div></a>
    <a class=card href="$DASH_PROD"><h3>Disk IO</h3><div id=p_io>&hellip;</div></a>
    <a class=card href="$DASH_PROD"><h3>Network</h3><div id=p_net>&hellip;</div></a>
  </div>
  <div id=svc_prod class=svcs></div>
  <details class=sect><summary class=sectitle>Containers</summary>
  <table class=ctbl><tbody id=pctr></tbody></table>
  </details>
  <details class=sect><summary class=sectitle>Database statements (24h)</summary>
  <table class=ctbl><thead><tr><th>Role</th><th>Statement</th><th>Calls</th><th>Total</th><th>Mean</th></tr></thead><tbody id=pgtop></tbody></table>
  <p class=sec>The apps' slowest statements on the prod Postgres by total time, from pg_stat_statements; the exporter's own (role monitor) are summed on the last line. The exporter sends a query id, never the statement text (<code>include_query</code> is off in chipi/infra's postgres compose), so a row names the role and the id: find the text with <code>select query from pg_stat_statements where queryid = &hellip;</code>.</p>
  </details>
  <div class=dock><a href="$DASH_PCON" style=color:inherit;text-decoration:none><span id=pdocker>&hellip;</span></a></div>
  <details class=sect><summary class=sectitle>Services</summary>
  <table><thead><tr><th>Service</th><th>Board</th><th>Role</th></tr></thead><tbody>
MID2
dsvc "podcast operator" "ops" "operator API + viewer"  "$DASH_OPER"
dsvc "podcast player"   "app" "consumer player (public)" "$DASH_PLAYER"
dsvc "edge / security"  "443" "shared Caddy + fail2ban" "$DASH_PEDGE"
dsvc "containers"       "cA"  "cAdvisor"               "$DASH_PCON"
cat <<MID3
  </tbody></table>
  </details>
</div>
</div>
<p class=sec id=fresh></p>
</section>
MID3
UMAMI_SITES=$(${HUB_DOCKER:-docker} exec umami-db psql -U umami -d umami -At -F '|' \
  -c "select domain, website_id from website where deleted_at is null and domain <> 'localhost'" 2>/dev/null \
  | awk -F'|' 'NF==2{printf "%s[\"%s\",\"%s\"]", (n++?",":""), $1, $2}')
# The operator's own Umami ids (the Player's distinct_id), for the Projects tab's "Beta users": a
# mini-local file, because this repo is public. Only well-formed uuids reach the page.
OP_IDS=$(get ~/homelab-hub.env HUB_OPERATOR_UMAMI_IDS | tr ',' '\n' \
  | grep -E '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' | awk '{printf "%s\"%s\"", (n++?",":""), $0}')
# The gateway's direct-provider models (model as LiteLLM logs it -> vendor), from the mini LiteLLM's own config:
# an alias whose api_base is a vendor's API (or a native deepseek/ moonshot/ dashscope/ zai/ model) is paid to
# that vendor, not OpenRouter and not local. The Spend tab reads these rows from the gateway's spend log.
DIRECT_MODELS=$(awk '
  /^  - model_name:/ { m = "" }
  /^      model:/ { m = $2; v = ""
    if (m ~ /^deepseek\//) v = "deepseek"; else if (m ~ /^moonshot\//) v = "moonshotai"
    else if (m ~ /^dashscope\//) v = "qwen"; else if (m ~ /^zai\//) v = "z-ai"
    if (v != "" && !(m in seen)) { seen[m] = 1; printf "%s\"%s\":\"%s\"", (n++ ? "," : ""), m, v } }
  /^      api_base:/ { v = ""
    if ($2 ~ /deepseek\.com/) v = "deepseek"; else if ($2 ~ /moonshot\.(ai|cn)/) v = "moonshotai"
    else if ($2 ~ /z\.ai|bigmodel\.cn/) v = "z-ai"; else if ($2 ~ /aliyuncs\.com|dashscope/) v = "qwen"
    if (v != "" && m != "" && !(m in seen)) { seen[m] = 1; printf "%s\"%s\":\"%s\"", (n++ ? "," : ""), m, v } }
' "$REPO/litellm/config.yaml" 2>/dev/null)
cat <<TOK
<script>const GTOK="$GF_VIEW";const UMAMI_SITES=[${UMAMI_SITES}];const HUB_OPERATOR_IDS=[${OP_IDS}];const DIRECTMODELS={${DIRECT_MODELS}};</script>
TOK
# the status semantics (hub-status.js), shared with the status.json job on the mini
echo '<script>'; cat "$(cd "$(dirname "$0")" && pwd)/hub-status.js"; echo '</script>'
# the Projects tab (hub-project.js), tested by test_project.js
echo '<script>'; cat "$(cd "$(dirname "$0")" && pwd)/hub-project.js"; echo '</script>'
# the service levels (hub-slo.js), tested by test_slo.js; the page reads the status job's slo.json
echo '<script>'; cat "$(cd "$(dirname "$0")" && pwd)/hub-slo.js"; echo '</script>'
# the CI tab (hub-ci.js), tested by test_ci.js; the page reads the CI job's ci.json
echo '<script>'; cat "$(cd "$(dirname "$0")" && pwd)/hub-ci.js"; echo '</script>'
# the Docker disk tables (hub-engines.js), tested by test_engines.js; the page queries VictoriaMetrics for them
echo '<script>'; cat "$(cd "$(dirname "$0")" && pwd)/hub-engines.js"; echo '</script>'
# the operator's dated reminders (reminders.json): in the page as it was when generated
echo '<script>const REMINDERS='; cat "$(cd "$(dirname "$0")/.." && pwd)/config/reminders.json"; echo ';</script>'
cat <<'SCRIPT'
<script>
const W=260,H=40,TS='tail6d0ed4.ts.net',G='https://grafana.'+TS;
// Service LINK targets = per-service caddy-tailscale nodes (real certs). The
// metric/alert FETCHES below stay same-origin (/vm/, /grafana/) — nginx proxies
// those to the backends; they must NOT become cross-origin (CORS).
const MINILINK={grafana:G,glitchtip:'https://glitchtip.'+TS,langfuse:'https://langfuse.'+TS,umami:'https://umami.'+TS,litellm:'https://litellm.'+TS+'/ui/',victoriametrics:'https://vm.'+TS+'/vmui',victorialogs:'https://vlogs.'+TS,victoriatraces:'https://vtraces.'+TS,n8n:'https://n8n.'+TS};
const DGXDASH=G+'/d/dgx-services/dgx-e28094-services';
const X3DASH=G+'/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node=x3';
const CI1DASH=G+'/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node=ci-1';
const SVC1DASH=G+'/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node=svc-1';
async function q(query){try{const j=await(await fetch('/vm/api/v1/query?query='+encodeURIComponent(query))).json();return j.data.result;}catch(e){return[];}}
const g1=async m=>{const r=await q(m);return r.length?r[0].value:null;};
// hub-status.js's sources in the browser: the same-origin VictoriaMetrics proxy, Grafana's alertmanager
// with the viewer token. Long subqueries (24h / 7d / 30d of 1-minute steps) are cached for 5 minutes.
const HSC={};
const HS={q:async e=>{if(!/\[(24h|7d|30d):1m\]/.test(e))return q(e);const c=HSC[e];if(c&&Date.now()-c.t<300000)return c.v;const v=await q(e);HSC[e]={t:Date.now(),v};return v;},
  alerts:async()=>{const r=await fetch('/grafana/api/alertmanager/grafana/api/v2/alerts',{headers:{Authorization:'Bearer '+GTOK}});if(!r.ok)throw new Error('alertmanager '+r.status);return r.json();},
  get now(){return Date.now()/1000;}};
async function draw(id,qq,fmt,max){
  const e=Math.floor(Date.now()/1000),s=e-3600;
  let j;try{j=await(await fetch('/vm/api/v1/query_range?query='+encodeURIComponent(qq)+'&start='+s+'&end='+e+'&step=60')).json();}catch(x){return;}
  const vs=((j.data.result[0]||{}).values||[]).map(p=>+p[1]);const el=document.getElementById(id);if(!el)return;
  if(!vs.length){el.innerHTML='<div class=cv>&mdash;</div>';return;}
  const mx=max||Math.max.apply(0,vs)*1.15||1;
  const pts=vs.map((y,i)=>((i/(vs.length-1))*W).toFixed(1)+','+(H-(y/mx)*H).toFixed(1)).join(' ');
  el.innerHTML='<div class=cv>'+fmt(vs[vs.length-1])+'</div><svg viewBox="0 0 '+W+' '+H+'" preserveAspectRatio=none class=spark><polyline points="'+pts+'"/></svg>';
}
function fmtUp(s){s=+s;const d=Math.floor(s/86400),h=Math.floor(s%86400/3600),m=Math.floor(s%3600/60);return d?d+'d '+h+'h':(h?h+'h '+m+'m':m+'m');}
// Docker disk per box (hub-engines.js draws; engine-df.py measures hourly, so the reads look back 3 h, the prunes 10 d)
async function engines(box){
  const L='{box="'+box+'"}',lb=x=>'last_over_time('+x+'[3h])';
  const [bytes,reclaim,count,measured,pruned,freed]=await Promise.all([q(lb('docker_engine_bytes'+L)),q(lb('docker_engine_reclaimable_bytes'+L)),q(lb('docker_engine_count'+L)),q(lb('docker_engine_measured_timestamp'+L)),q('last_over_time(homelab_maintenance_last_run_timestamp[10d])'),q('last_over_time(docker_prune_reclaimed_bytes'+L+'[10d])')]);
  const m=HubEngines.model({bytes,reclaim,count,measured,pruned,freed},box,Date.now()/1000);
  const tb=document.getElementById('eng_'+box),sm=document.getElementById('engsum_'+box);
  if(tb)tb.innerHTML=HubEngines.rows(m);if(sm)sm.innerHTML=HubEngines.summary(m);
}
async function ctable(elId,box,cpuq,memq){
  const rows=await q('container_uptime_seconds{box=\"'+box+'\"}');
  const el=document.getElementById(elId);if(!el)return;
  const col={running:'#3fb950',restarting:'#d29922',created:'#d29922',paused:'#d29922',exited:'#f85149',dead:'#f85149'};
  if(!rows.length){el.innerHTML='<tr><td class=muted colspan='+(cpuq?6:4)+'>no data</td></tr>';return;}
  const cpuM={},memM={};
  if(cpuq){(await q(cpuq)).forEach(s=>cpuM[s.metric.name]=+s.value[1]);(await q(memq)).forEach(s=>memM[s.metric.name]=+s.value[1]);}
  el.innerHTML=rows.sort((a,b)=>{const A=(a.metric.app||'')+'/'+a.metric.name,B=(b.metric.app||'')+'/'+b.metric.name;return A<B?-1:1;}).map(s=>{const m=s.metric;let c,up;if(m.state=='running'){if(m.health=='unhealthy'){c='#d29922';up='unhealthy';}else if(m.health=='starting'){c='#d29922';up='starting';}else{c='#3fb950';up=fmtUp(s.value[1]);}}else if(m.state=='exited'){if(m.exit_code=='0'){c='#7a7a8c';up='done';}else{c='#f85149';up='exit '+m.exit_code;}}else{c=col[m.state]||'#7a7a8c';up=m.state;}var cv=cpuq?cpuM[m.name]:null,mv=cpuq?memM[m.name]:null,res=cpuq?('<td class=u>'+(cv!=null?cv.toFixed(0)+'%':'&mdash;')+'</td><td class=u>'+(mv!=null?(mv/1048576).toFixed(0)+' MB':'&mdash;')+'</td>'):'';return '<tr><td>'+m.name+'</td><td><span class=dot style=\"background:'+c+'\"></span></td><td class=u>'+up+'</td>'+res+'<td>'+(m.port?'<code>'+m.port+'</code>':'&mdash;')+'</td></tr>';}).join('');
}
async function mini(){
  draw('c_cpu','mini_cpu_used_percent',x=>x.toFixed(0)+'%',100);
  draw('c_temp','mini_cpu_temp_celsius',x=>x.toFixed(0)+'&deg;C',100);
  {const mt=await g1('mini_mem_total_bytes'),gb=mt?(+mt[1]/1073741824).toFixed(0):'?';
   draw('c_mem','mini_mem_used_percent',x=>x.toFixed(0)+'% <span class=muted>/ '+gb+' GB</span>',100);}
  {const pf=await g1('100*node_filesystem_avail_bytes{instance="homelab",mountpoint="/System/Volumes/Data"}/node_filesystem_size_bytes{instance="homelab",mountpoint="/System/Volumes/Data"}');
   draw('c_disk','mini_disk_free_bytes',x=>(x/1073741824).toFixed(0)+' GB'+(pf?' <span class=muted>'+(+pf[1]).toFixed(0)+'% free</span>':''));}
  draw('c_io','mini_disk_io_bytes_per_sec',x=>(x/1048576).toFixed(1)+' MB/s');
  draw('c_net','sum(rate(node_network_receive_bytes_total{instance=\"homelab\"}[2m]))+sum(rate(node_network_transmit_bytes_total{instance=\"homelab\"}[2m]))',x=>(x/1048576).toFixed(1)+' MB/s');
  const L=x=>x?(+x[1]).toFixed(2):'&mdash;';
  const l1=await g1('mini_load1'),l5=await g1('mini_load5'),l15=await g1('mini_load15'),sw=await g1('mini_swap_used_bytes'),up=await g1('mini_uptime_seconds');
  const sr=document.getElementById('sysrow');if(sr)sr.innerHTML='Load <b>'+L(l1)+' / '+L(l5)+' / '+L(l15)+'</b> &middot; Swap <b>'+(sw?((+sw[1])/1048576).toFixed(0)+' MB':'&mdash;')+'</b> &middot; Up <b>'+(up?fmtUp(up[1]):'&mdash;')+'</b>';
  const run=await g1('mini_docker_running'),tot=await g1('mini_docker_total'),rst=await g1('mini_docker_restarting'),unh=await g1('mini_docker_unhealthy');
  const md=document.getElementById('mdocker');if(md&&run)md.innerHTML='<b>'+run[1]+'/'+tot[1]+'</b> running'+(rst&&+rst[1]?' &middot; <span style=color:#f85149>'+rst[1]+' restarting</span>':'')+(unh&&+unh[1]?' &middot; <span style=color:#f85149>'+unh[1]+' unhealthy</span>':'');
  ctable('mctr','mini','sum by (name) (rate(mini_container_cpu_seconds_total[5m]))*100','mini_container_mem_bytes');
  engines('mini');
}
async function dgx(){
  draw('g_temp','DCGM_FI_DEV_GPU_TEMP',x=>x.toFixed(0)+'&deg;C');
  draw('g_util','DCGM_FI_DEV_GPU_UTIL',x=>x.toFixed(0)+'%',100);
  draw('g_pow','DCGM_FI_DEV_POWER_USAGE',x=>x.toFixed(0)+' W');
  draw('g_vram','DCGM_FI_DEV_MEMORY_TEMP',x=>x.toFixed(0)+'&deg;C');
  const D='{instance="dgx-llm-1"}';
  draw('d_cpu','100-avg(rate(node_cpu_seconds_total{instance="dgx-llm-1",mode="idle"}[5m]))*100',x=>x.toFixed(0)+'%',100);
  {const mt=await g1('node_memory_MemTotal_bytes'+D),gb=mt?(+mt[1]/1073741824).toFixed(0):'?';
   draw('d_mem','100-node_memory_MemAvailable_bytes'+D+'/node_memory_MemTotal_bytes'+D+'*100',x=>x.toFixed(0)+'% <span class=muted>/ '+gb+' GB</span>',100);}
  {const pu=await g1('100*(1-node_filesystem_avail_bytes{instance="dgx-llm-1",mountpoint="/"}/node_filesystem_size_bytes{instance="dgx-llm-1",mountpoint="/"})');
   draw('d_disk','node_filesystem_avail_bytes{instance="dgx-llm-1",mountpoint="/"}',x=>(x/1073741824).toFixed(0)+' GB'+(pu?' <span class=muted>'+(+pu[1]).toFixed(0)+'% used</span>':''));}
  draw('d_io','sum(rate(node_disk_read_bytes_total'+D+'[2m]))+sum(rate(node_disk_written_bytes_total'+D+'[2m]))',x=>(x/1048576).toFixed(2)+' MB/s');
  draw('d_net','sum(rate(node_network_receive_bytes_total'+D+'[2m]))+sum(rate(node_network_transmit_bytes_total'+D+'[2m]))',x=>(x/1048576).toFixed(2)+' MB/s');
  const clk=await g1('DCGM_FI_DEV_SM_CLOCK'),mbw=await g1('DCGM_FI_DEV_MEM_COPY_UTIL');
  const L=x=>x?(+x[1]).toFixed(2):'&mdash;';
  const l1=await g1('node_load1'+D),l5=await g1('node_load5'+D),l15=await g1('node_load15'+D),up=await g1('node_time_seconds'+D+'-node_boot_time_seconds'+D);
  const dr=document.getElementById('dgxrow');if(dr)dr.innerHTML='Clock <b>'+(clk?(+clk[1]).toFixed(0)+' MHz':'&mdash;')+'</b> &middot; Mem-BW <b>'+(mbw?(+mbw[1]).toFixed(0)+'%':'&mdash;')+'</b> &middot; Load <b>'+L(l1)+' / '+L(l5)+' / '+L(l15)+'</b> &middot; Up <b>'+(up?fmtUp(up[1]):'&mdash;')+'</b>';
  // container_last_seen counts every cgroup cadvisor sees (system slices too) and id="/" is the
  // whole host, so both read the inventory / named containers instead (62-77 "containers" vs 12).
  const dr1=await g1('count(container_uptime_seconds{box="dgx",state="running"})'),dt1=await g1('count(container_uptime_seconds{box="dgx"})');
  const mem=await g1('sum(container_memory_working_set_bytes{instance="dgx-llm-1",name!=""})');
  const dd=document.getElementById('ddocker');if(dd)dd.innerHTML='<b>'+(dr1?dr1[1]:'0')+'/'+(dt1?dt1[1]:'&mdash;')+'</b> running &middot; <b>'+(mem?(+mem[1]/1e9).toFixed(1)+' GB':'&mdash;')+'</b> in containers';
  ctable('dgxctr','dgx');
  engines('dgx');
}
async function x3(){
  const X='{instance="x3"}',L=x=>x?(+x[1]).toFixed(2):'&mdash;',GB=v=>(v/1073741824).toFixed(0)+' GB';
  draw('x_cpu','100-avg(rate(node_cpu_seconds_total{instance="x3",mode="idle"}[5m]))*100',x=>x.toFixed(0)+'%',100);
  {const mt=await g1('node_memory_MemTotal_bytes'+X),gb=mt?GB(+mt[1]):'?';
   draw('x_mem','100-node_memory_MemAvailable_bytes'+X+'/node_memory_MemTotal_bytes'+X+'*100',x=>x.toFixed(0)+'% <span class=muted>/ '+gb+'</span>',100);}
  draw('x_gpu','max(node_drm_gpu_busy_percent'+X+')',x=>x.toFixed(0)+'%',100);
  {const gs=await g1('max(node_drm_memory_gtt_size_bytes'+X+')');
   draw('x_gtt','max(node_drm_memory_gtt_used_bytes'+X+')',x=>(x/1073741824).toFixed(1)+' GB'+(gs?' <span class=muted>/ '+GB(+gs[1])+'</span>':''));}
  {const pu=await g1('100*(1-node_filesystem_avail_bytes{instance="x3",mountpoint="/"}/node_filesystem_size_bytes{instance="x3",mountpoint="/"})');
   draw('x_disk','node_filesystem_avail_bytes{instance="x3",mountpoint="/"}',x=>GB(x)+(pu?' <span class=muted>'+(+pu[1]).toFixed(0)+'% used</span>':''));}
  draw('x_io','sum(rate(node_disk_read_bytes_total'+X+'[2m]))+sum(rate(node_disk_written_bytes_total'+X+'[2m]))',x=>(x/1048576).toFixed(1)+' MB/s');
  draw('x_net','sum(rate(node_network_receive_bytes_total'+X+'[2m]))+sum(rate(node_network_transmit_bytes_total'+X+'[2m]))',x=>(x/1048576).toFixed(2)+' MB/s');
  const l1=await g1('node_load1'+X),l5=await g1('node_load5'+X),l15=await g1('node_load15'+X);
  const sw=await g1('node_memory_SwapTotal_bytes'+X+'-node_memory_SwapFree_bytes'+X),ps=await g1('rate(node_pressure_memory_waiting_seconds_total'+X+'[5m])*100');
  const up=await g1('node_time_seconds'+X+'-node_boot_time_seconds'+X);
  const r=document.getElementById('x3row');if(r)r.innerHTML='Load <b>'+L(l1)+' / '+L(l5)+' / '+L(l15)+'</b> &middot; Swap used <b>'+(sw?GB(+sw[1]):'&mdash;')+'</b> &middot; Memory pressure <b>'+(ps?(+ps[1]).toFixed(1)+'%':'&mdash;')+'</b> &middot; Up <b>'+(up?fmtUp(up[1]):'&mdash;')+'</b>';
  engines('x3');
}
async function ci1(){
  const X='{instance="ci-1"}',L=x=>x?(+x[1]).toFixed(2):'&mdash;',GB=v=>(v/1073741824).toFixed(0)+' GB';
  draw('ci1_cpu','100-avg(rate(node_cpu_seconds_total{instance="ci-1",mode="idle"}[5m]))*100',x=>x.toFixed(0)+'%',100);
  {const mt=await g1('node_memory_MemTotal_bytes'+X),gb=mt?GB(+mt[1]):'?';
   draw('ci1_mem','100-node_memory_MemAvailable_bytes'+X+'/node_memory_MemTotal_bytes'+X+'*100',x=>x.toFixed(0)+'% <span class=muted>/ '+gb+'</span>',100);}
  {const pu=await g1('100*(1-node_filesystem_avail_bytes{instance="ci-1",mountpoint="/"}/node_filesystem_size_bytes{instance="ci-1",mountpoint="/"})');
   draw('ci1_disk','node_filesystem_avail_bytes{instance="ci-1",mountpoint="/"}',x=>GB(x)+(pu?' <span class=muted>'+(+pu[1]).toFixed(0)+'% used</span>':''));}
  draw('ci1_io','sum(rate(node_disk_read_bytes_total'+X+'[2m]))+sum(rate(node_disk_written_bytes_total'+X+'[2m]))',x=>(x/1048576).toFixed(1)+' MB/s');
  draw('ci1_net','sum(rate(node_network_receive_bytes_total'+X+'[2m]))+sum(rate(node_network_transmit_bytes_total'+X+'[2m]))',x=>(x/1048576).toFixed(2)+' MB/s');
  const l1=await g1('node_load1'+X),l5=await g1('node_load5'+X),l15=await g1('node_load15'+X);
  const sw=await g1('node_memory_SwapTotal_bytes'+X+'-node_memory_SwapFree_bytes'+X),ps=await g1('rate(node_pressure_memory_waiting_seconds_total'+X+'[5m])*100');
  const up=await g1('node_time_seconds'+X+'-node_boot_time_seconds'+X);
  const r=document.getElementById('ci1row');if(r)r.innerHTML='Load <b>'+L(l1)+' / '+L(l5)+' / '+L(l15)+'</b> &middot; Swap used <b>'+(sw?GB(+sw[1]):'&mdash;')+'</b> &middot; Memory pressure <b>'+(ps?(+ps[1]).toFixed(1)+'%':'&mdash;')+'</b> &middot; Up <b>'+(up?fmtUp(up[1]):'&mdash;')+'</b>';
}
async function svc1(){
  const X='{instance="svc-1"}',L=x=>x?(+x[1]).toFixed(2):'&mdash;',GB=v=>(v/1073741824).toFixed(0)+' GB';
  draw('svc1_cpu','100-avg(rate(node_cpu_seconds_total{instance="svc-1",mode="idle"}[5m]))*100',x=>x.toFixed(0)+'%',100);
  {const mt=await g1('node_memory_MemTotal_bytes'+X),gb=mt?GB(+mt[1]):'?';
   draw('svc1_mem','100-node_memory_MemAvailable_bytes'+X+'/node_memory_MemTotal_bytes'+X+'*100',x=>x.toFixed(0)+'% <span class=muted>/ '+gb+'</span>',100);}
  {const pu=await g1('100*(1-node_filesystem_avail_bytes{instance="svc-1",mountpoint="/"}/node_filesystem_size_bytes{instance="svc-1",mountpoint="/"})');
   draw('svc1_disk','node_filesystem_avail_bytes{instance="svc-1",mountpoint="/"}',x=>GB(x)+(pu?' <span class=muted>'+(+pu[1]).toFixed(0)+'% used</span>':''));}
  draw('svc1_io','sum(rate(node_disk_read_bytes_total'+X+'[2m]))+sum(rate(node_disk_written_bytes_total'+X+'[2m]))',x=>(x/1048576).toFixed(1)+' MB/s');
  draw('svc1_net','sum(rate(node_network_receive_bytes_total'+X+'[2m]))+sum(rate(node_network_transmit_bytes_total'+X+'[2m]))',x=>(x/1048576).toFixed(2)+' MB/s');
  const l1=await g1('node_load1'+X),l5=await g1('node_load5'+X),l15=await g1('node_load15'+X);
  const sw=await g1('node_memory_SwapTotal_bytes'+X+'-node_memory_SwapFree_bytes'+X),ps=await g1('rate(node_pressure_memory_waiting_seconds_total'+X+'[5m])*100');
  const up=await g1('node_time_seconds'+X+'-node_boot_time_seconds'+X);
  // the stage's scrape jobs (ADR-0017): one lamp each, grey when the job has no series
  {const sj=document.getElementById('stage_jobs');if(sj){const up={};(await q('max by (job) (last_over_time(up{environment="stage",instance="stage-cl"}[3m]))')).forEach(r=>up[r.metric.job]=+r.value[1]);
   sj.innerHTML=['api','player_mcp','player_obs','postgres','alloy'].map(j=>'<span class="dot '+(up[j]==null?'stale':(up[j]===1?'up':'down'))+'"></span>'+j).join(' &nbsp; ');}}
  // fintel's and Bathys's stages: their jobs are their own to name, so one lamp per job it has; none yet reads as "no targets yet"
  for(const [el,inst] of [['stage_jobs_fintel','stage-fintel'],['stage_jobs_bathys','stage-bathys']]){const sf=document.getElementById(el);if(sf){const rs=await q('max by (job) (last_over_time(up{instance="'+inst+'"}[3m]))');
   sf.innerHTML=rs.length?rs.map(r=>'<span class="dot '+(+r.value[1]===1?'up':'down')+'"></span>'+r.metric.job).join(' &nbsp; '):'<span class="dot stale"></span>no scrape targets yet';}}
  const r=document.getElementById('svc1row');if(r)r.innerHTML='Load <b>'+L(l1)+' / '+L(l5)+' / '+L(l15)+'</b> &middot; Swap used <b>'+(sw?GB(+sw[1]):'&mdash;')+'</b> &middot; Memory pressure <b>'+(ps?(+ps[1]).toFixed(1)+'%':'&mdash;')+'</b> &middot; Up <b>'+(up?fmtUp(up[1]):'&mdash;')+'</b>';
}
async function apps(){
  // the prod app boxes: one row each from its node and cAdvisor metrics; the collector lamp comes from HubStatus.boxes in fresh()
  const GB=v=>(v/1073741824).toFixed(1)+' GB',FOR={'prod-apps-1':'Bathys','prod-apps-2':'orrery, websites','prod-apps-3':'fintel'};
  const B=await HubStatus.boxes(HS),rows=[];
  for(const b of HubStatus.APP_BOXES){
    const X='{instance="'+b+'"}',v=async e=>{const r=await g1(e);return r?+r[1]:null;};
    const l1=await v('node_load1'+X),ncpu=await v('count(node_cpu_seconds_total{instance="'+b+'",mode="idle"})');
    const cpu=await v('100-avg(rate(node_cpu_seconds_total{instance="'+b+'",mode="idle"}[5m]))*100');
    const mt=await v('node_memory_MemTotal_bytes'+X),ma=await v('node_memory_MemAvailable_bytes'+X);
    const df=await v('node_filesystem_avail_bytes{instance="'+b+'",mountpoint="/"}'),ds=await v('node_filesystem_size_bytes{instance="'+b+'",mountpoint="/"}');
    const sw=await v('node_memory_SwapTotal_bytes'+X+'-node_memory_SwapFree_bytes'+X),up=await v('node_time_seconds'+X+'-node_boot_time_seconds'+X);
    const ctr=await v('count(container_last_seen{instance="'+b+'",name!=""})'),bx=B[b]||{};
    const dash=G+'/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node='+b,d='&mdash;';
    rows.push('<tr><td><a href="'+dash+'">'+b+'</a></td><td>'+FOR[b]+'</td><td><span class="dot '+(bx.state||'stale')+'"></span>'+(bx.ageSeconds==null?'no data':bx.ageSeconds+'s ago')+'</td>'
      +'<td class=u>'+(l1==null?d:l1.toFixed(2)+(ncpu?' <span class=muted>/ '+ncpu+' CPU</span>':''))+'</td><td class=u>'+(cpu==null?d:cpu.toFixed(0)+'%')+'</td>'
      +'<td class=u>'+(mt&&ma!=null?(100-100*ma/mt).toFixed(0)+'% <span class=muted>/ '+GB(mt)+'</span>':d)+'</td>'
      +'<td class=u>'+(df!=null&&ds?GB(df)+' <span class=muted>'+(100*df/ds).toFixed(0)+'%</span>':d)+'</td><td class=u>'+(sw==null?d:GB(sw))+'</td>'
      +'<td class=u>'+(ctr==null?d:ctr)+'</td><td class=u>'+(up==null?d:fmtUp(up))+'</td></tr>');
  }
  const el=document.getElementById('apps_rows');if(el)el.innerHTML=rows.join('');
}
async function prod(){
  const P='{instance="prod-podcast"}';
  draw('p_cpu','100-avg(rate(node_cpu_seconds_total{instance="prod-podcast",mode="idle"}[5m]))*100',x=>x.toFixed(0)+'%',100);
  {const mt=await g1('node_memory_MemTotal_bytes'+P),gb=mt?(+mt[1]/1073741824).toFixed(0):'?';
   draw('p_mem','100-node_memory_MemAvailable_bytes'+P+'/node_memory_MemTotal_bytes'+P+'*100',x=>x.toFixed(0)+'% <span class=muted>/ '+gb+' GB</span>',100);}
  {const pu=await g1('100*(1-node_filesystem_avail_bytes{instance="prod-podcast",mountpoint="/"}/node_filesystem_size_bytes{instance="prod-podcast",mountpoint="/"})');
   draw('p_disk','node_filesystem_avail_bytes{instance="prod-podcast",mountpoint="/"}',x=>(x/1073741824).toFixed(0)+' GB'+(pu?' <span class=muted>'+(+pu[1]).toFixed(0)+'% used</span>':''));}
  draw('p_io','sum(rate(node_disk_read_bytes_total'+P+'[2m]))+sum(rate(node_disk_written_bytes_total'+P+'[2m]))',x=>(x/1048576).toFixed(2)+' MB/s');
  draw('p_net','sum(rate(node_network_receive_bytes_total'+P+'[2m]))+sum(rate(node_network_transmit_bytes_total'+P+'[2m]))',x=>(x/1048576).toFixed(2)+' MB/s');
  const L=x=>x?(+x[1]).toFixed(2):'&mdash;';
  const l1=await g1('node_load1'+P),l5=await g1('node_load5'+P),l15=await g1('node_load15'+P);
  const up=await g1('node_time_seconds'+P+'-node_boot_time_seconds'+P);
  // every OOM kill on the box, from the kernel's counter (cadvisor's per-cgroup oom events miss most of
  // them: 2 against the classifier's 347 for 2026-10-25..11-08); named per container on the cards
  const oomH=await g1('sum(increase(node_vmstat_oom_kill{instance="prod-podcast"}[7d]))'),oN=oomH?Math.round(+oomH[1]):null;
  const pr=document.getElementById('prodrow');if(pr)pr.innerHTML='Load <b>'+L(l1)+' / '+L(l5)+' / '+L(l15)+'</b> &middot; Up <b>'+(up?fmtUp(up[1]):'&mdash;')+'</b>'
    +' &middot; OOM kills 7d <b'+(oN?' style=color:#f85149':'')+'>'+(oN==null?'&mdash;':oN)+'</b>';
  pgTop();
  const pr1=await g1('count(container_uptime_seconds{box="prod",state="running"})'),pt1=await g1('count(container_uptime_seconds{box="prod"})');
  const pd=document.getElementById('pdocker');if(pd)pd.innerHTML='<b>'+(pr1?pr1[1]:'0')+'/'+(pt1?pt1[1]:'&mdash;')+'</b> running';
  ctable('pctr','prod');
}
async function fleet(){
  const N=x=>x?(+x[1]).toFixed(0):'&mdash;';
  // needs-you = actionable-now only (bug queue + escalations); config-enhancement
  // and cleanup drafts are Fleet-3 BACKLOG, not operator debt (2026-08-05)
  const NY=await HubStatus.needsYou(HS);
  const dec=await g1('sum(count_over_time(signal_fleet_disposition{service="triage-fleet",disposition!="recurrence"}[24h]))');
  const sp=await g1('sum(last_over_time(flotilla_spend_day_usd{routine="triage/cycle"}[2h]))');
  const d=new Date(),mS=Math.max(3600,Math.floor((d-new Date(d.getFullYear(),d.getMonth(),1))/1000));
  const dayS=Math.max(3600,Math.floor((d-new Date(d.getFullYear(),d.getMonth(),d.getDate()))/1000));
  const mo=await g1('sum(sum_over_time(signal_fleet_cost_usd{service="triage-fleet"}['+mS+'s]))');
  const al=await g1('sum(sum_over_time(signal_fleet_cost_usd{service="triage-fleet"}[180d]))'); // VM retention = 6mo
  const tkD=await g1('sum(sum_over_time(signal_fleet_tokens{service="triage-fleet"}['+dayS+'s]))');
  const tkM=await g1('sum(sum_over_time(signal_fleet_tokens{service="triage-fleet"}['+mS+'s]))');
  const tkA=await g1('sum(sum_over_time(signal_fleet_tokens{service="triage-fleet"}[180d]))');
  const set=(id,html)=>{const e=document.getElementById(id);if(e)e.innerHTML=html;};
  const cv=v=>'<div class=cv>'+v+'</div>';
  set('f_inbox',cv(NY.total==null?'&mdash;':String(NY.total)));
  set('f_esc',cv(NY.escalations7d==null?'&mdash;':NY.escalations7d.toFixed(0)));set('f_dec',cv(N(dec)));
  const $=x=>x?'$'+(+x[1]).toFixed(2):'$0.00';
  const T=x=>{if(!x)return '0';const v=+x[1];return v>=1e6?(v/1e6).toFixed(1)+'M':v>=1e3?(v/1e3).toFixed(0)+'k':v.toFixed(0);};
  const duo=(c,t)=>cv($(c))+'<div class=muted style="font-size:12px">'+T(t)+' tok</div>';
  // previous calendar month: a window of its length that ends at this month's start
  const pS=Math.floor((new Date(d.getFullYear(),d.getMonth(),1)-new Date(d.getFullYear(),d.getMonth()-1,1))/1000);
  const prevSum=m=>g1('sum(sum_over_time('+m+'['+pS+'s] offset '+mS+'s))');
  const last=(c,t)=>'<div class=muted style="font-size:12px">last month '+$(c)+' &middot; '+T(t)+' tok</div>';
  const moP=await prevSum('signal_fleet_cost_usd{service="triage-fleet"}'),tkP=await prevSum('signal_fleet_tokens{service="triage-fleet"}');
  set('f_spend',duo(sp,tkD));set('f_month',duo(mo,tkM)+last(moP,tkP));set('f_total',duo(al,tkA));
  // bug-fix fleet row — zeros until chains run; same accounting shape
  const bs=await g1('sum(count_over_time(bugfix_fleet_flow{state="shipped"}[7d]))');
  const bx=await g1('sum(count_over_time(bugfix_fleet_flow{state=~"stuck|needs-info"}[7d]))');
  const be=await g1('sum(count_over_time(bugfix_fleet_cost_usd[7d]))');
  const bmo=await g1('sum(sum_over_time(bugfix_fleet_cost_usd['+mS+'s]))');
  const bal=await g1('sum(sum_over_time(bugfix_fleet_cost_usd[180d]))');
  const btM=await g1('sum(sum_over_time(bugfix_fleet_tokens['+mS+'s]))');
  const btA=await g1('sum(sum_over_time(bugfix_fleet_tokens[180d]))');
  const N0=x=>x?(+x[1]).toFixed(0):'0'; // no series = no chains yet; the dashboard shows 0 too (or vector(0))
  set('b_ship',cv(N0(bs)));set('b_stuck',cv(N0(bx)));set('b_ep',cv(N0(be)));
  const bmoP=await prevSum('bugfix_fleet_cost_usd'),btP=await prevSum('bugfix_fleet_tokens');
  set('b_month',duo(bmo,btM)+last(bmoP,btP));set('b_total',duo(bal,btA));
  try{const r=await(await fetch('https://api.github.com/search/issues?q=owner%3Achipi+is%3Aissue+is%3Aopen+label%3A%22triage-fleet%2Factionable%22')).json();
    set('b_route',cv(typeof r.total_count==='number'?String(r.total_count):'&rarr;'));}
  catch(e){set('b_route',cv('&rarr;'));}
  // One card per OpenRouter key, every workspace (openrouter-spend.sh, provisioning key,
  // 10m cadence): big number = month-to-date as OpenRouter bills it; small = workspace and
  // lifetime total. Sorted by lifetime spend; the lifetime column sums to the account total.
  const ksel='max by (key, workspace) (last_over_time(openrouter_key_usd{window="WIN"}[2h]))';
  const kt=await q(ksel.replace('WIN','total')), km=await q(ksel.replace('WIN','month'));
  const mon={};for(const r of km)mon[r.metric.key+'|'+r.metric.workspace]=r.value;
  // Last month = the final month-to-date sample before the UTC month turned (OpenRouter's
  // month is UTC; the collector samples every 10m, so up to ~10m of the month's end is missed).
  // Per-key series start 2026-11-02; until they span a whole month, keys that had a vertical
  // series fall back to it. No history at all shows a dash, never a made-up 0.
  const u0=Date.UTC(d.getUTCFullYear(),d.getUTCMonth(),1),uS=Math.max(60,Math.floor((d-u0)/1000));
  const upS=Math.floor((u0-Date.UTC(d.getUTCFullYear(),d.getUTCMonth()-1,1))/1000);
  const prevQ=sel=>q('max by (key, workspace, vertical) (last_over_time('+sel+'['+upS+'s] offset '+uS+'s))');
  const prv={};for(const r of await prevQ('openrouter_key_usd{window="month"}'))prv[r.metric.key+'|'+r.metric.workspace]=r.value;
  const vtk={gateway:'bugfleet-key',podcast:'podcast-scraper-prod',orrery:'orrery lab key',evals:'evals-harness'};
  const prvV={};for(const r of await prevQ('openrouter_vertical_usd{window="month"}'))if(vtk[r.metric.vertical])prvV[vtk[r.metric.vertical]]=r.value;
  const lastK=r=>{const k=r.metric.key+'|'+r.metric.workspace,v=prv[k]||prvV[r.metric.key];return v?$(v):'&mdash;';};
  const hx=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  kt.sort((a,b)=>b.value[1]-a.value[1]);
  set('v_keys', kt.length ? kt.map(r=>'<a class=card href="'+G+'/d/llm-gateway"><h3>'+hx(r.metric.key)+'</h3>'+
    cv($(mon[r.metric.key+'|'+r.metric.workspace])+' <span class=muted style="font-size:12px;font-weight:400">this month</span>')+
    '<div class=muted style="font-size:12px">last month '+lastK(r)+'</div>'+
    '<div class=muted style="font-size:12px">'+$(r.value)+' lifetime &middot; '+hx(r.metric.workspace)+'</div></a>').join('') : '<div class=muted>no key data</div>');
}
async function delivery(){
  const set=(id,html)=>{const e=document.getElementById(id);if(e)e.innerHTML=html;};
  const cv=v=>'<div class=cv>'+v+'</div>';
  const N=x=>x?(+x[1]).toFixed(0):'&mdash;';
  const up=await g1('sum(up{job="delivery"})'),tot=await g1('count(up{job="delivery"})');
  set('dl_up',cv((up?(+up[1]).toFixed(0):'0')+'/'+(tot?(+tot[1]).toFixed(0):'0')));
  set('dl_sent',cv(N(await g1('sum(increase(delivery_sent_total{status="delivered"}[24h]))'))));
  const br=await g1('sum(rate(delivery_sent_total{status=~"bounced|complaint"}[1h]))/clamp_min(sum(rate(delivery_sent_total{status=~"delivered|bounced|complaint"}[1h])),1)*100');
  set('dl_bounce',cv(br?(+br[1]).toFixed(1)+'%':'0%'));
  set('dl_dead',cv(N(await g1('sum(increase(delivery_sent_total{status="dead_lettered"}[24h]))'))));
  set('dl_pending',cv(N(await g1('sum(delivery_batch_pending)'))));
  const ca=await g1('max(delivery_events_cursor_age_seconds)');
  set('dl_cursor',cv(ca?fmtUp(ca[1]):'&mdash;'));
  // Lamp = the delivery alert rules (rules.yaml delivery-*): red when a worker is down; amber on
  // bounce/complaint >5%, a dead-letter in the last hour, the events cursor older than 1h, or
  // mail pending with nothing sent for 1h; grey when there are no workers to read.
  const D=await HubStatus.delivery(HS),st=document.getElementById('st_delivery');
  if(st){st.className='dot '+D.state;st.title=D.reasons.join('; ');}
}
async function hetzner(){
  // Hetzner status bulletins that touch us (infra/hetzner-status: correlated with prod's
  // datacenters in ours.json). hetzner_status_active is re-pushed every 10 min while a bulletin
  // is ongoing or starts within 7 days (direct/nearby) or is ongoing (service); empty = no bar.
  const el=document.getElementById('hetznerbar');if(!el)return;
  const rows=await q('last_over_time(hetzner_status_active{instance="homelab"}[15m])');
  if(!rows.length){el.innerHTML='';return;}
  const esc=s=>String(s||'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const when=m=>{const s=m.start?new Date(m.start):null,e=m.end?new Date(m.end):null,f=d=>d.toISOString().slice(0,16).replace('T',' ')+'Z';
    return m.phase==='upcoming'?'starts '+(s?f(s):'?'):'ongoing'+(e?' until '+f(e):'')+(s?', since '+f(s):'');};
  const order={direct:0,nearby:1,service:2},cls={direct:'crit',nearby:'warn',service:'plumb'},
        what={direct:'a prod location (NBG1, FSN1, HEL1)',nearby:'near us (same city)',service:'a Hetzner service we use'};
  rows.sort((a,b)=>(order[a.metric.relevance]??9)-(order[b.metric.relevance]??9));
  el.innerHTML=rows.map(r=>{const m=r.metric;return '<a class="abar '+(cls[m.relevance]||'plumb')+'" href="'+esc(m.link)+'">'
    +'<span class=hz>Hetzner &middot; '+esc(m.kind)+' &middot; '+esc(what[m.relevance]||m.relevance)+'</span><b>'+esc(m.category)+'</b> &mdash; '+esc(m.title)+' <span style="opacity:.75">('+esc(when(m))+')</span></a>';}).join('');
}
function reminders(){
  // The operator's dated reminders (reminders.json, decided by HubStatus.reminders): overdue is red, so it
  // is also in the critical bar on every tab; one coming within its warn_days is amber.
  const el=document.getElementById('remindbar');if(!el)return;
  const esc=s=>String(s||'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const R=HubStatus.reminders(typeof REMINDERS==='undefined'?[]:REMINDERS,Date.now());
  const when=r=>r.days<0?(-r.days)+' day'+(r.days===-1?'':'s')+' overdue':r.days===0?'today':'in '+r.days+' day'+(r.days===1?'':'s');
  el.innerHTML=R.items.map(r=>'<a class="abar '+(r.state==='overdue'?'crit':'warn')+'"'+(r.link?' href="'+esc(r.link)+'"':'')+'>'
    +'<span class=hz>Reminder &middot; '+esc(r.due)+'</span>'+esc(r.text)+' <span style="opacity:.75">('+when(r)+')</span></a>').join('')
    +(R.bad.length?'<a class="abar plumb"><span class=hz>Reminders</span>'+R.bad.length+' entr'+(R.bad.length===1?'y':'ies')+' in reminders.json not understood: '+esc(R.bad.join('; '))+'</a>':'');
}
async function cloudflare(){
  // Cloudflare status items that are ours (infra/cloudflare-edge/ours.json + PoPs carrying our
  // traffic): an incident listing one of our components is red, a degraded component of ours
  // amber, maintenance on a PoP of ours muted. Re-pushed every 5 min while true; empty = no bar.
  const el=document.getElementById('cfbar');if(!el)return;
  const esc=s=>String(s||'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const f=s=>s?String(s).slice(0,16).replace('T',' ')+'Z':'';
  const inc=await q('last_over_time(cloudflare_status_incident{instance="homelab",relevance="direct"}[10m])');
  const comp=await q('last_over_time(cloudflare_status_component{instance="homelab"}[10m])');
  const mnt=await q('last_over_time(cloudflare_status_maintenance{instance="homelab"}[10m])');
  const bar=(cls,href,tag,body)=>'<a class="abar '+cls+'"'+(href?' href="'+esc(href)+'"':'')+'><span class=hz>Cloudflare &middot; '+tag+'</span>'+body+'</a>';
  el.innerHTML=inc.map(r=>{const m=r.metric;return bar('crit',m.link,'incident on what we use','<b>'+esc(m.name)+'</b> &mdash; '+esc(m.components)+' <span style="opacity:.75">('+esc(m.impact)+', '+esc(m.status)+')</span>');}).join('')
    +comp.map(r=>{const m=r.metric;return bar('warn','https://www.cloudflarestatus.com/',m.kind==='pop'?'a PoP carrying our traffic':'a service we use','<b>'+esc(m.name)+'</b> &mdash; '+esc(String(m.status).replace(/_/g,' ')));}).join('')
    +mnt.map(r=>{const m=r.metric;return bar(m.status==='in_progress'?'warn':'plumb',m.link,'maintenance','<b>'+esc(m.components)+'</b> &mdash; '+(m.status==='in_progress'?'in progress':'starts '+esc(f(m.start)))+(m.end?' until '+esc(f(m.end)):''));}).join('');
}
async function providers(){
  // Provider status pages (infra/provider-status: GitHub, OpenRouter; correlated with what we use in
  // providers.json). An incident on what we use is red; a degraded component of ours, or maintenance on
  // what we use in progress, amber; announced maintenance and items not on what we use, muted.
  // Re-pushed every 5 min while true; empty = no bar.
  const el=document.getElementById('provbar');if(!el)return;
  const esc=s=>String(s||'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const f=s=>s?String(s).slice(0,16).replace('T',' ')+'Z':'';
  const NAME={github:'GitHub',openrouter:'OpenRouter'},PAGE={github:'https://www.githubstatus.com/',openrouter:'https://status.openrouter.ai/'};
  const act=await q('last_over_time(provider_status_active{instance="homelab"}[15m])');
  const comp=await q('last_over_time(provider_status_component{instance="homelab"}[15m])');
  const bar=(m,cls,href,tag,body)=>'<a class="abar '+cls+'" data-provider="'+esc(m.provider)+'"'+(href?' href="'+esc(href)+'"':'')+'><span class=hz>'+esc(NAME[m.provider]||m.provider)+' &middot; '+tag+'</span>'+body+'</a>';
  const rank=m=>m.kind==='incident'?(m.relevance==='direct'?0:3):(m.phase==='ongoing'?1:2);
  act.sort((a,b)=>rank(a.metric)-rank(b.metric));
  const named=new Set(act.filter(r=>r.metric.relevance==='direct').flatMap(r=>String(r.metric.components).split(', ').map(c=>r.metric.provider+'|'+c)));
  el.innerHTML=act.map(r=>{const m=r.metric,direct=m.relevance==='direct',on=m.components?' &mdash; '+esc(m.components):'';
      if(m.kind==='incident')return bar(m,direct?'crit':'plumb',m.link,direct?'incident on what we use':'incident (not on what we use)','<b>'+esc(m.name)+'</b>'+on+' <span style="opacity:.75">('+[m.impact,m.status].filter(Boolean).map(esc).join(', ')+(m.start?', since '+esc(f(m.start)):'')+')</span>');
      return bar(m,m.phase==='ongoing'&&direct?'warn':'plumb',m.link,'maintenance'+(direct?'':' (not on what we use)'),'<b>'+esc(m.name)+'</b>'+on+' <span style="opacity:.75">('+(m.phase==='ongoing'?'in progress':(m.start?'starts '+esc(f(m.start)):'announced'))+(m.end?' until '+esc(f(m.end)):'')+')</span>');}).join('')
    +comp.filter(r=>!named.has(r.metric.provider+'|'+r.metric.name)).map(r=>bar(r.metric,'warn',PAGE[r.metric.provider],'a service we use','<b>'+esc(r.metric.name)+'</b> &mdash; '+esc(String(r.metric.status).replace(/_/g,' '))));
}
async function uptime(){
  // Outside-in availability per probed endpoint (job site-probe). The long windows are
  // subqueries over 1-minute steps, so they are refreshed every 5 minutes, not every 30s.
  const tb=document.getElementById('uptbl');if(!tb)return;
  const P='probe_success{job="site-probe",run_id=""}';
  const OK='(max by (host) ('+P+') and on () (last_over_time(mini_vm_egress_ok{instance="homelab",target="internet"}[5m]) == 1))';
  const byHost=async(query)=>{const m={};(await q(query)).forEach(r=>m[r.metric.host]=+r.value[1]);return m;};
  if(!uptime.c||Date.now()-uptime.t>300000){
    uptime.c={d1:await byHost('avg_over_time('+OK+'[24h:1m])'),d7:await byHost('avg_over_time('+OK+'[7d:1m])'),d30:await byHost('avg_over_time('+OK+'[30d:1m])')};
    uptime.t=Date.now();
  }
  const c=uptime.c;
  const cur=await byHost('max by (host) (last_over_time('+P+'[3m]))');
  const ms=await byHost('max by (host) (last_over_time(probe_duration_seconds{job="site-probe"}[3m]))');
  const E='{instance="homelab",class=~"5xx_unreachable|5xx_server",window="';
  const e24=await byHost('sum by (host) (last_over_time(cloudflare_edge_requests'+E+'24h"}[15m]))');
  const e1=await g1('sum(last_over_time(cloudflare_edge_requests'+E+'1h"}[15m]))');
  const sec=await g1('sum(last_over_time(cloudflare_security_events{instance="homelab"}[15m]))');
  const set=(id,h)=>{const el=document.getElementById(id);if(el)el.innerHTML=h;};
  const hosts=Object.keys(cur).sort();
  const col=v=>v==null?'':(v>=0.999?'':(v>=0.99?'color:#d29922':'color:#f85149'));
  const pct=v=>v==null||isNaN(v)?'&mdash;':(v>=0.99995?'100%':(v*100).toFixed(2)+'%');
  const avg=m=>{const v=hosts.map(h=>m[h]).filter(x=>x!=null);return v.length?v.reduce((a,b)=>a+b,0)/v.length:null;};
  const worst=m=>{let w=null;hosts.forEach(h=>{if(m[h]!=null&&(w==null||m[h]<m[w]))w=h;});return w;};
  const S=await HubStatus.sites(HS),offline=S.offline,down=S.down;
  const agg=document.getElementById('up_agg');
  if(agg)agg.className='dot '+S.state;
  set('up_now',!S.total?'<div class=cv>&mdash;</div>':'<div class=cv style="'+(down.length?'color:#f85149':'')+'">'+S.up+'/'+S.total+'</div><span class=muted>'+(offline?'mini offline: unknown':(down.length?'down: '+down.join(', '):'all answering'))+'</span>');
  for(const [id,k] of [['up_24h','d1'],['up_7d','d7'],['up_30d','d30']]){const a=avg(c[k]),w=worst(c[k]);
    set(id,'<div class=cv style="'+col(a)+'">'+pct(a)+'</div><span class=muted>'+(w&&c[k][w]<0.99995?'lowest: '+w+' '+pct(c[k][w]):'every endpoint')+'</span>');}
  set('up_edge','<div class=cv>'+(e1?(+e1[1]).toFixed(0):'&mdash;')+'</div><span class=muted>all hosts, Cloudflare</span>');
  set('up_sec','<div class=cv>'+(sec?(+sec[1]).toFixed(0):'&mdash;')+'</div><span class=muted>WAF / bots</span>');
  tb.innerHTML=hosts.length?hosts.map(h=>{const u=cur[h];return '<tr><td>'+h+'</td><td><span class=dot style="background:'+(offline?'#7a7a8c':(u?'#3fb950':'#f85149'))+'"></span></td>'
    +['d1','d7','d30'].map(k=>'<td class=u style="'+col(c[k][h])+'">'+pct(c[k][h])+'</td>').join('')
    +'<td class=u>'+(e24[h]!=null?e24[h].toFixed(0):'0')+'</td><td class=u>'+(ms[h]!=null?(ms[h]*1000).toFixed(0)+' ms':'&mdash;')+'</td></tr>';}).join('')
    :'<tr><td class=muted colspan=7>no probe data</td></tr>';
}
async function alerts(){
  // One consolidated notification surface: EVERYTHING alert-worthy is (or
  // becomes) a Grafana rule over VM/VLogs — disk, apps, security, delivery,
  // fleet substrate, LLM billing — so the banner renders ONE truth, not N
  // platform integrations. Plumbing states (DatasourceNoData/Error) are
  // wiring problems: shown muted, never as incidents.
  const el=document.getElementById('alertbar');if(!el)return;
  const A=await HubStatus.alerts(HS);if(!A.ok){el.innerHTML='';return;}
  const crit=A.critical,warn=A.warning,info=A.info||[],plumb={length:A.plumbing};
  const line=a=>'<b>'+a.name+(a.instance?' · '+a.instance:'')+'</b>'+(a.summary?' — '+a.summary.slice(0,110):'')+(a.substrate?' <span style="opacity:.7">[substrate — yours alone]</span>':'');
  let html='';
  if(crit.length)html+='<a class="abar crit" href="'+G+'/alerting/list">&#128308; '+crit.map(line).join('<br>')+'</a>';
  if(warn.length)html+='<a class="abar warn" href="'+G+'/alerting/list">&#9888;&#65039; '+warn.map(line).join('<br>')+'</a>';
  // good to know (muted in policies.yaml, never sent): one grey line, so amber means "yours to act on"
  if(info.length)html+='<a class="abar plumb info" href="'+G+'/alerting/list">Good to know (not sent): '+info.map(line).join('<br>')+'</a>';
  if(plumb.length)html+='<a class="abar plumb" href="'+G+'/alerting/list">'+plumb.length+' plumbing alert(s) (NoData/Error) — observability wiring, not incidents</a>';
  el.innerHTML=html;el.dataset.warn=warn.length;el.dataset.info=info.length;el.dataset.plumb=plumb.length;
}
// several boxes behind one lamp: down if any is down, stale if any lags, the oldest sample's age
function worstBox(bs){const st=bs.some(b=>b.state==='down')?'down':(bs.some(b=>b.state!=='up')?'stale':'up'),ages=bs.map(b=>b.ageSeconds).filter(a=>a!=null);return {state:st,ageSeconds:ages.length===bs.length?Math.max(...ages):null};}
async function fresh(){
  // box lamps from HubStatus.boxes: green under 3 minutes since the last sample, grey lagging, red gone
  const B=await HubStatus.boxes(HS),age=b=>b.ageSeconds==null?'no data':b.ageSeconds+'s ago';
  const el=document.getElementById('fresh');if(el)el.innerHTML='collectors &middot; mini '+age(B.mini)+' &middot; dgx '+age(B.dgx)+' &middot; x3 '+age(B.x3)+' &middot; ci-1 '+age(B['ci-1'])+' &middot; svc-1 '+age(B['svc-1'])+' &middot; prod '+age(B.prod)+HubStatus.APP_BOXES.map(b=>' &middot; '+b+' '+age(B[b])).join('');
  for(const [id,b] of [['st_mini',B.mini],['st_dgx',B.dgx],['st_x3',B.x3],['st_ci-1',B['ci-1']],['st_svc-1',B['svc-1']],['st_prod',B.prod],['st_apps',worstBox(HubStatus.APP_BOXES.map(b=>B[b]))]]){const e=document.getElementById(id);if(!e)continue;
    e.className='dot '+b.state;e.title=b.ageSeconds!=null?b.ageSeconds+'s since last sample':'no samples >5m — box dark?';}}
async function podcastHealth(){
  // prod-ops-health traffic lights, decided in HubStatus.podcast (staleness overrides green).
  const P=await HubStatus.podcast(HS),word={up:'GREEN',down:'RED',mid:'ORANGE',stale:'STALE'};
  const set=(id,html)=>{const e=document.getElementById(id);if(e)e.innerHTML=html;};
  const light=(id,st)=>set(id,'<div class=cv><span class="dot '+(st||'stale')+'"></span>'+(st?word[st]:'&mdash;')+'</div>');
  light('ph_overall',P.known?P.state:null);
  const hd=document.getElementById('ph_agg');if(hd)hd.className='dot '+P.state;
  // The pusher owns the check list: a check this page does not know yet gets a card (before "Last check").
  const grow=id=>{const row=document.querySelector('#podcast_prod .charts');const age=document.getElementById('ph_age');if(!row||!age)return;
    const a=document.createElement('a');a.className='card';a.href='https://github.com/chipi/infra/actions/workflows/prod-ops-health.yml';
    a.innerHTML='<h3></h3><div id="'+id+'">&hellip;</div>';a.querySelector('h3').textContent=id.slice(3).replace(/_/g,' ');
    row.insertBefore(a,age.closest('a.card'));};
  for(const [c,st] of Object.entries(P.checks)){const id='ph_'+c;if(!document.getElementById(id))grow(id);light(id,st);}
  if(P.ageHours!=null)set('ph_age','<div class=cv>'+(P.ageHours<1?'&lt;1':P.ageHours)+'h ago</div>'+(P.stale?'<div class=muted style="font-size:12px">STALE &mdash; check not running</div>':''));
  else set('ph_age','<div class=cv>&mdash;</div><div class=muted style="font-size:12px">no run in 28h</div>');
}
// ---- Service cards (Hosts tab): one card per key service, grouped. Each reads the shared
// container inventory (container_uptime_seconds{box}), memory/CPU (cadvisor on prod and the
// DGX, mini_container_* on the mini), outside probes for public hosts, and the per-host health
// checks. Lamp: red = a container not running, a probe failing now or a health check down;
// amber = 24h availability under 99.9%, memory over 90% of its limit, or unhealthy/starting;
// grey = no data, or (DGX) not expected in the current GPU mode.
const DGXMODE={prod:'prod-vllm :8003','research-vllm':'autoresearch vLLM :8003',code:'coder-next :9000',
  ollama:'Ollama :11434','research-ollama':'Ollama :11434',free:'nothing',
  'judging-a':'judge A :8003','judging-b':'judge B :8003','judging-qwen-next':'judge Qwen-Next :8003','judging-nemotron':'judge Nemotron :8003'};
const SVCS={
 prod:[
  ['Close Listening','Player app',['player-api-1'],['closelistening.app']],
  ['Close Listening','MCP',['player-mcp-1'],['mcp.closelistening.app']],
  ['Close Listening','Obs',['player-obs-1'],['obs.closelistening.app']],
  ['Close Listening','Operator',['operator-api-1','operator-viewer-1'],[]],
  ['Close Listening','Control plane',['compose-api-1','compose-workbench-1'],[]],
  ['Close Listening','Learning app',['player-learning-app-1'],[]],
  ['Close Listening','Background jobs',['player-board-summarizer-1','player-digest-scheduler-1'],[],'JOBS'],
  ['Close Listening','Database',['postgres-postgres-1','postgres-exporter-1'],[],'PG'],
  ['Orrery','Web',['orrery-web'],['www.orrerylearn.com']],
  ['Orrery','Lab API',['orrery-lab-api'],['lab-api.orrerylearn.com']],
  ['Orrery','MCP',['orrery-mcp'],['mcp.orrerylearn.com']],
  ['Evals','Evals',['evals-nginx','evals-inspector','evals-mcp'],['evals.humancopilot.eu']],
  ['Shared','LiteLLM (prod)',['litellm','litellm-postgres','litellm-spend-push'],[]],
  ['Shared','Observability',['alloy','cadvisor'],[]]],
 // the prod app boxes (chipi/infra IADR-012): the websites moved to prod-apps-2 and Bathys went live on prod-apps-1 on
 // 2027-01-01; fintel (prod-apps-3) joins as it deploys. No container inventory runs there: apps() cards read cAdvisor (cadvisorState).
 'prod-apps-1':[
  ['Bathys','Site and API',['bathys-prod-web-1','bathys-prod-api-1'],['bathys.org']],
  ['Bathys','Database',['bathys-prod-db-1'],[]],
  ['Bathys','Feeds worker',['bathys-prod-feeds-1'],[]],
  ['Bathys','Telemetry',['bathys-prod-alloy-1'],[]],
  ['Collectors · prod-apps-1','Alloy and cAdvisor',['alloy','cadvisor'],[]]],
 'prod-apps-2':[
  ['Websites','Static sites',['websites-nginx'],['www.humancopilot.eu','www.markodragoljevic.com','airandspacehistory.com','www.devwhateverops.com']],
  ['Collectors · prod-apps-2','Alloy and cAdvisor',['alloy','cadvisor'],[]]],
 'prod-apps-3':[
  ['Collectors · prod-apps-3','Alloy and cAdvisor',['alloy','cadvisor'],[]]],
 mini:[
  ['Edge','Caddy and the svc-1 forwards',['caddy','svc1-forward-grafana','svc1-forward-victoriametrics','svc1-forward-victorialogs','svc1-forward-victoriatraces','svc1-forward-glitchtip','svc1-forward-langfuse','svc1-forward-litellm','svc1-forward-umami'],[]],
  ['Edge','Evals compare',['evals-compare'],[]],
  ['Collectors','Alloy',['alloy-homelab'],[]],
  ['Home','Home automation',['home-assistant','mosquitto','unifi-poller'],[]]],
 dgx:[
  ['GPU','Main LLM',[],[],'MAIN'],
  ['GPU','Translate',['vllm-translate'],[],'translate',['prod','ollama']],
  ['GPU','Image reader',['llama-vision'],[],'vision',['prod']],
  ['Speech','Speaches',['faster-whisper'],[],'whisper',['!robotics']],
  ['Speech','Diarization',['pyannote'],[],'diarization',['!robotics']],
  ['Speech','MOSS',['moss'],[],'moss',['!robotics']],
  ['Collectors','Collectors',['alloy','cadvisor','dcgm-exporter'],[],'cadvisor']],
 x3:[
  ['Assistant eval UIs','LibreChat',['assistant-eval-librechat','assistant-eval-mongodb','assistant-eval-meilisearch'],[]],
  ['Assistant eval UIs','Open WebUI',['assistant-eval-openwebui'],[]],
  ['Assistant eval UIs','Grafana MCP',['assistant-eval-mcp-grafana'],[]],
  ['X3 collectors','Alloy (research)',[],[],'alloy-research']],
 'ci-1':[
  ['Runners','CI runner sync',[],[],'ci-runner-sync'],
  ['Collectors','Alloy',[],[],'alloy-optiplex']],
 'svc-1':[
  ['Observability','Grafana',['grafana'],[]],
  ['Observability','VictoriaMetrics',['victoriametrics'],[]],
  ['Observability','VictoriaLogs',['victorialogs'],[]],
  ['Observability','VictoriaTraces',['victoriatraces'],[]],
  ['Observability','GlitchTip',['glitchtip-web-1','glitchtip-worker-1','glitchtip-postgres-1','glitchtip-redis-1'],['telemetry.closelistening.app','telemetry.orrerylearn.com','telemetry.humancopilot.eu']],
  ['Observability','Langfuse',['langfuse-langfuse-web-1','langfuse-langfuse-worker-1','langfuse-clickhouse-1','langfuse-postgres-1','langfuse-redis-1','langfuse-minio-1'],[]],
  ['Observability','Umami',['umami','umami-db'],['analytics.closelistening.app','analytics.orrerylearn.com','analytics.humancopilot.eu','analytics.markodragoljevic.com','analytics.airandspacehistory.com']],
  ['Gateway','LiteLLM (homelab)',['litellm','litellm-postgres'],[]],
  ['Apps','Hub',['homelab-home','hub-jobs'],[]],
  ['Apps','Delivery',['delivery-email','delivery-events','delivery-push'],[]],
  ['Apps','n8n (plumbing)',['n8n','n8n-db','n8n-egress','n8n-front'],[]],
  ['Apps','Flotilla',['flotillad','flotilla-front','flotilla-hosts','flotilla-egress','flotilla-egress-plumbing','flotilla-egress-reads','flotilla-egress-seo','flotilla-egress-shadow','flotilla-worker-marketing','flotilla-worker-ops-act-host','flotilla-worker-ops-read','flotilla-worker-plumbing','flotilla-worker-reads','flotilla-worker-triage','flotilla-worker-triage-shadow'],[]],
  ['Apps','Evals catalogs',['podcast-evals-catalog','podcast-evals-front','podcast-evals-mcp','fleet-evals-catalog','fleet-evals-front','fleet-evals-mcp','bakeoff-evals-catalog','bakeoff-evals-front','bakeoff-evals-mcp','robotics-evals-catalog','robotics-evals-front','robotics-evals-mcp'],[]],
  ['Apps','Robotics lab',['robotics-lab-mission-control-1','robotics-lab-observatory-1','robotics-lab-workshop-1'],[]],
  ['Apps','Second brain',['sb-mcp','sb-mcp-front'],[]],
  ['Apps','Translation service',['translation-service'],[]],
  ['Apps','SearXNG',['searxng'],[]],
  ['Edge','Caddy',['caddy'],[]],
  ['Collectors','Alloy',[],[],'alloy-optiplex'],
  ['Collectors','cAdvisor',['cadvisor'],[]]]};
const SVCLAMP={},SVCCTR={};
// A box with cAdvisor but no container inventory (the prod app boxes): rows shaped like container_uptime_seconds{box},
// running while cAdvisor saw the container in the last 3 minutes, valued with its uptime.
async function cadvisorState(b){
  const I='instance="'+b+'",name!=""',out={};
  const seen=await q('max by (name) (time()-container_last_seen{'+I+'})'),up=await q('max by (name) (time()-container_start_time_seconds{'+I+'})');
  const upOf={};up.forEach(r=>upOf[r.metric.name]=r.value[1]);
  seen.forEach(r=>{const n=r.metric.name;out[n]={metric:{name:n,state:+r.value[1]<180?'running':'exited'},value:[r.value[0],upOf[n]||'0']};});
  return out;
}
function fmtAge(s){s=+s;return s<3600?Math.round(s/60)+'m':(s<48*3600?(s/3600).toFixed(1)+'h':(s/86400).toFixed(1)+'d');}
const PGS='instance="prod-podcast",job="postgres"',PGD=PGS+',datname="closelistening"';
async function pgTop(){
  const el=document.getElementById('pgtop');if(!el)return;
  // the apps' statements: the exporter's own (role monitor) were the top 5 of 24h on 2026-11-29, about 33 s of
  // the 46 s, so they are summed on one line instead
  const S=await q('topk(5, sum by (queryid, user) (increase(pg_stat_statements_seconds_total{'+PGD+',user!="monitor"}[24h])))');
  const C={};(await q('sum by (queryid, user) (increase(pg_stat_statements_calls_total{'+PGD+',user!="monitor"}[24h]))')).forEach(r=>C[r.metric.queryid+'|'+r.metric.user]=+r.value[1]);
  const mon=await pg1('sum(increase(pg_stat_statements_seconds_total{'+PGD+',user="monitor"}[24h]))'),all=await pg1('sum(increase(pg_stat_statements_seconds_total{'+PGD+'}[24h]))');
  if(!S.length){el.innerHTML='<tr><td class=muted colspan=5>no data</td></tr>';return;}
  el.innerHTML=S.sort((a,b)=>b.value[1]-a.value[1]).map(r=>{const t=+r.value[1],n=C[r.metric.queryid+'|'+r.metric.user]||0;
    return '<tr><td>'+r.metric.user+'</td><td><code>'+r.metric.queryid+'</code></td><td class=u>'+Math.round(n)+'</td><td class=u>'+t.toFixed(1)+' s</td><td class=u>'+(n?(t/n*1000).toFixed(2)+' ms':'&mdash;')+'</td></tr>';}).join('')
    +(mon!=null&&all?'<tr><td class=muted colspan=5>the exporter\'s own statements (role monitor): '+mon.toFixed(1)+' s of '+all.toFixed(1)+' s</td></tr>':'');
}
async function pg1(e){const r=(await q(e))[0];return r?+r.value[1]:null;}
// The prod Postgres now (postgres-exporter): the Database card's lines and lamp.
async function pgState(){
  const [up,conn,max,hit,size,tx,dl]=await Promise.all([pg1('max(last_over_time(pg_up{'+PGS+'}[3m]))'),
    pg1('sum(pg_stat_database_numbackends{'+PGS+'})'),pg1('max(pg_settings_max_connections{'+PGS+'})'),
    pg1('sum(increase(pg_stat_database_blks_hit{'+PGD+'}[1h])) / (sum(increase(pg_stat_database_blks_hit{'+PGD+'}[1h])) + sum(increase(pg_stat_database_blks_read{'+PGD+'}[1h])))'),
    pg1('max(pg_database_size_bytes{'+PGD+'})'),pg1('max(pg_stat_activity_max_tx_duration{'+PGS+'})'),
    pg1('sum(increase(pg_stat_database_deadlocks{'+PGS+'}[24h]))')]);
  return {up,conn,max,hit,size,tx,dl};
}
// Time since each nightly command and each digest cadence last succeeded (the three APIs report the
// same ages; the youngest is kept).
async function jobState(){
  const pipe={},dig={};
  (await q('min by (command_type) (last_over_time(podcast_pipeline_last_success_age_seconds{instance="prod-podcast"}[10m]))')).forEach(r=>pipe[r.metric.command_type]=+r.value[1]);
  (await q('min by (cadence) (last_over_time(podcast_digest_last_success_age_seconds{instance="prod-podcast"}[10m]))')).forEach(r=>dig[r.metric.cadence]=+r.value[1]);
  return {pipe,dig};
}
async function services(){
  const byName=async(qq,key='name')=>{const m={};(await q(qq)).forEach(r=>m[r.metric[key]]=r);return m;};
  const val=r=>r?+r.value[1]:null;
  const gb=b=>b==null?'?':(b<1e9?Math.round(b/1e6)+' MB':(b/1e9>=10?(b/1e9).toFixed(0):(b/1e9).toFixed(1))+' GB');
  const hx=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const probeNow=await byName('max by (host) (last_over_time(probe_success{job="site-probe",run_id=""}[3m]))','host');
  const probeMs=await byName('max by (host) (last_over_time(probe_duration_seconds{job="site-probe"}[3m]))','host');
  const d1=(uptime.c&&uptime.c.d1)||{};
  const mode0=(await q('last_over_time(dgx_gpu_mode[5m])'))[0];
  const dsu=await byName('last_over_time(dgx_service_up[2m])','service');
  const up=n=>dsu[n]?val(dsu[n])===1:null;
  let mode=mode0?mode0.metric.mode:null;
  if(mode==='free'&&up('ollama'))mode=up('translate')?'ollama':'research-ollama';
  const msu=await byName('last_over_time(service_up[2m])','service');
  const xsu=await byName('last_over_time(service_up{box="x3"}[3m])','service');
  const csu=await byName('last_over_time(service_up{box="ci-1"}[3m])','service');
  const ssu=await byName('last_over_time(service_up{box="svc-1"}[3m])','service');
  for(const box of ['prod','mini','dgx','x3','ci-1','svc-1',...HubStatus.APP_BOXES]){
    const el=document.getElementById('svc_'+box);if(!el)continue;
    const appBox=HubStatus.APP_BOXES.includes(box);
    const inst=appBox?box:{prod:'prod-podcast',dgx:'dgx-llm-1','svc-1':'svc-1'}[box];
    const st=appBox?await cadvisorState(box):await byName('container_uptime_seconds{box="'+box+'"}');
    // svc-1 runs cAdvisor (instance svc-1), so its cards get memory, CPU, restarts and OOM kills like prod's
    const x3=box==='x3'||box==='ci-1';
    const mem=x3?{}:inst?await byName('max by (name) (container_memory_working_set_bytes{instance="'+inst+'",name!=""})'):await byName('mini_container_mem_bytes');
    const lim=x3?{}:inst?await byName('max by (name) (container_spec_memory_limit_bytes{instance="'+inst+'",name!=""})'):{};
    const cpu=x3?{}:inst?await byName('sum by (name) (rate(container_cpu_usage_seconds_total{instance="'+inst+'",name!=""}[5m]))*100'):await byName('sum by (name) (rate(mini_container_cpu_seconds_total[5m]))*100');
    // In-place restarts (same container id, new start time): changes_prometheus, because VM's changes()
    // counts a series' first sample, so every deploy (a new id) would read as a restart.
    const rst=inst?await byName('sum by (name) (changes_prometheus(container_start_time_seconds{instance="'+inst+'",name!=""}[7d]))'):{};
    const rst1=inst?await byName('sum by (name) (changes_prometheus(container_start_time_seconds{instance="'+inst+'",name!=""}[24h]))'):{};
    // prod: the kills prod-oom-classify named from the kernel log (the prod-oom-* alerts' source); the DGX: cadvisor's
    const oom=box==='prod'?await byName('sum by (container) (count_over_time(prod_oom_kill{instance="prod-podcast"}[7d]))','container')
      :(inst?await byName('sum by (name) (increase_pure(container_oom_events_total{instance="'+inst+'",name!=""}[7d]))'):{});
    const pg=box==='prod'?await pgState():null,jobs=box==='prod'?await jobState():null;
    const groups={};
    for(const g of new Set(SVCS[box].map(x=>x[0])))if(!SVCCTR[g]||SVCCTR[g].box===box)SVCCTR[g]={run:0,tot:0,box};
    for(const [g,name,ctrs,hosts,check,modes] of SVCS[box]){
      let title=name,lamp='up',lines=[],why=[];
      if(check==='MAIN'){
        const port=mode==='code'?'coder':(mode==='ollama'||mode==='research-ollama'?'ollama':'vllm8003');
        title='Main LLM';lines.push('mode <b>'+hx(mode||'?')+'</b> &middot; '+hx(DGXMODE[mode]||'?'));
        if(!mode)lamp='stale';else if(mode==='free')lamp='stale';else if(mode==='BROKEN-BOTH'){lamp='down';why.push('two LLMs');}
        else if(up(port)===false){lamp='down';why.push('port closed');}
        const mc={prod:'vllm-prod-vllm'}[mode];  // the other modes' container names are not mapped yet
        if(mc&&st[mc]){lines.push('mem '+gb(val(mem[mc]))+' &middot; cpu '+(val(cpu[mc])||0).toFixed(0)+'%');lines.push('up '+fmtUp(val(st[mc])));}
      }else{
        // modes: the modes it runs in, or ['!m', ...] the modes it is stopped in
        const off=modes&&mode&&(modes[0][0]==='!'?modes.includes('!'+mode):!modes.includes(mode));
        const rows=ctrs.map(c=>st[c]);
        const running=rows.filter(r=>r&&r.metric.state==='running').length;
        const cc=SVCCTR[g]=SVCCTR[g]||{run:0,tot:0,box};if(cc.box===box){cc.run+=running;cc.tot+=ctrs.length;}
        if(ctrs.length){
          if(!rows.some(Boolean))lamp='stale';
          else if(running<ctrs.length&&!off){lamp='down';why.push(running+'/'+ctrs.length+' running');}
          if(rows.some(r=>r&&/unhealthy|starting/.test(r.metric.health||''))&&lamp==='up'){lamp='mid';why.push('health check');}
          const m=ctrs.reduce((a,c)=>a+(val(mem[c])||0),0),l=ctrs.map(c=>val(lim[c])).filter(x=>x&&x<1e15).reduce((a,b)=>a+b,0);
          const c=ctrs.reduce((a,c)=>a+(val(cpu[c])||0),0);
          if(m)lines.push('mem '+gb(m)+(l?' / '+gb(l):'')+' &middot; cpu '+c.toFixed(0)+'%');
          if(l&&m/l>0.9&&lamp==='up'){lamp='mid';why.push('memory over 90% of limit');}
          const r7=ctrs.reduce((a,c)=>a+(val(rst[c])||0),0),r1=ctrs.reduce((a,c)=>a+(val(rst1[c])||0),0),o7=ctrs.reduce((a,c)=>a+(val(oom[c])||0),0);
          if(r7||o7)lines.push([r7?'restarts 7d '+r7:'',o7?'OOM kills 7d '+o7:''].filter(Boolean).join(' &middot; '));
          if(o7&&lamp==='up'){lamp='mid';why.push('OOM kill this week');}
          else if(r1&&lamp==='up'){lamp='mid';why.push('restarted in 24h');}
          const upS=rows.filter(Boolean).map(r=>val(r)).filter(x=>x!=null);
          if(upS.length&&running)lines.push('up '+fmtUp(Math.min(...upS)));
        }
        if(check==='PG'&&pg){
          lines.push('conn '+(pg.conn==null?'?':pg.conn)+' / '+(pg.max==null?'?':pg.max)+' &middot; cache hit 1h '+(pg.hit==null?'&mdash;':(pg.hit*100).toFixed(pg.hit>0.999?2:1)+'%'));
          lines.push('size '+gb(pg.size)+' &middot; longest tx '+(pg.tx==null?'&mdash;':fmtAge(pg.tx))+' &middot; deadlocks 24h '+(pg.dl==null?'&mdash;':Math.round(pg.dl)));
          if(pg.up===0){lamp='down';why.push('pg_up 0: exporter cannot reach Postgres');}
          else if(pg.up==null&&lamp==='up'){lamp='mid';why.push('no exporter data');}
          else if(lamp==='up'){
            if(pg.conn!=null&&pg.max&&pg.conn/pg.max>0.8){lamp='mid';why.push('connections over 80% of max');}
            else if(pg.dl>0){lamp='mid';why.push('deadlock in 24h');}
            else if(pg.tx>300){lamp='mid';why.push('a transaction open '+fmtAge(pg.tx));}}
        }else if(check==='JOBS'&&jobs){
          const p=jobs.pipe.full_incremental_pipeline,e=jobs.pipe.corpus_enrichment;
          lines.push('pipeline ok '+(p==null?'&mdash;':fmtAge(p)+' ago')+' &middot; enrichment '+(e==null?'&mdash;':fmtAge(e)+' ago'));
          const dg=Object.entries(jobs.dig).sort((a,b)=>a[1]-b[1]);
          if(dg.length)lines.push('digests ok: '+dg.map(([c,s])=>hx(c.replace(/_/g,' '))+' '+fmtAge(s)).join(', '));
          // last_success = the last hourly tick that sent at least one digest, so a quiet stretch is not a
          // failure (prod session, 2026-11-29): daily_recap only sends when a user finished an episode that
          // day and new_episodes only when there are some (no lamp); recommendations is monthly on the 1st,
          // weekly at the user's day and hour. The nightly runs every day from 00:00Z.
          const late={recommendations:40*86400,weekly:8*86400};  // the thresholds of delivery-cadence-recommendations-stale and the weekly rule (rules.yaml)
          if(p!=null&&p>26*3600&&lamp==='up'){lamp='mid';why.push('pipeline last ok '+fmtAge(p)+' ago');}
          for(const [c,lim] of Object.entries(late))if(jobs.dig[c]>lim&&lamp==='up'){lamp='mid';why.push(c+' digest last sent '+fmtAge(jobs.dig[c])+' ago');}
        }else if(check){const ok=box==='dgx'?up(check):(box==='x3'?(xsu[check]?val(xsu[check])===1:null):box==='ci-1'?(csu[check]?val(csu[check])===1:null):box==='svc-1'?(ssu[check]?val(ssu[check])===1:null):(msu[check]?val(msu[check])===1:null));
          if((box==='x3'||box==='ci-1'||box==='svc-1')&&!ctrs.length&&ok===null)lamp='stale';
          if(ok===false&&!off){lamp='down';why.push('health check failed');}}
        if(hosts.length){
          const dn=hosts.filter(h=>probeNow[h]&&val(probeNow[h])===0);
          const av=hosts.map(h=>d1[h]).filter(x=>x!=null),ms=hosts.map(h=>val(probeMs[h])).filter(x=>x!=null);
          const a=av.length?Math.min(...av):null;
          lines.push((hosts.length>1?hosts.length+' hosts &middot; ':'')+'24h '+(a==null?'&mdash;':(a>=0.99995?'100%':(a*100).toFixed(2)+'%'))+(ms.length?' &middot; '+Math.round(Math.max(...ms)*1000)+' ms':''));
          if(dn.length){lamp='down';why.push('down: '+dn.join(', '));}
          else if(a!=null&&a<0.999&&lamp==='up'){lamp='mid';why.push('24h under 99.9%');}
        }
        if(off){lamp='stale';why=['off in mode '+mode];}
      }
      (groups[g]=groups[g]||[]).push('<a class=card href="'+(box==='prod'?G+'/d/prod-infra-containers/containers':(box==='dgx'?DGXDASH:(box==='x3'?X3DASH:(box==='ci-1'?CI1DASH:(box==='svc-1'?SVC1DASH:(appBox?G+'/d/rYdddlPWk/node-exporter-full?var-job=integrations%2Funix&var-node='+box:G))))))+'"><h3><span class="dot '+lamp+'"></span>'+hx(title)+'</h3>'+
        (why.length?'<div class=ln style="color:'+(lamp==='down'?'#f85149':(lamp==='mid'?'#d29922':'#8888aa'))+'">'+hx(why.join(' · '))+'</div>':'')+
        lines.map(x=>'<div class=ln>'+x+'</div>').join('')+'</a>');
    }
    for(const [g,c] of Object.entries(groups)){const ls=c.join('');SVCLAMP[g]=/dot down/.test(ls)?'down':(/dot mid/.test(ls)?'mid':(/dot up/.test(ls)?'up':'stale'));}
    const html=Object.entries(groups).map(([g,c])=>'<h4>'+hx(g)+'</h4><div class=charts>'+c.join('')+'</div>').join('');
    if(el.innerHTML!==html)el.innerHTML=html;
  }
}
// ---- Overview project blocks (Orrery, Evals, Websites), shaped like the Podcast block. No
// health run reports these apps, so a block is built from what is collected: outside probes of
// the project's public hosts, its prod containers (the Hosts service cards' lamps), Cloudflare's
// 24h request and 5xx counts for its hosts, and the app's own metrics where it exports any.
const PROJ=[
 {id:'cl',name:'Close Listening',group:'Close Listening',hosts:['closelistening.app','mcp.closelistening.app','obs.closelistening.app'],
  edge:'(www\\.)?closelistening\\.app|(mcp|obs)\\.closelistening\\.app',umami:['closelistening.app'],keys:['podcast-scraper-prod'],vllm:['NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4']},
 {id:'orrery',name:'Orrery',group:'Orrery',hosts:['www.orrerylearn.com','lab-api.orrerylearn.com','mcp.orrerylearn.com'],
  edge:'(www\\.)?orrerylearn\\.com|(lab-api|mcp)\\.orrerylearn\\.com',umami:['orrerylearn.com'],keys:['orrery lab key']},
 {id:'evals',name:'Evals',group:'Evals',hosts:['evals.humancopilot.eu'],edge:'evals\\.humancopilot\\.eu',umami:['evals.humancopilot.eu'],keys:['evals-harness'],ollama:true},
 {id:'web',name:'Websites',group:'Websites',hosts:['www.humancopilot.eu','www.markodragoljevic.com','airandspacehistory.com','www.devwhateverops.com'],
  edge:'(www\\.)?(humancopilot\\.eu|markodragoljevic\\.com|airandspacehistory\\.com|devwhateverops\\.com)',
  umami:['humancopilot.eu','markodragoljevic.com','airandspacehistory.com','devwhateverops.com'],keys:[]}];
// The Speed column: each app's server p95 over 7 days against the 7 before, from its own request histogram
// (the Projects pages' selections: Close Listening without its background calls, Orrery's user routes
// without /ask, the evals inspector without health and /metrics), and its slowest route with 10+ calls.
const PERF={
 cl:{h:'http_request_duration_seconds',sel:'instance="prod-podcast",job="api",handler!~"/internal/.*|/api/health|/metrics|/api/app/auth/status|/api/app/version"',by:'service, handler',name:m=>m.handler,cap:60},
 orrery:{h:'http_server_request_duration_seconds',sel:'job="orrery",route=~"/mcp|/authorize|/authorize/consent|/auth/google/callback|/token|/register"',by:'service, route',name:m=>m.route,cap:60},
 evals:{h:'evals_inspector_request_seconds',sel:'route!~"/api/health|/metrics"',by:'route',name:m=>m.route,cap:10}};
async function perf7d(id){
  const P=PERF[id];if(!P)return null;
  const p95=o=>'histogram_quantile(0.95, sum by (le) (increase('+P.h+'_bucket{'+P.sel+'}[7d]'+o+')))';
  const [cur,prev]=await Promise.all([g1(p95('')),g1(p95(' offset 7d'))]);
  const w=(await q('topk(1, histogram_quantile(0.95, sum by ('+P.by+', le) (increase('+P.h+'_bucket{'+P.sel+'}[7d]))) and on ('+P.by+') (sum by ('+P.by+') (increase('+P.h+'_count{'+P.sel+'}[7d])) >= 10))'))[0];
  return {cur:cur?+cur[1]:null,prev:prev?+prev[1]:null,worst:w?{name:P.name(w.metric),v:+w.value[1]}:null,cap:P.cap};
}
function perfCell(r){
  if(!r)return '<span class=s>no request metrics</span>';
  const f=v=>v==null||!isFinite(v)?'&mdash;':(v>=r.cap?'&gt; '+r.cap+' s':(v<1?Math.round(v*1000)+' ms':v.toFixed(v<10?2:1)+' s'));
  const d=r.cur!=null&&r.prev!=null&&isFinite(r.cur)&&isFinite(r.prev)?(r.cur>r.prev*1.2?' <span style=color:#f85149>&#9650; vs '+f(r.prev)+'</span>':(r.cur<r.prev/1.2?' <span style=color:#3fb950>&#9660; vs '+f(r.prev)+'</span>':' <span class=s>= '+f(r.prev)+'</span>')):'';
  return 'p95 '+f(r.cur)+d+(r.worst?'<div class=s>slowest <code>'+String(r.worst.name).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]))+'</code> '+f(r.worst.v)+'</div>':'');
}
// Umami visitors per site (24h distinct sessions, pageviews), through Grafana's umami-pg
// datasource with the hub's viewer token. Cached 10 minutes: the numbers move slowly.
function spark(d,lo,hi){if(!d||!d.some(x=>x!=null))return '';const xs=d.filter(x=>x!=null),w=56,h=16;
  const mn=lo!=null?Math.min(lo,...xs):0,mx=hi!=null?hi:Math.max(mn+1e-9,...xs,mn===0?1:mn);
  const pts=d.map((x,i)=>x==null?null:(i*(w-2)/(d.length-1)+1).toFixed(1)+','+(h-1-(x-mn)/(mx-mn||1)*(h-2)).toFixed(1)).filter(Boolean).join(' ');
  return ' <svg width='+w+' height='+h+' viewBox="0 0 '+w+' '+h+'" class=sl style="vertical-align:middle" aria-label="daily values, 14 days"><polyline points="'+pts+'" fill=none stroke=#7aa2ff stroke-width=1.5 vector-effect=non-scaling-stroke /></svg>';}
async function umami(){
  if(umami.c&&Date.now()-umami.t<600000)return umami.c;
  const sql="select website_id::text as id, count(distinct session_id) filter (where created_at > now() - interval '24 hours') as v24,"
    +" count(*) filter (where created_at > now() - interval '24 hours' and event_type = 1) as p24,"
    +" count(distinct session_id) as v7, count(*) filter (where event_type = 1) as p7"
    +" from website_event where created_at > now() - interval '7 days' group by 1";
  const out={};
  try{const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
      body:JSON.stringify({queries:[{refId:'A',datasource:{uid:'umami-pg'},rawSql:sql,format:'table'}],from:'now-7d',to:'now'})})).json();
    const f=r.results.A.frames[0],n=f.schema.fields.map(x=>x.name),v=f.data.values,col=k=>v[n.indexOf(k)];
    const byId={};col('id').forEach((id,i)=>byId[id]={v24:+col('v24')[i],p24:+col('p24')[i],v7:+col('v7')[i],p7:+col('p7')[i]});
    const dsql="select website_id::text as id, (now()::date - created_at::date) as ago, count(distinct session_id) as v"
      +" from website_event where created_at > now()::date - 13 group by 1, 2";
    const r2=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
      body:JSON.stringify({queries:[{refId:'B',datasource:{uid:'umami-pg'},rawSql:dsql,format:'table'}],from:'now-14d',to:'now'})})).json();
    const f2=r2.results.B.frames[0],n2=f2.schema.fields.map(x=>x.name),v2=f2.data.values,c2=k=>v2[n2.indexOf(k)];
    const days={};c2('id').forEach((id,i)=>{const a=+c2('ago')[i];if(a>=0&&a<14)(days[id]=days[id]||Array(14).fill(0))[13-a]+= +c2('v')[i];});
    for(const [dom,id] of UMAMI_SITES){const s=byId[id]||{v24:0,p24:0,v7:0,p7:0},k=dom.replace(/^www\./,''),o=out[k]=out[k]||{v24:0,p24:0,v7:0,p7:0,d:Array(14).fill(0)};
      for(const x of ['v24','p24','v7','p7'])o[x]+=s[x];
      (days[id]||[]).forEach((x,i)=>o.d[i]+=x);}
  }catch(e){return umami.c||null;}
  umami.c=out;umami.t=Date.now();return out;
}
// 14 daily points (oldest first) of an instant expression, via query_range at a 1-day step
// ending now. Cached 10 minutes per expression: these move slowly and the subqueries cost.
async function daily(expr){
  daily.c=daily.c||{};const c=daily.c[expr];if(c&&Date.now()-c.t<600000)return c.v;
  const e=Math.floor(Date.now()/1000),st=e-13*86400;let v=null;
  try{const j=await(await fetch('/vm/api/v1/query_range?query='+encodeURIComponent(expr)+'&start='+st+'&end='+e+'&step=86400')).json();
    const r=j.data.result[0];if(r){v=Array(14).fill(null);r.values.forEach(([t,x])=>{const i=Math.round((+t-st)/86400);if(i>=0&&i<14)v[i]=+x;});}}catch(x){}
  daily.c[expr]={t:Date.now(),v};return v;
}
// One row per project, the same columns for all: health (Close Listening: its daily health run;
// the others have none, so containers running + sites up + their service cards), sites, requests,
// visitors (Umami), edge 5xx, and LLM spend this month on the project's own OpenRouter key.
async function projects(){
  const el=document.getElementById('projrows');if(!el)return;
  const um=await umami(),d1=(uptime.c&&uptime.c.d1)||{};
  const now={},ms={};
  (await q('max by (host) (last_over_time(probe_success{job="site-probe",run_id=""}[3m]))')).forEach(r=>now[r.metric.host]=+r.value[1]);
  (await q('max by (host) (last_over_time(probe_duration_seconds{job="site-probe"}[3m]))')).forEach(r=>ms[r.metric.host]=+r.value[1]);
  // LLM spend and tokens over this month's COMPLETED UTC days (OpenRouter's activity has no partial
  // day, so spend uses the same days as tokens): OpenRouter per key, plus the project's local models
  // (prod-vllm's Qwen on the DGX for Close Listening; Ollama on all three machines for Evals, the only
  // Ollama user known). Translate on the DGX exports no token counter, so it is not in this.
  const rg=spendRange('month'),kU={},kT={};const cl=await gatewayCallers('month');
  (await q('sum by (key) (last_over_time(openrouter_model_usd{window="month",key!=""}[2h]))')).forEach(r=>kU[r.metric.key]=+r.value[1]);
  (await q('sum by (key) (last_over_time(openrouter_model_tokens{window="month",key!=""}[2h]))')).forEach(r=>kT[r.metric.key]=+r.value[1]);
  const vT={};if(rg.R)(await q('sum by (model_name) (increase(vllm:prompt_tokens_total{instance="dgx-llm-1"}['+rg.R+'s] offset '+rg.O+'s)) + sum by (model_name) (increase(vllm:generation_tokens_total{instance="dgx-llm-1"}['+rg.R+'s] offset '+rg.O+'s))')).forEach(r=>vT[r.metric.model_name]=+r.value[1]);
  let olT=0;
  if(rg.R)try{const to=Date.now()-rg.O*1000,from=to-rg.R*1000;
    for(const ex of ['job:"ollama" "prompt eval time =" | extract_regexp "prompt eval time = +[0-9.]+ ms / +(?P<n>[0-9]+) tokens" | stats sum(n) as t',
                     'job:"ollama" "eval time =" -"prompt eval time" | extract_regexp "eval time = +[0-9.]+ ms / +(?P<n>[0-9]+) tokens" | stats sum(n) as t']){
      const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
        body:JSON.stringify({queries:[{refId:'O',datasource:{uid:'victorialogs'},expr:ex,queryType:'stats'}],from:String(from),to:String(to)})})).json();
      (r.results.O.frames||[]).forEach(f=>{const v=f.data.values[f.data.values.length-1];olT+= +(v[v.length-1]||0);});}}catch(e){olT=null;}
  const tk=v=>v>=1e9?(v/1e9).toFixed(1)+'B':v>=1e6?(v/1e6).toFixed(1)+'M':v>=1e3?(v/1e3).toFixed(0)+'k':String(Math.round(v));
  const pct=v=>v==null?'&mdash;':(v>=0.99995?'100%':(v*100).toFixed(2)+'%');
  const vis=doms=>{if(!um)return null;const xs=doms.map(d=>um[d]).filter(Boolean);return xs.length?xs.reduce((a,b)=>({v24:a.v24+b.v24,p24:a.p24+b.p24,v7:a.v7+b.v7,p7:a.p7+b.p7,d:a.d.map((x,i)=>x+b.d[i])})):null;};
  // Close Listening health run
  const A='{app="podcast"}',ts=await g1('last_over_time(prod_ops_health_last_run_timestamp'+A+'[28h])'),agg=await g1('last_over_time(prod_ops_health_aggregate'+A+'[28h])');
  const chk=await q('last_over_time(prod_ops_health_check'+A+'[28h])'),nowS=Date.now()/1000,stale=!ts||nowS-(+ts[1])>26*3600;
  const bad=chk.filter(r=>+r.value[1]!==1).map(r=>r.metric.check.replace(/_/g,' '));
  let rows='';
  for(const p of PROJ){
    const E='{instance="homelab",window="24h",host=~`'+p.edge+'`';
    const req=await g1('sum(last_over_time(cloudflare_edge_requests'+E+'}[15m]))');
    const e5=await g1('sum(last_over_time(cloudflare_edge_requests'+E+',class=~"5xx_unreachable|5xx_server"}[15m]))');
    const e4=await g1('sum(last_over_time(cloudflare_edge_requests'+E+',class="4xx"}[15m]))');
    const sRq=await daily('sum(last_over_time(cloudflare_edge_requests'+E+'}[15m]))');
    const dn=p.hosts.filter(h=>now[h]===0),av=p.hosts.map(h=>d1[h]).filter(x=>x!=null),a=av.length?Math.min(...av):null;
    const cc=SVCCTR[p.group],sl=SVCLAMP[p.group]||'stale';
    let lamp,health;
    if(p.id==='cl'){
      lamp=agg==null?'stale':(stale?'stale':(+agg[1]===1?'up':(+agg[1]===0?'down':'mid')));
      const h=ts?Math.floor((nowS-+ts[1])/3600):null;
      health=stale?'health run stale':(bad.length?bad.join(', ')+' not green':(chk.length+'/'+chk.length+' checks'))+(h!=null?' &middot; '+(h<1?'&lt;1':h)+'h ago':'');
      if(dn.length||sl==='down')lamp='down';else if(lamp==='up'&&(sl==='mid'||(a!=null&&a<0.999)))lamp='mid';
    }else{
      lamp=dn.length||sl==='down'?'down':((a!=null&&a<0.999)||sl==='mid'?'mid':(sl==='stale'?'stale':'up'));
      health=(cc&&cc.tot?cc.run+'/'+cc.tot+' containers':'containers &mdash;')+(dn.length?' &middot; down: '+dn.join(', '):((a!=null&&a<0.999)?' &middot; 24h under 99.9%':''));
    }
    const mine=cl.filter(x=>x.proj===p.name),vv=vis(p.umami),spend=mine.length?mine.reduce((a,x)=>a+x.usd,0):null;
    const orT=mine.reduce((a,x)=>a+x.tOR,0),dT=mine.reduce((a,x)=>a+(x.tDir||0),0),loT=mine.reduce((a,x)=>a+x.tLoc,0)+(p.ollama&&olT?olT:0),allT=orT+dT+loT;
    const worst=Math.max(0,...p.hosts.map(h=>ms[h]||0));
    rows+='<tr><td><span class="dot '+lamp+'"></span>'+ico(PROJECT_SITE[p.name])+p.name+'</td>'
      +'<td data-l=Health><span class=s>'+health+'</span></td>'
      +'<td data-l=Sites>'+(p.hosts.length-dn.length)+'/'+p.hosts.length+' &middot; '+pct(a)+'<div class=s>slowest '+Math.round(worst*1000)+' ms</div></td>'
      +'<td data-l="Requests 24h">'+(req?Math.round(+req[1]).toLocaleString():'&mdash;')+spark(sRq)+'</td>'
      +'<td data-l="Visitors 24h">'+(vv?vv.v24+spark(vv.d)+'<div class=s>'+vv.p24+' views &middot; 7d '+vv.v7+'</div>':'&mdash;')+'</td>'
      +'<td data-l="Edge 5xx 24h">'+(e5?Math.round(+e5[1]):(req?'0':'&mdash;'))+'</td>'
      +'<td data-l="Edge 4xx 24h">'+(e4?Math.round(+e4[1]).toLocaleString():(req?'0':'&mdash;'))+'</td>'
      +'<td data-l="Speed 7d">'+perfCell(await perf7d(p.id))+'</td>'
      +'<td data-l="LLM spend">'+(spend==null?'<span class=s>no LLM calls</span>':'$'+spend.toFixed(2)+'<div class=s>'+mine.map(x=>x.key+' ('+x.gw+')').join(', ')+'</div>')+'</td>'
      +'<td data-l="LLM tokens">'+(allT?tk(allT)+'<div class=s>'+[orT?tk(orT)+' OpenRouter':'',dT?tk(dT)+' direct':'',loT?tk(loT)+' local':''].filter(Boolean).join(' &middot; ')+'</div>':(p.keys.length||p.vllm||p.ollama?'0':'&mdash;'))+'</td></tr>';
  }
  if(el.innerHTML!==rows)el.innerHTML=rows;
  const nt=document.getElementById('proj_llm_note');if(nt)nt.innerHTML='LLM spend and tokens: this month, '+rg.label+', by the caller (the gateway key that made the call, mini and prod LiteLLM; dollars are LiteLLM&#39;s estimate), not the OpenRouter key that paid. Evals also gets Ollama on the DGX, X3 and MacBook. Edge counts: Cloudflare, last 24h.';
}
// ---- Spend tab. One period for every number: completed UTC days only, because OpenRouter's
// activity API (spend per key/model/provider) has no partial day. month = this UTC month's
// completed days, 30d / 7d = that many completed days, yesterday = the last completed day.
// VM-based numbers (fleets, DGX tokens) use the same range: [R] offset <seconds since UTC midnight>.
function spendRange(p){
  const n=new Date(),mid=Date.UTC(n.getUTCFullYear(),n.getUTCMonth(),n.getUTCDate()),m0=Date.UTC(n.getUTCFullYear(),n.getUTCMonth(),1);
  const O=Math.max(1,Math.floor((n-mid)/1000)),days={month:Math.round((mid-m0)/86400000),'30d':30,'7d':7,yesterday:1}[p];
  const f=t=>new Date(t).toISOString().slice(0,10);
  return {R:days*86400,O,days,label:days?f(mid-days*86400000)+' to '+f(mid-86400000)+' (UTC, '+days+' day'+(days>1?'s':'')+')':'no completed day this month yet'};
}
// ---- trend arrow: the last 7 days against the 7 before; nothing when either week has no data
// (a short history must not look like a jump). Neutral colour: up is not good or bad by itself.
function trend(d){if(!d||d.length<14)return '';const a=d.slice(-7),b=d.slice(-14,-7);
  if(!a.some(x=>x!=null)||!b.some(x=>x!=null))return '';const sa=a.reduce((p,x)=>p+(x||0),0),sb=b.reduce((p,x)=>p+(x||0),0);
  if(!sb&&!sa)return '';const ch=sb?(sa-sb)/sb:1,t='last 7 days vs the 7 before: '+(sb?(ch>=0?'+':'')+(ch*100).toFixed(0)+'%':'from 0');
  const ar=Math.abs(ch)<0.1?'&#8594;':(ch>0?'&#9650;':'&#9660;'),txt=!sb?' new':(Math.abs(ch)<0.1?'':(ch>10?'&gt;10&times;':Math.abs(ch*100).toFixed(0)+'%'));
  return '<span class=tr title="'+t+'" style="color:#9a9ac2;font-size:11px;font-weight:500;margin:0 2px;vertical-align:middle;white-space:nowrap">'+ar+txt+'</span>';}
const sparkT=(d,lo,hi)=>spark(d,lo,hi)+trend(d);
// 14 completed UTC days (oldest first) from gauges that carry a day="YYYY-MM-DD" label
function dayArr(byDay){const out=[],n=new Date(),mid=Date.UTC(n.getUTCFullYear(),n.getUTCMonth(),n.getUTCDate());
  for(let i=14;i>=1;i--){const d=new Date(mid-i*86400000).toISOString().slice(0,10);out.push(byDay[d]!=null?byDay[d]:null);}return out;}
async function dayGauge(metric,by){const m={};(await q('last_over_time('+metric+'[2h])')).forEach(r=>{const k=by?r.metric[by]:'_';(m[k]=m[k]||{})[r.metric.day]=(m[k][r.metric.day]||0)+ +r.value[1];});
  const o={};for(const k in m)o[k]=dayArr(m[k]);return o;}
// logos: the site's own icon through DuckDuckGo's icon service; gone quietly if it fails
const VENDOR_SITE={anthropic:'anthropic.com',openai:'openai.com',google:'deepmind.google',deepseek:'deepseek.com',qwen:'qwen.ai','meta-llama':'llama.com',
  mistralai:'mistral.ai',moonshotai:'moonshot.ai',pyannote:'pyannote.ai','z-ai':'z.ai',nvidia:'nvidia.com',microsoft:'microsoft.com','x-ai':'x.ai',cohere:'cohere.com'};
const PROJECT_SITE={'Close Listening':'closelistening.app','Orrery':'orrerylearn.com','Evals':'humancopilot.eu','Websites':'humancopilot.eu','Fleets':'github.com'};
const ico=dom=>dom?'<img src="https://icons.duckduckgo.com/ip3/'+dom+'.ico" width=14 height=14 alt="" loading=lazy style="vertical-align:-2px;margin-right:5px;border-radius:3px" onerror="this.remove()">':'';
// Open weights or proprietary: an official weights repo on Hugging Face = open (checked 2026-11-03
// against the HF API per family); none = proprietary; local models are open by definition (their
// weights are on our disks); "?" where the API-served model may not be the published one.
const OPEN_RE=/^(deepseek\/|moonshotai\/kimi-k3$|z-ai\/glm-|mistralai\/(mistral-large-(2512|4)|mistral-medium-3-5|mistral-small|ministral|mixtral)|qwen\/qwen3(\.[56])?-\d|google\/gemma|openai\/gpt-oss|meta-llama\/|nvidia\/|microsoft\/phi)/;
const PROP_RE=/^(anthropic\/|openai\/|google\/gemini|qwen\/qwen[\d.]*-(max|plus)|mistralai\/mistral-medium-3\.1|moonshotai\/kimi-k3\.1|x-ai\/)/;
function weights(full,src){if(src!=='OpenRouter'&&src!=='Direct')return 'open';if(OPEN_RE.test(full))return 'open';if(PROP_RE.test(full))return 'proprietary';return '?';}
// where a click on a model goes: open models to their Hugging Face organisation, proprietary ones to
// OpenRouter's model page (vendors do not all have a page per model); vendors to their own site
const HF_ORG={deepseek:'deepseek-ai',moonshotai:'moonshotai','z-ai':'zai-org',mistralai:'mistralai',qwen:'Qwen',google:'google',openai:'openai','meta-llama':'meta-llama',nvidia:'nvidia',microsoft:'microsoft'};
function modelUrl(full,src,model){if(src==='vLLM'||src==='Speech')return 'https://huggingface.co/'+full;if(src==='Ollama')return 'https://ollama.com/library';
  const [v,m]=[full.split('/')[0],full.split('/').slice(1).join('/')];
  return weights(full,src)==='open'&&HF_ORG[v]?'https://huggingface.co/'+HF_ORG[v]+'?search_models='+encodeURIComponent(m):'https://openrouter.ai/'+full;}
// Ollama's token lines are in VictoriaLogs from 2026-10-30; earlier days are unknown, not zero
const OLLAMA_LOGS_FROM=Date.UTC(2026,9,30);
// Open models' size and shape, fetched from Hugging Face 2026-11-03: p = total parameters (billions,
// safetensors count), a = active per token (from the name: A3B, A17B...), arch/e = dense or MoE with
// experts (config.json), ctx = context length. approx = stored as packed int weights, so the count
// is not confirmed. Proprietary models publish none of this. Add a model here when it shows up.
const MODEL_FACTS={"deepseek/deepseek-v4-pro":{"p":1598.8,"arch":"MoE","e":"384 experts, 6 per token","ctx":1048576,"src":"HF parameter count (packed int weights: not confirmed); HF config.json","approx":1},"deepseek/deepseek-v4-flash":{"p":290.9,"arch":"MoE","e":"256 experts, 6 per token","ctx":1048576,"src":"HF parameter count (packed int weights: not confirmed); HF config.json","approx":1},"deepseek/deepseek-v4.1-flash":{"p":763.2,"arch":"MoE","e":"384 experts, 6 per token","ctx":1048576,"src":"HF parameter count (packed int weights: not confirmed); HF config.json","approx":1},"moonshotai/kimi-k3":{"p":2779.9,"arch":"MoE","e":"896 experts, 16 per token","ctx":1048576,"src":"HF parameter count (packed int weights: not confirmed); HF config.json","approx":1},"z-ai/glm-4.5-air":{"p":110.5,"arch":"MoE","e":"128 experts, 8 per token","ctx":131072,"src":"HF parameter count; HF config.json"},"z-ai/glm-4.6":{"p":356.8,"arch":"MoE","e":"160 experts, 8 per token","ctx":202752,"src":"HF parameter count; HF config.json"},"z-ai/glm-5":{"p":753.9,"arch":"MoE","e":"256 experts, 8 per token","ctx":202752,"src":"HF parameter count; HF config.json"},"z-ai/glm-5.3-flash":{"p":321.3,"arch":"MoE","e":"288 experts, 8 per token","ctx":1048576,"src":"HF parameter count; HF config.json"},"mistralai/mistral-large-2512":{"arch":"MoE","e":"128 experts, 4 per token","ctx":294912,"p":675,"src":"HF config.json; model name"},"mistralai/mistral-large-4-0":{"arch":"MoE","e":"128 experts, 4 per token","ctx":1048576,"p":1000,"a":52,"src":"HF config.json; model name"},"mistralai/mistral-medium-3-5":{"p":127.7,"arch":"dense","ctx":262144,"src":"HF parameter count; HF config.json"},"mistralai/mistral-small-3.2-24b-instruct":{"p":24.0,"arch":"dense","ctx":131072,"src":"HF parameter count; HF config.json"},"qwen/qwen3-30b-a3b-instruct-2507":{"p":30.5,"arch":"MoE","e":"128 experts, 8 per token","ctx":262144,"a":3.0,"src":"HF parameter count; HF config.json"},"qwen/qwen3.5-122b-a10b":{"p":125.1,"arch":"MoE","e":"256 experts, 8 per token","ctx":262144,"a":10.0,"src":"HF parameter count; HF config.json"},"qwen/qwen3.5-397b-a17b":{"p":403.4,"arch":"MoE","e":"512 experts, 10 per token","ctx":262144,"a":17.0,"src":"HF parameter count; HF config.json"},"qwen/qwen3.6-35b-a3b":{"p":36.0,"arch":"MoE","e":"256 experts, 8 per token","ctx":262144,"a":3.0,"src":"HF parameter count; HF config.json"},"google/gemma-3-27b-it":{"p":27.4,"arch":"dense","src":"HF parameter count; model name"},"google/gemma-4-26b-a4b-it":{"p":25.8,"arch":"MoE","e":"128 experts","ctx":262144,"a":4.0,"src":"HF parameter count; HF config.json"},"google/gemma-4-31b-it":{"p":31.3,"arch":"dense","ctx":262144,"src":"HF parameter count; HF config.json"},"openai/gpt-oss-120b":{"p":116.8,"arch":"MoE","e":"128 experts, 4 per token","ctx":131072,"src":"HF parameter count; HF config.json"},"meta-llama/llama-3.3-70b-instruct":{"p":70.6,"arch":"dense","src":"HF parameter count; model name"},"meta-llama/llama-4-scout":{"p":108.6,"a":17,"arch":"MoE","e":"16 experts","src":"HF parameter count; model name"},"meta-llama/llama-4-maverick":{"p":401.6,"a":17,"arch":"MoE","e":"128 experts","src":"HF parameter count; model name"},"NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4":{"p":30.5,"arch":"MoE","e":"128 experts, 8 per token","ctx":262144,"a":3.0,"src":"HF parameter count; HF config.json"}};
// The DGX's other models. whisper: the served CTranslate2 conversion has no parameter count on HF; its
// upstream openai/whisper-large-v3-turbo has 808.9M (32 encoder, 4 decoder layers). translategemma's
// config is gated; it is Gemma 3 based (dense). pyannote publishes no count: a pipeline of models.
Object.assign(MODEL_FACTS,{'google/translategemma-12b-it':{p:12.2,arch:'dense',src:'HF parameter count; Gemma 3 family (config gated)'},
  'deepdml/faster-whisper-large-v3-turbo-ct2':{p:0.81,arch:'encoder-decoder',e:'32 encoder + 4 decoder layers',src:'HF openai/whisper-large-v3-turbo (served as a CTranslate2 int8 conversion)'},
  'OpenMOSS-Team/MOSS-Transcribe-Diarize':{p:0.91,arch:'audio LM',ctx:131072,src:'HF parameter count; HF config.json'},
  'pyannote/speaker-diarization-community-1':{arch:'pipeline',e:'segmentation + speaker embedding + PLDA clustering',src:'HF model card files'}});
// which container serves which DGX model (port for the reader)
// whisper prints a clip's length as mm:ss.sss, or hh:mm:ss.sss from an hour up; both read as seconds
const WHISPER_AUDIO='container:"faster-whisper" "Processing audio with duration" | extract_regexp "duration (?:(?P<h>[0-9]+):)?(?P<m>[0-9]+):(?P<s>[0-9.]+)$" | format if (h:"") "0" as h | math h*3600 + m*60 + s as sec';
const DGX_CT={'NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4':['vllm-prod-vllm',8003],'google/translategemma-12b-it':['vllm-translate',8005],
  'deepdml/faster-whisper-large-v3-turbo-ct2':['faster-whisper',8000],'pyannote/speaker-diarization-community-1':['pyannote',8001],'OpenMOSS-Team/MOSS-Transcribe-Diarize':['moss',8004]};
const mfact=full=>MODEL_FACTS[String(full).replace(/:.*$/,'')]||null;
// weights-only memory: 4-bit ~0.56 B/param (scales add ~12%), 8-bit ~1.05; an MoE loads every expert,
// so it needs memory for its total size, not its active size. KV cache for the context comes on top.
const memGB=p=>[Math.ceil(p*0.56),Math.ceil(p*1.05)];
const gb=v=>v>=1000?(v/1000).toFixed(1)+' TB':v+' GB';
function factCells(F){const hx=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const td=(v,t)=>'<td class=u style="white-space:nowrap"'+(t?' title="'+hx(t)+'"':'')+'>'+v+'</td>';
  if(!F)return td('&mdash;')+td('&mdash;')+td('&mdash;')+td('&mdash;');
  const ap=F.approx?'~':'',src=F.src+(F.approx?'. Packed weights: size not confirmed':''),m=F.p?memGB(F.p):null;
  const sz=p=>p>=1000?(p/1000).toFixed(1)+'T':(p>=100?Math.round(p):p)+'B',ex=/(\d+) experts(?:, (\d+) per token)?/.exec(F.e||'');
  return td(F.p?ap+sz(F.p)+(F.a?' <span class=muted style="font-size:11px">'+F.a+'B active</span>':''):'&mdash;',src)
    +td(F.arch==='MoE'?'MoE'+(ex?' '+ex[1]+(ex[2]?'&times;'+ex[2]:''):''):(F.arch||'&mdash;'),(F.e?F.arch+': '+F.e+'. ':'')+src)
    +td(F.ctx?(F.ctx>=1e6?Math.round(F.ctx/1048576)+'M':Math.round(F.ctx/1024)+'k'):'&mdash;')
    +td(m?ap+gb(m[0])+' / '+gb(m[1]):'&mdash;',src);}
// a long list in a narrow cell: the first two, then "+N", the whole list on hover
function short(l,n=2){const hx=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  return '<td class=u title="'+hx(l.join(', '))+'">'+hx(l.slice(0,n).join(', '))+(l.length>n?' <span class=muted>+'+(l.length-n)+'</span>':'')+'</td>';}
// ---- Who called: the gateway key (LiteLLM, mini and prod), not the OpenRouter key that paid.
// OpenRouter only knows the paying key, and keys were shared (eval-harness's aliases used the
// podcast key until 2026-10-30), so per-project spend comes from the gateways' own logs: the mini's
// "LiteLLM_DailyUserSpend" (litellm-pg datasource) and prod's litellm_model_* (box="prod", pushed by
// chipi/infra spend-to-vm.sh). Gateway dollars are LiteLLM's own price estimate, not OpenRouter's
// bill. OpenRouter keys no gateway uses are "direct". Same completed UTC days as everything else.
const CALLERPROJ=[[/^eval-harness$/,'Evals'],[/^fleet-/,'Fleets'],[/^(proj-podcast|podcast-)/,'Close Listening'],[/^proj-orrery/,'Orrery'],[/^hub-/,'Homelab']];
const DIRECTKEYS=['pi-key','photo-key','opencode-key','Default key'];
// the gateway's direct-provider models (DIRECTMODELS, from the mini LiteLLM's config) as a SQL list
const DIRECT_IN=Object.keys(DIRECTMODELS).map(m=>"'"+m.replace(/'/g,"''")+"'").join(',')||"''";
const VB_NONE={qwen:'no balance API (token plan)','z-ai':'no balance API'};
const DIRECT_NAME={deepseek:'DeepSeek',qwen:'Qwen (Alibaba)','z-ai':'Z (GLM)',moonshotai:'Kimi (Moonshot)'};
async function gatewayCallers(p){
  gatewayCallers.c=gatewayCallers.c||{};const c=gatewayCallers.c[p];if(c&&Date.now()-c.t<300000)return c.v;
  const rg=spendRange(p),out=[];if(!rg.R){gatewayCallers.c[p]={t:Date.now(),v:out};return out;}
  // tDir/uDir: calls the gateway sent straight to a vendor (DeepSeek, Qwen, Z, Kimi): paid, not on OpenRouter's bill
  const get=(gw,key)=>{let r=out.find(x=>x.gw===gw&&x.key===key);if(!r){r={gw,key,usd:0,uDir:0,tOR:0,tLoc:0,tDir:0,req:0,proj:(CALLERPROJ.find(([re])=>re.test(key))||[0,'Other'])[1]};out.push(r);}return r;};
  try{
    const d0=new Date(Date.now()-rg.O*1000-rg.R*1000).toISOString().slice(0,10),d1=new Date(Date.now()-rg.O*1000).toISOString().slice(0,10);
    const sql="SELECT COALESCE(v.key_alias, '(no alias)') AS k, CASE WHEN d.custom_llm_provider='openrouter' OR d.model LIKE 'openrouter/%' THEN 'or' WHEN d.model IN ("+DIRECT_IN+") THEN 'dir' ELSE 'loc' END AS s,"
      +" SUM(d.spend) AS u, SUM(d.prompt_tokens)+SUM(d.completion_tokens) AS t, SUM(d.api_requests) AS r"
      +" FROM \"LiteLLM_DailyUserSpend\" d LEFT JOIN \"LiteLLM_VerificationToken\" v ON v.token = d.api_key"
      +" WHERE d.date >= '"+d0+"' AND d.date < '"+d1+"' GROUP BY 1,2";
    const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
      body:JSON.stringify({queries:[{refId:'G',datasource:{uid:'litellm-pg'},rawSql:sql,format:'table'}],from:'now-31d',to:'now'})})).json();
    const f=r.results.G.frames[0],n=f.schema.fields.map(x=>x.name),col=k=>f.data.values[n.indexOf(k)]||[];
    col('k').forEach((k,i)=>{const x=get('mini',k),s=col('s')[i];x.usd+= +col('u')[i];x.req+= +col('r')[i];
      if(s==='or')x.tOR+= +col('t')[i];else if(s==='dir'){x.tDir+= +col('t')[i];x.uDir+= +col('u')[i];}else x.tLoc+= +col('t')[i];});
  }catch(e){}
  const W='window="'+p+'"',by=async e=>q('sum by (key_alias, provider) (last_over_time('+e+'{box="prod",'+W+'}[2h]))');
  (await by('litellm_model_usd')).forEach(r=>{get('prod',r.metric.key_alias).usd+= +r.value[1];});
  (await by('litellm_model_tokens')).forEach(r=>{const x=get('prod',r.metric.key_alias);if(r.metric.provider==='openrouter')x.tOR+= +r.value[1];else x.tLoc+= +r.value[1];});
  (await by('litellm_model_requests')).forEach(r=>{get('prod',r.metric.key_alias).req+= +r.value[1];});
  const v=out.filter(x=>x.usd>=0.0005||x.tOR+x.tLoc+x.tDir>0);
  gatewayCallers.c[p]={t:Date.now(),v};return v;
}
async function spendModels(){
  const p=spendPeriod;
  // a slower call for an earlier period must not overwrite the period now selected
  const set=(id,h)=>{if(spendPeriod!==p)return;const e=document.getElementById(id);if(e&&e.innerHTML!==h)e.innerHTML=h;};
  const usd=x=>'$'+(x>=100?x.toFixed(0):x.toFixed(2));
  const tk=v=>v>=1e9?(v/1e9).toFixed(1)+'B':v>=1e6?(v/1e6).toFixed(1)+'M':v>=1e3?(v/1e3).toFixed(0)+'k':String(Math.round(v));
  const hx=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const rg=spendRange(p),W='window="'+p+'"',L='[2h]';
  set('sp_range',rg.label);
  // the chat route's answers by backend (status-job.js from the mini LiteLLM's spend log, same windows): the X3
  // and the DGX are free; the cloud step is the Alibaba token plan (list price; the plan is prepaid), OpenRouter
  // before 2026-12-04 (its card only while the window still holds OpenRouter answers)
  {const by2=async qq=>{const m={};(await q(qq)).forEach(r=>m[r.metric.backend]=+r.value[1]);return m;};
   const ac=await by2('last_over_time(hub_assistant_calls{'+W+'}'+L+')'),au=await by2('last_over_time(hub_assistant_usd{'+W+'}'+L+')');
   const B=[['x3','X3, local','#hosts/x3',' target=_self','free'],['dgx','DGX, prod vLLM','#hosts/dgx',' target=_self','free'],
     ['alibaba','Cloud: Alibaba token plan','https://modelstudio.console.alibabacloud.com/','',null],['openrouter','Cloud: OpenRouter (before 4 Dec)','https://openrouter.ai/activity','',null]];
   const t=B.reduce((a,[k])=>a+(ac[k]||0),0),pct=n=>t?' &middot; '+Math.round(100*n/t)+'%':'';
   set('sp_assistant',!Object.keys(ac).length?'<div class=muted>no data yet (the hub job writes it every 5 minutes)</div>':
     B.filter(([k])=>k!=='openrouter'||(ac[k]||0)>0).map(([k,h,href,tgt,free])=>{const n=ac[k]||0;
       return '<a class=card href="'+href+'"'+tgt+'><h3>'+h+'</h3><div class=cv>'+n+' answers</div><span class=muted>'+(free||usd(au[k]||0)+(k==='alibaba'?' list price':''))+pct(n)+'</span></a>';}).join(''));}
  // the token plan's usage by purpose (status-job.js, hub_plan_*): fixed windows, so not the selected period; a
  // 15 min lookback because the job rewrites every series each 5 minutes and a model that left the window must go
  {const PW=['today','7d'],P=[['coding','Coding (claude-gw, opencode, pi)'],['bakeoff','Coding bake-off'],['chat','Chat'],['grading','Grading'],['other','Other']];
   const pg=async(n,l)=>{const m={};(await q('last_over_time('+n+'{window="'+l+'"}[15m])')).forEach(r=>{const k=r.metric.purpose+'|'+(r.metric.model||'');m[k]=+r.value[1];});return m;};
   const d={};
   for(const w of PW)d[w]={c:await pg('hub_plan_calls',w),p:await pg('hub_plan_prompt_tokens',w),o:await pg('hub_plan_completion_tokens',w),mc:await pg('hub_plan_model_calls',w),mt:await pg('hub_plan_model_tokens',w)};
   const val=(m,k)=>m[k+'|']||0;
   set('sp_plan',!Object.keys(d.today.c).length&&!Object.keys(d['7d'].c).length?'<div class=muted>no data yet (the hub job writes it every 5 minutes)</div>':
     P.map(([k,h])=>'<div class=card><h3>'+h+'</h3>'+PW.map(w=>'<div class=cv>'+tk(val(d[w].p,k)+val(d[w].o,k))+' <span class=muted>'+(w==='7d'?'7 days':w)+'</span></div>'
       +'<span class=muted>'+val(d[w].c,k)+' calls &middot; '+tk(val(d[w].p,k))+' in &middot; '+tk(val(d[w].o,k))+' out</span>').join('')+'</div>').join('')
     +PW.map(w=>{const ms=Object.keys(d[w].mt).map(x=>{const[pu,mo]=x.split('|');return{pu,mo,t:d[w].mt[x],c:d[w].mc[x]||0};}).sort((a,b)=>b.t-a.t);
       return '<div class=card><h3>Models, '+(w==='7d'?'last 7 days':w)+'</h3>'+(ms.length?ms.map(x=>'<span class=muted>'+hx(x.mo)+' ('+hx(x.pu)+'): '+tk(x.t)+' &middot; '+x.c+' calls</span>').join('<br>'):'<span class=muted>no calls</span>')+'</div>';}).join(''));}
  // the two Anthropic API accounts (status-job.js, hub_anthropic_*): fixed windows; 30 days against the $200 credit
  {const AW=['today','7d','30d'],AA=[['automation','Account A: automation','claude-auto-*'],['evals','Account B: evals','claude-eval-* and the Claude eval arms']],CREDIT=200;
   const ag=async(n,w,by)=>{const m={};(await q('last_over_time('+n+'{window="'+w+'"}[15m])')).forEach(r=>{m[by(r.metric)]=+r.value[1];});return m;};
   const d={};
   for(const w of AW)d[w]={u:await ag('hub_anthropic_usd',w,m=>m.account),c:await ag('hub_anthropic_calls',w,m=>m.account),
     mu:await ag('hub_anthropic_model_usd',w,m=>m.account+'|'+m.model+'|'+m.key),mc:await ag('hub_anthropic_model_calls',w,m=>m.account+'|'+m.model+'|'+m.key)};
   set('sp_anthropic',!Object.keys(d['30d'].u).length?'<div class=muted>no data yet (the hub job writes it every 5 minutes)</div>':
     AA.map(([a,h,groups])=>{const u30=d['30d'].u[a]||0,pc=Math.min(100,Math.round(100*u30/CREDIT)),col=pc>=90?'#e06c75':pc>=70?'#e5c07b':'#98c379';
       const ms=Object.keys(d['30d'].mu).filter(k=>k.startsWith(a+'|')).map(k=>{const[,mo,ke]=k.split('|');return{mo,ke,u:d['30d'].mu[k],c:d['30d'].mc[k]||0};}).sort((x,y)=>y.u-x.u);
       return '<div class=card><h3>'+h+'</h3><div class=cv>'+usd(u30)+' <span class=muted>of $'+CREDIT+', 30 days</span></div>'
         +'<div style="height:6px;background:#26263a;border-radius:3px;margin:4px 0 6px"><div style="height:6px;width:'+pc+'%;background:'+col+';border-radius:3px"></div></div>'
         +'<span class=muted>'+pc+'% used &middot; '+(d['30d'].c[a]||0)+' calls</span><br>'
         +['today','7d'].map(w=>'<span class=muted>'+(w==='7d'?'7 days':w)+': '+usd(d[w].u[a]||0)+' &middot; '+(d[w].c[a]||0)+' calls</span>').join('<br>')
         +'<br><span class=muted style="font-size:12px">'+hx(groups)+'</span></div>'
         +'<div class=card><h3>'+h.split(':')[0]+': models, 30 days</h3>'+(ms.length?ms.slice(0,12).map(x=>'<span class=muted>'+hx(x.mo)+' ('+hx(x.ke)+'): '+usd(x.u)+' &middot; '+x.c+' calls</span>').join('<br>'):'<span class=muted>no calls</span>')+'</div>';}).join(''));}
  const one=async qq=>{const r=await q(qq);return r.length?+r[0].value[1]:0;};
  const vm=expr=>expr.replace(/\[R\]/g,'['+rg.R+'s] offset '+rg.O+'s');
  // ---- one row per (source, key, vendor, model, served by) ----
  const rows=[],get=(src,key,ven,model,by,full)=>{const k=[src,key,ven,model,by].join('|');let r=rows.find(x=>x.k===k);if(!r){r={k,src,key,ven,model,by,full:full||model,usd:0,i:0,o:0,req:0};rows.push(r);}return r;};
  const lbl=['key','vendor','model','provider'];
  const orq=async(name,extra)=>q('sum by (key, vendor, model, provider) (last_over_time('+name+'{'+W+',key!=""'+(extra?','+extra:'')+'}'+L+'))');
  (await orq('openrouter_model_usd')).forEach(r=>{const m=r.metric;get('OpenRouter',m.key,m.vendor,m.model.replace(/^[^/]+\//,''),m.provider,m.model).usd+= +r.value[1];});
  (await orq('openrouter_model_tokens','kind="prompt"')).forEach(r=>{const m=r.metric;get('OpenRouter',m.key,m.vendor,m.model.replace(/^[^/]+\//,''),m.provider,m.model).i+= +r.value[1];});
  (await orq('openrouter_model_tokens','kind="completion"')).forEach(r=>{const m=r.metric;get('OpenRouter',m.key,m.vendor,m.model.replace(/^[^/]+\//,''),m.provider,m.model).o+= +r.value[1];});
  (await orq('openrouter_model_requests')).forEach(r=>{const m=r.metric;get('OpenRouter',m.key,m.vendor,m.model.replace(/^[^/]+\//,''),m.provider,m.model).req+= +r.value[1];});
  // Direct to a vendor's own API through the mini gateway (DeepSeek, Qwen, Z, Kimi; DIRECTMODELS from its
  // config). Dollars are LiteLLM's price estimate per call, not the vendor's bill. dvDay: 14 daily $ per vendor.
  const dvDay={};
  if(rg.R&&DIRECT_IN!=="''")try{
    const pg=async(id,sql)=>{const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
        body:JSON.stringify({queries:[{refId:id,datasource:{uid:'litellm-pg'},rawSql:sql,format:'table'}],from:'now-31d',to:'now'})})).json();
      const f=r.results[id].frames[0],n=f.schema.fields.map(x=>x.name);return k=>f.data.values[n.indexOf(k)]||[];};
    const d0=new Date(Date.now()-rg.O*1000-rg.R*1000).toISOString().slice(0,10),d1=new Date(Date.now()-rg.O*1000).toISOString().slice(0,10);
    const c=await pg('D',"SELECT COALESCE(v.key_alias,'(no alias)') AS k, d.model AS m, SUM(d.spend) AS u, SUM(d.prompt_tokens) AS i, SUM(d.completion_tokens) AS o, SUM(d.api_requests) AS r"
      +" FROM \"LiteLLM_DailyUserSpend\" d LEFT JOIN \"LiteLLM_VerificationToken\" v ON v.token = d.api_key"
      +" WHERE d.date >= '"+d0+"' AND d.date < '"+d1+"' AND d.model IN ("+DIRECT_IN+") GROUP BY 1,2");
    c('k').forEach((k,i)=>{const m=String(c('m')[i]),ven=DIRECTMODELS[m]||'unknown',name=m.replace(/^[^/]+\//,''),r=get('Direct',k,ven,name,'LiteLLM (mini)',ven+'/'+name);
      r.usd+= +c('u')[i];r.i+= +c('i')[i];r.o+= +c('o')[i];r.req+= +c('r')[i];});
    const st=new Date(Date.now()-14*86400000).toISOString().slice(0,10),base=Date.now()-14*86400000;
    const c2=await pg('E',"SELECT d.model AS m, d.date AS dt, SUM(d.spend) AS u FROM \"LiteLLM_DailyUserSpend\" d WHERE d.date >= '"+st+"' AND d.model IN ("+DIRECT_IN+") GROUP BY 1,2");
    c2('m').forEach((m,i)=>{const di=Math.floor((Date.parse(String(c2('dt')[i]).slice(0,10))-base)/86400000)+1;if(di<0||di>=14)return;
      for(const v of [DIRECTMODELS[m]||'unknown','_'])(dvDay[v]=dvDay[v]||Array(14).fill(0))[di]+= +c2('u')[i];});
  }catch(e){}
  // vLLM on the DGX: its own counters, every caller; vendor read from the model name
  const venOf=n=>{const l=n.toLowerCase();for(const v of ['qwen','gemma','llama','mistral','deepseek','nemotron','gpt-oss','phi'])if(l.includes(v))return v==='gpt-oss'?'openai':(v==='gemma'?'google':(v==='llama'?'meta-llama':(v==='nemotron'?'nvidia':(v==='phi'?'microsoft':(v==='mistral'?'mistralai':v)))));return 'unknown';};
  if(rg.R){
    const vq=async e=>{const m={};(await q(vm(e))).forEach(r=>m[r.metric.model_name]=+r.value[1]);return m;};
    const vi=await vq('sum by (model_name) (increase(vllm:prompt_tokens_total{instance="dgx-llm-1"}[R]))'),vo=await vq('sum by (model_name) (increase(vllm:generation_tokens_total{instance="dgx-llm-1"}[R]))'),
          vr=await vq('sum by (model_name) (increase(vllm:request_success_total{instance="dgx-llm-1"}[R]))');
    for(const n of new Set([...Object.keys(vi),...Object.keys(vo)])){if(!(vi[n]||vo[n]))continue;const r=get('vLLM','DGX vLLM (all callers)',venOf(n),n.split('/').pop(),'DGX',n);r.i+=vi[n]||0;r.o+=vo[n]||0;r.req+=vr[n]||0;}
  }
  // Ollama on the DGX, X3, MacBook: per-request log lines, no model or key in them
  if(rg.R)try{
    const to=Date.now()-rg.O*1000,from=to-rg.R*1000,names={'dgx-llm-1':'DGX','x3':'X3','macbook':'MacBook'};
    const vls=async expr=>{const m={};const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
        body:JSON.stringify({queries:[{refId:'O',datasource:{uid:'victorialogs'},expr,queryType:'stats'}],from:String(from),to:String(to)})})).json();
      (r.results.O.frames||[]).forEach(f=>{const fl=f.schema.fields[f.schema.fields.length-1],v=f.data.values[f.data.values.length-1];if(fl&&fl.labels)m[fl.labels.instance]=(m[fl.labels.instance]||0)+ +(v[v.length-1]||0);});return m;};
    const oi=await vls('job:"ollama" "prompt eval time =" | extract_regexp "prompt eval time = +[0-9.]+ ms / +(?P<n>[0-9]+) tokens" | stats by (instance) sum(n) as t');
    const oo=await vls('job:"ollama" "eval time =" -"prompt eval time" | extract_regexp "eval time = +[0-9.]+ ms / +(?P<n>[0-9]+) tokens" | stats by (instance) sum(n) as t');
    const oq=await vls('job:"ollama" "prompt eval time =" | stats by (instance) count() as t');
    for(const h of new Set([...Object.keys(oi),...Object.keys(oo)])){const r=get('Ollama','Ollama (no key)','unknown','Ollama models (not logged)',names[h]||h);r.i+=oi[h]||0;r.o+=oo[h]||0;r.req+=oq[h]||0;}
  }catch(e){}
  // Speech on the DGX: pyannote and moss count their own requests (/metrics); faster-whisper has no
  // /metrics, so its access and "Processing audio with duration" log lines give requests and audio.
  if(rg.R)try{
    const n1=async e=>{const r=await q(vm(e));return r.length?+r[0].value[1]:0;};
    const to=Date.now()-rg.O*1000,from=to-rg.R*1000;
    const ls=async expr=>{const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
        body:JSON.stringify({queries:[{refId:'W',datasource:{uid:'victorialogs'},expr,queryType:'stats'}],from:String(from),to:String(to)})})).json();
      const o={};((r.results.W||{}).frames||[]).forEach(f=>{const l=f.schema.fields[1].labels||{},v=f.data.values[1];o[l.__name__]=+v[v.length-1]||0;});return o;};
    const [dz,ms,wq,wa,dza,msa]=await Promise.all([n1('sum(increase_pure(http_requests_total{job="pyannote-app",handler="/v1/diarize"}[R]))'),
      n1('sum(increase_pure(http_requests_total{job="moss-app",handler="/v1/transcribe"}[R]))'),
      ls('container:"faster-whisper" "POST /v1/audio/transcriptions" | stats count() as n'),
      ls(WHISPER_AUDIO+' | stats sum(sec) as sec'),
      n1('sum(increase(audio_seconds_total{job="pyannote-app",endpoint="/v1/diarize"}[R]))'),
      n1('sum(increase(audio_seconds_total{job="moss-app",endpoint="/v1/transcribe"}[R]))')]);
    const sp=(ven,full,req,audio)=>{if(!req)return;const r=get('Speech','DGX speech (all callers)',ven,full.split('/').pop(),'DGX',full);r.req+=req;r.audio=(r.audio||0)+(audio||0);};
    sp('openai','deepdml/faster-whisper-large-v3-turbo-ct2',wq.n,wa.sec||0);
    sp('pyannote','pyannote/speaker-diarization-community-1',dz,dza);sp('openmoss','OpenMOSS-Team/MOSS-Transcribe-Diarize',ms,msa);
  }catch(e){}
  const sum=(xs,f)=>xs.reduce((a,x)=>a+(x[f]||0),0),src=n=>rows.filter(r=>r.src===n);
  // ---- Totals ----
  const today=await one('sum(last_over_time(openrouter_key_usd{window="day"}'+L+'))');
  const fl=rg.R?await one(vm('sum(sum_over_time(signal_fleet_cost_usd{service="triage-fleet"}[R]))'))+await one(vm('sum(sum_over_time(bugfix_fleet_cost_usd[R]))')):0;
  const cr=await one('max(last_over_time(openrouter_account_usd{kind="credits"}'+L+')) - max(last_over_time(openrouter_account_usd{kind="usage"}'+L+'))');
  // credit left per direct vendor from their balance APIs (DeepSeek, Kimi); Z and Qwen have none for our keys
  const vb=await HubStatus.vendorBalances(HS),vbHave=[...new Set(vb.map(x=>x.vendor))],SYM={USD:'$',CNY:'&yen;'};
  const vbFmt=v=>{const r=vb.filter(x=>x.vendor===v);return r.length?r.map(x=>(x.left<0?'-':'')+(SYM[x.currency]||x.currency+' ')+Math.abs(x.left).toFixed(2)).join(' + '):(v in VB_NONE?VB_NONE[v]:'no data');};
  const t=n=>sum(src(n),'i')+sum(src(n),'o'),card=(ti,v,sub,ms)=>'<a class=card'+(ms!=null?' data-msrc="'+ms+'"':'')+'><h3>'+ti+'</h3><div class=cv>'+v+'</div>'
    +(Array.isArray(sub)?'<div class=subkv>'+sub.filter(Boolean).map(([l,x])=>'<span>'+l+'</span><b>'+x+'</b>').join('')+'</div>':(sub?'<span class=muted>'+sub+'</span>':''))+'</a>';
  const allT=t('OpenRouter')+t('Direct')+t('vLLM')+t('Ollama');
  // 14-day daily lines: OpenRouter spend (account, from the vendor-day gauges), vLLM tokens, Ollama tokens
  const vdd={};(await q('last_over_time(openrouter_vendor_day_usd'+L+')')).forEach(r=>vdd[r.metric.day]=(vdd[r.metric.day]||0)+ +r.value[1]);
  const orLine=dayArr(vdd);
  const vtk=(await dayGauge('openrouter_vendor_day_tokens'))._||null,kDay=await dayGauge('openrouter_key_day_usd','key'),kTok=await dayGauge('openrouter_key_day_tokens','key');
  const mDay=await dayGauge('openrouter_model_day_usd','model');
  const vLine=await daily('sum(increase(vllm:prompt_tokens_total{instance="dgx-llm-1"}[1d])) + sum(increase(vllm:generation_tokens_total{instance="dgx-llm-1"}[1d]))');
  let oLine=null;try{const e=Date.now(),st=e-14*86400000;
    const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
      body:JSON.stringify({queries:[{refId:'D',datasource:{uid:'victorialogs'},expr:'job:"ollama" "eval time =" | extract_regexp "eval time = +[0-9.]+ ms / +(?P<n>[0-9]+) tokens" | stats sum(n) as t',queryType:'statsRange',step:'1d'}],from:String(st),to:String(e)})})).json();
    const f=(r.results.D.frames||[])[0];if(f){const ts=f.data.values[0],vs=f.data.values[f.data.values.length-1];oLine=Array(14).fill(0);ts.forEach((t0,i)=>{const k=Math.floor((+t0-st)/86400000);if(k>=0&&k<14)oLine[k]+= +vs[i]||0;});
      oLine=oLine.map((v,k)=>st+(k+1)*86400000<=OLLAMA_LOGS_FROM?null:v);}}catch(x){}
  const add=(...ls)=>{const ok=ls.filter(Boolean);return ok.length?ok[0].map((_,i)=>ok.some(l=>l[i]!=null)?ok.reduce((p,l)=>p+(l[i]||0),0):null):null;};
  const spR=n=>src('Speech').find(r=>r.model.startsWith(n))||{},orU=sum(src('OpenRouter'),'usd');
  // Ollama per host (DGX, X3, MacBook), from the per-host rows above;
  // the X3's tokens are in its Ollama log (job=ollama, service=ollama; service=assistant before 2026-11-19)
  const oH=h=>{const rr=src('Ollama').filter(r=>r.by===h);return sum(rr,'i')+sum(rr,'o');};
  const oRows=['DGX','X3','MacBook'].filter(h=>oH(h)).map(h=>['Ollama &middot; '+h,tk(oH(h))]);
  // the four vendors paid directly, each with its own line even at $0, so a missing one shows as $0, not as absent
  const dU=sum(src('Direct'),'usd'),dVen=v=>sum(src('Direct').filter(r=>r.ven===v),'usd');
  const dRows=Object.keys(DIRECT_NAME).map(v=>[DIRECT_NAME[v],usd(dVen(v))]);
  set('sp_totals',card('All tokens',tk(allT)+sparkT(add(vtk,vLine,oLine)),[['OpenRouter',tk(t('OpenRouter'))],t('Direct')?['Direct',tk(t('Direct'))]:null,['vLLM',tk(t('vLLM'))],['Ollama',tk(t('Ollama'))]],'')
    +card('Local tokens',tk(t('vLLM')+t('Ollama'))+sparkT(add(vLine,oLine)),[['vLLM (DGX)',tk(t('vLLM'))],...oRows,['Cost','$0']],'vLLM')
    +(sum(src('Speech'),'req')?card('Speech requests',Math.round(sum(src('Speech'),'req')).toLocaleString(),
      [['Whisper',Math.round(spR('faster-whisper').req||0).toLocaleString()],['Audio',Math.round((spR('faster-whisper').audio||0)/3600).toLocaleString()+' h'],
       ['Diarization',Math.round(spR('speaker-diarization').req||0).toLocaleString()],spR('MOSS').req?['MOSS',Math.round(spR('MOSS').req).toLocaleString()]:null],'Speech'):'')
    +card('OpenRouter spend',usd(orU)+sparkT(orLine),[['Requests',Math.round(sum(src('OpenRouter'),'req')).toLocaleString()],['Today (live)',usd(today)]],'OpenRouter')
    +card('Direct to vendors',usd(dU)+sparkT(dvDay._||null),[...dRows,['Requests',Math.round(sum(src('Direct'),'req')).toLocaleString()],['With OpenRouter',usd(orU+dU)]],'Direct')
    +card('OpenRouter fleets',usd(fl),[['Share',orU?(fl/orU*100).toFixed(1)+'%':'&mdash;'],['Fleets','triage + bug-fix']])
    +card('OpenRouter credit left','<span style="'+(cr<1?'color:#f85149':'')+'">'+usd(cr)+'</span>',[['Top up','openrouter.ai']])
    +card('Direct vendor credit left',vbHave.length+' of '+Object.keys(DIRECT_NAME).length,Object.keys(DIRECT_NAME).map(v=>[DIRECT_NAME[v],vbFmt(v)])));
  // ---- By caller ----
  const cl=await gatewayCallers(p),dKeys={};
  // mini callers' daily tokens over 14 days, one query (prod's gateway pushes period totals only)
  const cLine={};try{const st=new Date(Date.now()-14*86400000).toISOString().slice(0,10);
    const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
      body:JSON.stringify({queries:[{refId:'C',datasource:{uid:'litellm-pg'},rawSql:"SELECT COALESCE(v.key_alias,'(no alias)') AS k, d.date AS dt, SUM(d.prompt_tokens)+SUM(d.completion_tokens) AS t FROM \"LiteLLM_DailyUserSpend\" d LEFT JOIN \"LiteLLM_VerificationToken\" v ON v.token = d.api_key WHERE d.date >= '"+st+"' GROUP BY 1,2",format:'table'}],from:'now-15d',to:'now'})})).json();
    const f=r.results.C.frames[0],n=f.schema.fields.map(x=>x.name),c=k=>f.data.values[n.indexOf(k)]||[],base=Date.now()-14*86400000;
    c('k').forEach((k,i)=>{const di=Math.floor((Date.parse(String(c('dt')[i]).slice(0,10))-base)/86400000)+1;if(di>=0&&di<14)(cLine[k]=cLine[k]||Array(14).fill(0))[di]+= +c('t')[i];});}catch(x){}
  rows.filter(r=>r.src==='OpenRouter'&&DIRECTKEYS.includes(r.key)).forEach(r=>{const x=dKeys[r.key]=dKeys[r.key]||{usd:0,t:0};x.usd+=r.usd;x.t+=r.i+r.o;});
  const orBill=sum(src('OpenRouter'),'usd'),gwDir=cl.reduce((a,x)=>a+(x.uDir||0),0),gwOR=cl.reduce((a,x)=>a+x.usd-(x.uDir||0),0),dir=Object.values(dKeys).reduce((a,x)=>a+x.usd,0);
  // local-only (vLLM / Ollama) costs nothing: its big number is tokens, not $0
  const big=(u,t)=>u>=0.005||!t?usd(u):tk(t)+' <span class=muted style="font-size:12px;font-weight:400">tokens</span>';
  const ccard=(t,b,tok,sub)=>'<a class="card site"><h3>'+t+'</h3><div class=cv>'+b+'</div><div class=kv>'+tok+'</div>'+(sub?'<span class=muted style="font-size:12px">'+sub+'</span>':'')+'</a>';
  const cT=x=>x.tOR+x.tLoc+(x.tDir||0);
  set('sp_callers',cl.sort((a,b)=>b.usd-a.usd||cT(b)-cT(a)).map(x=>ccard(hx(x.key),big(x.usd,cT(x))+(x.gw==='mini'&&cLine[x.key]?sparkT(cLine[x.key]):''),'<span>Project</span><b>'+x.proj+'</b><span>Tokens</span><b>'+tk(cT(x))+[x.tDir?tk(x.tDir)+' direct':'',x.tLoc?tk(x.tLoc)+' local':''].filter(Boolean).map(s=>' ('+s+')').join('')+'</b><span>Via</span><b>'+x.gw+' gateway &middot; '+Math.round(x.req).toLocaleString()+' req</b>')).join('')
    +Object.entries(dKeys).filter(([k,x])=>x.usd>=0.005).map(([k,x])=>ccard(hx(k),usd(x.usd),'<span>Project</span><b>Other</b><span>Tokens</span><b>'+tk(x.t)+'</b><span>Via</span><b>direct to OpenRouter</b>')).join('')
    +(t('Ollama')?ccard('Ollama (no gateway)',big(0,t('Ollama'))+sparkT(oLine),'<span>Project</span><b>Evals</b><span>Requests</span><b>'+Math.round(sum(src('Ollama'),'req')).toLocaleString()+'</b><span>Via</span><b>straight to Ollama</b>'):'')
    +(t('vLLM')?ccard('vLLM (all callers)',big(0,t('vLLM'))+sparkT(vLine),'<span>Requests</span><b>'+Math.round(sum(src('vLLM'),'req')).toLocaleString()+'</b><span>Note</span><b>gateway callers above are part of it</b>'):''));
  const gap=orBill-gwOR-dir;
  set('sp_callers_note','Gateway callers: '+usd(gwOR)+' (LiteLLM&#39;s own price estimate) + direct keys '+usd(dir)+' = '+usd(gwOR+dir)+' against OpenRouter&#39;s bill of '+usd(orBill)
    +' ('+(gap>=0?'+':'')+usd(gap).replace('$','$')+' difference: pricing estimates, and calls by keys no gateway logs).'
    +(gwDir>=0.005?' Not in that comparison: '+usd(gwDir)+' the gateway sent straight to a vendor (DeepSeek, Qwen, Z, Kimi), also LiteLLM&#39;s estimate.':''));
  // ---- group helper ----
  const group=f=>{const g={};rows.forEach(r=>{const k=f(r);const x=g[k]=g[k]||{k,usd:0,i:0,o:0,req:0,src:new Set(),rows:[]};x.usd+=r.usd;x.i+=r.i;x.o+=r.o;x.req+=r.req;x.audio=(x.audio||0)+(r.audio||0);x.src.add(r.src);x.rows.push(r);});
    return Object.values(g).filter(x=>x.usd>=0.005||x.i+x.o>0||x.req>0).sort((a,b)=>b.usd-a.usd||(b.i+b.o)-(a.i+a.o));};
  const srcTag=x=>[...x.src].join(' + ');
  // ---- By key ----
  const life={};(await q('max by (key) (last_over_time(openrouter_key_usd{window="total"}'+L+'))')).forEach(r=>life[r.metric.key]=+r.value[1]);
  set('sp_keys',group(r=>r.key).map(x=>{const top={};x.rows.forEach(r=>top[r.model]=(top[r.model]||0)+r.usd+(r.i+r.o)*1e-9);
    const tops=Object.entries(top).sort((a,b)=>b[1]-a[1]).slice(0,2).map(e=>hx(e[0]));
    const kl=x.src.has('OpenRouter')?kDay[x.k]:(x.src.has('Direct')?null:(x.src.has('vLLM')?vLine:oLine));
    return '<a class="card site"><h3>'+hx(x.k)+'</h3><div class=cv>'+(x.src.has('OpenRouter')||x.src.has('Direct')?usd(x.usd):(x.src.has('Speech')?Math.round(x.req).toLocaleString()+' <span class=muted style="font-size:12px;font-weight:400">requests</span>':big(0,x.i+x.o)))+sparkT(kl)+'</div><div class=kv><span>Tokens</span><b>'+tk(x.i+x.o)+'</b><span>Top</span><b>'+(tops.join(', ')||'&mdash;')+'</b>'
      +'<span>Source</span><b>'+srcTag(x)+'</b>'+(life[x.k]!=null?'<span>Lifetime</span><b>'+usd(life[x.k])+'</b>':'')+'</div></a>';}).join('')||'<div class=muted>nothing in this period</div>');
  // ---- By vendor ----
  const vd={};(await q('last_over_time(openrouter_vendor_day_usd'+L+')')).forEach(r=>{(vd[r.metric.vendor]=vd[r.metric.vendor]||{})[r.metric.day]=+r.value[1];});
  const days=[...new Set(Object.values(vd).flatMap(o=>Object.keys(o)))].sort().slice(-14);
  set('sp_vendor',group(r=>r.ven).map(x=>'<a class=card href="https://'+(VENDOR_SITE[x.k]||'openrouter.ai')+'"><h3>'+ico(VENDOR_SITE[x.k])+hx(x.k)+'</h3><div class=cv>'+(x.src.has('OpenRouter')||x.src.has('Direct')?usd(x.usd):big(0,x.i+x.o))+(vd[x.k]||dvDay[x.k]?sparkT(add(vd[x.k]?dayArr(vd[x.k]):null,dvDay[x.k]||null)):'')
    +'</div>'+(x.src.has('OpenRouter')&&x.src.has('Direct')?'<span class=muted>'+usd(sum(x.rows.filter(r=>r.src==='OpenRouter'),'usd'))+' OpenRouter &middot; '+usd(sum(x.rows.filter(r=>r.src==='Direct'),'usd'))+' direct</span><br>':'')+'<span class=muted>'+tk(x.i+x.o)+' tokens &middot; '+srcTag(x)+'</span></a>').join('')||'<div class=muted>nothing in this period</div>');
  // ---- By model: vendor and model in their own columns ----
  const mg=group(r=>r.src+'|'+r.ven+'|'+r.model);
  const mTok=await dayGauge('openrouter_model_day_tokens','model');
  const MM={};
  set('sp_models',mg.map(x=>{const r0=x.rows[0],id=x.k;
    const w=weights(r0.full,r0.src),F=mfact(r0.full),line=r0.src==='OpenRouter'?mDay[r0.full]:(r0.src==='vLLM'?vLine:(r0.src==='Ollama'?oLine:null));
    MM[id]={x,r0,w,F,line,tline:r0.src==='OpenRouter'?mTok[r0.full]:line};
    return '<tr data-src="'+r0.src+'" data-ven="'+hx(r0.ven)+'" data-m="'+hx(r0.model.toLowerCase())+'" data-w="'+w+'" data-u="'+x.usd+'" data-t="'+(x.i+x.o)+'" data-i="'+x.i+'" data-o="'+x.o+'" data-r="'+x.req+'" data-p="'+(F&&F.p||'')+'" data-mem="'+(F&&F.p||'')+'" data-c="'+(F&&F.ctx||'')+'" data-a="'+(F&&F.arch?F.arch.toLowerCase():'none')+'">'
      +'<td class=ven><a href="https://'+(VENDOR_SITE[r0.ven]||'openrouter.ai')+'" title="'+hx(r0.ven)+'">'+ico(VENDOR_SITE[r0.ven])+'<span class=vn>'+hx(r0.ven)+'</span></a></td>'
      +'<td class=mod><a href="#spend/'+p+'/m/'+encodeURIComponent(id)+'" target=_self>'+hx(r0.model)+'</a></td><td>'+sparkT(line)+'</td>'
      +'<td>'+(r0.src==='OpenRouter'||r0.src==='Direct'?usd(x.usd):'$0')+'</td><td>'+(r0.src==='Speech'?(x.audio?Math.round(x.audio/3600)+' h audio':'&mdash;'):tk(x.i+x.o))+'</td><td>'+(r0.src==='Speech'?'&mdash;':tk(x.i)+' / '+tk(x.o))+'</td><td>'+Math.round(x.req).toLocaleString()+'</td>'
      +'<td class=u>'+r0.src+'</td><td class=u style="color:'+(w==='open'?'#3fb950':(w==='proprietary'?'#c8c8e0':'#d29922'))+'">'+w+'</td>'+factCells(F)+'</tr>';}).join('')
    ||'<tr><td class=muted colspan=13>nothing in this period</td></tr>');
  if(spendPeriod===p){MODELS=MM;MODELS_P=p;MODELS_LABEL=rg.label;modelPage();}
  const sel=document.getElementById('sp_mven'),vens=[...new Set(mg.map(x=>x.rows[0].ven))].sort(),cur=sel?sel.value:'';
  if(sel){const h='<option value="">All vendors</option>'+vens.map(v=>'<option'+(v===cur?' selected':'')+'>'+hx(v)+'</option>').join('');if(sel.innerHTML!==h)sel.innerHTML=h;}
  modelFilter();
  // ---- local models by consumer (mini gateway log) ----
  try{
    const d0=new Date(Date.now()-rg.O*1000-rg.R*1000).toISOString().slice(0,10),d1=new Date(Date.now()-rg.O*1000).toISOString().slice(0,10);
    const sql="SELECT COALESCE(v.key_alias, LEFT(d.api_key,8)) AS k, d.model AS m, SUM(d.prompt_tokens) AS i, SUM(d.completion_tokens) AS o, SUM(d.api_requests) AS r"
      +" FROM \"LiteLLM_DailyUserSpend\" d LEFT JOIN \"LiteLLM_VerificationToken\" v ON v.token = d.api_key"
      +" WHERE d.date >= '"+d0+"' AND d.date < '"+d1+"' AND COALESCE(d.custom_llm_provider,'') <> 'openrouter' AND d.model NOT LIKE 'openrouter/%'"
      +" AND d.model NOT IN ("+DIRECT_IN+")"
      +" GROUP BY 1,2 HAVING SUM(d.prompt_tokens)+SUM(d.completion_tokens) > 0 ORDER BY 3 DESC";
    const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
      body:JSON.stringify({queries:[{refId:'L',datasource:{uid:'litellm-pg'},rawSql:sql,format:'table'}],from:'now-31d',to:'now'})})).json();
    const f=r.results.L.frames[0],n=f.schema.fields.map(x=>x.name),c=k=>f.data.values[n.indexOf(k)];
    // prod's gateway: per key x model series pushed by chipi/infra spend-to-vm.sh (box="prod")
    const pr={};for(const [kind,f] of [['prompt','i'],['completion','o']])(await q('sum by (key_alias, model) (last_over_time(litellm_model_tokens{box="prod",window="'+p+'",kind="'+kind+'",provider!="openrouter"}[2h]))')).forEach(r=>{const k=r.metric.key_alias+'|'+r.metric.model;(pr[k]=pr[k]||{i:0,o:0,r:0})[f]+= +r.value[1];});
    (await q('sum by (key_alias, model) (last_over_time(litellm_model_requests{box="prod",window="'+p+'",provider!="openrouter"}[2h]))')).forEach(r=>{const k=r.metric.key_alias+'|'+r.metric.model;(pr[k]=pr[k]||{i:0,o:0,r:0}).r+= +r.value[1];});
    const rowsC=Object.entries(pr).filter(([k,v])=>v.i+v.o>0).sort((a,b)=>(b[1].i+b[1].o)-(a[1].i+a[1].o)).map(([k,v])=>{const [ka,m]=k.split('|');return '<tr><td>prod</td><td>'+hx(ka)+'</td><td>'+hx(m.replace(/^hosted_vllm\//,''))+'</td><td>'+tk(v.i)+' / '+tk(v.o)+'</td><td>'+Math.round(v.r)+'</td></tr>';})
      .concat((c('k')||[]).map((k,i)=>'<tr><td>mini</td><td>'+hx(k)+'</td><td>'+hx(String(c('m')[i]).replace(/^hosted_vllm\//,''))+'</td><td>'+tk(+c('i')[i])+' / '+tk(+c('o')[i])+'</td><td>'+Math.round(+c('r')[i])+'</td></tr>'));
    set('sp_consumers',rowsC.length?rowsC.join(''):'<tr><td class=muted colspan=5>no local-model calls through either gateway in this period</td></tr>');
  }catch(e){set('sp_consumers','<tr><td class=muted colspan=5>gateway logs unavailable</td></tr>');}
}
// ---- Sites tab: one card per probed host, grouped by project, in the Overview card layout.
const SITEGROUPS=[['Close Listening',/closelistening\.app$/],['Orrery',/orrerylearn\.com$/],['Evals',/^evals\.humancopilot\.eu$/],
  ['Websites',/(humancopilot\.eu|markodragoljevic\.com|airandspacehistory\.com|devwhateverops\.com)$/]];
async function siteGroups(){
  const el=document.getElementById('site_groups');if(!el)return;
  const now={},ms={},rq={},er={};
  (await q('max by (host) (last_over_time(probe_success{job="site-probe",run_id=""}[3m]))')).forEach(r=>now[r.metric.host]=+r.value[1]);
  (await q('max by (host) (last_over_time(probe_duration_seconds{job="site-probe"}[3m]))')).forEach(r=>ms[r.metric.host]=+r.value[1]);
  const E='{instance="homelab",window="24h"';
  (await q('sum by (host) (last_over_time(cloudflare_edge_requests'+E+'}[15m]))')).forEach(r=>rq[r.metric.host]=+r.value[1]);
  (await q('sum by (host) (last_over_time(cloudflare_edge_requests'+E+',class=~"5xx_unreachable|5xx_server"}[15m]))')).forEach(r=>er[r.metric.host]=+r.value[1]);
  const um=await umami(),d1=(uptime.c&&uptime.c.d1)||{};
  const pct=v=>v==null?'&mdash;':(v>=0.99995?'100%':(v*100).toFixed(2)+'%');
  const site=h=>h.replace(/^www\./,''),both=(m,h)=>{const a=m[h],b=h.startsWith('www.')?m[site(h)]:m['www.'+h];return a==null&&b==null?null:(a||0)+(b||0);};
  const hosts=Object.keys(now).sort(),groups={};
  for(const h of hosts){const g=(SITEGROUPS.find(([n,re])=>re.test(h))||['Other'])[0];(groups[g]=groups[g]||[]).push(h);}
  const order=SITEGROUPS.map(x=>x[0]).concat(['Other']);
  const html=order.filter(g=>groups[g]).map(g=>'<h4 style="font-size:11px;text-transform:uppercase;letter-spacing:.05em;color:#9a9ac2;margin:14px 0 6px">'+g+'</h4><div class=charts>'
    +groups[g].sort((a,b)=>(um&&um[site(b)]?1:0)-(um&&um[site(a)]?1:0)||a.localeCompare(b)).map(h=>{
      const k=site(h),u=um&&um[k],n=both(rq,h),e=both(er,h),v=d1[h],l=now[h]===0?'down':(v!=null&&v<0.999?'mid':(v==null?'stale':'up'));
      const row=(a,b)=>'<span>'+a+'</span><b>'+b+'</b>';
      return '<a class="card site" href="https://'+h+'" title="'+h+'"><h3><span class="dot '+l+'"></span>'+k+'</h3><div class=kv>'
        +row('Uptime',pct(v)+(ms[h]?' &middot; '+Math.round(ms[h]*1000)+' ms':''))
        +row('Requests',(n!=null?Math.round(n).toLocaleString():'&mdash;')+' &middot; '+(e?Math.round(e):(n!=null?0:'&mdash;'))+' 5xx')
        +row('Visitors',u?u.v24+' &middot; '+u.p24+' views':'&mdash;')+'</div>'
        +(u?spark(u.d).replace(' <svg width=56 height=16','<svg preserveAspectRatio="none"'):'<svg></svg>')+'</a>';}).join('')+'</div>').join('');
  if(el.innerHTML!==html)el.innerHTML=html;
}
// ---- Fleets tab. Triage: needs-you (bug queue + escalations, as before) with the backlog beside
// it, the decision mix, escalations, spend, the last cycle (flotilla) and the signal sources. The bug-fix
// cards (bugfix_fleet_issues) went with the job that wrote them (retired 2026-11-16); fleetDetail() covers it.
async function fleetCards(){
  const set=(id,h)=>{const e=document.getElementById(id);if(e&&e.innerHTML!==h)e.innerHTML=h;};
  const cv=v=>'<div class=cv>'+v+'</div>',mut=t=>'<div class=muted style="font-size:12px">'+t+'</div>';
  const by=async(qq,k)=>{const m={};(await q(qq)).forEach(r=>m[r.metric[k]]=+r.value[1]);return m;};
  const one=async qq=>{const r=await q(qq);return r.length?+r[0].value[1]:null;};
  const usd=x=>'$'+(x||0).toFixed(2);
  // backlog beside needs-you
  const qd=await by('last_over_time(signal_fleet_queue_depth{service="triage-fleet"}[2h])','kind'),old=await one('max(last_over_time(signal_fleet_queue_oldest_age_seconds{service="triage-fleet"}[2h]))');
  const bl=Object.entries(qd).filter(([k,v])=>k!=='bug'&&v>0);
  set('fl_backlog',bl.length?'backlog '+bl.map(([k,v])=>v+' '+k).join(' &middot; ')+(old?' &middot; oldest '+fmtUp(old):''):'');
  // decisions: 7-day count (recurrences left out), 14-day line, 7-day mix; spend is in the shared Spend 7d card
  const dec=await one('sum(count_over_time(signal_fleet_disposition{service="triage-fleet",disposition!="recurrence"}[7d]))');
  const decD=await daily('sum(count_over_time(signal_fleet_disposition{service="triage-fleet",disposition!="recurrence"}[1d]))');
  const mix=await by('sum by (disposition) (count_over_time(signal_fleet_disposition{service="triage-fleet"}[7d]))','disposition');
  const col={file:'#7aa2ff',recurrence:'#8888aa',escalate:'#d29922',dismiss:'#3d3d63'},tot=Object.values(mix).reduce((a,b)=>a+b,0);
  const bar=tot?'<div style="display:flex;height:6px;border-radius:3px;overflow:hidden;margin:6px 0 4px">'+['file','recurrence','escalate','dismiss'].filter(k=>mix[k]).map(k=>'<span style="flex:'+mix[k]+';background:'+col[k]+'"></span>').join('')+'</div>'
    +mut(['file','recurrence','escalate','dismiss'].filter(k=>mix[k]).map(k=>'<span style="color:'+col[k]+'">&#9632;</span> '+mix[k]+' '+k).join(' &middot; ')+' (7d)'):'';
  set('fl_dec',cv((dec==null?'&mdash;':Math.round(dec))+spark(decD))+bar);
  const esc=await one('sum(last_over_time(signal_fleet_escalations_7d{service="triage-fleet"}[2h]))'),escD=await daily('sum(count_over_time(signal_fleet_disposition{service="triage-fleet",disposition="escalate"}[1d]))');
  set('fl_esc',cv((esc==null?'&mdash;':Math.round(esc))+spark(escD))+mut('line: escalations per day, 14 days'));
  // last triage cycle: flotilla's triage/cycle routine since the switch (2026-11-11); one flotilla_run
  // series per status, autonomy and version, so the newest series is the last run
  const cy=(await q('tlast_over_time(flotilla_run{routine="triage/cycle",status!="skipped"}[1d])')).sort((a,b)=>b.value[1]-a.value[1])[0];
  const ct=cy?+cy.value[1]:null,cs=cy?await one('last_over_time(flotilla_run_seconds{routine="triage/cycle",autonomy="'+cy.metric.autonomy+'"}[1d])'):null;
  const ok=cy&&cy.metric.status==='ok',age=ct?Date.now()/1000-ct:null;
  set('fl_cycle',cv(cy?'<span style="color:'+(ok?'#3fb950':'#f85149')+'">'+cy.metric.status+'</span>':'&mdash;')+mut((age!=null?fmtUp(age)+' ago':'no cycle in 24h')+(cs?' &middot; '+cs.toFixed(0)+' s':'')+(cy?' &middot; '+cy.metric.autonomy+(cy.metric.version?' &middot; '+cy.metric.version:''):'')));
  // sources
  const pr=await by('last_over_time(signal_fleet_probes{service="triage-fleet"}[1d])','source'),gs=await by('last_over_time(signal_fleet_glitchtip_sync{service="triage-fleet"}[1d])','kind');
  set('fl_src',cv(Object.keys(pr).length+' sources')+mut('watching '+Object.keys(pr).sort().join(', ')+(gs.mapped!=null?'<br>GlitchTip: '+Math.round(gs.mapped||0)+' mapped &middot; '+Math.round(gs.merged||0)+' merged &middot; '+Math.round(gs.resolved||0)+' resolved'+(gs.errors?' &middot; <span style=color:#f85149>'+Math.round(gs.errors)+' errors</span>':''):'')));
  const tdot=document.getElementById('fl_tdot');if(tdot)tdot.className='dot '+(!cy?'stale':(!ok?'down':(age!=null&&age>7200?'mid':'up')));
}
// ---- Automation tab: flotilla's fleets (one card per fleet, a row per routine it reports) and n8n.
// flotilla_run has one series per routine, status, autonomy and version; the newest of a routine is its
// last run. A routine named with "@v2" is a shadow or a new version of the one before the "@".
async function automation(){
  const FL='https://flotilla.tail6d0ed4.ts.net';
  const set=(id,h)=>{const e=document.getElementById(id);if(e&&e.innerHTML!==h)e.innerHTML=h;};
  const mut=t=>'<div class=muted style="font-size:12px">'+t+'</div>',now=Date.now()/1000;
  const by=async qq=>{const m={};(await q(qq)).forEach(r=>m[r.metric.routine]=+r.value[1]);return m;};
  const up=(await q('max by (version) (last_over_time(flotilla_up[15m]))'))[0];
  const runs=await q('tlast_over_time(flotilla_run[7d])');
  const okAt=await by('max by (routine) (flotilla_routine_last_success_timestamp_seconds)');
  const fresh=await by('max by (routine) (flotilla_routine_freshness_seconds)');
  const spend=await by('max by (routine) (last_over_time(flotilla_spend_day_usd[2h]))'),DAYS=await runDays();
  const last={};runs.forEach(r=>{const k=r.metric.routine,t=+r.value[1];if(!last[k]||t>last[k].t)last[k]={t,status:r.metric.status,autonomy:r.metric.autonomy};});
  const names=[...new Set([...Object.keys(last),...Object.keys(okAt),...Object.keys(fresh)])].filter(Boolean).sort();
  const fleets={};names.forEach(n=>{const f=n.split('/')[0];(fleets[f]=fleets[f]||[]).push(n);});
  const dotOf=n=>{const l=last[n],ok=okAt[n],w=fresh[n];
    if(l&&l.status==='error')return 'down';
    if(ok&&w)return now-ok<=w*1.5?'up':'mid';
    if(l&&now-l.t<86400)return l.status==='ok'||l.status==='skipped'?'up':'mid';
    return 'stale';};
  const rank={down:3,mid:2,up:1,stale:0};
  const cards=Object.keys(fleets).sort().map(f=>{
    const rows=fleets[f].map(n=>{const l=last[n],d=dotOf(n),r=n.slice(f.length+1),base=r.split('@')[0];
      const when=l?fmtUp(now-l.t)+' ago':(okAt[n]?'ok '+fmtUp(now-okAt[n])+' ago':'no run in 7d');
      const what=l?'<span style="color:'+(l.status==='error'?'#f85149':l.status==='ok'?'#3fb950':'#8888aa')+'">'+l.status+'</span> '+when:when;
      return '<div style="display:flex;gap:6px;align-items:baseline;font-size:12px;margin:3px 0"><span class="dot '+d+'"></span>'
        +'<a href="'+FL+'/fleets/'+encodeURIComponent(f)+'/'+encodeURIComponent(base)+'" style="flex:1">'+r+'</a>'
        +'<span class=muted>'+what+(spend[n]>=0.005?' &middot; $'+spend[n].toFixed(2)+' today':'')+'</span>'+dayStrip(DAYS[n])+'</div>';}).join('');
    const worst=fleets[f].map(dotOf).sort((a,b)=>rank[b]-rank[a])[0];
    return '<div class=card style="flex:0 1 370px;min-width:330px"><h3><span class="dot '+worst+'"></span><a href="'+FL+'/fleets/'+encodeURIComponent(f)+'">'+f+'</a>'
      +' <span class=muted style="font-weight:400">'+fleets[f].length+' routine'+(fleets[f].length>1?'s':'')+'</span></h3>'+rows+'</div>';});
  set('au_fleets',cards.length?cards.join(''):'<div class=muted>no flotilla metrics</div>');
  set('au_fver',up?(up.metric.version||'')+(+up.value[1]?'':' &middot; down'):'no heartbeat');
  const fd=document.getElementById('au_fdot');if(fd)fd.className='dot '+(!up?'stale':(+up.value[1]?'up':'down'));
  // n8n: its own /metrics, scraped as job="n8n"
  const nUp=(await q('max(last_over_time(up{job="n8n"}[15m]))'))[0],nv=(await q('max by (version) (last_over_time(n8n_version_info[1h]))'))[0];
  const nAct=(await q('max(last_over_time(n8n_active_workflow_count[1h]))'))[0],nOk=nUp&&+nUp.value[1]>0;
  set('au_n8n','<div class=cv>'+(nUp?(nOk?'<span style="color:#3fb950">up</span>':'<span style="color:#f85149">down</span>'):'&mdash;')+'</div>'
    +mut((nv?nv.metric.version+' &middot; ':'')+(nAct?(+nAct.value[1]).toFixed(0)+' active workflow'+(+nAct.value[1]===1?'':'s'):'workflows unknown')));
  const nd=document.getElementById('au_ndot');if(nd)nd.className='dot '+(!nUp?'stale':(nOk?'up':'down'));
  // n8n's egress proxy, from its log lines in VictoriaLogs (container n8n-egress): a refused connection logs
  // only its decision, an allowed one also a close line, with `error` set when it failed. Alerts on the same
  // queries: rules.yaml, group n8n-egress.
  const E='container:="n8n-egress" ',cnt=async s=>{const r=(await vlq(E+'_time:7d '+s+' | stats count() as n'))[0];return r?+r.n:0;};
  const okN=await cnt('msg:"CANONICAL-PROXY-CN-CLOSE" -error:!""'),refN=await cnt('allow:false'),errN=await cnt('error:!""');
  const t0=Math.floor(Date.now()/864e5)-13,days=Array(14).fill(null);
  (await vlq(E+'_time:14d msg:"CANONICAL-PROXY-CN-CLOSE" | stats by (_time:1d) count() as n')).forEach(r=>{const i=Math.floor(Date.parse(r._time)/864e5)-t0;if(i>=0&&i<14)days[i]=+r.n;});
  const fi=days.findIndex(x=>x!=null);for(let i=Math.max(fi,0);i<14&&fi>=0;i++)if(days[i]==null)days[i]=0;
  const hs=await vlq(E+'_time:7d msg:"CANONICAL-PROXY-CN-CLOSE" | stats by (requested_host) count() as n | sort by (n desc) | limit 3');
  const lr=(await vlq(E+'_time:7d allow:false | sort by (_time desc) | limit 1'))[0];
  const ag=t=>{const s=Date.now()/1000-Date.parse(t)/1000;return s<3600?Math.round(s/60)+' min ago':s<86400?Math.round(s/3600)+' h ago':Math.round(s/86400)+' d ago';};
  const hx=s=>String(s||'').replace(/:443$/,'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const parts=[[okN,'#3fb950','allowed'],[refN,'#d29922','refused'],[errN,'#f85149','failed']],tot=okN+refN+errN;
  set('au_egress','<div class=cv>'+tot.toLocaleString()+spark(days)+'</div>'
    +(tot?'<div style="display:flex;height:6px;border-radius:3px;overflow:hidden;margin:6px 0 4px">'+parts.filter(p=>p[0]).map(p=>'<span style="flex:'+p[0]+';background:'+p[1]+'"></span>').join('')+'</div>':'')
    +mut(parts.map(p=>'<span style="color:'+p[1]+'">&#9632;</span> '+p[0]+' '+p[2]).join(' &middot; '))
    +(hs.length?mut(hs.map(r=>hx(r.requested_host)+' '+r.n).join(' &middot; ')):'')
    +mut(lr?'last refused: '+hx(lr.requested_host)+', '+ag(lr._time):'nothing refused in 7 days')
    +mut('line: connections per day, 14 days'));
}
// ---- Automation tab, per-fleet detail (every fleet but triage, which has its own cards above) and the
// RFC-0014 case cards. Runs come from flotillad's "run end" log lines in VictoriaLogs (status, duration, spend,
// and on a failure the run's output in `detail`); a fleet is the routine name's prefix.
const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'})[c]);
async function vlq(query){try{const t=await(await fetch('/vl/select/logsql/query',{method:'POST',body:new URLSearchParams({query})})).text();
  return t.split('\n').filter(Boolean).map(l=>JSON.parse(l));}catch(e){return[];}}
const RUN_END='service:flotillad (msg:"run end" OR msg:"shadow run end")';
// One time frame on the whole tab: counts and spend over the last 7 days against the 7 before, lines over 14
// days (one point per UTC day), states (needs you, last cycle, backup age) as they are now.
// runDays(): flotillad's "run end" lines per UTC day, routine and status, shared by the overview strips and the
// fleet sections; cached for the refresh.
async function runDays(){
  if(runDays.p&&Date.now()-runDays.t<240000)return runDays.p;runDays.t=Date.now();
  runDays.p=(async()=>{const rows=await vlq('_time:14d '+RUN_END+' | stats by (_time:1d, routine, status) count() n, sum(spend_usd) usd, quantile(0.5, duration_s) p50');
    const mid=Math.floor(Date.now()/86400000)*86400,D={};
    rows.forEach(r=>{const i=13-Math.round((mid-Date.parse(r._time)/1000)/86400);if(i<0||i>13||!r.routine)return;
      const d=D[r.routine]=D[r.routine]||{};const s=d[r.status]=d[r.status]||{n:Array(14).fill(0),usd:Array(14).fill(0),p50:Array(14).fill(null)};
      s.n[i]+= +r.n;s.usd[i]+= +r.usd||0;s.p50[i]=+r.p50;});
    return D;})();
  return runDays.p;
}
// a routine's last 14 days as squares: red a day with a failure, green with an ok run, grey only skipped, dark none
function dayStrip(d){if(!d)return '';const c=[];for(let i=0;i<14;i++){const e=d.error&&d.error.n[i],o=d.ok&&d.ok.n[i],s=d.skipped&&d.skipped.n[i];
  c.push('<span title="'+(13-i)+'d ago: '+(o||0)+' ok, '+(e||0)+' failed" style="display:inline-block;width:5px;height:9px;margin-left:1px;border-radius:1px;background:'+(e?'#f85149':o?'#3fb950':s?'#55556b':'#22222f')+'"></span>');}
  return '<span style="white-space:nowrap">'+c.join('')+'</span>';}
async function fleetDetail(){
  const FL='https://flotilla.tail6d0ed4.ts.net',now=Date.now()/1000;
  const mut=t=>'<div class=muted style="font-size:12px">'+t+'</div>',cv=v=>'<div class=cv>'+v+'</div>';
  const card=(h,body,href)=>(href?'<a class=card href="'+href+'"':'<div class=card')+' style="flex:0 1 270px;min-width:230px"><h3>'+h+'</h3>'+body+(href?'</a>':'</div>');
  const sq=c=>'<span style="color:'+c+'">&#9632;</span> ';
  const bar=parts=>{const p=parts.filter(x=>x[1]>0);return p.length?'<div style="display:flex;height:6px;border-radius:3px;overflow:hidden;margin:6px 0 4px">'+p.map(([,v,c])=>'<span style="flex:'+v+';background:'+c+'"></span>').join('')+'</div>'+mut(p.map(([k,v,c])=>sq(c)+(typeof v==='number'&&v%1?'$'+v.toFixed(2):Math.round(v).toLocaleString())+' '+k).join(' &middot; ')):'';};
  const sum=a=>a.reduce((x,y)=>x+(y||0),0),add=(a,b)=>a.map((x,i)=>(x||0)+((b&&b[i])||0));
  const dur=s=>s==null?'&mdash;':s<60?s.toFixed(1)+' s':(s/60).toFixed(1)+' min';
  const [D,cur,prev,fails,hbD]=await Promise.all([runDays(),
    vlq('_time:7d '+RUN_END+' | stats by (routine, status) count() n, sum(spend_usd) usd, quantile(0.5, duration_s) p50'),
    vlq('_time:7d offset 7d '+RUN_END+' | stats by (routine) count() n, sum(spend_usd) usd'),
    vlq('_time:7d '+RUN_END+' status:error | sort by (_time desc) | limit 500 | fields _time, routine, run_id, detail'),
    vlq('_time:14d '+RUN_END+' routine:"platform/heartbeat" | stats by (_time:1d, status) count() n')]);
  const fleetOf=r=>String(r||'').split('/')[0],F={},named=a=>a.filter(r=>r.routine);
  const fl=f=>F[f]=F[f]||{st:{ok:0,error:0,skipped:0},usd:0,prevUsd:0,prevN:0,r:{},fails:[]};
  named(cur).forEach(r=>{const x=fl(fleetOf(r.routine)),k=r.routine.slice(fleetOf(r.routine).length+1),y=x.r[k]=x.r[k]||{ok:0,error:0,skipped:0,usd:0,p50:null};
    x.st[r.status]=(x.st[r.status]||0)+ +r.n;y[r.status]=(y[r.status]||0)+ +r.n;x.usd+= +r.usd||0;y.usd+= +r.usd||0;if(r.status==='ok')y.p50=+r.p50;});
  named(prev).forEach(r=>{const x=fl(fleetOf(r.routine));x.prevUsd+= +r.usd||0;x.prevN+= +r.n;});
  named(fails).forEach(r=>fl(fleetOf(r.routine)).fails.push(r));
  // a failure's own words: its FAIL lines if it has any, else its last lines
  const words=d=>{const l=String(d||'').split('\n').map(s=>s.trim()).filter(Boolean),f=l.filter(s=>/FAIL|Error|error/.test(s));return esc((f.length?f:l.slice(-2)).slice(0,3).join(' · ').slice(0,240));};
  const cause=d=>{d=String(d||'');return /Errno|Read-only file system|No such file|Permission denied|postgres|store error/i.test(d)?'store / files':/worker/i.test(d)?'worker':/model|litellm|timed out|APIError/i.test(d)?'model':/proxy|egress|407/i.test(d)?'proxy':'other';};
  const CAUSE_COL={worker:'#d29922',model:'#7aa2ff','proxy':'#bc8cff','store / files':'#f85149',other:'#8888aa'};
  const RCOL=['#7aa2ff','#3fb950','#d29922','#bc8cff','#56d4dd','#f0883e'];
  const shared=f=>{const x=F[f],tot=x.st.ok+x.st.error+x.st.skipped,ks=Object.keys(x.r).sort();
    const rd=ks.map(k=>D[f+'/'+k]||{}),daySum=(st,key)=>rd.reduce((a,d)=>add(a,d[st]&&d[st][key]),Array(14).fill(0));
    const runsD=add(add(daySum('ok','n'),daySum('error','n')),daySum('skipped','n')),failD=daySum('error','n'),usdD=['ok','error','skipped'].reduce((a,s)=>add(a,daySum(s,'usd')),Array(14).fill(0));
    const delta=(a,b)=>b?' &middot; '+(a>=b?'&#9650;':'&#9660;')+Math.abs(Math.round((a-b)/b*100))+'% vs the 7 days before':'';
    const lf=x.fails[0],fc={};x.fails.forEach(r=>{const c=cause(r.detail);fc[c]=(fc[c]||0)+1;});
    const slow=ks.filter(k=>x.r[k].p50!=null).sort((a,b)=>x.r[b].p50-x.r[a].p50)[0],slowD=slow&&D[f+'/'+slow]&&D[f+'/'+slow].ok?D[f+'/'+slow].ok.p50:null;
    return [
      card('Runs 7d',cv(tot.toLocaleString()+spark(runsD))+bar([['ok',x.st.ok,'#3fb950'],['failed',x.st.error,'#f85149'],['skipped',x.st.skipped,'#55556b']])
        +mut(ks.map(k=>{const y=x.r[k];return esc(k)+' '+y.ok+(y.error?' / <span style="color:#f85149">'+y.error+'</span>':'');}).join(' &middot; ')+delta(tot,x.prevN)),FL+'/fleets/'+encodeURIComponent(f)),
      card('Failures 7d',cv((x.st.error?'<span style="color:#f85149">'+x.st.error+'</span>':'<span style="color:#3fb950">0</span>')+spark(failD))
        +bar(Object.keys(fc).sort((a,b)=>fc[b]-fc[a]).map(c=>[c,fc[c],CAUSE_COL[c]]))
        +(lf?mut('last '+fmtUp(now-Date.parse(lf._time)/1000)+' ago, '+esc(lf.routine.slice(f.length+1))+': '+words(lf.detail)):mut('no failed run in 7 days')),lf?FL+'/runs/'+encodeURIComponent(lf.run_id):null),
      card('Spend 7d',x.usd>=0.005?cv('$'+x.usd.toFixed(2)+spark(usdD))+bar(ks.filter(k=>x.r[k].usd>=0.005).map((k,i)=>[esc(k),x.r[k].usd,RCOL[i%RCOL.length]]))+mut('the 7 days before $'+x.prevUsd.toFixed(2)+delta(x.usd,x.prevUsd).replace(' vs the 7 days before',''))
        :cv('<span class=muted style="font-size:15px">no model calls</span>')+mut('$0.00 this week &middot; $'+x.prevUsd.toFixed(2)+' the 7 days before')),
      card('Typical run',cv(dur(slow?x.r[slow].p50:null)+spark(slowD))+mut((slow?'slowest: '+esc(slow)+' (line: its median per day)<br>':'')+ks.filter(k=>k!==slow&&x.r[k].p50!=null).map(k=>esc(k)+' '+dur(x.r[k].p50)).join(' &middot; ')))];};
  // each fleet's own cards (states, or what it does), after the shared row
  const own={
    ops:async()=>{const ts=(await q('max(last_over_time(homelab_backup_offsite_last_success_timestamp[3d]))'))[0],by=(await q('max(last_over_time(homelab_backup_offsite_bytes[3d]))'))[0],fi=(await q('max(last_over_time(homelab_backup_offsite_files[3d]))'))[0];
      const ageD=await daily('max(time() - last_over_time(homelab_backup_offsite_last_success_timestamp[3d]))/3600'),byD=await daily('max(last_over_time(homelab_backup_offsite_bytes[3d]))');
      const age=ts?now- +ts.value[1]:null,b0=byD&&byD.find(v=>v!=null),b1=by?+by.value[1]:null;
      return [card('Off-site DB backup',cv((age==null?'&mdash;':'<span style="color:'+(age>129600?'#f85149':'#3fb950')+'">'+fmtUp(age)+' ago</span>')+spark(ageD))
        +mut((b1?(b1/1e6).toFixed(0)+' MB':'')+(fi?' &middot; '+(+fi.value[1])+' files':'')+(b0&&b1?' &middot; '+(b1>=b0?'+':'')+((b1-b0)/1e6).toFixed(0)+' MB in 14 days':'')+'<br>line: its age each day (a missed night is a peak); red after 36 h'))];},
    platform:async()=>{const okD=Array(14).fill(null),erD=Array(14).fill(0),mid=Math.floor(Date.now()/86400000)*86400;
      hbD.forEach(r=>{const i=13-Math.round((mid-Date.parse(r._time)/1000)/86400);if(i<0||i>13)return;if(r.status==='ok')okD[i]=(okD[i]||0)+ +r.n;if(r.status==='error')erD[i]+= +r.n;});
      const rate=okD.map((o,i)=>o==null&&!erD[i]?null:100*(o||0)/((o||0)+erD[i])),x=(F.platform||{}).r||{},h=x.heartbeat||{ok:0,error:0};
      const t=h.ok+h.error;
      return [card('Heartbeat 7d',cv((t?'<span style="color:'+(h.error?'#d29922':'#3fb950')+'">'+(100*h.ok/t).toFixed(1)+'%</span>':'&mdash;')+spark(rate,90,100))
        +mut(h.ok+' passed &middot; '+h.error+' failed<br>checks the scheduler, a worker, the store, the proxy, telemetry and the models; line: pass rate per day'),FL+'/fleets/platform/heartbeat')];},
    bugfix:async()=>{let n='&rarr;';try{const r=await(await fetch('https://api.github.com/search/issues?q=owner%3Achipi+is%3Aissue+is%3Aopen+label%3A%22triage-fleet%2Factionable%22')).json();if(typeof r.total_count==='number')n=String(r.total_count);}catch(e){}
      return [card('Routable now',cv(n)+mut('open issues triage marked actionable (a GitHub search: no history, so no line)'),'https://github.com/search?q=owner%3Achipi+is%3Aissue+is%3Aopen+label%3A%22triage-fleet%2Factionable%22')];}};
  // Cases (flotilla_cases_open, a gauge, and flotilla_case_moves_total, a counter since 2026-11-23 whose first
  // sample holds the store's whole history, so its value is shown as "all time", not as a window). A case's
  // fleet is the routine that opened it, or a hook's project (meetings, platform). Triage files through its
  // ledger, not cases.
  const CST={awaiting_approval:['waiting for you','#bc8cff'],escalated:['escalated','#d29922'],handed_over:['handed over','#7aa2ff'],
    planned:['planned','#56d4dd'],executing:['executing','#f0883e'],checking:['checking','#8888aa']};
  const openC={},movC={};
  (await q('sum by (fleet, status) (flotilla_cases_open)')).forEach(r=>{const v=+r.value[1];if(v>0)(openC[r.metric.fleet]=openC[r.metric.fleet]||{})[r.metric.status]=v;});
  (await q('sum by (fleet, to, resolution) (flotilla_case_moves_total{to=~"detected|closed"})')).forEach(r=>{const m=movC[r.metric.fleet]=movC[r.metric.fleet]||{opened:0,closed:0,how:{}},v=Math.round(+r.value[1]);
    if(r.metric.to==='detected')m.opened+=v;else{m.closed+=v;const k=(r.metric.resolution||'other').replace(/_/g,' ');m.how[k]=(m.how[k]||0)+v;}});
  const casesCard=f=>{const o=openC[f]||{},m=movC[f];if(!m&&!Object.keys(o).length)return null;
    const tot=Object.values(o).reduce((a,b)=>a+b,0),wait=o.awaiting_approval||0,ks=Object.keys(o).sort((a,b)=>o[b]-o[a]);
    return card('Cases',cv(tot+(wait?' <a href="'+FL+'/approvals" style="font-size:13px;color:#bc8cff">'+wait+' waiting for you &rarr;</a>':''))
      +bar(ks.map(k=>[(CST[k]||[k.replace(/_/g,' ')])[0],o[k],(CST[k]||[0,'#55556b'])[1]]))
      +(tot?'':mut('none open'))
      +(m?mut('all time: '+m.opened+' opened &middot; '+m.closed+' closed'+(m.closed?' ('+Object.keys(m.how).map(k=>m.how[k]+' '+esc(k)).join(', ')+')':'')):''),FL+'/cases');};
  const html=[];
  for(const f of Object.keys(F).sort()){const x=F[f],lf=x.fails[0];if(!Object.keys(x.r).length)continue;
    const row1='<div class=charts>'+shared(f).join('')+'</div>';
    if(f==='triage'){const t=document.getElementById('au_sh_triage');if(t&&t.innerHTML!==shared(f).join(''))t.innerHTML=shared(f).join('');continue;}
    const cc=casesCard(f),mine=(cc?[cc]:[]).concat(own[f]?await own[f]():[]);
    const dot=lf&&now-Date.parse(lf._time)/1000<86400?'down':(x.st.error?'mid':'up');
    html.push('<div style="margin:0 0 22px"><h2><span class="dot '+dot+'"></span><a href="'+FL+'/fleets/'+encodeURIComponent(f)+'">'+esc(f)+' fleet &rarr;</a> <span class=muted style="font-size:13px;font-weight:400">in flotilla</span></h2>'
      +row1+(mine.length?'<div class=charts>'+mine.join('')+'</div>':'')+'</div>');}
  const el=document.getElementById('au_detail'),h=html.join('');if(el&&el.innerHTML!==h)el.innerHTML=h;
  // RFC-0014 cases: each one's n8n flows (n8n's per-workflow counters, which restart at zero when n8n does, so
  // increase()) and flotilla's side (its hook calls, and the runs of the routines the case uses)
  const CASES=[{name:'Case 3: a meeting into decisions and follow-ups',hook:'meeting',fleets:['meetings','plumbing'],
    flows:[['case3meetinghook','Drive notes &rarr; flotilla'],['case3createtasks','create_tasks &rarr; Google Tasks'],['case3postdecisio','post_decisions &rarr; Google Doc']],
    links:[['Drive folder','https://drive.google.com/drive/folders/19-16sCI6H6egNTbB1G6RJx6cdVdJnq5Q'],['Decisions Doc','https://docs.google.com/document/d/1uzHJ3t00ZdVsUlyLHQdYLo05z-Ugd5FnRLU8V4BW0os/edit'],['Tasks','https://tasks.google.com/'],['Approvals',FL+'/approvals']]}];
  const wf=async m=>{const o={};(await q('sum by (workflow_id) (increase(n8n_workflow_'+m+'_total[7d]))')).forEach(r=>o[r.metric.workflow_id]=Math.round(+r.value[1]));return o;};
  const st=await wf('started'),bad=await wf('failed'),N8='https://n8n.tail6d0ed4.ts.net',out=[];
  for(const c of CASES){const hk=await vlq('_time:7d service:flotillad msg:"hook call" hook:"'+c.hook+'" | stats by (how) count() n'),hm={};hk.forEach(r=>hm[r.how]=+r.n);
    const hkD=Array(14).fill(0),mid=Math.floor(Date.now()/86400000)*86400;
    (await vlq('_time:14d service:flotillad msg:"hook call" hook:"'+c.hook+'" how:opened | stats by (_time:1d) count() n')).forEach(r=>{const i=13-Math.round((mid-Date.parse(r._time)/1000)/86400);if(i>=0&&i<14)hkD[i]+= +r.n;});
    const cr={};Object.keys(D).filter(r=>c.fleets.includes(fleetOf(r))).forEach(r=>{const d=D[r];cr[r]=sum(['ok','error','skipped'].map(s=>d[s]?sum(d[s].n.slice(7)):0));});
    const rows=[];for(const [id,label] of c.flows){const s=st[id]||0,b=bad[id]||0,ln=await daily('sum(increase(n8n_workflow_started_total{workflow_id="'+id+'"}[1d]))');
      rows.push('<div style="display:flex;gap:6px;align-items:center;font-size:12px;margin:3px 0"><span class="dot '+(b?'down':(s?'up':'stale'))+'"></span><a href="'+N8+'/workflow/'+id+'" style="flex:1">'+label+'</a>'
        +'<span class=muted>'+s+' runs'+(b?' &middot; <span style="color:#f85149">'+b+' failed</span>':'')+'</span>'+spark(ln)+'</div>');}
    out.push('<div class=card style="flex:1 1 520px"><h3>'+c.name+'</h3>'+rows.join('')
      +'<div style="margin-top:6px">'+mut('flotilla, 7 days: hook <b>'+c.hook+'</b> opened '+(hm.opened||0)+' case'+((hm.opened||0)===1?'':'s')+(hm.replay?' &middot; '+hm.replay+' replays':'')+' '+spark(hkD))+'</div>'
      +bar(Object.keys(cr).sort().map((r,i)=>[esc(r),cr[r],RCOL[i%RCOL.length]]))
      +(Object.keys(cr).length?'':mut('its routines (meetings/*, plumbing/*) have not run yet'))
      +mut(c.links.map(([t,u])=>'<a href="'+u+'">'+t+'</a>').join(' &middot; '))+'</div>');}
  const ce=document.getElementById('au_cases'),ch=out.join('');if(ce&&ce.innerHTML!==ch)ce.innerHTML=ch;
}
// By model filters (source, vendor, text) and the totals row that follows them; client-side only.
let modelSrc='';
function modelFilter(){
  const ven=(document.getElementById('sp_mven')||{}).value||'',txt=((document.getElementById('sp_mq')||{}).value||'').toLowerCase(),wt=(document.getElementById('sp_mw')||{}).value||'',ar=(document.getElementById('sp_ma')||{}).value||'';
  let u=0,i=0,o=0,r=0,n=0;
  document.querySelectorAll('#sp_models tr[data-src]').forEach(tr=>{const d=tr.dataset,show=(!modelSrc||d.src===modelSrc)&&(!ven||d.ven===ven)&&(!wt||d.w===wt)&&(!ar||d.a===ar)&&(!txt||d.m.includes(txt));
    tr.style.display=show?'':'none';if(show){u+= +d.u;i+= +d.i;o+= +d.o;r+= +d.r;n++;}});
  const tk=v=>v>=1e9?(v/1e9).toFixed(1)+'B':v>=1e6?(v/1e6).toFixed(1)+'M':v>=1e3?(v/1e3).toFixed(0)+'k':String(Math.round(v));
  const f=document.getElementById('sp_mtotal');if(f)f.innerHTML='<td>Total</td><td>'+n+' models</td><td></td><td>$'+u.toFixed(2)+'</td><td>'+tk(i+o)+'</td><td>'+tk(i)+' / '+tk(o)+'</td><td>'+Math.round(r).toLocaleString()+'</td><td></td><td></td><td></td><td></td><td></td><td></td>';
  modelSort();
}
// column sorting: click a header; numbers sort high first, text A-Z; a second click reverses
let mSortK='u',mSortDir=-1;
const M_NUM=['u','t','i','r','p','c','mem'];
function modelSort(){const tb=document.getElementById('sp_models');if(!tb)return;const num=M_NUM.includes(mSortK);
  [...tb.querySelectorAll('tr[data-src]')].sort((a,b)=>{const x=a.dataset[mSortK]||'',y=b.dataset[mSortK]||'';const ex=x===''||x==='none',ey=y===''||y==='none';
    if(ex!==ey)return ex?1:-1;return (num?(+x-+y):x.localeCompare(y))*mSortDir;}).forEach(tr=>tb.appendChild(tr));
  document.querySelectorAll('table.models th[data-k]').forEach(th=>{th.style.cursor='pointer';const t=th.textContent.replace(/ [\u25B2\u25BC]$/,'');th.textContent=t+(th.dataset.k===mSortK?(mSortDir<0?' \u25BC':' \u25B2'):'');});}
document.querySelector('table.models thead')?.addEventListener('click',e=>{const th=e.target.closest('th[data-k]');if(!th)return;
  const k=th.dataset.k;if(k===mSortK)mSortDir=-mSortDir;else{mSortK=k;mSortDir=M_NUM.includes(k)?-1:1;}modelSort();});
document.getElementById('sp_mw')?.addEventListener('change',modelFilter);
document.getElementById('sp_ma')?.addEventListener('change',modelFilter);
document.getElementById('sp_totals')?.addEventListener('click',e=>{const c=e.target.closest('a.card[data-msrc]');if(!c)return;
  const a=document.querySelector('#sp_msrc a[data-v="'+c.dataset.msrc+'"]');if(a)a.click();document.getElementById('sp_mfilter')?.scrollIntoView({behavior:'smooth',block:'start'});});
document.getElementById('sp_msrc')?.addEventListener('click',e=>{const a=e.target.closest('a');if(!a)return;modelSrc=a.dataset.v;
  document.querySelectorAll('#sp_msrc a').forEach(x=>x.classList.toggle('on',x===a));modelFilter();});
document.getElementById('sp_mven')?.addEventListener('change',modelFilter);
document.getElementById('sp_mq')?.addEventListener('input',modelFilter);
// Tabs: the hash picks one (#overview default), so links and the back button work.
// Hosts has sub-tabs (#hosts/prod default, #hosts/apps, #hosts/mini, #hosts/dgx, #hosts/x3, #hosts/ci-1, #hosts/delivery).
const TABS=['overview','projects','sites','levels','ci','hosts','automation','spend'],SUBS=['prod','apps','mini','dgx','x3','ci-1','svc-1','delivery'];
// Projects: #projects/<app>/<period>/<compare>, rendered by hub-project.js from the page's proxies.
const PJ_SRC={now:()=>Date.now()/1000,
  async vmRange(e,s,en,st){const j=await(await fetch('/vm/api/v1/query_range?query='+encodeURIComponent(e)+'&start='+s+'&end='+en+'&step='+st)).json();return((j.data.result[0]||{}).values||[]).map(p=>[+p[0],+p[1]]);},
  async vmAt(e,t){const j=await(await fetch('/vm/api/v1/query?query='+encodeURIComponent(e)+'&time='+t)).json();const r=j.data.result[0];return r?+r.value[1]:null;},
  async vmVec(e,t){const j=await(await fetch('/vm/api/v1/query?query='+encodeURIComponent(e)+'&time='+t)).json();return j.data.result;},
  async sql(s){const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
      body:JSON.stringify({queries:[{refId:'A',datasource:{uid:'umami-pg'},rawSql:s,format:'table'}],from:'now-1y',to:'now'})})).json();
    const f=((r.results||{}).A||{}).frames;if(!f||!f[0])return[];const n=f[0].schema.fields.map(x=>x.name),v=f[0].data.values;
    return (v[0]||[]).map((_,i)=>Object.fromEntries(n.map((k,j)=>[k,v[j][i]])));},
  async vl(q){const t=await(await fetch('/vl/select/logsql/query',{method:'POST',body:new URLSearchParams({query:q})})).text();return t.split('\n').filter(Boolean).map(l=>JSON.parse(l));},
  async vt(q){const t=await(await fetch('/vt/select/logsql/query',{method:'POST',body:new URLSearchParams({query:q})})).text();return t.split('\n').filter(Boolean).map(l=>JSON.parse(l));}};
// Service levels (hub-slo.js): the status job's slo.json as it is, drawn on the Levels tab, the Overview card
// and the Projects band; the page computes no number, and numbers older than 15 minutes are grey.
let SLO_DOC=null;
async function sloLevels(){
  try{const r=await fetch('/slo.json',{cache:'no-store'});SLO_DOC=r.ok?await r.json():null;}catch(e){SLO_DOC=null;}
  sloPaint();
}
function sloPaint(){
  const v=HubSlo.view(SLO_DOC,Date.now()/1000),set=(id,h)=>{const e=document.getElementById(id);if(e&&e.innerHTML!==h)e.innerHTML=h;};
  set('slo_tab',HubSlo.levelsHtml(v));set('ov_slo',HubSlo.cardHtml(v));
  const a=location.hash.slice(1).split('/')[1];
  set('pj_slo',location.hash.startsWith('#projects')?HubSlo.bandHtml(v,HubProject.APPS[a]?a:'cl'):'');
}
// CI (hub-ci.js): the CI job's ci.json as it is, drawn on the CI tab; the page computes no number, and numbers
// older than 15 minutes are grey.
// Routes: #ci (the list), #ci/runs/<page>/<repo>/<result> (paged, filtered: in the hash, so reload and back keep them),
// #ci/run/<repo>/<id> (one run: ci-runs/<repo>/<id>.json, and each finished job's ci-logs/<repo>/<job>.txt, read once).
// The 30 s refresh redraws only when the text changed, and keeps each log block's scroll.
let CI_DOC=null,CI_LOADED=false,CI_RUN={key:'',st:'loading',d:null},CI_LOGS={},CI_SEEN='',CI_SLOTS={};
async function ciTab(){
  try{const r=await fetch('/ci.json',{cache:'no-store'});CI_DOC=r.ok?await r.json():null;}catch(e){CI_DOC=null;}
  CI_LOADED=true;ciPaint();await ciRoute();
}
// The Slot pressure cards (one per box) are the CI numbers that come from VictoriaMetrics (the runners' slot gauges), read per period and again after 2 minutes.
async function ciSlots(){
  const rt=HubCi.parseRoute(location.hash),per=rt&&rt.kind==='list'?rt.period:null;
  if(!per||!CI_DOC||!CI_DOC.stats||!CI_DOC.stats.windows)return;
  const at=async(e,t)=>{const j=await(await fetch('/vm/api/v1/query?query='+encodeURIComponent(e)+'&time='+t)).json();const r=j.data.result[0];return r?+r.value[1]:null;};
  await Promise.all(['x3','ci-1'].map(async box=>{
    const S=CI_SLOTS[box]=CI_SLOTS[box]||{},c=S[per];
    if(c&&Date.now()-c.t<120000)return;
    S[per]=Object.assign({st:'loading'},c,{t:Date.now()});
    try{S[per]=Object.assign(await HubCi.slotStats(at,CI_DOC.stats,per,box),{st:'ok',t:Date.now()});}catch(e){S[per]={st:'error',t:Date.now()};}
  }));
  ciPaint();
}
function ciPaint(){
  const e=document.getElementById('ci_tab');if(!e||!CI_LOADED)return;
  const n=Date.now()/1000,rt=HubCi.parseRoute(location.hash)||{kind:'list',page:1,repo:'all',concl:'all'};
  const h=HubCi.html(HubCi.view(CI_DOC,n),n,{route:rt,run:rt.kind==='run'&&CI_RUN.key===rt.repo+'/'+rt.id?CI_RUN:null,logs:CI_LOGS,slots:CI_SLOTS});
  if(e.innerHTML===h)return;
  const keep={};e.querySelectorAll('pre.ci-log').forEach(p=>{const j=p.closest('[data-job]');if(j)keep[j.dataset.job]=[p.scrollTop,p.scrollLeft];});
  e.innerHTML=h;
  e.querySelectorAll('pre.ci-log').forEach(p=>{const j=p.closest('[data-job]'),k=j&&keep[j.dataset.job];if(k){p.scrollTop=k[0];p.scrollLeft=k[1];}else p.scrollTop=p.scrollHeight;});
}
async function ciRoute(){
  // a run page opens at the top; a filtered list (a card, a repo, a failure row, a page of runs) at the past runs;
  // a change of period alone does not move the page
  ciSlots();
  const rt=HubCi.parseRoute(location.hash),run=rt&&rt.kind==='run',k=!rt?'':run?'run/'+rt.repo+'/'+rt.id:'list/'+rt.page+'/'+rt.repo+'/'+rt.concl+'/'+rt.when;
  if(k!==CI_SEEN){const was=CI_SEEN;CI_SEEN=k;
    if(run)window.scrollTo(0,0);else if(rt&&k!=='list/1/all/all/any')document.getElementById('ci_runs')?.scrollIntoView();else if(rt&&was.startsWith('run/'))window.scrollTo(0,0);}
  if(!rt||rt.kind!=='run')return;
  const key=rt.repo+'/'+rt.id,fresh=CI_RUN.key!==key,recent=j=>Date.now()-Date.parse(j.completed)<3600000;
  if(fresh){CI_RUN={key,st:'loading',d:null};CI_LOGS={};ciPaint();}
  const wantLog=j=>j.status==='completed'&&j.conclusion!=='skipped'&&(!CI_LOGS[j.id]||(CI_LOGS[j.id].st==='none'&&recent(j)));
  if(!fresh&&CI_RUN.st==='ok'&&CI_RUN.d.status==='completed'&&!(CI_RUN.d.jobs||[]).some(wantLog))return;
  try{const r=await fetch('/ci-runs/'+encodeURIComponent(rt.repo)+'/'+rt.id+'.json',{cache:'no-store'});
    if(CI_RUN.key!==key)return;
    if(r.ok){CI_RUN.d=await r.json();CI_RUN.st='ok';CI_RUN.msg='';}else{CI_RUN.st=r.status===404?'missing':'error';CI_RUN.msg='HTTP '+r.status;}
  }catch(e){if(CI_RUN.key!==key)return;CI_RUN.st='error';CI_RUN.msg=String(e.message||e);}
  ciPaint();
  if(CI_RUN.st!=='ok')return;
  await Promise.all((CI_RUN.d.jobs||[]).filter(wantLog).map(async j=>{
    if(!CI_LOGS[j.id]){CI_LOGS[j.id]={st:'loading'};ciPaint();}
    try{const r=await fetch('/ci-logs/'+encodeURIComponent(rt.repo)+'/'+j.id+'.txt',{cache:'no-store'});
      if(CI_RUN.key!==key)return;
      CI_LOGS[j.id]=r.ok?{st:'ok',text:await r.text()}:r.status===404?{st:'none'}:{st:'error',msg:'HTTP '+r.status};
    }catch(e){if(CI_RUN.key!==key)return;CI_LOGS[j.id]={st:'error',msg:String(e.message||e)};}
    ciPaint();}));
}
document.getElementById('ci_tab')?.addEventListener('change',e=>{if(!['ci_f_repo','ci_f_concl','ci_f_when'].includes(e.target.id))return;
  const rt=HubCi.parseRoute(location.hash)||{};
  location.hash=HubCi.listHref({page:1,period:rt.period,when:document.getElementById('ci_f_when').value,repo:document.getElementById('ci_f_repo').value,concl:document.getElementById('ci_f_concl').value});});
let PJ_KEY='',PJ_T=0;
function projectsPage(force){const [,a,p,c,u]=location.hash.slice(1).split('/'),apps=HubProject.APPS,id=apps[a]?a:'cl';
  const period=HubProject.PERIODS[p]?p:'7d',compare=HubProject.COMPARES[c]&&(c!=='week'||period==='today')?c:'prev',aud=u==='beta'?'beta':'all',k=id+'/'+period+'/'+compare+'/'+aud;
  document.querySelectorAll('#pj_apps a').forEach(x=>x.classList.toggle('on',x.dataset.app===id));sloPaint();
  // re-read every 5 minutes, or when the view changes; the numbers move slowly
  if(!force&&k===PJ_KEY&&Date.now()-PJ_T<300000)return;PJ_KEY=k;PJ_T=Date.now();
  HubProject.render(document.getElementById('pj_page'),HubProject.resolve(apps[id],UMAMI_SITES,HUB_OPERATOR_IDS),period,compare,PJ_SRC,aud);}
function showTab(){const [h0,sb,mk,...mr]=location.hash.slice(1).split('/'),h=h0==='fleets'?'automation':h0,t=TABS.includes(h)?h:'overview',u=SUBS.includes(sb)?sb:'prod';
  if(t==='projects')projectsPage();
  if(t==='ci'){ciPaint();ciRoute();}
  MODEL_ID=t==='spend'&&mk==='m'?decodeURIComponent(mr.join('/')):'';
  document.querySelectorAll('section.tab').forEach(e=>e.classList.toggle('on',e.id==='t-'+t));
  document.querySelectorAll('.tabs a').forEach(a=>a.classList.toggle('on',a.getAttribute('href')==='#'+t));
  document.querySelectorAll('.sub').forEach(e=>e.classList.toggle('on',e.dataset.sub===u));
  document.querySelectorAll('#t-hosts .subtabs a').forEach(a=>a.classList.toggle('on',a.getAttribute('href')==='#hosts/'+u));
  const pv=['month','30d','7d','yesterday'].includes(sb)?sb:'30d';
  document.querySelectorAll('#sp_period a').forEach(a=>{a.classList.toggle('on',a.dataset.p===pv);a.setAttribute('href','#spend/'+a.dataset.p+(MODEL_ID?'/m/'+encodeURIComponent(MODEL_ID):''));});
  if(t==='spend'&&spendPeriod!==pv){spendPeriod=pv;spendModels();}
  if(t==='spend')modelPage();}
let spendPeriod='30d',MODEL_ID='',MODELS=null,MODELS_P='',MODELS_LABEL='';
// One model's page: what the model is (facts table) and how we use it (the period's rows for it, split
// by key and by provider), from the same rows the By model table is built from.
function modelPage(){const main=document.getElementById('sp_main'),pg=document.getElementById('sp_model');if(!main||!pg)return;
  main.style.display=MODEL_ID?'none':'';pg.style.display=MODEL_ID?'':'none';if(!MODEL_ID)return;
  const hx=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const usd=x=>'$'+(x>=100?x.toFixed(0):x.toFixed(2));
  const tk=v=>v>=1e9?(v/1e9).toFixed(1)+'B':v>=1e6?(v/1e6).toFixed(1)+'M':v>=1e3?(v/1e3).toFixed(0)+'k':String(Math.round(v));
  const [src,ven,model]=MODEL_ID.split('|'),back='<p><a href="#spend/'+spendPeriod+'" target=_self>&larr; All models</a></p>';
  if(!MODELS||MODELS_P!==spendPeriod){pg.innerHTML=back+'<h2>'+hx(model||'')+'</h2><p class=muted>loading&hellip;</p>';return;}
  const M=MODELS[MODEL_ID];
  if(!M){pg.innerHTML=back+'<h2>'+ico(VENDOR_SITE[ven])+hx(ven||'')+' / '+hx(model||'')+'</h2><p class=muted>No use of this model in '+hx(MODELS_LABEL)+'. Pick another period above.</p>';return;}
  const {x,r0,w,F,line,tline}=M,paid=r0.src==='OpenRouter',T=x.i+x.o;
  const stat=(k,v,sub)=>'<div><span>'+k+'</span><b>'+v+'</b>'+(sub?'<i>'+sub+'</i>':'')+'</div>';
  const kv=(k,v)=>'<tr><td class=muted style="width:180px">'+k+'</td><td>'+v+'</td></tr>';
  const sz=p=>p>=1000?(p/1000).toFixed(2)+' T':p+' B',m=F&&F.p?memGB(F.p):null,ap=F&&F.approx?'~':'';
  const split=f=>{const g={};x.rows.forEach(r=>{const k=f(r),y=g[k]=g[k]||{k,usd:0,i:0,o:0,req:0};y.usd+=r.usd;y.i+=r.i;y.o+=r.o;y.req+=r.req;});
    return Object.values(g).filter(y=>y.usd>0||y.i+y.o>0).sort((a,b)=>b.usd-a.usd||(b.i+b.o)-(a.i+a.o));};
  const tbl=(h,l)=>'<table class="ctbl mtbl"><thead><tr><th>'+h+'</th><th>Spend</th><th>Share</th><th>Tokens</th><th>In / out</th><th>Requests</th><th>$ / 1M tokens</th></tr></thead><tbody>'
    +l.map(y=>'<tr><td>'+hx(y.k)+'</td><td>'+(paid?usd(y.usd):'$0')+'</td><td>'+(paid&&x.usd?Math.round(y.usd/x.usd*100):(T?Math.round((y.i+y.o)/T*100):0))+'%</td><td>'+tk(y.i+y.o)+'</td><td>'+tk(y.i)+' / '+tk(y.o)+'</td><td>'+Math.round(y.req).toLocaleString()+'</td><td>'+(paid&&y.i+y.o?usd(y.usd/(y.i+y.o)*1e6):'&mdash;')+'</td></tr>').join('')+'</tbody></table>';
  const links=['<a href="https://'+(VENDOR_SITE[r0.ven]||'openrouter.ai')+'">'+hx(r0.ven)+' website</a>','<a href="'+modelUrl(r0.full,r0.src,r0.model)+'">'+(w==='open'?'weights on Hugging Face':(r0.src==='OpenRouter'?'OpenRouter model page':'model page'))+'</a>'];
  if(paid&&w==='open')links.push('<a href="https://openrouter.ai/'+hx(r0.full)+'">OpenRouter model page</a>');
  pg.innerHTML=back
    +'<h2 style="font-size:20px;text-transform:none;letter-spacing:0">'+ico(VENDOR_SITE[r0.ven])+hx(r0.ven)+' / '+hx(r0.model)+'</h2>'
    +'<p class=sec>'+hx(r0.full)+' &middot; '+r0.src+' &middot; <span style="color:'+(w==='open'?'#3fb950':(w==='proprietary'?'#c8c8e0':'#d29922'))+'">'+(w==='open'?'open weights':(w==='proprietary'?'proprietary':'weights not known'))+'</span> &middot; '+links.join(' &middot; ')+'</p>'
    +'<h2>Our use &middot; '+hx(MODELS_LABEL)+'</h2><div class=mstats>'
    +stat('Spend',paid?usd(x.usd):'$0',paid?'':'local, no cost')+stat('Tokens',tk(T),tk(x.i)+' in / '+tk(x.o)+' out')+stat('Requests',Math.round(x.req).toLocaleString())
    +stat('$ per 1M tokens',paid&&T?usd(x.usd/T*1e6):'&mdash;')+stat('Tokens per request',x.req?tk(T/x.req):'&mdash;',x.req?tk(x.i/x.req)+' in / '+tk(x.o/x.req)+' out':'')
    +stat('Cost per request',paid&&x.req?'$'+(x.usd/x.req).toFixed(4):'&mdash;')+'</div>'
    +'<div class=charts>'
    +(paid?'<a class="card site"><h3>Spend, 14 days</h3><div class=cv>'+usd((line||[]).reduce((a,b)=>a+(b||0),0))+sparkT(line)+'</div></a>':'')
    +'<a class="card site"><h3>Tokens, 14 days</h3><div class=cv>'+tk((tline||[]).reduce((a,b)=>a+(b||0),0))+sparkT(tline)+'</div>'+(r0.src!=='OpenRouter'?'<span class=muted style="font-size:12px">all '+r0.src+' models together</span>':'')+'</a></div>'
    +(r0.src==='vLLM'||r0.src==='Ollama'||r0.src==='Speech'?'<div id=sp_rt><h2>How it runs</h2><p class=muted>loading&hellip;</p></div>':'')
    +'<h2>By key</h2>'+tbl('Key',split(r=>r.key))
    +'<h2>'+(paid?'Served by (OpenRouter provider)':'Served by')+'</h2>'+tbl('Provider',split(r=>r.by))
    +'<h2>The model</h2><table class=ctbl><tbody>'
    +kv('Weights',w==='open'?'open (published on Hugging Face)':(w==='proprietary'?'proprietary: size and architecture not published':'not known'))
    +(F?kv('Parameters',F.p?ap+sz(F.p)+' total'+(F.a?', '+F.a+' B active per token':''):'&mdash;')
      +kv('Architecture',F.arch&&F.arch!=='MoE'&&F.arch!=='dense'?hx(F.arch)+(F.e?': '+hx(F.e):''):F.arch==='MoE'?'Mixture of experts (MoE)'+(F.e?': '+hx(F.e):'')+'. A router sends each token to a few experts, so it computes like a smaller model but must hold all of it in memory.':(F.arch==='dense'?'Dense: every parameter works on every token.':'&mdash;'))
      +kv('Context',F.ctx?F.ctx.toLocaleString()+' tokens':'&mdash;')
      +kv('Memory to load the weights',m?ap+gb(m[0])+' at 4-bit &middot; '+ap+gb(m[1])+' at 8-bit &middot; '+ap+gb(Math.ceil(F.p*2))+' at 16-bit (BF16); the KV cache for the context comes on top':'&mdash;')
      +kv('Source',hx(F.src)+', checked 2026-11-03'+(F.approx?'. Stored as packed integer weights, so the count is not confirmed':''))
     :(w==='open'?kv('Size','not in the facts table yet'):''))
    +'</tbody></table>';
  if(r0.src==='vLLM'||r0.src==='Ollama'||r0.src==='Speech')runtime(r0,MODEL_ID,spendPeriod);}
// ---- How a local model runs, over the selected period (same completed UTC days as everything else).
// vLLM: its own /metrics (latency histograms, KV and prefix cache, queue) and DCGM for the GPU.
// Ollama: no metrics endpoint; its llama.cpp timing lines in VictoriaLogs, per machine, no model name.
async function runtime(r0,id,per){
  const box=()=>MODEL_ID===id&&spendPeriod===per?document.getElementById('sp_rt'):null;
  const rg=spendRange(per);if(!rg.R){const b=box();if(b)b.innerHTML='<h2>How it runs</h2><p class=muted>no completed day in this period yet</p>';return;}
  const end=Math.floor(Date.now()/1000)-rg.O,start=end-rg.R,step=rg.R>=6*86400?86400:(rg.R>=2*86400?21600:3600),n=Math.round(rg.R/step);
  const W='['+rg.R+'s] offset '+rg.O+'s',SQ='['+rg.R+'s:5m] offset '+rg.O+'s';
  const one=async e=>{const r=await q(e);return r.length&&isFinite(+r[0].value[1])?+r[0].value[1]:null;};
  const line=async e=>{try{const j=await(await fetch('/vm/api/v1/query_range?query='+encodeURIComponent(e)+'&start='+(start+step)+'&end='+end+'&step='+step)).json();
    const r=j.data.result[0];if(!r)return null;const v=Array(n).fill(null);r.values.forEach(([t,x])=>{const i=Math.round((+t-start)/step)-1;if(i>=0&&i<n&&isFinite(+x))v[i]=+x;});return v;}catch(x){return null;}};
  const hx=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  const tk=v=>v>=1e9?(v/1e9).toFixed(1)+'B':v>=1e6?(v/1e6).toFixed(1)+'M':v>=1e3?(v/1e3).toFixed(1)+'k':String(Math.round(v));
  const sec=v=>v==null?'&mdash;':(v<1?Math.round(v*1000)+' ms':v.toFixed(v<10?2:1)+' s'),pc=v=>v==null?'&mdash;':(v>0&&v<0.01?'&lt;1%':Math.round(v*100)+'%'),nm=(v,d)=>v==null?'&mdash;':(+v).toFixed(d||0);
  const per_='per '+(step===86400?'day':(step===21600?'6 hours':'hour'));
  const crd=(t,v,l,sub)=>'<a class="card site"><h3>'+t+'</h3><div class=cv>'+v+(l?sparkT(l.length>=14?l:l):'')+'</div>'+(sub?'<span class=muted style="font-size:12px">'+sub+'</span>':'')+'</a>';
  const grp=(t,cards)=>'<h3 style="margin:14px 0 6px;font-size:13px;color:#9a9ac2;text-transform:uppercase;letter-spacing:.05em">'+t+'</h3><div class=charts>'+cards.join('')+'</div>';
  if(r0.src==='vLLM'){
    const [CT,PORT]=DGX_CT[r0.full]||['?','?'];
    const F='{instance="dgx-llm-1",model_name="'+r0.full+'"}',G='{instance="dgx-llm-1"}',busy='and on() sum(vllm:num_requests_running'+F+') > 0';
    const hq=(qq,m,w)=>'histogram_quantile('+qq+', sum by (le) (increase(vllm:'+m+'_bucket'+F+(w||W)+')))';
    const ratio=(a,b,w)=>'sum(increase(vllm:'+a+F+(w||W)+')) / sum(increase(vllm:'+b+F+(w||W)+'))';
    const S='['+step+'s]';
    const [req,len,ttft50,ttft95,itl50,e2e50,e2e95,q95,pre95,pin,pin95,gout,hit,cachedsh,preempt,kvmax,kv95,wait,waitmax,run,tps,gpu,pw,pwmax,temp,kwh,toks,mem,cfg]=await Promise.all([
      one('sum(increase(vllm:request_success_total'+F+W+'))'),one('sum(increase(vllm:request_success_total{instance="dgx-llm-1",model_name="'+r0.full+'",finished_reason="length"}'+W+'))'),
      one(hq(0.5,'time_to_first_token_seconds')),one(hq(0.95,'time_to_first_token_seconds')),one(hq(0.5,'inter_token_latency_seconds')),
      one(hq(0.5,'e2e_request_latency_seconds')),one(hq(0.95,'e2e_request_latency_seconds')),one(hq(0.95,'request_queue_time_seconds')),one(hq(0.95,'request_prefill_time_seconds')),
      one(ratio('request_prompt_tokens_sum','request_prompt_tokens_count')),one(hq(0.95,'request_prompt_tokens')),one(ratio('request_generation_tokens_sum','request_generation_tokens_count')),
      one(ratio('prefix_cache_hits_total','prefix_cache_queries_total')),one(ratio('prompt_tokens_cached_total','prompt_tokens_total')),one('sum(increase(vllm:num_preemptions_total'+F+W+'))'),
      one('max_over_time(max(vllm:kv_cache_usage_perc'+F+')'+SQ+')'),one('quantile_over_time(0.95, (max(vllm:kv_cache_usage_perc'+F+') '+busy+')'+SQ+')'),
      one('sum_over_time((sum(vllm:num_requests_waiting'+F+') > bool 0)'+SQ+') / count_over_time((sum(vllm:num_requests_running'+F+') > 0)'+SQ+')'),one('max_over_time(sum(vllm:num_requests_waiting'+F+')'+SQ+')'),
      one('max_over_time(sum(vllm:num_requests_running'+F+')'+SQ+')'),one('quantile_over_time(0.5, (sum(rate(vllm:generation_tokens_total'+F+'[5m])) > 1)'+SQ+')'),
      one('avg_over_time((avg(DCGM_FI_DEV_GPU_UTIL'+G+') '+busy+')'+SQ+')'),one('avg_over_time((avg(DCGM_FI_DEV_POWER_USAGE'+G+') '+busy+')'+SQ+')'),
      one('max_over_time(max(DCGM_FI_DEV_POWER_USAGE'+G+')'+SQ+')'),one('max_over_time(max(DCGM_FI_DEV_GPU_TEMP'+G+')'+SQ+')'),
      one('sum(increase(DCGM_FI_DEV_TOTAL_ENERGY_CONSUMPTION'+G+W+')) / 3.6e9'),
      one('sum(increase(vllm:prompt_tokens_total'+F+W+')) + sum(increase(vllm:generation_tokens_total'+F+W+'))'),
      one('sum(dgx_gpu_process_memory_bytes{instance="dgx-llm-1",container="'+CT+'"})'),q('vllm:cache_config_info{instance="dgx-llm-1",job="'+(CT==='vllm-translate'?'vllm-translate':'vllm-autoresearch')+'"}')]);
    const [lReq,lTtft,lE2e,lTps,lKv,lGpu,lPw,lHit]=await Promise.all([
      line('sum(increase(vllm:request_success_total'+F+S+'))'),line(hq(0.95,'time_to_first_token_seconds',S)),line(hq(0.95,'e2e_request_latency_seconds',S)),
      line('quantile_over_time(0.5, (sum(rate(vllm:generation_tokens_total'+F+'[5m])) > 1)['+step+'s:5m])'),line('max_over_time(max(vllm:kv_cache_usage_perc'+F+')['+step+'s:5m])'),
      line('avg_over_time((avg(DCGM_FI_DEV_GPU_UTIL'+G+') '+busy+')['+step+'s:5m])'),line('avg_over_time(avg(DCGM_FI_DEV_POWER_USAGE'+G+')['+step+'s:5m])'),
      line(ratio('prefix_cache_hits_total','prefix_cache_queries_total',S))]);
    const c=(cfg[0]||{}).metric||{},kvTok=c.num_gpu_blocks&&c.block_size?+c.num_gpu_blocks*+c.block_size:null;
    const b=box();if(!b)return;
    if(!req){b.innerHTML='<h2>How it runs</h2><p class=muted>no requests to this model in '+hx(rg.label)+'</p>';return;}
    // what the numbers point at: each line states its rule and the measured values it rests on
    const notes=[];
    if(kvmax!=null&&kvmax>=0.9)notes.push('The KV cache filled to '+pc(kvmax)+' at its peak'+(preempt?' and '+nm(preempt)+' request'+(preempt>1?'s were':' was')+' preempted (recomputed)':'')+', while its 95th percentile when busy was '+pc(kv95)+'. The cache is '+(c.kv_cache_memory_bytes?(c.kv_cache_memory_bytes/2**30).toFixed(1)+' GiB':'?')+(kvTok?' ('+tk(kvTok)+' tokens)':'')+' at gpu_memory_utilization '+hx(c.gpu_memory_utilization||'?')+'. Peaks come from long prompts (95th percentile '+tk(pin95||0)+' tokens) running together: more KV memory, or a lower max_num_seqs / max context for this caller, removes the preemptions.');
    if(cachedsh!=null)notes.push(pc(cachedsh)+' of prompt tokens were served from the prefix cache (block hit rate '+pc(hit)+'). Prompts that start with the same text (system prompt, instructions, shared context) and put the varying part last raise this, and cut prefill (95th percentile '+sec(pre95)+').');
    if(len)notes.push(nm(len)+' request'+(len>1?'s':'')+' ('+(len/req*100).toFixed(1)+'%) stopped at max_tokens, so their answers are cut off; the caller sets the limit.');
    if(wait!=null)notes.push(wait<0.02?'Requests almost never queued (a wait in '+pc(wait)+' of busy 5-minute windows, at most '+nm(waitmax)+' waiting; up to '+nm(run)+' ran at once): capacity is not the limit.':'Requests waited in '+pc(wait)+' of busy 5-minute windows (at most '+nm(waitmax)+' waiting): at those times the server is the bottleneck.');
    if(e2e95!=null&&itl50)notes.push('One stream decodes at about '+Math.round(1/itl50)+' tokens/s (inter-token '+sec(itl50)+'), so end-to-end time is mostly output length: 95th percentile '+sec(e2e95)+' for '+tk(gout||0)+' output tokens on average.');
    b.innerHTML='<h2>How it runs &middot; vLLM on the DGX</h2><p class=sec>'+hx(rg.label)+'; lines '+per_+'. Container '+CT+', port '+PORT+'. GPU figures are the whole GPU (DCGM), shared with the other DGX services.</p>'
      +grp('Traffic',[crd('Requests',Math.round(req).toLocaleString(),lReq,len?nm(len)+' cut at max_tokens':'none cut at max_tokens'),
        crd('Prompt / request',tk(pin||0),null,'95th percentile '+tk(pin95||0)),crd('Output / request',tk(gout||0),null,'mean'),crd('Most at once',nm(run),null,'running; '+nm(waitmax)+' waiting at most')])
      +grp('Latency',[crd('First token, p95',sec(ttft95),lTtft,'median '+sec(ttft50)),crd('End to end, p95',sec(e2e95),lE2e,'median '+sec(e2e50)),
        crd('Per token',sec(itl50),null,'median inter-token = '+(itl50?Math.round(1/itl50):'?')+' tokens/s per stream'),crd('Queue, p95',sec(q95),null,'prefill p95 '+sec(pre95))])
      +grp('Throughput and caches',[crd('Output tokens/s',nm(tps),lTps,'median while generating'),crd('Prefix cache hits',pc(hit),lHit,pc(cachedsh)+' of prompt tokens cached'),
        crd('KV cache peak',pc(kvmax),lKv,'p95 when busy '+pc(kv95)+' &middot; '+nm(preempt)+' preemptions'),crd('KV cache size',c.kv_cache_memory_bytes?(c.kv_cache_memory_bytes/2**30).toFixed(1)+' GiB':'&mdash;',null,(kvTok?tk(kvTok)+' tokens &middot; ':'')+hx(c.cache_dtype||'')+(c.enable_prefix_caching==='True'?' &middot; prefix caching on':''))])
      +grp('GPU (NVIDIA GB10, whole GPU)',[crd('GPU busy while serving',gpu==null?'&mdash;':Math.round(gpu)+'%',lGpu,'average utilisation while requests run'),
        crd('Power',pw==null?'&mdash;':Math.round(pw)+' W',lPw,'while serving; peak '+(pwmax==null?'?':Math.round(pwmax))+' W, max '+(temp==null?'?':Math.round(temp))+' &deg;C'),
        crd('Energy',kwh==null?'&mdash;':kwh.toFixed(1)+' kWh',null,kwh&&toks?'whole GPU; '+(kwh*1000/(toks/1e6)).toFixed(0)+' Wh per 1M tokens of this model, upper bound':'whole GPU'),
        crd('GPU memory',mem?(mem/1e9).toFixed(1)+' GB':'&mdash;',null,CT+' now (weights + KV cache)')])
      +(notes.length?'<h3 style="margin:14px 0 6px;font-size:13px;color:#9a9ac2;text-transform:uppercase;letter-spacing:.05em">What the numbers point at</h3><ul style="max-width:900px;line-height:1.55;color:#c8c8e0;font-size:13px;padding-left:18px">'+notes.map(x=>'<li>'+x+'</li>').join('')+'</ul>':'');
    return;}
  if(r0.src==='Speech'){
    const [CT,PORT]=DGX_CT[r0.full]||['?','?'],JOB={pyannote:['pyannote-app','/v1/diarize'],moss:['moss-app','/v1/transcribe']}[CT];
    const S='['+step+'s]',N='{instance="dgx-llm-1",name="'+CT+'"}';
    const common=[one('sum(dgx_gpu_process_memory_bytes{instance="dgx-llm-1",container="'+CT+'"})'),one('max_over_time(max(container_memory_working_set_bytes'+N+')'+SQ+')'),
      one('sum(rate(container_cpu_usage_seconds_total'+N+W+'))'),line('max_over_time(max(container_memory_working_set_bytes'+N+')['+step+'s:5m])')];
    let cards,head;
    if(JOB){const H='{job="'+JOB[0]+'",handler="'+JOB[1]+'"}',hq=(qq,w)=>'histogram_quantile('+qq+', sum by (le) (increase_pure(http_request_duration_seconds_bucket'+H+(w||W)+')))';
      const mean=w=>'sum(increase_pure(http_request_duration_seconds_sum'+H+w+')) / sum(increase_pure(http_request_duration_seconds_count'+H+w+'))';
      const A='{job="'+JOB[0]+'",endpoint="'+JOB[1]+'"}',aq=qq=>'histogram_quantile('+qq+', sum by (le) (increase(audio_duration_seconds_bucket'+A+W+')))';
      const [req,err,avg,busy,lReq,lAvg,gm,cm,cpu,lMem,aud,proc,c50,c95,lAud,lRtf,areq]=await Promise.all([one('sum(increase_pure(http_requests_total'+H+W+'))'),one('sum(increase_pure(http_requests_total{job="'+JOB[0]+'",handler="'+JOB[1]+'",status=~"5.."}'+W+'))'),
        one(mean(W)),one('sum(increase_pure(http_request_duration_seconds_sum'+H+W+'))'),line('sum(increase_pure(http_requests_total'+H+S+'))'),line(mean(S)),...common,
        one('sum(increase(audio_seconds_total'+A+W+'))'),one('sum(increase(audio_processing_seconds_total'+A+W+'))'),one(aq(0.5)),one(aq(0.95)),
        line('sum(increase(audio_seconds_total'+A+S+'))'),line('sum(increase(audio_processing_seconds_total'+A+S+')) / sum(increase(audio_seconds_total'+A+S+'))'),
        one('sum(increase(audio_requests_total'+A+W+'))')]);
      const mm=v=>v==null?'&mdash;':(v>=3600?(v/3600).toFixed(1)+' h':(v>=60?(v/60).toFixed(v<600?1:0)+' min':Math.round(v)+' s'));
      // processing per successful request from the audio counters (decode + inference); the HTTP
      // duration metric only where those do not exist yet. The http_* series are created on a handler's
      // first request, so increase() would drop that first value after each restart: increase_pure.
      const per=areq&&proc!=null?proc/areq:avg,perSub=areq&&proc!=null?'mean per successful request: decode + inference, not the upload':'mean, the whole request end to end';
      const rtf=aud&&proc!=null?proc/aud:null,xr=v=>v==null?'&mdash;':v.toFixed(3)+' <span class=muted style="font-size:12px;font-weight:400">('+Math.round(1/v)+'&times; real time)</span>';
      head='its own /metrics (requests and their duration per endpoint '+JOB[1]+'; audio length per counted request since 2026-11-03)';
      cards=grp('Traffic and latency',[crd('Requests',Math.round(req||0).toLocaleString(),lReq,(err?nm(err)+' failed (5xx)':'none failed')),crd('Time per request',sec(per),areq&&proc!=null?null:lAvg,perSub)])
        +grp('Audio and speed',[crd('Audio processed',aud?mm(aud):'&mdash;',lAud,aud?'clip length, approximate (buckets): median ~'+mm(c50)+', 95th percentile ~'+mm(c95):'reported since 2026-11-03'),
          crd('Real-time factor',xr(rtf),lRtf,'processing time / audio length, successful requests')])
        +grp('Resources',[crd('GPU memory',gm?(gm/1e9).toFixed(1)+' GB':'&mdash;',null,CT+' now'),crd('Container memory',cm?(cm/1e9).toFixed(1)+' GB':'&mdash;',lMem,'peak in the period (RAM)'),
          crd('CPU',cpu==null?'&mdash;':(cpu).toFixed(2)+' cores',null,'average over the period')]);}
    else{// whisper: log lines
      const lq2=async(expr,type)=>{try{const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
          body:JSON.stringify({queries:[{refId:'A',datasource:{uid:'victorialogs'},expr,queryType:type||'stats',step:step+'s'}],from:String(start*1000),to:String(end*1000)})})).json();
        const o={};((r.results.A||{}).frames||[]).forEach(f=>{const l=f.schema.fields[1].labels||{},vs=f.data.values;o[l.__name__]=type==='statsRange'?{t:vs[0],v:vs[1]}:+vs[1][vs[1].length-1];});return o;}catch(x){return {};}};
      const AU=WHISPER_AUDIO;
      const [a,rq,rl,al,err,gm,cm,cpu,lMem]=await Promise.all([lq2(AU+' | stats count() as n, sum(sec) as sec, quantile(0.5, sec) as p50, quantile(0.95, sec) as p95'),
        lq2('container:"faster-whisper" "POST /v1/audio/transcriptions" | stats count() as n'),lq2('container:"faster-whisper" "POST /v1/audio/transcriptions" | stats count() as n','statsRange'),
        lq2(AU+' | stats sum(sec) as sec','statsRange'),lq2('container:"faster-whisper" "POST /v1/audio/transcriptions" -"200 OK" | stats count() as n'),...common]);
      const toLine=o=>{if(!o)return null;const v=Array(n).fill(null);o.t.forEach((t,i)=>{const k=Math.floor((t/1000-start)/step);if(k>=0&&k<n)v[k]=+o.v[i];});return v;};
      // real-time factor: processing wall time / audio length. Start = "Processing audio with duration",
      // end = the next "is idle" (logged when no request is left running); overlapping requests count as
      // one busy stretch for their audio together.
      let rtf=null,rtfLine=null,longMed=null,shortMed=null,busyS=0;
      try{const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
          body:JSON.stringify({queries:[{refId:'A',datasource:{uid:'victorialogs'},expr:'container:"faster-whisper" ("Processing audio with duration" or "is idle") | extract_regexp "duration (?P<d>[0-9:.]+)$" | fields _time, d',queryType:'instant',maxLines:100000}],from:String(start*1000),to:String(end*1000)})})).json();
        const f=((r.results.A||{}).frames||[])[0];
        if(f){const fi=k=>f.schema.fields.findIndex(x=>x.name===k),T=f.data.values[fi('Time')],Lb=f.data.values[fi('labels')];
          const ev=T.map((t,i)=>({t:+t,d:(Lb[i]||{}).d})).sort((a,b)=>a.t-b.t),toS=d=>d.split(':').reduce((a,x)=>a*60+ +x,0);
          const bs=Array(n).fill(0),as=Array(n).fill(0),one=[],shortR=[];let open=[],audio=0;
          for(const e of ev){if(e.d){open.push({t:e.t,a:toS(e.d)});continue;}if(!open.length)continue;
            const w=(e.t-open[0].t)/1000,a=open.reduce((p,x)=>p+x.a,0),k=Math.floor((open[0].t/1000-start)/step);
            if(w>=0&&a>0){busyS+=w;audio+=a;if(k>=0&&k<n){bs[k]+=w;as[k]+=a;}if(open.length===1)(a>=60?one:shortR).push(w/a);}open=[];}
          const med=l=>{if(!l.length)return null;const x=[...l].sort((p,q)=>p-q);return x[Math.floor(x.length/2)];};
          if(audio){rtf=busyS/audio;rtfLine=bs.map((b,i)=>as[i]?b/as[i]:null);longMed=med(one);shortMed=med(shortR);}}}catch(x){}
      const xr=v=>v==null?'&mdash;':v.toFixed(3)+' <span class=muted style="font-size:12px;font-weight:400">('+Math.round(1/v)+'&times; real time)</span>';
      const mm=v=>v==null?'&mdash;':(v>=3600?(v/3600).toFixed(1)+' h':(v>=60?Math.round(v/60)+' min':Math.round(v)+' s'));
      head='its log lines (faster-whisper serves no /metrics): each request and the length of its audio';
      cards=grp('Traffic',[crd('Requests',Math.round(rq.n||0).toLocaleString(),toLine(rl.n),(err.n?nm(err.n)+' not 200 OK':'all 200 OK')),
          crd('Audio transcribed',mm(a.sec),toLine(al.sec),'median clip '+mm(a.p50)+', 95th percentile '+mm(a.p95))])
        +grp('Speed',[crd('Real-time factor',xr(rtf),rtfLine,'processing time / audio length, all requests; '+(busyS/3600).toFixed(1)+' h busy'),
          crd('Clips of 1 min or more',xr(longMed),null,'median per clip'),crd('Clips under 1 min',xr(shortMed),null,'median per clip: fixed overhead per request dominates')])
        +grp('Resources',[crd('GPU memory',gm?(gm/1e9).toFixed(1)+' GB':'&mdash;',null,CT+' now'),crd('Container memory',cm?(cm/1e9).toFixed(1)+' GB':'&mdash;',lMem,'peak in the period (RAM)'),
          crd('CPU',cpu==null?'&mdash;':(cpu).toFixed(2)+' cores',null,'average over the period')]);}
    const b=box();if(!b)return;
    b.innerHTML='<h2>How it runs &middot; '+hx(CT)+' on the DGX</h2><p class=sec>'+hx(rg.label)+'; lines '+per_+'. Port '+PORT+'. From '+head+', cAdvisor (container) and the GPU process list.</p>'+cards;
    return;}
  // Ollama: three per-machine stats queries over the period's log lines
  const lq=async(expr,type)=>{try{const r=await(await fetch('/grafana/api/ds/query',{method:'POST',headers:{Authorization:'Bearer '+GTOK,'Content-Type':'application/json'},
      body:JSON.stringify({queries:[{refId:'A',datasource:{uid:'victorialogs'},expr,queryType:type||'stats',step:step+'s'}],from:String(start*1000),to:String(end*1000)})})).json();
    const o={};((r.results.A||{}).frames||[]).forEach(f=>{const l=f.schema.fields[1].labels||{},vs=f.data.values;(o[l.instance]=o[l.instance]||{})[l.__name__]=type==='statsRange'?{t:vs[0],v:vs[1]}:+vs[1][vs[1].length-1];});return o;}catch(x){return {};}};
  const TL=p=>'job:"ollama" '+p+' | extract_regexp "= +(?P<ms>[0-9.]+) ms / +(?P<n>[0-9]+) tokens( \\\\( *[0-9.]+ ms per token, +(?P<tps>[0-9.]+) tokens per second)?"';
  const [gen,pro,tot,rng]=await Promise.all([
    lq(TL('"eval time =" -"prompt eval time"')+' | stats by (instance) count() as req, quantile(0.5, tps) as tps50, avg(n) as outn'),
    lq(TL('"prompt eval time ="')+' | stats by (instance) quantile(0.5, tps) as ptps50, avg(n) as inn'),
    lq(TL('"total time ="')+' | stats by (instance) quantile(0.5, ms) as t50, quantile(0.95, ms) as t95'),
    lq(TL('"eval time =" -"prompt eval time"')+' | stats by (instance) quantile(0.5, tps) as tps50','statsRange')]);
  const b=box();if(!b)return;const ins=Object.keys(gen).sort();
  if(!ins.length){b.innerHTML='<h2>How it runs</h2><p class=muted>no Ollama requests in '+hx(rg.label)+'</p>';return;}
  const toLine=o=>{if(!o)return null;const v=Array(n).fill(null);o.t.forEach((t,i)=>{const k=Math.floor((t/1000-start)/step);if(k>=0&&k<n)v[k]=+o.v[i];});return v;};
  const NAME={'dgx-llm-1':'DGX','x3':'X3 (omarchy)','macbook':'MacBook'};
  b.innerHTML='<h2>How it runs &middot; Ollama</h2><p class=sec>'+hx(rg.label)+'; per machine, from Ollama&rsquo;s own timing lines (they name no model, so this is every model on that machine). Lines: median output speed '+per_+'.</p>'
    +grp('By machine',ins.map(i=>{const g=gen[i]||{},p=pro[i]||{},t=tot[i]||{};
      return crd(hx(NAME[i]||i),nm(g.tps50,1)+' <span class=muted style="font-size:12px;font-weight:400">tokens/s out</span>',toLine((rng[i]||{}).tps50),
        Math.round(g.req||0).toLocaleString()+' requests &middot; prompt '+nm(p.ptps50,0)+' tokens/s &middot; '+tk(p.inn||0)+' in / '+tk(g.outn||0)+' out per request &middot; total '+sec((t.t50||0)/1000)+' median, '+sec((t.t95||0)/1000)+' p95');}));
}
addEventListener('hashchange',showTab);showTab();
// Overview cards and the strip copy what the tabs already show: one query per signal.
function mirror(){
  document.querySelectorAll('[data-mirror]').forEach(e=>{const s=document.getElementById(e.dataset.mirror);if(s&&e.innerHTML!==s.innerHTML)e.innerHTML=s.innerHTML;});
  document.querySelectorAll('[data-dot]').forEach(e=>{const s=document.getElementById(e.dataset.dot);if(s)e.className=s.className;});
  document.querySelectorAll('[data-text]').forEach(e=>{const s=document.getElementById(e.dataset.text);if(s)e.textContent=s.textContent.trim();});}
function notices(){
  const bars=['hetznerbar','cfbar','alertbar','provbar','remindbar'].map(i=>document.getElementById(i));
  const crit=bars.flatMap(b=>[...b.querySelectorAll('.abar.crit')]).map(e=>e.outerHTML).join('');
  const cb=document.getElementById('critbar');if(cb.innerHTML!==crit)cb.innerHTML=crit;
  const n=(b,sel)=>b.querySelectorAll(sel).length,a=bars[2].dataset;
  const parts=[[+(a.warn||0),'alert'],[n(bars[0],'.abar:not(.crit)'),'Hetzner'],[n(bars[1],'.abar:not(.crit)'),'Cloudflare'],[n(bars[3],'.abar[data-provider="github"]:not(.crit)'),'GitHub'],[n(bars[3],'.abar[data-provider="openrouter"]:not(.crit)'),'OpenRouter'],[n(bars[4],'.abar.warn'),'reminder'],[+(a.info||0),'good to know'],[+(a.plumb||0)+n(bars[4],'.abar.plumb'),'plumbing']]
    .filter(p=>p[0]).map(p=>p[0]+' '+p[1]+((p[1]==='alert'||p[1]==='reminder')&&p[0]>1?'s':''));
  const det=document.getElementById('notices');det.hidden=!parts.length;
  const t=parts.length?'Notices: '+parts.join(' &middot; '):'';
  const sm=document.getElementById('nsum');if(sm.innerHTML!==t)sm.innerHTML=t;}
setInterval(()=>{mirror();notices();},2000);
async function overview(){
  const set=(id,h)=>{const e=document.getElementById(id);if(e)e.innerHTML=h;};
  const m=await g1('sum(max by (key, workspace) (last_over_time(openrouter_key_usd{window="month"}[2h])))');
  const C=await HubStatus.credit(HS),c=C.leftUsd==null?null:[0,C.leftUsd];
  const usd=x=>x?'$'+(+x[1]).toFixed(2):'&mdash;';
  set('ov_month','<div class=cv>'+usd(m)+'</div><div class=muted style="font-size:12px">all keys, UTC month</div>');
  const low=C.low;
  set('ov_credit','<div class=cv'+(low?' style="color:#f85149"':'')+'>'+usd(c)+'</div><div class=muted style="font-size:12px">'+(low?'under $1: auto top-up did not refill it':'of credit bought')+'</div>');
  set('ov_credit_s',usd(c));}
// Alert noise (hub-status.js alertNoise): the status job's alert-noise.json as it is. A noisy rule is a
// structural problem: fix the cause or relax the rule. The Monday briefing lists the same rules.
async function alertNoise(){
  const el=document.getElementById('noise_tab');if(!el)return;let d=null;
  try{const r=await fetch('/alert-noise.json',{cache:'no-store'});d=r.ok?await r.json():null;}catch(e){d=null;}
  let h;
  if(!d||d.error)h='<p class=muted>not available'+(d&&d.error?': '+d.error:'')+'</p>';
  else{const row=r=>'<tr><td>'+r.name.replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))+(r.muted?' <span class=muted>(muted)</span>':'')+'</td><td class=u>'+r.fired+'</td><td class=u>'+r.selfCleared+'</td><td class=u>'+(r.medianMin==null?'&mdash;':r.medianMin+' min')+'</td><td class=u>'+(r.firingNow?'yes':'')+'</td></tr>';
    const head='<tr><th>Rule</th><th>Fired</th><th>Cleared by itself &lt;'+d.bar.selfClearMin+' min</th><th>Median</th><th>Now</th></tr>';
    const noisy=d.rules.filter(r=>r.noisy),rest=d.rules.filter(r=>!r.noisy);
    h='<p class=muted>Noisy: fired '+d.bar.fired+'+ times, or cleared by itself '+d.bar.selfCleared+'+ times. Fix the cause or relax the rule. As of '+new Date(d.takenAt).toLocaleTimeString('en-GB',{hour:'2-digit',minute:'2-digit'})+'.</p>'
      +(noisy.length?'<table>'+head+noisy.map(row).join('')+'</table>':'<p>No noisy rule.</p>')
      +(rest.length?'<details><summary class=muted>'+rest.length+' other rule'+(rest.length>1?'s':'')+' fired</summary><table>'+head+rest.map(row).join('')+'</table></details>':'');}
  if(el.innerHTML!==h)el.innerHTML=h;
}
function refresh(){sloLevels();ciTab();alertNoise();overview();services().then(projects);spendModels();siteGroups();fleetCards();automation();fleetDetail();hetzner();reminders();cloudflare();providers();uptime();alerts();podcastHealth();mini();dgx();x3();ci1();svc1();apps();prod();fleet();delivery();fresh();if(document.getElementById('t-projects')?.classList.contains('on'))projectsPage();}
refresh();setInterval(refresh,30000);
</script>
SCRIPT
cat <<FTR
</body></html>
FTR
} > "$OUT"
# The page carries the logins table, so only its owner reads it: 600 on the mini (other accounts share its
# group, staff). Where the owner's group is their own (svc-1's marko:marko), 640 lets the hub's nginx read it through
# that group (nginx/40-hub-group.sh) and nobody else.
if [ "$(id -gn)" = "$(id -un)" ]; then chmod 640 "$OUT"; else chmod 600 "$OUT"; fi
