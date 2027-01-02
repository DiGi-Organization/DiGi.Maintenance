# AI Guidelines: UI Styles and Themes

One look for the DiGi web pages and the DiGi Node tray application: the colour of a message, the theme values, the
openable details pane, the closable banner and the buttons of a row. Applies to every new or changed message, banner,
notice, details pane or list row in either. History: [Evidence](evidence.md).

## Checklist
Read this first; open a section only when its line applies to the change.
- The colour is the level: blue information, amber needs attention or waits, red failed or refused; one panel per thing (§1).
- Colours come from the theme values, never typed into a page; no dark variant (§2).
- More to tell about a row: the grey panel under it, opened by the arrow (§3).
- **The outcome of a button is a banner**, a failure too, in words that stand alone; it is not a line in the page (§4).
- Stays text in the page: a value to correct, an open dialog, an empty section, a new token, a refusal with a link (§4).
- Buttons of a row are icons in a fixed order; one that cannot be used is greyed, not hidden (§5).
- **Why a row cannot be used, or what its state means, is an amber "!" after its name**, opened above a scrolling list (§5).
- Known gaps: fix them when the area is touched, do not copy them (§6).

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
- Several notes about one thing share one panel: the heading, then the notes as a list. A single note leads the panel
  itself. No left bar and no bare coloured text for a message.
- Web: `createNodeMessage(level, text)` of `wwwroot/js/user.js` with the `digi-message` classes of `settings.css`
  (`DiGi.User.WebAPI.UI`); `setNodeMessageText` for a panel whose words change, and the same classes on a `div` for one
  that holds a list. Tray: a `Border` with the style above (`DiGi.Node.UI/Themes/DiGi.xaml`).
- An ended session has one notice, made by `user.js` with `session.css`; a page never writes its own
  (`Coding - Web Sessions.md` §3–§4).
- A short remark at one field or row (why a button is disabled, a value to check) is text, not a panel: warning text
  colour `#8A5A00` when it asks for a look.
- A row that cannot be used, or whose state needs explaining, says so behind an amber "!" after its name, not in a line
  under it or beside its progress (§5).
- Success (`#28A745` on `#E2F5E9`, `digi-message-success`, `Style_Border_Banner_Success`) confirms something done. It
  says how nothing is wrong, so it is not one of the three levels; a banner of §4 may take it.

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

## 4. Banner: the outcome of something the user did (web)
"All messages are marked as read.", "Imported from …", "The run was not started." - said once, above the page, instead of
a line of text somewhere in the form. `showNodeBanner(level, text)` of `user.js` (`digiUser.showNodeBanner` from another
script), classes `digi-banner*` of `settings.css`.

- **Every button whose work ends out of sight of its words answers with a banner**: saved, reset, revoked, copied,
  started, could not be cancelled. A failure is told too: a button that fails without a word looks broken.
- The words stand alone, away from the button: "The limits are saved.", never "Saved.".
- Place: fixed at the top centre, above the page; the newest on top, four at most; the same words replace the older one.
- Level: `success` done, `info` done with something to do next, `warning` done only in part, `error` failed or refused.
- Time: success and information 5 s, warning 10 s, **error until it is closed**. Pointing at a banner or focusing its
  close button holds its time. A thin line at the bottom shows the time left (hidden under `prefers-reduced-motion`).
- Layout: three columns - a 20 px level icon, the text (first sentence semibold), a plain 28 px cross without a border
  or ground (a soft ground while pointed at). Icon and cross sit level with the first line of text.
- The cross is always there, also on a banner that leaves by itself.
- **What has to stay in sight stays in the page**, as a panel of §1: a list of things to check, and a state that lasts
  (a machine that failed its check, no machine is free). No banner repeats that panel or only points at it
  ("Check the notes above the form."): it covers the page and says nothing new. The exception is a panel out of sight
  of the button that caused it (Export at the top of the Run form, its list by Run).
- **These stay text where they are**, never a banner: a value to correct, by its field; the answer of an open dialog,
  which would cover the banner; why a section is empty; what has to be read or copied in peace (a new token, a changed
  password); a refusal that holds a link ("Sign in again"); a result that belongs to one row (the test of a model).

## 5. Buttons of a list row (web)
Icons, not text buttons, at the top right of the row (`.digi-node-row-actions`), so that they form columns down the list.

- Order: **three dots** (`createNodeRowMenu`), the **main action** (`createNodeIconButton`), the **arrow** of §3, last.
- Main action: what the row is for, one icon - a saved setup runs with the play icon (`resume`), as a paused run resumes.
- Three dots: everything else, by name - for a saved setup "Open", then "Delete". What destroys comes last and asks first.
- Every icon has a `title` and an `aria-label` that say what it does.
- **An action that cannot be taken stays in its place, greyed** (`disabled`), never hidden, so the columns hold. Its
  `title` says what to do first ("Open this setup first: it changed").
- **Why the row cannot be used** is an amber "!" (`#E09100`) after its name: `createNodeHelp(name, reason)` with the
  `error` icon and `digi-node-help-warning`. Shown on hover, keyboard focus or a tap, as the grey "?" help of a field;
  several reasons share one mark. No warning line stays under the row.
- **A state that needs explaining** takes the same mark, after the name and its badges: a paused run says that nothing new
  starts, and the day it must finish by. Made with `createNodeWarningMark(name, label, text)`. What moves stays in sight
  beside the progress ("Finishing 1 running job.", "Waiting for a machine.").
- In a list that scrolls, `floatNodeHelp(mark)` opens the words above the page; without it the edge of the list cuts them
  off. Build the mark again only when its words change, or a refresh closes it while it is read.

## 6. Where the code does not follow this yet
Change these when the area is touched; do not copy them.
- Web: the error of a job (`.digi-node-job-error`) and the refusals that stay in the Account and Integrations forms are
  bare red text, not a panel.
- Web: a model that was removed while its rules could not be deleted is told as text in the AI models card.
- Web: rows of Jobs and Machines still show Delete or Remove as a bin beside the three dots; Activity rows have text
  buttons.
