# Evidence — Coding - WebAPI Access Tokens

Incidents and measurements behind [Coding - WebAPI Access Tokens.md](../Coding%20-%20WebAPI%20Access%20Tokens.md), keyed by
its sections. Read only when a rule is disputed or changed.

## §1 — The token card moved out of the host's settings page (2026-12-20)
The Page row named the host's page, e.g. `DiGi.GIS.WebAPI.UI/…/Views/User/Settings.cshtml` + `gis-theme.css`. The card
moved into the shared view `DiGi.User.WebAPI.UI/…/Views/User/SettingsIntegrations.cshtml` at `/settings/integrations`
(D50): both hosts deleted their `Settings.cshtml`, list Account, Integrations and Nodes in `SettingsTabs`, and the card's
style moved to `settings.css` shipped with the views (DiGi-Organization/DiGi.User.WebAPI.UI#2,
DiGi-Organization/DiGi.GIS.WebAPI.UI#102, DiGi-Organization/DiGi.WebAPI.UI#9). The `data-role` hooks and
`digiUser.setupAccessTokens('<section id>')` are unchanged, so `user.js` needed no change for the move itself.

## §3.1 — `GetUserEmail` became `SessionUserEmailAsync` (2026-12-23)
The rule read: "Replace the route's `Query.GetUserEmail(securityKeyManager, tokenRevocationStore, Request.Headers.Authorization)`",
and every other route kept `GetUserEmail`. A password change now ends sessions, so both checks ask
`SessionValidityStore`, which reads the database: `GetUserEmail` became the async `Query.SessionUserEmailAsync` and both
methods gained the store as a parameter (DiGi-Organization/DiGi.GIS.WebAPI#113, `2dbe222`).

## §4.4 — Copy selected the token but copied nothing (2026-12-14)
The first Settings page (DiGi.GIS.WebAPI.UI 1f3ef6f) called `navigator.clipboard.writeText` and, in its `catch`, only
selected the field. The user saw the text highlighted, pasted, and got whatever was on the clipboard before. Reproduced on
https://gis.digiproject.uk/settings with a real click: `writeText` rejected with `NotAllowedError`; the fallback
`document.execCommand('copy')` on the selected read-only input returned `true`. Fixed in DiGi.User.WebAPI.UI 1285d76,
copies synced in DiGi.GIS.WebAPI.UI 92ba4a4 and DiGi.WebAPI.UI 04b59c2 (DiGi.User.WebAPI.UI#1).

## §4.5 — Copy button 10 px below the field (2026-12-14)
`.gis-token-secret` is `display:flex; align-items:flex-end`, and the label inside it kept `.gis-field-label`'s
`margin-bottom: 10px`. Flex alignment uses margin boxes, so the button's bottom edge sat at the label's margin edge:
measured input bottom 1103 px, button bottom 1113 px; with the label margin set to 0 both were 1103 px. Same commits as
§4.4.

## §5.4 — 401 from a file that held page text, not the token (2026-12-14)
The first save of `%USERPROFILE%\.digi\gis_token.txt` ran `Get-Clipboard` while the clipboard still held text copied from
the page (the Copy defect of §4.4). `labelsexport` answered 401 with a body that names no cause. Checked without printing
the file: 150 characters, 12 whitespace-separated words, no `digi_pat_` anywhere. After the token itself was copied the
same request answered 200 with the 43.6 MB all-areas export. The validator's `Query.AccessTokenString` returns `null` for
anything not starting with `digi_pat_`, so this case never reaches the database.
