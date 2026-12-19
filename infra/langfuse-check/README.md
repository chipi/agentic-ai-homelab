# langfuse-check — is LiteLLM's trace export to Langfuse accepted?

A dead-man for silent Langfuse key drift. On 2026-08-15 the OrbStack→colima migration reseeded
Langfuse with a new key pair; LiteLLM kept the old keys, every trace export got 401, and nothing
logged it for three hours.

- `check.sh` reads each gateway's `LANGFUSE_PUBLIC_KEY`/`LANGFUSE_SECRET_KEY` (the mini's from
  `../litellm/.env`), calls Langfuse's `/api/public/projects` with them (200 = accepted) and pushes
  `langfuse_export_up{gateway}` to VictoriaMetrics, in a loop.
- `com.homelab.langfuse-check.plist` runs it as a KeepAlive LaunchDaemon on the mini.
- Alert: `langfuse-export-down` (fires in about 15 minutes).

When it fires, the fix is the keys: make LiteLLM's `LANGFUSE_*` match a project key pair in
Langfuse ([`../litellm/README.md`](../litellm/README.md)), then restart LiteLLM.
