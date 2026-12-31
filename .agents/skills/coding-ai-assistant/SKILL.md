---
name: coding-ai-assistant
description: "Use when building or extending the AI Assistant (DiGi.Harness tools, browser client tools, generated code, users' own models) - the model is no security boundary, access is set per account (off by default), host-only sign-in cookie, sandbox only."
---

# Coding — AI Assistant (DiGi.Harness chat, tools, client tools, generated code)

How the DiGi AI Assistant works and how to extend it safely: the agent loop of `DiGi.Harness`, the chat endpoints and
widget of `DiGi.Harness.WebAPI`, and the hosts that plug into them (`GISHarnessHost` in DiGi.GIS.WebAPI.UI, the planned
`View3DHarnessHost` in DiGi.WebAPI.UI). It replaces the `Coding - Harness.md` that DiGi.GIS.WebAPI.UI#98 planned. The
review of the planned work behind these rules (DiGi.GIS.WebAPI.UI#98, DiGi.Harness.WebAPI#3, DiGi.WebAPI.UI#5),
with file and line references: [Evidence](evidence.md). The design and the decisions (`Dnnn`) of
users' own models: `DiGi.Node/documentation/23 - Own AI Models.md` (workspace-relative).

> [!CAUTION]
> **The model is never a security boundary.** Whatever the model sends is untrusted input from the internet: tool
> inputs, scripts, object ids, link text. The text a tool returns from data can steer the model (prompt injection): names,
> addresses, file contents. Every limit is enforced by code the model cannot change: the user's own credential, allowlists,
> the sandbox, size and time caps. A rule that holds only because the system prompt asks for it is not a control.

## Checklist
Read this first; open a section only when its line applies to the change.
- Treat model output as hostile input and tool data as possibly injected. Tools act with the signed-in user's own credential, never more (§1).
- No anonymous chat. Who may chat is one setting per account (`users.assistant_access`); missing, unknown or unreadable = Off (§3).
- A new host implements `IHarnessModelHost`, or it has no setting per account and no limits. A capability allowlist (scripting, client tools) denies by default and uses its own key name (§3).
- A user's own model gets no extra tool or right, and no other model ever answers in its place (§1).
- A user's key: services only from `UserProviders`, HTTPS, no redirects, sealed by the web server, routes closed to models (§3).
- A new host needs a real sign-in: reference DiGi.User.WebAPI.UI (its own host-only cookie), never widen `digi_user_token` to the parent domain (§3); its pages follow `Coding - Web Sessions.md`.
- Every relay or chat POST is JSON only. `[Consumes]` lets a request with no `Content-Type` through, so check `HasJsonContentType()` too (§3).
- Server tools: errors are results, only a requested cancellation is rethrown, fixed base URI, allowlisted writes, `Bearer` = the user's token (§4).
- Capability text goes in tool descriptions, not in the cached per-host system prompt (§4).
- Client tools: host-owned definitions, a dedicated event after the pending call is registered, server-side ordering, `toolresults` outside the session lock, a session `Closed` token (§5).
- Page adapter: bind `runTool`, turn `{ ok: false }` into an error result, explicit ids for destructive tools, no `export_view3d`/`undo`/`redo` for the agent by default (§5).
- Generated code runs out of process in an OS sandbox. The deny-list is advisory; the worker folder has no secrets; a startup negative canary gates the tools (§6).
- `RunTurnAsync` rebuilds every `ToolResultContent` from id, text and `IsError`. An attachment is lost unless the loop copies it (§6).
- Widget: no HTML, no images, no auto-fetched URL. Links only absolute http(s), click-through, with the full address shown (§7).
- Bound everything: iterations, tool calls per step, answer and result size, request bodies, timeouts, sessions, objects. Limits per account are counted before the first model call; what cannot be counted is refused (§8).
- Data sent to a provider leaves the organisation: the operator's list of services plus the user's confirmation (D120), and a disclosure line in the panel (§9).
- Log through `Serilog.Modify.Log` templates: ids, hashes, sizes, outcomes; no keys, no script text, no personal data (§9).
- Facts: ownership 404, duplicate 409, timeout, cancellation, ordering, hostile prompts; browser check on desktop and phone (§10).
- Before starting #98, #3 or #5, apply the corrections in §11.

**Sections (rules in full, code, traps):** [guideline.md](guideline.md) - before changing code a checklist line covers, read the section it names.
