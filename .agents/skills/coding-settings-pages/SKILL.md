---
name: coding-settings-pages
description: "Use when adding or renaming a tab of a settings page (Account/Integrations/Nodes) or writing a link to one - a sub-tab's hash is its label kebab-cased (#ai-models, #access-tokens) and its panel's id; internal hooks stay namespaced."
---

# AI Guidelines: Settings Pages

The settings pages of the web hosts (`/settings/account`, `/settings/integrations`, `/settings/nodes`; the views are
shipped by `DiGi.User.WebAPI.UI/Views/User/` and a host may override one at the same path) hold two tab layers, and every
tab is a link whose address a user shares.

They need a session: the check, log out and unsaved input follow `Coding - Web Sessions.md`.

> **The hash of a sub-tab is its tab's label in lower case, spaces to hyphens** (`#machines`, `#run`, `#ai-models`,
> `#access-tokens`) - never an internal block name (`#settings-nodes-calculate`).

## 1. The two tab layers
- **Top-level tabs** (Account, Integrations, Nodes) are **server routes** - `/settings/account`, `/settings/integrations`,
  `/settings/nodes`. They are entries of the **Profile menu**: a host's `_Layout.cshtml` renders the shared partial
  `Views/Shared/_SettingsMenu.cshtml` there, one link per tab in `SettingsTabs` with `aria-current="page"` on the active
  one. The pages carry no bar of their own (until 2026-12-30 a `_SettingsTabs.cshtml` bar of `<nav>` links), and a tab
  the host does not list answers 404. Never make them hash tabs: routes give deep links, a sign-in `returnUrl` and
  polling only on the visible page (`DiGi.Node/documentation/10 - Web UI.md` - §1.2, workspace-relative).
- **A page's own sub-tabs** are one hash bar inside one page - `digiUser.setupNodeTabs()` wires `[data-role="node-tabs"]`
  and shows the panel each link names. All panels but the first start `hidden`, and the tabs are wired before the other
  setup calls of the page.

## 2. The hash is the tab's label
**Rule:** a sub-tab's hash is its label in lower case with spaces turned into hyphens, and that same string is its panel's
element id: the Machines tab links `#machines` to `<div id="machines">`, the "AI models" tab links `#ai-models` to
`<div id="ai-models">`, "Access tokens" links `#access-tokens`. A new sub-tab follows the rule without being told.
**Why:** the hash is the tab's public address - `setupNodeTabs` resolves it by element id, so the label is the only name a
link needs, and a reader can check a link against the tab it names.
**Symptom:** the first version of these pages named panels after internal blocks - `settings-nodes-calculate` for the tab
"Run", `settings-nodes-machines-tab`, `settings-integrations-models` - three conventions across two pages, and a shared
link named nothing (standardised 2026-12-28).
**Detect:**
```bash
rg -n 'role="tab" href="#' DiGi.*/**/Views        # every hash is its tab's label lower-cased
```

## 3. Renaming a hash is a link change and happens in one change
A panel's id is an address, so a rename updates every link and hook together and greps clean afterwards: the bell's
"All activity" (`DiGi.User.WebAPI.UI/.../Views/Shared/_NodeBell.cshtml`), its notification link and the `?job=` /
`?workflow=` fallbacks in `wwwroot/js/user.js` (`#activity`, `#jobs`, `#run`), a host's own links (the GIS NodesMap
"Back to Jobs" -> `/settings/nodes#jobs`), and the facts that pin every tab's hash (`UserController_NodesView`,
`UserController_IntegrationsView` in `DiGi.Test`). Then `rg '<old hash>' DiGi.*` returns nothing. A stale link fails
silently - it lands on the page's first tab instead of naming the wrong one loudly.

## 4. What is not a link keeps its namespaced id
Only link targets take the short label id. Internal hooks stay namespaced - `settings-nodes-machines`,
`settings-nodes-work`, `gis-access-tokens`, every `data-role`, the `*-title` aria ids - because `digiUser.setup*('<id>')`
reads them and a bare id could collide with an element of a host's layout. The shared assets these pages use
(`wwwroot/js/user.js`, `wwwroot/css/settings.css`) are edited only at `DiGi.User.WebAPI.UI`, never at a host's copy
(`CopyUserAssets` overwrites it; `Coding - WebAPI Access Tokens.md` - §4).
