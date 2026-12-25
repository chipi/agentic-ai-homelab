# Brief: agents from every harness and account working as one team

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
