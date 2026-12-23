---
name: coding-webapi-access-tokens
description: "Use when accepting or using a personal access token (digi_pat_) - opt-in per route and scope, hash-only storage, Settings page copy fallback, never print, create or put one in a URL."
---

# Coding — WebAPI Access Tokens (Personal Access Tokens through User Settings)

A **personal access token** (`digi_pat_…`) lets a script or an AI model call a DiGi Web API route **as its owner**
without the one-hour session. The user creates it on the site's Settings page, it is limited to **one scope**, it always
expires, and it can be revoked. It is a credential: an agent never creates one, never prints one and never puts one in a
URL, a file in a repository or a chat. Incidents behind the rules: [Evidence](evidence.md).
Paths are workspace-relative.

> [!CAUTION]
> **A token opens only the routes that opt in, for the scope they name.** Every other route keeps the session-only check,
> and the token management routes are `[Authorize]` (session JWT only), so a leaked token can neither widen its own reach
> nor mint another. A route that accepts tokens without naming a scope would accept every token ever issued.

## Checklist
Read this first; open a section only when its line applies to the change.
- Who owns what: format and storage in DiGi.User.WebAPI, scopes and the validator interface in DiGi.WebAPI, the relay, `user.js` and the settings views in DiGi.User.WebAPI.UI; the tabs a host offers (§1).
- Secret = `digi_pat_` + 32 random bytes Base64url; only the SHA-256 hex is stored; shown once; 1–365 days (default 90); at most 10 active (§2).
- Management routes (`user/accesstokens`) are `[Authorize]` session-only; a revoke of another user's token answers 404 (§2).
- A route accepts a token only through `Query.UserEmailAsync(..., AccessTokenScope.<X>, ...)`; every other route keeps `SessionUserEmailAsync` (§3).
- A new scope: a constant in `DiGi.WebAPI.Constants.AccessTokenScope` (added, never renamed — stored with every token), allowed in `CreateAccessTokenAsync`, one fact per route (§3).
- Settings tab: the shared view's markup with the `data-role` hooks plus `digiUser.setupAccessTokens('<section id>')` at `/settings/integrations`; never fork `user.js` (§4).
- Copy needs the `execCommand('copy')` fallback; `display:flex` beats `hidden`; a stacked label's margin breaks `align-items:flex-end` (§4).
- Using a token: the user creates and saves it outside every repository; send `Authorization: Bearer`; check a token file's shape without printing it (§5).
- A 401 with a token: wrong file content, wrong scope, expired or revoked, or a route that does not opt in — diagnose in that order (§5).
- Facts: refusals, round trip, opt-in routes vs every other route, relay statuses (§6).

**Sections (rules in full, code, traps):** [guideline.md](guideline.md) - before changing code a checklist line covers, read the section it names.
