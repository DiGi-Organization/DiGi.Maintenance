---
name: coding-web-sessions
description: "Use when a web page or site needs a signed-in visitor, or a page script saves something - RequireSessionAsync not the cookie, no-store, one ended-session notice, unsaved work kept, return after sleep."
---

# AI Guidelines: Web Sessions

How a DiGi web site treats a signed-in visitor: who checks the session, what a page does when it ends, and how work on
the page survives it. Applies to every new site with a sign-in, every page that needs one, and every page script that
saves something. The behaviour is shared: `DiGi.User.WebAPI.UI` owns `user.js`, `session.css` and the server helpers, and
its `README.md` lists every part a host supplies ("What a host supplies for this"). Examples: DiGi.GIS.WebAPI.UI
(private pages, labelling), DiGi.WebAPI.UI (public pages, a drawing). Origin: DiGi.User.WebAPI.UI#30.

> **A cookie says that somebody signed in once, not that the session is good.** A token lives one hour, and its key
> changes when the service restarts. Ask the service before showing a private page.

## 1. A new site with a sign-in
1. The relay, the asset copy and the cookie: `Coding - AI Assistant.md` §3.4. The cookie stays host-only.
2. `_Layout.cshtml`: the header form from `DiGi.User.WebAPI.UI.Query.IsSignedIn(Context)`; `data-digi-session` on `body`
   from `Query.IsSessionRequired(Context)`; `~/css/session.css` on **every** page, since a session ends on public ones too.
3. `Views/User/Login.cshtml`: `ViewData["LoginNotice"]` above the form, as `<p class="digi-session-reason" role="status">`.
4. The checks of §6. Do not deploy a site with a new `user.js` before its own pages follow §2 and §3: Log out leaves the
   page, and would drop unsaved work without asking.

## 2. A page that needs a session
```csharp
IActionResult? actionResult = await DiGi.User.WebAPI.UI.Modify.RequireSessionAsync(this, httpClientFactory, cancellationToken);
if (actionResult is not null)
{
    return actionResult;
}
```
- Validate the address first (400), then the session, then read data.
- No session or a refused one: `/login` with `returnUrl` (path **and** query) and the reason. The service cannot say:
  **503 with the cookie kept**, so an outage signs nobody out. Never write this redirect by hand.
- A JSON or image route of the page answers 401 without a session and never redirects: a script cannot use a sign-in page.
- A public page makes no session call for its header; `user.js` checks after loading.
- **An answer about the visitor carries `Cache-Control: no-store`.** Back reads a page's requests from the browser cache:
  a stored `user/session` answer showed a visitor who had logged out as signed in. `RequireSessionAsync` sets it for the page.

## 3. Page scripts and unsaved work
| Need | Use |
|---|---|
| Any request with the session | `digiUser.fetchWithAuth` |
| A save made with one click (a label, an outline, a message) | `digiUser.saveWithAuth`: kept when the session has ended, sent once after signing in again |
| Something typed, chosen or drawn and not saved | `digiUser.registerUnsavedWork(callback)`: Log out asks, an ended session leaves the page in place |
| The text for a 401 | `digiUser.writeMessage` with `digiUser.sessionRefusedText` |
| Own polling | stop on `digi:signed-out`, go on from `digi:signed-in`, and read again what failed meanwhile |

- **Never redirect to `/login` or write "your session has expired" in a page script.** Two notices, or a redirect that
  loses a drawing, are the symptom. One place ends a session: `endSession` in `user.js`.
- **A 401 of one route is not an ended session.** `fetchWithAuth` asks `user/session` before it ends anything; a page that
  sends the visitor to sign in on any 401 loops while the session is good.
- Unsaved means *different from what is stored*: compare with the last loaded, saved or exported state. "Can undo" stays
  true after an export and asks about saved work.
- Private content on a public page (the assistant panel) is put away on `digi:signed-out` and kept for `digi:signed-in`.

## 4. What the visitor sees
- Log out ends on `/login` with "You have been logged out". When it fails, the page says that the visitor is still logged in.
- A private page whose session ended is replaced by `/login`, which says why and returns to the same address and tab.
- A public page, or one with unsaved work, stays and shows the amber notice with "Log in again" (`Coding - UI Styles.md` §1).
- "Reconnecting…" is for an unreachable service only, never for an ended session.

## 5. Coming back after an absence
**Timers do not run while a computer sleeps, and no event is certain on waking.** `user.js` therefore compares the clock
with the expiry on the first touch, on window focus, when the network returns and every ten seconds. A private page without
unsaved work is hidden from a visitor who was away until the service has answered. An active visitor's page is never
hidden, and a hidden page always says that it is being checked. Keep these rules when changing `keepAlive` or
`checkExpiredSession`.

## 6. Required checks
**Facts** (`TestServer` over a scripted service; `PrivatePages_Session` in `DiGi.GIS.WebAPI.UI.xUnit`,
`SettingsPages_Session` in `DiGi.WebAPI.UI.xUnit`), for each private page: no cookie → 302 and no call; 401 → 302 with the
reason and the cookie deleted; 500 and no answer → 503, cookie kept; 200 → the page, `no-store`, `data-digi-session`. A
public page makes no session call. The sign-in page shows the notice for `ended` and `signedout`, none for an unknown value.

**Browser** (`Coding - Browser Testing.md` §3; a simulated service, never production):
- Log out from each kind of page, then Back: nothing of the visitor shows.
- The session ends while the page is open, with and without unsaved work; sign in in another tab; the work is saved once.
- 401 with a good session: a message with a link, no loop. The service down: 503 page, nobody signed out.
- Ten hours away: awake; asleep and then a click, a focus or no touch at all; network late; unsaved work.
- The notice is reachable above an open dialog, and at phone width.

## 7. Detect old code
Run from the workspace root; every hit is a page that trusts the cookie or signs in on its own.
```bash
# header or page decided by the cookie
grep -rnE "Cookies\.ContainsKey" --include=*.cs --include=*.cshtml --exclude-dir={bin,obj} DiGi.*
# hand-written sign-in redirect
grep -rnE 'Content\("~/login"\)' --include=*Controller.cs --exclude-dir={bin,obj,DiGi.User.WebAPI.UI} DiGi.*
# script with its own handling
grep -rnE 'login\?returnUrl|session has expired' --include=*.js --exclude=user.js --exclude-dir={bin,obj} DiGi.*
```
