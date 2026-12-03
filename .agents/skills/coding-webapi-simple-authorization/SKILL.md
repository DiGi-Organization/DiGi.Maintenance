---
name: coding-webapi-simple-authorization
description: "Use when implementing or auditing API-key tiered WebAPI authorization - deny by default, key header, constant-time compare, fail-closed factory, host auth pipeline."
---

# Coding — WebAPI Simple Authorization (Tiered Access & API Key)

Lightweight API-key tiers for WebAPI controllers and diagnostic/administrative endpoints, configured by a local `.conf`
instead of an OAuth2/JWT provider.

> [!CAUTION]
> **Deny by default.** Every branch that is not an exact key match returns **401**: a missing or unreadable configuration,
> `Enabled=false`, a blank configured key, a blank supplied key. The first version returned "authorized" when enforcement
> was not configured, and `api.digiproject.uk` served host telemetry, the assembly inventory and the internal route catalog
> to anonymous callers — with a valid key unused in the conf and a green 28-test suite.

## Checklist
Read this first; open a section only when its line applies to the change.
- Public: health, coarse version, the published route catalog; protected (`key` header): telemetry, inventories, hidden/write catalogs, commit hashes, admin actions (§1, §6).
- `[Feature]Configuration` with `Key`/`Enabled`/`Open`; the factory probes build-produced paths, then `DIGI_DIAGNOSTICS_KEY`, then fails closed (§2).
- `IsAuthorized`: `null` or not `Enabled` or a blank key on either side → `false`; `Open` is the only bypass, never deployed; compare with `CryptographicOperations.FixedTimeEquals` (§2).
- Register the configuration once as a singleton; one public constructor; key via `[FromHeader(Name = "key")]`, never the query string; unauthorized → 401 (§3).
- A second gate (per-dataset flag) also answers 401: an absent flag denies, ship it in the committed default, log the two denials differently (§3).
- The key gate is an action check, not `[Authorize]`; the host inserts authentication middleware itself — reproduce pipeline claims before touching `Program.cs` (§3).
- Committed conf denies by default, the secret lives in `user files/`; deploy overwrites a target conf the source carries (§4).
- Facts assert every denial plus the grant on synthetic confs; probe the running host for binding (§5).

**Sections (rules in full, code, traps):** [guideline.md](guideline.md) - before changing code a checklist line covers, read the section it names.
