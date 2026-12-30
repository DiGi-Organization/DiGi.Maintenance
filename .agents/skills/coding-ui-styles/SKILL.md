---
name: coding-ui-styles
description: "Use when adding or changing a message, banner, warning or details pane in a DiGi web page or the DiGi Node tray - blue informs, amber warns (waiting included), red only for errors and failures."
---

# AI Guidelines: UI Styles and Themes

One look for the DiGi web pages and the DiGi Node tray application: the colour of a message, the theme values, and the
openable details pane. Applies to every new or changed message, banner, notice or details pane in either.

## 1. Message levels
The colour says how bad it is, the same on the web and in the tray.

| Level | Colour | Use for | Border | Background | Web class | Tray style |
|---|---|---|---|---|---|---|
| Information | blue | Something to know that asks nothing to keep working: a budget notice, the outcome of a report | `#0078D4` | `#E1F0FE` | `digi-message-info` | `Style_Border_Banner_Information` |
| Warning | amber | Nothing failed, but it needs attention: a run will wait, no machine is free, a plan limits the machines, an update is available or required | `#F9A825` | `#FFF8E1` | `digi-message-warning` | `Style_Border_Banner` |
| Error | red | Something failed or is refused: a failed check, a failed request, a value that stops the action | `#DC3545` | `#FDF0F1` | `digi-message-error` | `Style_Border_Banner_Danger` |

- A state that only waits is amber, never red: red read as "failed" makes the user act on nothing.
- Shape: 1 px border, 8 px corners, 10 px / 16 px padding, text in the body colour (`#333`). The first sentence is
  semibold and says what is the matter; the rest follows in the same panel.
- Web: `createNodeMessage(level, text)` of `wwwroot/js/user.js` with the `digi-message` classes of `settings.css`
  (`DiGi.User.WebAPI.UI`). Tray: a `Border` with the style above (`DiGi.Node.UI/Themes/DiGi.xaml`).
- A short remark at one field or row (why a button is disabled, what a saved setup differs in) is text, not a panel.
- Success (`#28A745` on `#E2F5E9`, `Style_Border_Banner_Success`) confirms something done; it is not one of the levels.

## 2. Theme
- One light theme. Web custom properties are owned by `DiGi.WebAPI/wwwroot/css/digi-web.css` (edit only there; it has
  no dark variant); the tray brushes in `DiGi.Node.UI/Themes/DiGi.xaml` take the same values.
- Page `#F4F4F9`, card `#FFFFFF` (border `#DDDDDD`), details panel `#F8F9FA` (border `#E0E0E0`), text `#333333`,
  muted `#666666`, primary `#0078D4` (hover `#005A9E`), error text `#B02A37`, warning text `#8A5A00`.
- Web: `var(--name, fallback)` where `digi-web.css` has the property. Tray: `DynamicResource` only, so that
  `HighContrast.xaml` can replace the brush.
- A moving mark (the pulse of a busy machine or a running job, `digi-node-pulse`) stops under
  `prefers-reduced-motion`.

## 3. Openable details pane
A row that has more to tell opens a grey framed panel under itself, as a machine does on `/settings/nodes#machines`.

- Toggle: an arrow at the top right of the row, last of `.digi-node-row-actions` —
  `button.digi-node-icon.digi-node-toggle` holding `createNodeIcon('chevron')`, with `aria-label`, `title` and
  `aria-expanded`. The arrow points down when closed and turns 180° when open.
- Panel: background `#F8F9FA`, 1 px border `#E0E0E0`, 4 px corners, padding `0.75rem 1rem`, font `0.9rem`, a top margin
  of `0.75rem` (`.digi-node-details`; in a job or saved setup row `.digi-node-job-details`).
- Content: label and value rows (`addNodeFact`), parts with a title and a line above them (`createNodeBlock`; no line
  above the first). Parameters of a run are written with `showNodeParameters`, never as raw JSON.
- Rebuild the content only when it changed, so that focus and already read names stay. On a phone the panel takes the
  whole width.

## 4. Where the code does not follow this yet
Change these when the area is touched; do not copy them.
- Web: the banner of a machine that failed its security check (`.digi-node-banner`) is amber; a failure is red.
- Web: `.digi-node-warning` (a left bar, no panel) still shows other warnings.
