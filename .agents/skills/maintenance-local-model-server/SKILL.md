---
name: maintenance-local-model-server
description: "Use when delegating to a local LM Studio model, drafting one file behind a build gate or sizing a sub-agent task - draft and ledger, client limit under server context, one slot, thinking budget."
---

# AI Guidelines: Local Model Server — LM Studio for Agent and Sub-Agent Work

Scope: delegating work to a local model served by **LM Studio** (OpenAI-compatible, default `http://localhost:1234`),
sizing a sub-agent (child) task, and checking or reloading the server with `Scripts/LocalModelServer.ps1`.
Root-cause analysis and measurements behind these rules:
[Evidence](evidence.md).

> **Keep the client's limits under the server's:** `client max prompt + client max output ≤ server context per slot`.
> **Use one slot (`--parallel 1`)**, because slots share one KV pool. **Preflight before delegating.** If either rule is
> broken, sessions fail with `Context size has been exceeded`, including the compaction call meant to rescue them.
> **Keep the server-side thinking budget on** (2,048 tokens per response): without it, a review can end with an empty
> answer and `finish=length`, and a larger max output only buys more thinking.

## Checklist
Read this first; open a section only when its line applies to the task.
- Is the task a local one (`ai: light`/`ai: standard`), and does its input fit the per-task budget? (§1)
- Did `LocalModelServer.ps1 preflight` pass before you start children? (§5)
- Is the server on one slot (or `Dual98k` with non-unified KV), with Flash Attention and q8_0 K/V from the per-model defaults? (§2)
- New model: per-model defaults written, full offload measured (not estimated), MTP on if the model has a draft head? (§2.6)
- Is client max prompt + max output ≤ the loaded context, set explicitly in the client? (§3)
- Does each child search before reading, cap tool output, finish in ≤ 20 turns and hand off ≤ 300 words? (§4)
- Was a context error split rather than retried? (§4)
- Is the thinking budget set, and was an empty `finish=length` answer fixed by the budget, not by a larger max output? (§3)
- From a cloud session: one file of a routed kind drafted with `draft` (build/facts/rule gate), a verdict recorded for every passing draft, a `ledger` STOP honoured? (§8)
- Endpoint from `user files/LocalModelServer.conf` (no address in a repository), no secrets or third-party files sent to a non-loopback base, no `sessions`/`logs` output pasted into public issues? (§6)

**Sections (rules in full, code, traps):** [guideline.md](guideline.md) - before changing code a checklist line covers, read the section it names.
