# Evidence: Local Model Server

Incidents and measurements behind [Maintenance - Local Model Server.md](../Maintenance%20-%20Local%20Model%20Server.md),
keyed by its sections. Measured 2026-11-28 with `qwen/qwen3.8-27b` (Q4_K_M, 17.74 GB, max context 262,144, MTP draft
head) on a single 32 GB workstation GPU. Agent clients reached LM Studio over a private network.

## Incident (2026-11-23 and 2026-11-28)
Local child sessions spawned by a cloud parent failed with "The model is loaded with a 90,112-token context window, which
the agent session exceeded", "The LM Studio server rejected the request: Context size has been exceeded", and
"compaction model call failed … retried 5 times". The server was loaded with context 90,112, 4 slots and unified KV
(f16). The client had no explicit limits.

```mermaid
flowchart LR
    A[Parent agent<br/>cloud model] -->|spawns| B[Child 1<br/>local]
    A -->|spawns| C[Child 2<br/>local]
    B --> S[(LM Studio<br/>1 model, 4 slots<br/>ONE unified KV pool = 90,112)]
    C --> S
    B -. assumes 128k limit .-> L{{Client compacts<br/>at ~104k}}
    S -. real limit 90,112 .-> X[[Context size has been exceeded]]
```

## §3 RC1 — client and server disagree on the limit
Client session events, per local child:

```text
tokenLimit:            128000
systemTokens:           11870
toolDefinitionsTokens:  28914
conversationTokens:    ~63000
currentTokens:        ~103900   trigger: threshold   -> compaction
```

The provider's model entry had `max_prompt_tokens = NULL` and `max_output_tokens = NULL`, so the client fell back to
128,000 and compacted at ~81% (~104k). The server rejected every request between 90,112 and ~104k, and the client
retried each one unchanged:

```text
request (92303 tokens) exceeds the available context size (90112 tokens), try increasing it
request (109349 tokens) exceeds the available context size (90112 tokens), try increasing it
```

The compaction call needs the whole ~104k as input, so it failed the same way. After 5 retries the child stopped.

## §2.3 RC2 — parallel slots share one KV pool
```text
load_model: initializing, n_slots = 4, n_ctx_slot = 90112, kv_unified = 'true'
slot 0 (task 9352): n_tokens = 45468
slot 1 (task 9361): n_tokens = 45293      -> 90,761 > 90,112
failed to find free space in the KV cache, retrying with smaller batch size
decode: Context size has been exceeded. off=1399, n_batch=1
```

Both tasks failed at the same moment, although neither prompt was too large on its own.

## §3 RC3 — fixed overhead
| Component | Tokens | Share of 90,112 |
|---|---:|---:|
| System prompt (instructions, environment, skills list) | 11,870 | 13% |
| 59 built-in tool schemas | 28,914 | 32% |
| **Overhead before the first user message** | **~40,800** | **45%** |
| First real request observed | 44,560–44,983 | 50% |

About 35 of the 59 tools are orchestration tools a coding child never uses. Deferred MCP tools were not part of the
problem.

## §4 RC4 — growth per turn
Requests grew from 44.8k to 109k tokens over ~25 turns (~2.5k/turn), mostly from tool output: full-file views, broad
greps, shell output. The server logged `chat template supports preserving reasoning, enabled by default (may use more
tokens)`, so earlier reasoning is re-sent with the history.

## §3 RC5 — no output budget
Requests carried only `model`, `messages`, `tools`, `stream`, `stream_options`, with no `max_tokens`, and llama.cpp
defaults to `n_predict = -1`. In the controlled test, 1,411 of 1,753 completion tokens (~80%) were reasoning.

## §3 RC7 — thinking consumes the whole output budget (2026-12-01)
Found after the fixes for RC1–RC6. The context was not the problem: the prompts were only ~8–10k tokens. A code review
sent with a rising output limit returned no answer each time:

```text
chat -MaxTokens  3000   prompt= 8,124  completion= 3,000  reasoning= 2,908  finish=length
chat -MaxTokens  6000   prompt=10,216  completion= 6,000  reasoning= 5,949  finish=length
chat -MaxTokens 16000   prompt=10,214  completion=16,000  reasoning=15,819  finish=length   (127 s)
```

`/no_think`, `chat_template_kwargs.enable_thinking=false` and `reasoning: {effort}` were ignored. The same ~10.4k-token
review of one C# source file, per setting:

| Setting | max_tokens | Completion | Reasoning | Finish | Wall | Answer |
|---|---:|---:|---:|---|---:|---|
| No budget | 16,000 | 16,000 | 15,819 | length | 127 s | none |
| `reasoning_effort: low` | 16,000 | 16,000 | 15,493 | length | 106 s | none |
| `reasoning_effort: medium` | 16,000 | 16,000 | 15,740 | length | 105 s | none |
| `reasoning_effort: none` | 6,000 | 6,000 | 0 | length | 43 s | thinking leaked into the answer, truncated (an earlier run answered in 2.1k tokens) |
| **Budget 2,048** | 6,000 | 2,713 | 2,047 | **stop** | **22 s** | 8 concrete findings |
| Budget 2,048, streaming + tools, no `max_tokens` (agent-style) | — | 2,074 | 1,958 | tool_calls | — | capped |
| No budget + `chat` retry with a temporary budget of 2,000 | 6,000 | 2,606 | 1,974 | stop | 20 s | recovered |

The budget took effect on the next request without a model reload. These measurements come from the helper script
`Scripts/LocalModelServer.ps1` was ported from.

Retired from the guideline's §5 example, because 1,500 output tokens are fewer than the 2,048 thinking budget and can
leave no answer:

```powershell
pwsh -NoProfile -File .\LocalModelServer.ps1 chat -Prompt "Summarise as Markdown" -Path .\Foo.cs -MaxTokens 1500 -Out "$env:TEMP\s.md"
```

## §2.4 RC6 — VRAM and the KV cache
With f16 KV, `lms load --estimate-only` gave 28.94 GiB at 90,112 and 33.79 GiB at 131,072. 90k was the largest
context that fitted next to ~3 GiB of desktop use, which is where 90,112 came from. At ~90k the server logged
`prompt state size 10394.901 MiB`, above llama.cpp's `--cache-ram` limit of 8,192 MiB, so long prompts were fully
reprocessed when they changed slots. With Flash Attention + q8_0 K/V, the measured marginal cost was ~2.8 GiB per
64k tokens (~0.043 MiB/token). 131k fitted with ~6–8 GiB headroom, and 2 × 196k left no headroom (31.96 of 32.6 GiB).

## §2.3 Parallel 1 vs 2 (measured)
| Profile | Child A | Child B | Batch wall | Notes |
|---|---:|---:|---:|---|
| Parallel 1 (131k) | 22.4 s | 45.0 s (queued) | **45.0 s** | full speed each: 3.0–3.1k tok/s prefill, 114–122 tok/s decode |
| Parallel 2 (2 × 98k, non-unified) | 43.1 s | 40.5 s | **43.1 s** | prefill dropped to 1.65k + 2.76k tok/s, one decode to 26 tok/s |

## §5 Verification after the fix (2026-11-28)
Agent131k: prefill 3,010–3,147 tok/s, decode 114–137 tok/s, MTP acceptance 0.65.

| Test | HTTP | Wall | Prompt tokens | Completion (reasoning) | Errors |
|---|---:|---:|---:|---:|---:|
| T1 preflight | 200 | — | ctx 131,072, safe prompt budget 114,688 | — | 0 |
| T2 single agent-sized | 200 | 26.5 s | 42,606 | 1,753 (1,411) | 0 |
| T3 child A | 200 | 22.4 s | 54,729 | 442 (143) | 0 |
| T3 child B | 200 | 45.0 s (queued) | 44,003 | 1,051 (718) | 0 |
| **T3 combined** | — | 45.0 s | **98,732** (> the old 90,112 pool) | — | **0** |

Dual98k (2 × 98,304, non-unified): T2 29.3 s, T3 43.1 s / 40.5 s, 0 errors. After the new profile loaded, the server log
held **0** `exceeds the available context` / `Context size has been exceeded` / `failed to find free space` lines.

## §2.6 Adding `qwen/qwen4-35b-a3b` (2026-12-06)
Q4_K_M GGUF, 33.59 GiB, 41 blocks, 256 experts (8 used), full attention every 4th layer, 2 KV heads × 256.
Tensor groups: `per_layer_token_embd` 13.11 GiB, expert FFNs 18.66 GiB, everything else ~1.8 GiB. Without per-model
defaults LM Studio loaded it at 8,192 context, 4 slots (unified KV), 26/41 layers on the GPU; `--estimate-only` at full
offload and 131,072 said 39.78 GiB, more than the 32.6 GiB card.

| Load | VRAM used / free (MiB) | Decode | Prefill / TTFT |
|---|---:|---:|---|
| `Agent131k`, full offload | 26,100 / 6,088 | 205 tok/s (61-token prompt), 166 tok/s at 42k | 42,359 tokens in 5.66 s (~7.5k tok/s) |
| `Agent131k` + MTP | 27,526 / 4,662 | 238–262 tok/s | — |
| `Agent192k` + MTP | 28,718 / 3,889 idle; 28,968 / 3,220 under load | 148 tok/s at 122k | 122,149 tokens in 19.5 s |

Reasoning with the 2,048 budget: 763–1,416 reasoning tokens, `finish=stop`. Vision: a solid red 64×64 PNG over
`/v1/chat/completions` answered "Red".

`e2e` on `Agent192k` + MTP: T1 ctx 196,608, safe prompt budget 180,224; T2 200, 13.0 s, 39,287 prompt, 938 (482);
T3 child A 200, 12.1 s, 50,903, 445 (20); child B 200, 21.0 s (queued), 40,629, 610 (105); T3 combined 91,532;
Markdown valid; `ERRORS: 0`; GPU ~29,080 MiB.

## §1 Tokenizer density (exact counts via `tokens -Exact`)
| Content | Chars/token |
|---|---:|
| C# source | 4.5 |
| PowerShell script | 3.2 |
| Markdown guidelines and READMEs | 3.6–3.8 |
| Markdown made of number-heavy tables (111 KB → 54,657 tokens) | **2.0** |

## §8 Why `draft` exists, and the first gated drafts (2026-12-06, `qwen/qwen4-35b-a3b`, `Agent131k`)
During the JSON 3D View feature (DiGi.WebAPI.UI#1) the cloud session ran `preflight` before delegating; with the
model not loaded it failed, and after `profile apply Agent131k` it still failed on `context: loaded 131072 < required
196608 (client prompt 180224 + output 16384)` — an agent-client requirement. The session treated the model as
unavailable and used it only twice through `chat`; both drafts (Core#16 and GLTF#2 facts) needed hand fixes to usings,
nullable annotations, brace style and an xUnit analyzer warning, and one answer lacked the expected H1. Every implementation
piece went to cloud sub-agents.

First gated drafts:

| Id | Kind | Target | Attempts | Rejections fed back | Wall | Tokens (prompt / completion) | Verdict |
|---|---|---|---:|---|---:|---|---|
| 20261206-203635 | test | `DiGi.Core.xUnit/Facts/Clamp.cs` (6 facts) | 3 | CS1501 (unqualified `Clamp(...)` bound inside `Facts`), an answer with no fenced block | 38.6 s | 13,476 / 7,218 | accepted |
| 20261206-203806 | xmldoc | `DiGi.Core/Query/Clamp.cs` | 2 | CA1200 (`cref` with a prefix) | 15.1 s | 4,561 / 2,548 | edited — accurate, but repeated the dynamic-operator note four times |

The unfenced answer led to the fallbacks in `Get-FencedBlock` (a fence not at line start, then a bare C# answer).
