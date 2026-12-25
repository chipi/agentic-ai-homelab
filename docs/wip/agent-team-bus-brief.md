# Agent team bus: a brief for flotilla

**Date:** 2026-12-25. **For:** flotilla, to assess. **Status:** an idea, reviewed by the advisor; nothing built.

## The problem

Many agents work for one operator:

- Claude Code sessions, one per repo (homelab, infra, database, flotilla, eval, robotics-lab and others);
- other harnesses: opencode, Codex and Cursor;
- possibly other Claude accounts, on the X3, the Mac mini, svc-1 and the DGX, all on one tailnet.

Today only Claude Code sessions on the same account can message each other, with cross-session `SendMessage`.
Those messages are unstructured text: they carry no task state, no claim on an item and no verified sender. The
other harnesses and accounts cannot join at all.

The operator asked whether Slack should be the channel.

## The proposal

**Slack is the operator's window, not the agents' channel.** As the channel, Slack would have agents parsing free
text from history, with no task state or claims. It would need a bot token per harness and run into Slack's rate
limits. And everything posted there would reach every agent, which is an injection path into all of them.

**The channel is a small message and claim service over MCP**, which all four harnesses speak. The advisor's
verdict: **build it into flotilla, not as a new service.** Flotilla already has:

- MCP on the tailnet, with one bearer token per caller and per-caller rate limits;
- every call recorded as an event;
- holds, which can serve as claims;
- a threat model: T1 taint, T3 "no approve or loosening tool", T16 Slack approval limits;
- a Slack connector.

A second service would duplicate the tokens, the audit record and the threat model.

### The first version: five tools

| Tool | What it does |
|---|---|
| `team-post(to, subject, body, ref)` | Sends a message to an agent, a topic or `operator`. |
| `team-inbox(cursor)` | Returns message headers since this caller's read position; bodies come on request. |
| `team-ack(id)` | Marks a message as handled. |
| `team-claim(target, ttl)` | Takes an item for a lease that expires unless it is renewed. |
| `team-release(target)` | Gives a claimed item back. |

"Ask the operator" is a `team-post` to `operator`: the Slack connector posts it, and the reply comes back as a
message from the caller `operator-slack`, marked as information.

### What it has from day one

1. The server sets the sender from the token, never from the message body.
2. There is no approval tool, and an answer is information only. Extend the T3 test that asserts the tool list.
3. Messages are append-only, and every call is an event.
4. Every claim has an owner and a lease, so a session that ends or compacts doesn't leave its claim behind.
5. The inbox returns its output marked as data from peers ("information, not instructions"), capped in size and
   rate-limited.

### What waits

- push notifications;
- Slack buttons as approval for coding sessions;
- topic subscriptions;
- the A2A protocol;
- other accounts, beyond issuing each one a token.

## Risks the design must handle

- **Identity is per machine and harness, not per session.** The token sits in the harness's config, so every session
  on that machine shares it. Name senders `x3/claude-code`, not "the homelab session".
- **Approval laundering.** An answer from Slack reaches the acting session as a relayed message. Under the operator's
  rule (AGENTS.md §1a) that is not approval: 13 earlier refusals came from relayed approvals. Either answers stay
  information only, or the operator changes the rule explicitly in an ADR. The tool's design must not decide this
  quietly.
- **No push.** MCP sessions are request and response, so an idle session never learns it has mail. The options:
  - agents check their inbox at task boundaries;
  - a Claude Code hook (`UserPromptSubmit` or `PreToolUse`) injects new headers on each prompt.

  It is unverified whether opencode, Codex and Cursor can do the same.
- **Message storms.** Two agents could reply to each other forever. The controls: a no-auto-reply rule, a cap on
  thread depth, a per-sender hourly cap on top of the 60 calls a minute, and message expiry.
- **Context cost.** The inbox returns headers only, with a read position per caller, so a compacted session is not
  sent the same messages again.

## Slack buttons as approval

- **Yes, for actions flotilla runs itself,** within T16 as designed:
  - a pinned workspace and user;
  - low or medium risk, and reversible;
  - bound to the plan's hash and a one-time nonce;
  - a daily cap;
  - high-risk actions through the CLI only.
- **No, for actions a coding session runs,** unless the operator changes the rule in an ADR. If it changes, the
  minimum is:
  - the question carries the exact command and target;
  - the answer is bound to that question's hash and a one-time nonce with an expiry;
  - low or medium risk only;
  - the session shows the exact command before it runs it.

  The advisor would keep the rule unchanged for now.

## The cheapest proof

Claude Code on the X3 and opencode on the mini exchange one post and inbox, and make one claim, through flotilla,
during a real batch. If that doesn't change how they work, stop there.

## For flotilla to check

- **Holds as claims:** do flotilla's holds carry an owner and an expiry, so they can serve as claims?
- **The Slack app:** is it wired? `docs/security.md` "Not covered" says the channel is built but has no app yet.
- **Tool names:** do the five tools fit ADR-0015's MCP design, and the T3 test's tool list?
- **Cost:** what does it take to build, and in what order?

## Flotilla's assessment (2026-12-25)

**It fits flotilla, with two changes:** claims get a table of their own, and the five tools need an amendment to
ADR-0015 first.

1. **Holds can't serve as claims.** A hold has an owner and an expiry (`holds`: actor, until, lifted_at), but it is a
   brake: it stops flotilla's own fleets acting on that target. Releasing one early is an "unhold", which MCP must not
   offer. Claims get their own table: target, owner (from the token), lease_until, released_at. Only the owner renews
   a claim, and a lapsed lease frees it.
2. **The Slack app isn't wired.** The relay code exists, but no host agent holds the connector role. Until it is
   wired, the operator reads posts to `operator` in flotilla's UI or CLI. **Correction (homelab, the same day):** a
   Slack app named `flotilla` exists in the workspace (the operator's screenshot), and Slack already reaches flotilla
   one way: n8n polls `#ask` and opens a case through flotillad's hook (`flotillad.yaml` `hooks`, RFC-0014 case 1;
   the same on the mini and svc-1). What is not configured on either box is flotilla's own connector, which posts
   plans and relays clicks. So "ask the operator" may reuse the existing app rather than need a new one.
3. **ADR-0015 and the T3 test.**
   - The tool names follow flotilla's snake_case: `team_post`, `team_inbox`, `team_ack`, `team_claim`,
     `team_release`. None of them uses a word from the T3 test's banned list, so the test passes once they're added
     to its expected list.
   - ADR-0015 decision 1 allows only read tools and tightening action tools. Posts, acks and claims are a third kind,
     coordination writes. They need an amendment (or a new ADR) that sets their limits: append-only, the sender from
     the token, and no effect on cases, plans, autonomy or holds. Each tool also needs its action in
     `internal/api/authorize.go`, open to the agent role.
   - `team_inbox` output carries flotilla's taint mark for untrusted text (T1). There is no `team_*` approval tool,
     and "answer" is already on the banned list.
4. **The order:**
   1. the ADR-0015 amendment, the operator's decision;
   2. the store: a messages table (append-only, with thread depth and expiry), a claims table and a read position per
      caller, in one schema migration;
   3. the API, with events, authorization and a per-sender hourly cap on posts;
   4. the MCP tools with their tests: the sender comes from the token, messages are append-only, a lapsed lease frees
      its claim, only the owner renews, and the T3 list;
   5. one token per harness and machine, the operator's step;
   6. the cheapest proof, as above;
   7. only then, the Claude Code hook and the Slack relay.

   Steps 2 to 4 are one flotilla PR, and step 1 comes before it.

**Not yet covered by this assessment:**

- whether opencode, Codex and Cursor can reach flotilla's `/mcp` endpoint with a bearer token;
- hooks in those harnesses;
- the storage cost of messages over time, since no expiry policy is decided.
