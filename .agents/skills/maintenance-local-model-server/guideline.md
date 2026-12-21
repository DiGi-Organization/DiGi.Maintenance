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

## 1. When to delegate locally
The `ai: *` tier (`GitHub - Labels.md` §3) decides the model. A local model (~27B dense, or a 35B MoE with ~3B
active, §2.6) takes `ai: light` and `ai: standard` work. Design, unknown-cause debugging and domain-heavy decisions stay with the cloud parent. Budgets below are
**on top of** the ~41k fixed overhead (§3).

| Task type | Local? | Input budget | Output budget | Read strategy | Sub-agent pattern |
|---|---|---:|---:|---|---|
| Code generation, single file or feature | yes | ≤ 25k | ≤ 6k | grep/glob first, then line ranges of target methods and interfaces | one child per feature |
| Refactoring ≤ 5 files | yes | ≤ 35k | ≤ 8k | read in ranges, edit as you go, never hold all files | one child or one per file group |
| Refactoring across the repository | split | ≤ 20k per chunk | ≤ 6k per chunk | the parent lists files + rules; 3–5 files per child | the cloud parent plans, children run chunks **sequentially** |
| Debugging with a known stack trace | yes | ≤ 30k | ≤ 6k | trace → grep symbol → ±40 lines → widen only if needed | single pass, ≤ 15 tool turns |
| Debugging an unknown cause / concurrency | delegate reasoning | ≤ 20k per hypothesis | ≤ 4k | targeted search per hypothesis | the parent reasons; children run repros, logs, tests |
| Unit tests | yes (ideal) | ≤ 20k | ≤ 8k | class under test + one existing test file as style | one child per class |
| Test run and triage | yes | ≤ 15k | ≤ 3k | filtered output (`TestSummary.ps1`) | report failing facts + key lines |
| Architecture and planning | prefer cloud | ≤ 30k of summaries | ≤ 6k | tree, READMEs, interfaces — not implementations | children summarise modules (≤ 2k each) |
| Documentation | yes, per section | ≤ 25k per section | ≤ 8k | source for that section only | one child per section; the parent merges |
| Review of a diff | yes, ≤ 1,500 changed lines | ≤ 40k | ≤ 4k | scoped `git diff -U5` | split big diffs by directory |
| Repository search / Q&A | yes | ≤ 10k | ≤ 2k | grep with a result limit | single pass, `path:line` citations |

From a cloud session (Claude Code sub-agents are cloud-only), the local model drafts one file at a time behind a
build/facts/rule gate — §8.

**Size before sending:** `LocalModelServer.ps1 tokens <files>` (heuristic, ±10%; `-Exact` asks the server). A flat
chars/token ratio is unsafe. Qwen splits digits into one token each, so number-heavy tables and CSVs run at
~2.0 chars/token, while prose and C# run at 3.6–4.5. 1 KB of prose or source ≈ 280 tokens.

**Level-of-detail suffixes** (put one in every child prompt):

| Preset | Suffix | Typical output |
|---|---|---|
| Terse | "Answer in ≤ 10 lines. No preamble, no recap." | 200–800 |
| Concise (child default) | "Be concise. Return only code changes and a ≤ 5-bullet summary." | 1–3k |
| Thorough | "Explain reasoning step by step, then give the final code." | 3–8k |
| Report-back | "Finish with a handoff block ≤ 300 words: what changed, files, open issues." | ≤ 500 |

A preset limits the **answer** only. It does not limit thinking, and neither does `/no_think`. The server-side budget
caps thinking (§3), so add ~2,048 tokens to the typical output when you choose `-MaxTokens` (≥ 4,096 for a Concise
review). For a hard task that needs deeper thinking, raise the budget for that task (`LocalModelServer.ps1 reasoning
6144`), then set it back to 2,048.

## 2. Server setup (LM Studio)
1. **Per-model defaults carry the load settings and the thinking budget.** Use `%USERPROFILE%\.lmstudio\.internal\user-concrete-model-default-config\<publisher>\<model>.json`
   (UI: My Models → model → ⚙ → Load, and the Inference tab). LM Studio reads it without a restart, and JIT loads use it too. `lms load` has
   **no flags** for Flash Attention or K/V quantization, so they only come from this file. `profile apply` rewrites
   it (backing it up to `%USERPROFILE%\.lmstudio\.internal\lmserver-backups\`) and reloads.

   | Setting | Key | Value | Why |
   |---|---|---|---|
   | Context Length | `llm.load.contextLength` | 131072 | above a client's assumed 128k (§3) |
   | GPU Offload | `llm.load.llama.acceleration.offloadRatio` | 1 | any CPU offload costs a lot of speed |
   | CPU threads | `llm.load.llama.cpuThreadPoolSize` | `LMS_CPU_THREADS` | leave cores for the IDE and hosts |
   | Flash Attention | `llm.load.llama.flashAttention` | true | needed for V-cache quantization on CUDA |
   | K / V cache | `llm.load.llama.kCacheQuantizationType` / `vCacheQuantizationType` | `{ "checked": true, "value": "q8_0" }` | ~½ KV memory, negligible coding-quality loss |
   | Max Concurrent Predictions | `llm.load.numParallelSessions` | 1 | see 3. |
   | Reasoning budget | `llm.prediction.reasoning.budgetTokens` | `{ "checked": true, "value": 2048 }` | caps thinking per response (§3) |

   The `llm.load.*` keys go in `load.fields` and need a reload. The reasoning budget is an **inference** setting: it
   goes in `operation.fields`, applies to the **next request without a reload**, and applies to every client.
2. **Profiles** (`LocalModelServer.ps1 profile list`). Every profile uses full offload, and `profile apply` also writes
   its thinking budget:

   | Profile | Context | Parallel | KV | Thinking budget | Use |
   |---|---:|---:|---|---:|---|
   | `Agent131k` (default) | 131,072 | 1 | q8_0, unified | 2,048 | normal agent and child work |
   | `Agent160k` | 163,840 | 1 | q8_0 | 2,048 | long sessions, large analysis |
   | `Agent192k` | 196,608 | 1 | q8_0 | 2,048 | maximum practical; close other GPU apps |
   | `Dual98k` | 98,304 **per slot** | 2 | q8_0, `useUnifiedKvCache=false` | 2,048 | two truly parallel children; client max prompt ≤ 86,016 |
   | `Legacy90k` | 90,112 shared | 4 | f16, unified | unlimited | the LM Studio default layout that fails; rollback/repro only |

   With `useUnifiedKvCache=false`, `-c` is the **per-slot** size. The log confirms it:
   `n_slots = 2, n_ctx_slot = 98304, kv_unified = 'false'`.
3. **Why parallel 1.** LM Studio defaults to 4 slots and a **unified** KV cache. Each slot may grow to the full context,
   but **all slots together** share one pool. Two children at ~45k each overflow a 90k pool together, even though
   neither prompt is too big alone. On one GPU, two parallel slots saved ~4% batch wall time and halved each slot's
   context, so serialize heavy agent work.
4. **VRAM.** q8_0 KV costs ~0.043 MiB/token (~2.8 GiB per extra 64k tokens). Keep ≥ 3 GiB free for the desktop,
   Revit/Rhino and browsers. `preflight` warns below 2 GiB.
5. **Other traps:** the global default context is 8,192. A model **without** per-model defaults JIT-loads with 8k, so add
   defaults before giving a new model to agents. JIT with "unload previous" on means requesting a second model
   **unloads** the first, so use one model per burst. Keep the server log mode at `succinct`, because verbose logs
   whole prompts (§6). The chat UI's context-overflow policy does not apply to API clients.
6. **Adding a model.** `LMS_MODEL` in `user files/LocalModelServer.conf` names the default; pass `-Model` otherwise.

   | Model | Profile | MTP | Client max prompt / output |
   |---|---|---|---:|
   | `qwen/qwen3.8-27b` | `Agent131k` | — | 114,688 / 16,384 |
   | `qwen/qwen4-35b-a3b` (hybrid MoE, vision) | `Agent192k` | on | 180,224 / 16,384 |

   - **Measure full offload, never trust the estimate.** LM Studio's GPU Offload default and `lms load --estimate-only`
     count every tensor as GPU-resident. `qwen4-35b-a3b` Q4_K_M is a 33.6 GiB file, so LM Studio chose 26 of 41 layers
     and an 8k context; but 13.1 GiB of it is `per_layer_token_embd` (a lookup table llama.cpp keeps in system RAM), so
     full offload uses ~26 GiB on a 32 GiB card. Detection: `profile apply <Name> -Model <id>` reports `VramFreeMiB`; a
     tensor-size breakdown of the GGUF shows the table. Hybrid attention (1 full-attention layer in 4, 2 KV heads) also
     makes its KV cache small, which is why it affords `Agent192k`.
   - **MTP speculative decoding** for a model with a draft head (`nextn_predict_layers` in its GGUF): per-model default
     `llm.load.speculativeDecoding.draftMtp` = `true` (`lms load --speculative-draft-mtp`). `profile apply` keeps
     keys it does not manage, so the setting survives a profile change. Measured on `qwen4-35b-a3b`: ~+25% decode for
     ~1.3 GiB VRAM — turn it off first when VRAM free drops below the §2.4 headroom.
   - The server-side reasoning budget (§3) also bounds `qwen4-35b-a3b` (`finish=stop`); re-run `e2e` after adding a model.

## 3. Client limits
The server can't fix a client's assumptions. When a client has no explicit limit, it falls back to its own default
(128,000 for the Copilot app) and compacts at ~80% of it (~104k). That is above a 90k server, so every request in
between is rejected and retried unchanged. The compaction call fails too, because summarizing ~104k needs ~104k of
input. **Change the client limit whenever you change the server context.**

```text
Server context per slot                      131,072
- output reserve (client max output)         -16,384
= client max prompt                          114,688
- fixed overhead (system prompt + tools)     -40,800   (~12k system + ~29k for 59 tool schemas, measured)
= working budget for conversation/tool I/O   ~73,900   (~29 turns at ~2.5k/turn)
```

| Client | Where to set the limits |
|---|---|
| Copilot app (custom provider) | the provider's model entry: max prompt tokens 114,688, max output tokens 16,384 (per model, §2.6). Stored in `provider_models` (`max_prompt_tokens`, `max_output_tokens`, `supports_vision`) in `%USERPROFILE%\.copilot\data.db`; never edit it while the app runs, back it up first |
| opencode | `opencode.jsonc` → `provider.<id>.models.<model>.limit`: `context` is the **whole** server context (prompt + output), `output` the max output; a vision model also needs `"attachment": true` and `modalities.input` `["text", "image"]` |
| LM Studio Bionic and other agent apps | the model's context/output limit in the app's settings, same values |
| Claude Code (offloading) | `LocalModelServer.ps1 chat`, which always sends `max_tokens` and refuses a prompt + output above the loaded context |

**Always bound output.** Without `max_tokens`, llama.cpp generates until the window is full (`n_predict = -1`). In
measurements, ~80% of completion tokens were reasoning, and earlier `reasoning_content` is re-sent with the history.

**A bounded output does not bound thinking.** On review- and analysis-style prompts, `qwen3.8` thinks until the output
runs out: the answer is empty, `finish=length`, and reasoning ≈ max output, on a ~10k-token prompt. It looks like
context exhaustion but is not, and a larger max output only buys more thinking. Per-request switches measured on
`qwen3.8` with this server (re-measure for another model or runtime):

| Switch | Result |
|---|---|
| `/no_think` in the prompt | ignored |
| `chat_template_kwargs.enable_thinking=false`, `reasoning: {effort}` | ignored |
| `reasoning_effort: "low"` / `"medium"` | ignored: no answer |
| `reasoning_effort: "none"` | thinking off, but the model then reasons **inside the answer** and can still hit the cap |
| **Per-model reasoning budget** (§2) | works: thinking stops at the budget, then a clean answer (`finish=stop`) |

The budget needs no client support: it also covers clients that send no `max_tokens` and streaming tool-call requests,
and it caps the `reasoning_content` re-sent each turn at ~2k tokens.

**Reduce fixed overhead.** Tool schemas cost ~29k tokens per request with 59 tools. Give local coding children an agent
definition that exposes only `view`/`edit`/`create`/`grep`/`glob`/shell, which brings it down to ~5–8k (~20k freed).

## 4. Guardrails for child sessions
1. Run `preflight` before starting local children (§5).
2. Run one heavy local child at a time (at most two on `Dual98k`, each fitting in 98k).
3. **Search before reading:** grep/glob, then line ranges. Never read a file over 500 lines without a range, and never
   read a large generated or number-heavy file in full.
4. **Cap tool output:** use result limits, `-q`/`--no-pager`, `| Select-Object -First 50`, and the context scripts
   (`Maintenance - Scripts.md` §7). Never dump whole build logs, JSON or minified files.
5. **Budget turns:** at ~2.5k tokens/turn, `Agent131k` allows ~25–30 working turns, so plan children to finish in ≤ 20.
6. **Bound output:** every prompt gets a level-of-detail preset (§1) and a handoff limit.
7. **Hand off results, not conversations:** the parent gets ≤ 300 words plus file paths, never a transcript.
8. **Fail fast:** after one context error, **split the task**. A retry sends the same size again.
9. **Chunking:** use map → reduce (≤ 5 files per child, the parent merges), plan → execute (executors read only the plan
   and their slice), bisect (search child → read child → fix child), or section-wise docs.
10. **Keep the thinking budget on** (`preflight` warns without it). An empty answer with `finish=length` is fixed by the
    budget, never by a larger max output (§3).
11. **Reset at ~70% of the budget (or ~20 turns)** with this handoff:

```markdown
## Handoff
- Goal: <one line>
- Done: <bullets, ≤5>
- Files touched: <paths>
- Key facts: <symbols, line numbers, decisions — ≤10 bullets>
- Next step: <one concrete action>
- Do NOT re-read: <files already summarized>
```

## 5. `Scripts/LocalModelServer.ps1`
A PowerShell 7 CLI (`pwsh -NoProfile -File`) that wraps the LM Studio REST API, `lms`, `nvidia-smi`, the server log and
per-session `events.jsonl`. Settings precedence is parameter > environment variable > `user files/LocalModelServer.conf`
> default (`Maintenance - Scripts.md` §2). The command catalog is in `Scripts/README.md`. Exit codes: 0 OK, 1 a check
or request failed, 2 usage error.

```powershell
pwsh -NoProfile -File .\LocalModelServer.ps1 preflight                    # before delegating to local children
pwsh -NoProfile -File .\LocalModelServer.ps1 tokens "..\..\DiGi.Core\DiGi.Core\Query\*.cs"   # does this slice fit one child?
pwsh -NoProfile -File .\LocalModelServer.ps1 chat -Prompt "Summarise as Markdown" -Path .\Foo.cs -MaxTokens 4096 -Out "$env:TEMP\s.md"   # ~2k thinking + answer
pwsh -NoProfile -File .\LocalModelServer.ps1 reasoning show               # <tokens> | off sets the thinking budget, no reload
pwsh -NoProfile -File .\LocalModelServer.ps1 sessions -Errors -Last 3     # after a child fails: what happened?
pwsh -NoProfile -File .\LocalModelServer.ps1 logs -Errors -Since (Get-Date).AddMinutes(-30)
```

- `draft` and `ledger`: §8.
- `preflight [-Fix]` checks the server, the model being loaded, context ≥ client prompt + output, the KV pool
  (FAIL on > 1 slot with unified KV), VRAM headroom, other loaded models, the thinking budget (WARN if unlimited or
  above half the output reserve), and the last session's client limit against the server. `-Fix` applies `Agent131k`.
- `reasoning show | <tokens> | off` reads or sets the thinking budget (backup first, `-WhatIf` supported).
- If thinking uses all of `-MaxTokens` with no answer, `chat` **retries once** with a temporary lower budget, then
  restores the file. The budget is shared by every client, so the temporary value also hits requests running at that
  moment. `-Reasoning none` sends `reasoning_effort: "none"` instead (§3 shows its cost).
- **The budget is a file on the machine running the script.** With a non-loopback `LMS_BASE`, `chat` does not retry,
  `preflight` only warns, and `reasoning` must run on the server machine.
- `profile apply <Name>` interrupts every running request (~8 s reload). Apply only when no session uses the model.
  It supports `-WhatIf`.
- `e2e [-ReferencePath files]` sends an agent-sized request (~42k tokens, 6 tool schemas, Markdown output validated)
  and then two concurrent child-sized requests (~55k + ~44k, more than a 90k shared pool). It defaults to this folder's
  guidelines, so pass a repository's own docs to test with them. Pass: `ERRORS: 0`.
- Watch these log lines: `n_slots = X, n_ctx_slot = Y, kv_unified = Z` (expect `1, 131072`), `exceeds the available
  context size` (client limit too high, or the server reloaded smaller), `failed to find free space in the KV cache` (shared
  pool full), and `prompt state size ... exceeds cache size limit` (the prompt cache was skipped, which costs prefill time
  only).

## 6. Security and privacy
- **No addresses in a repository.** The endpoint lives in the git-ignored `user files/LocalModelServer.conf` or
  `LMS_BASE`. A server bound to `0.0.0.0` is unauthenticated by default, so bind it to loopback or a private
  tailnet interface only, and turn on LM Studio's API-token requirement before exposing it beyond localhost.
- **Content leaves the machine** when `chat`, `tokens -Exact` or `e2e` target a non-loopback base (the script warns).
  Never send secrets, `*.conf` files or third-party confidential code to a shared endpoint.
- **Logs hold prompts.** Verbose server logs and `events.jsonl` contain prompt text, and `sessions -Errors` can quote it.
  Never paste that output into a public issue, PR or wiki page. Summarise it instead.
- Workstation measurements (hardware, driver, VRAM tables) go in `user files/`, not in this guideline.

## 7. Troubleshooting
| Symptom | Check | Fix |
|---|---|---|
| `Context size has been exceeded` with two or more children | `n_slots` > 1 and `kv_unified = 'true'` in the log | `profile apply Agent131k`, or `Dual98k` |
| `exceeds the available context size (N)` | `status`: LoadedContext vs ClientLimitSeen | server context ≥ client prompt + output (§3) |
| Model loads with 8k context | no per-model defaults | `profile apply`, or always `lms load -c …` |
| The model was replaced by another | JIT request for another model with "unload previous" on | one model per burst |
| Very slow first token on every turn | `prompt state size ... exceeds cache size limit` | shorter contexts, fewer tools, earlier child reset |
| Out-of-memory on load, or the system stutters | `status`: VramFreeMiB | smaller profile, close GPU-heavy apps, keep q8_0 |
| Output never ends or is mostly reasoning | the client sends no `max_tokens`, no thinking budget | `reasoning 2048`, set the client's max output, use a concise preset |
| Empty answer, `finish=length`, reasoning ≈ max output | `reasoning show` | `reasoning 2048` (no reload); do not raise max output (§3) |
| Compaction itself fails | compaction input ≥ server context | fix the client limit (§3) |
| Rollback | `profile apply Legacy90k` (backs up the JSON first) | `profile apply Agent131k` restores |

## 8. Drafting one file from a cloud session (`draft`, `ledger`)
Claude Code's sub-agents run only on cloud models, so a cloud session reaches the local model one request at a time.
`draft` makes that request safe to accept: the build, the facts and the rule check decide, not the reader. No agent
preflight is needed — only the model loaded and prompt + `-MaxTokens` (default 12,000) within the loaded context;
`Agent131k` suffices (`preflight -Need <tokens>` checks the same by hand). The default `preflight` sizes for an agent
client and fails for reasons that do not apply to a single request ([Evidence](evidence.md) §8).

**Routed to the local model first** whenever it is loaded; the cloud model reviews the diff and records a verdict:

| `-Kind` | Task | Gate | Pass |
|---|---|---|---|
| `test` | xUnit facts for one class or method group | test project builds (errors; warnings in the file), the new facts pass (`-TestFilter`, default `FullyQualifiedName~<file name>`), rule check | `-Project <test csproj>` (library built first — `TestSummary.ps1`), `-Style` one fact file without `using Xunit;`, `-Path` the source under test |
| `xmldoc` | XML doc comments of one existing file | only `///` lines changed, library builds (CS1591, CA1200 …), rule check | `-Project <library csproj>` |
| `code` | one file that follows a fixed pattern: a `Query`/`Modify`/`Create` method, a converter, a Goo/Param pair, a serializable class with its three constructors | builds, rule check (+ facts with `-TestFilter`) | `-Project` a csproj that compiles `-Out` — for facts, the test project that references its library; `-Style` a sibling file, `-Guideline` the pattern's file (`Coding - Serialization.md`, `Coding - Grasshopper.md`) |
| `text` | commit message or issue comment from a saved diff or log | balanced fences only — the reviewer checks every claim | `-Path` the diff in the scratch folder |

**Stays with the cloud model:** work spanning files or repositories, design, rendering and browser behaviour (three.js,
CSS), unknown-cause debugging, geometry and numerics, an input above ~25k tokens (§1).

```powershell
pwsh -NoProfile -File .\LocalModelServer.ps1 draft -Kind test -Prompt "Facts for both Query.Clamp overloads: below, inside, above, at a bound, Range partly outside, null range" `
    -Out ..\..\DiGi.Test\DiGi.Core.xUnit\Facts\Clamp.cs -Path ..\..\DiGi.Core\DiGi.Core\Query\Clamp.cs -Style ..\..\DiGi.Test\DiGi.Core.xUnit\Facts\Append.cs `
    -Api 'DiGi.Core:Classes\.Range_T_\.(Range|Min|Max)\b' -Project ..\..\DiGi.Test\DiGi.Core.xUnit\DiGi.Core.xUnit.csproj
pwsh -NoProfile -File .\LocalModelServer.ps1 ledger -Id 20261206-203635 -Verdict accepted   # after reviewing the diff
pwsh -NoProfile -File .\LocalModelServer.ps1 ledger                                          # outcomes and routing per kind
```
- **Prompt:** the task, a one-fenced-block output contract, the `## C#` and `## Architecture` sections of
  `DiGi/CLAUDE.md`, the Checklist of every guideline of the kind (plus `-Guideline`), `-Api "<Assembly>:<Match>"`
  lines from `GetApi.ps1`, the current file, `-Style` and `-Path`.
- **Paths:** a relative `-Out`, `-Project`, `-Style` or `-Path` starts at the PowerShell location (`Set-Location`
  counts). For `test`, `-Out` must lie under the `-Project` folder; for `code`, under that folder or the folder of a
  project it references (`ProjectReference`, followed transitively). Otherwise exit 2 before the model is called — a
  file the build does not compile would pass it unread.
- **Gate failure:** the errors go back to the model, up to `-Retries` (default 2). After the last failure the target is
  restored (a new file deleted), the last attempt kept in `%TEMP%\LocalModelServer-drafts\`, exit 1 — the cloud model
  then does the task, from that attempt if it is close.
- An existing file keeps its BOM, line endings and final-newline state, so the diff holds only the drafted change.
- **Verdict for every passing draft** after review: `accepted` (committed as drafted), `edited` (committed after fixes),
  `discarded` (rewritten). A failed gate is recorded as `discarded`. Ledger: `user files/reports/local-model-drafts.csv`.
- **Routing follows the ledger:** with ≥ 5 judged among a kind's last 10, under 70 % `accepted` + `edited` prints
  `STOP - route to cloud` and exits 1 — remove that kind from the table above until the model or the prompt changes;
  a kind that keeps passing may widen (a second file pattern, a larger class).
