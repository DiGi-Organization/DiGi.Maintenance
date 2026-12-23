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

## 1. Parts and owners
| Part | Repository / file | Role |
|---|---|---|
| Entity | `DiGi.User/…/Classes/UserAccessToken.cs` | `Id`, `Name`, `Scope`, `CreatedAt`, `ExpiresAt`, `RevokedAt` — never the secret |
| Table | `DiGi.User.PostgreSQL/…/Create/TableAsync_UserAccessToken.cs` | `user_access_tokens`: `token_hash TEXT NOT NULL UNIQUE`, `email` → users `ON DELETE CASCADE` |
| Format, limits, routes, validator | `DiGi.User.WebAPI/…/Constants/AccessToken.cs`, `Create/UserAccessTokenString.cs`, `Query/AccessTokenHash.cs`, `Query/AccessTokenString.cs`, `Classes/UserAccessTokenValidator.cs`, `UserController` | issue, list, revoke, validate |
| Contract | `DiGi.WebAPI/…/Interfaces/IAccessTokenValidator.cs`, `Constants/AccessTokenScope.cs` | the only types a resource service references |
| Resource route | e.g. `DiGi.GIS.WebAPI/…/Query/UserEmailAsync.cs`, `OrtoAreaController` (`areas`, `labelsexport`) | opt-in per route |
| Relay + script | `DiGi.User.WebAPI.UI/…/UserController.cs` (`user/accesstokens`), `wwwroot/js/user.js` (`setupAccessTokens`) | the browser's only way in |
| Page | shared view `DiGi.User.WebAPI.UI/…/Views/User/SettingsIntegrations.cshtml`, shown at `/settings/integrations`; a host may override it at the same path | markup and style only |

`IAccessTokenValidator` lives in DiGi.WebAPI so a resource service never references DiGi.User.WebAPI: the user extension
registers it (`Modify/InitializeAsync.cs`: `AddSingleton<IAccessTokenValidator>(… new UserAccessTokenValidator(…))`), and
a controller takes it as an **optional** constructor parameter — `null` (user extension not loaded) means session only.

## 2. Issuing and storing (DiGi.User.WebAPI)
1. **Format:** `Constants.AccessToken.Prefix` (`digi_pat_`) + `SecretByteCount` (32) bytes from `RandomNumberGenerator`,
   unpadded Base64url. The prefix tells a reader and a secret scanner what the string is, and lets a route tell a token
   from a session JWT without parsing (`Query.AccessTokenString` returns `null` for anything else).
2. **Only the hash is stored:** `Query.AccessTokenHash` = lower-case hex SHA-256 of the UTF-8 secret. `POST
   user/accesstokens` returns the secret once, in `Token`; `GET` lists descriptions only. A lost token is revoked and
   replaced, never recovered.
3. **Limits** (`Constants.AccessToken`): name 1–`NameMaxLength` (100) characters without control characters; lifetime
   1–`LifetimeDays_Maximum` (365) days, default `LifetimeDays_Default` (90) — every token expires; at most
   `ActiveTokenCount_Maximum` (10) active. The count is enforced **inside the `INSERT … SELECT … WHERE (SELECT count(*) …)
   < @maximum`**, not by the controller's earlier read alone, so two parallel creates cannot exceed it (409 either way).
4. **Validation** (`GetUserAccessTokenEmailAsync`): `token_hash = @token_hash AND scope = @scope AND revoked_at IS NULL AND
   expires_at > now()`, joined to the user row — a deleted user's tokens die with it. A refusal is logged with the scope,
   never the token.
5. **Management is session-only:** `GET`/`POST`/`DELETE user/accesstokens` sit behind `[Authorize]` (session JWT). A
   revoke matches `id` **and** the caller's email, so another user's token answers 404 like an unknown one.

## 3. Accepting a token on a route (resource services)
1. Replace the route's `await Query.SessionUserEmailAsync(securityKeyManager, tokenRevocationStore, sessionValidityStore,
   Request.Headers.Authorization, cancellationToken)` with `await Query.UserEmailAsync(securityKeyManager,
   tokenRevocationStore, sessionValidityStore, accessTokenValidator, Request.Headers.Authorization,
   DiGi.WebAPI.Constants.AccessTokenScope.<Scope>, cancellationToken)`: the session JWT first, then the validator for that
   one scope; `null` → 401. The controller takes `DiGi.WebAPI.Classes.SessionValidityStore?` as an optional parameter;
   without it every session token is refused. A password change ends older sessions through that store (503, not 401,
   when `sessions_valid_from` cannot be read) and not personal access tokens, which it revokes unless the user unticks it.
2. **Opt in per route, read routes by default.** Today only `gis/ortoarea/areas` and `gis/ortoarea/labelsexport` accept
   `gis.ortoarea.read`. A token that can write is a design decision for an issue, not a side effect of reusing a scope.
   Detection: `rg -n "UserEmailAsync\(" --glob "*.cs"` lists every opted-in route; each must name a scope constant.
3. **A new scope:** add a constant to `AccessTokenScope` (XML doc names its routes), allow it in
   `CreateAccessTokenAsync` (it refuses any scope but the known ones with 400), offer it on the Settings page, and add a
   fact per route. Scopes are stored with every token: **add, never rename or reuse** a value.
4. Document on the route (XML `<para>`) that it accepts a token of scope X, and list the address in the page's "How an AI
   model uses a token" help. A relay in a UI host still forwards the session cookie only; tokens go to the API directly.

## 4. The Settings page (DiGi.User.WebAPI.UI + host)
1. **Relay** (DiGi.User.WebAPI.UI `UserController`): `GET user/accesstokens`, `POST user/accesstokens` (`{"Name","Days"}`)
   and `POST user/accesstokens/revoke` (`{"Id"}`) — a JSON POST, not a DELETE, so the relay's JSON content-type check
   guards it (`Coding - AI Assistant.md` §4–5). Each forwards the session cookie as `Bearer`; the token is created for the
   visitor the cookie names, nothing in the body can choose another.
2. **Markup in the shared view:** a `<section id="…">` with a `form` (`tokenName`, `tokenDays`), `[data-role="secret"]` holding a
   read-only `[data-role="secret-value"]` input and a `[data-role="copy"]` button, `[data-role="status"]`,
   `[data-role="list"]`, `[data-role="empty"]`; then `digiUser.setupAccessTokens('<section id>')`. The markup ships in
   DiGi.User.WebAPI.UI as `Views/User/SettingsIntegrations.cshtml` at `/settings/integrations` instead of in each host,
   and a host may override it by placing its own view at the same path (D50); the hooks and the function name are unchanged.
3. **`user.js` has one owner**, DiGi.User.WebAPI.UI: hosts copy its `wwwroot` at build (`CopyUserAssets` target) and keep
   their committed copies byte-identical (DiGi.GIS.WebAPI.UI, DiGi.WebAPI.UI). Fix the owner, then copy;
   `cmp` the copies before committing.
4. **Copy must not depend on `navigator.clipboard`:** `writeText` is refused (`NotAllowedError`) when the page is not
   focused, in an embedded browser or outside a secure context. Fall back to selecting the field and
   `document.execCommand('copy')` inside the same click, and say whether it worked; selecting alone copies nothing
   (DiGi.User.WebAPI.UI#1).
5. **CSS traps** — the card's style ships with the views in `DiGi.User.WebAPI.UI/wwwroot/css/settings.css` (copied into
   each host's `wwwroot/css` at build; `.settings-token-secret`, `.settings-field-label`), while `gis-theme.css` still
   carries the GIS theme's own `.gis-token-secret` and `.gis-field-label`: `display:flex` overrides the `hidden` attribute — restate
   `[hidden] { display:none }`; a stacked `.gis-field-label` keeps a bottom margin, and `align-items:flex-end` aligns
   margin boxes, so the button sits that margin below the input — zero the label's margin inside the row.

## 5. Using a token (scripts and AI models)
1. **The user creates it**, on the Settings page (Profile menu → Settings), with the narrowest scope and a short lifetime;
   an agent asks for it and never creates, copies or revokes one itself. The user saves it **outside every repository**,
   e.g. with the token on the clipboard:
   ```powershell
   New-Item -ItemType Directory -Force "$env:USERPROFILE\.digi" | Out-Null; Get-Clipboard | Set-Content -NoNewline "$env:USERPROFILE\.digi\gis_token.txt"
   ```
2. **Send it in the header only:** `Authorization: Bearer digi_pat_…`, never in a query string, a log or a command echo:
   ```bash
   curl -s -A curl/8.0 -H "Authorization: Bearer $(tr -d '\r\n' < "$USERPROFILE/.digi/gis_token.txt")" -o orto-areas.csv \
     -w "%{http_code} %{size_download}\n" "https://api.digiproject.uk/gis/ortoarea/labelsexport"
   ```
3. **Check a token file without printing it** — booleans and lengths only:
   ```bash
   python -I - "$USERPROFILE/.digi/gis_token.txt" <<'EOF'
   import sys; t = open(sys.argv[1], 'rb').read().decode('utf-8-sig').strip()
   print('starts_digi_pat', t.startswith('digi_pat_'), 'has_ws', any(c.isspace() for c in t))
   EOF
   ```
4. **401 with a token, in this order:** the file holds something else (the clipboard held page text: whitespace, no
   `digi_pat_`); the token's scope is not the route's; it expired or was revoked (Settings lists only active tokens);
   the route does not opt in (§3.2) or the API build predates it (`Coding - Deployed WebAPI.md`). The body never says
   which — by design.
5. **When done**, tell the user the token can be revoked in Settings; a token that appeared in a screenshot or a chat is
   revoked and replaced.

## 6. Facts
| Fact | Proves |
|---|---|
| `DiGi.User.WebAPI.xUnit` `UserController_AccessTokens` (`_Refusals`, `_RoundTrip`), `AccessToken_Helpers`, `UserAccessToken_Serialization` | limits and 400/409/404, create → list → validate → revoke, prefix and hash, no secret serialized |
| `DiGi.User.PostgreSQL.xUnit` `UserPostgreSQLConverter_AccessToken` | table, atomic limit, scope/expiry/revocation filter (`*_Test.conf` database) |
| `DiGi.GIS.WebAPI.xUnit` `OrtoAreaController_AccessToken` | a token passes `areas` and `labelsexport` only; every other route still 401; unknown token and missing validator 401 |
| `DiGi.User.WebAPI.UI.xUnit` `UserController_AccessTokens` | relay methods, cookie as `Bearer`, 401/400 without asking, 409/404 relayed, 503 when unreachable |

A new opted-in route extends `OrtoAreaController_AccessToken` (or its service's equivalent) with both sides: the route
passes the gate with the scope, and a token of another scope answers 401.
