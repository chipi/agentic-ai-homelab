# RFCs — proposals under review

Proposals that need a "should we?" review before becoming decisions.

Distinct from `docs/adr/` (architecture decisions that have been
*accepted*). An RFC moves to:
- An ADR if accepted (structural decision).
- A `docs/history/0002-decisions.md` entry if accepted at operational
  level.
- Deletion if rejected (with a brief rationale appended to the closing
  commit).

## Format

`RFC-NNNN-short-slug.md`. Numbered sequentially.

Required sections:
- **Status** (Proposed / Under review / Accepted → ADR-NNNN / Rejected)
- **Motivation** — what problem we're trying to solve
- **Proposal** — what we're suggesting
- **Open questions** — what's not yet resolved
- **Alternatives considered**
- **Discussion** — append-only thread of considerations (date-stamped)

## When to write an RFC vs going straight to ADR

- ADR: the operator has decided. Document the decision and move on.
- RFC: the operator wants to think about it / get input / sleep on it.
  When ready, promote to ADR.

For a single-operator repo, most decisions become ADRs directly. RFC is
for the cases where you want to write down the reasoning before you've
landed on an answer.

## Index

- [RFC-0001 — LiteLLM proxy as the Langfuse capture layer](RFC-0001-litellm-langfuse-capture.md) — *Accepted* (implemented, 2026-07-25)
- [RFC-0002 — Autonomous bug-fix fleet (cheap workers, Claude PR-gate)](https://github.com/chipi/flotilla/blob/main/docs/history/origin/RFC-0002-autonomous-bug-fix-fleet.md) — *moved to flotilla 2026-11-17 (its history)*
- [RFC-0003 — Signal-to-action fleet (o11y triage: dismiss / file / escalate)](https://github.com/chipi/flotilla/blob/main/docs/history/origin/RFC-0003-signal-to-action-fleet.md) — *moved to flotilla 2026-11-17 (its history)*
- [RFC-0004 — fleetd: the fleet supervisor daemon](https://github.com/chipi/flotilla/blob/main/docs/history/origin/RFC-0004-fleetd-supervisor.md) — *moved to flotilla 2026-11-17 (its history)*
- [RFC-0005 — Fleet 3 v1: unattended recovery of prod after a reboot](https://github.com/chipi/flotilla/blob/main/docs/history/origin/RFC-0005-remediation-fleet-post-reboot-recovery.md) — *moved to flotilla 2026-11-17 (its history)*
- [RFC-0006 — Self-hosted Infisical on the Mac mini for engineering secrets](RFC-0006-self-hosted-infisical-engineering-secrets.md) — *Rejected 2026-10-17* (RFC-0007 chosen)
- [RFC-0007 — Engineering secrets in sops + age, per project and environment](RFC-0007-sops-age-engineering-secrets.md) — *Accepted 2026-10-17, not built*; prod part reconciled with chipi/infra 2026-12-19
- [RFC-0008 — A local assistant on the X3, and the X3 as a deployment surface](RFC-0008-x3-local-assistant.md) — *Accepted*; steps 1 and 2 built, step 3 not started; the X3's GPU failed 2026-12-07 and the assistant runs on the DGX
- [RFC-0009 — Service levels: SLIs and SLOs for every service, shown on the Hub](RFC-0009-service-slos.md) — *Accepted*, built (2026-11-16)
- [RFC-0010 — What n8n is for on the homelab, and which flows to build](RFC-0010-n8n-flows.md) — *Accepted*
- [RFC-0011 — A self-hosted CI runner fleet across the homelab, with a CI view in the hub](RFC-0011-ci-runner-fleet.md) — *Accepted*, phase A done, the CI box chosen (B2)
- [RFC-0012 — A services box: the production Docker stacks off the Mac mini](RFC-0012-services-box.md) — *Proposed*
- [RFC-0013 — The chat model bake-off: how we evaluate chat models](RFC-0013-chat-model-bakeoff.md) — *Accepted*
- [RFC-0014 — Tuning the chat baseline before the bake-off](RFC-0014-chat-baseline-tuning.md) — *In progress*
- [RFC-0015 — The vision model bake-off: how we evaluate the image reader](RFC-0015-vision-model-bakeoff.md) — *Accepted*
- RFC-0016, RFC-0017, RFC-0018 (the translation bake-off and the translation service) moved to
  [chipi/translation-service](https://github.com/chipi/translation-service/blob/main/docs/rfc/README.md) on 2026-12-12 with their numbers, with everything else about
  translation; the numbers stay taken here. The next RFC here is RFC-0019.
