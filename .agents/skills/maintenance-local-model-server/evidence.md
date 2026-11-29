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

## §1 Tokenizer density (exact counts via `tokens -Exact`)
| Content | Chars/token |
|---|---:|
| C# source | 4.5 |
| PowerShell script | 3.2 |
| Markdown guidelines and READMEs | 3.6–3.8 |
| Markdown made of number-heavy tables (111 KB → 54,657 tokens) | **2.0** |
