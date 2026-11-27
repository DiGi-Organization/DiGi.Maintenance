# Task: File-Based Issue Workflow for [PROJECT]

Set up local Markdown issue tracking (instead of GitHub Issues) in `[DOCS_DIR]\issues\`. Agents read these files on
every issue task, so keep them short: rules file about 5 KB, no repetition of rules that live elsewhere.

**Inputs**
- `[DOCS_DIR]`: the project's documentation folder. Read its README and AI guidelines only to derive the **Stage**
  values, the project-specific **Difficulty** signals and the project rules to link (not copy).
- Reference implementation (optional, copy its wording): `C:\Users\jakub\GitHub\Uponor\ufh-revit\Playground\Uponor.Loop\documentation\issues\`.
- Rule sources, already distilled below; open only if something is unclear:
  `C:\Users\jakub\GitHub\DiGi\DiGi.Maintenance\documentation\AI Guidelines\` (`GitHub - Issues.md`,
  `GitHub - Labels.md`, `GitHub - Sub-Issues.md`).

## 1. Layout

```text
issues/
├── README.md                  rules: layout, fields, workflow, rules
├── ISSUES.md                  registry: next ID, one row per issue, open and closed
├── TEMPLATE.md                issue README template
├── open/{id}/                 open issue (open/ and closed/ hold a .gitkeep)
│   ├── README.md              header, description, files, comments
│   ├── Implementation Plan.md only on request
│   ├── images/                screenshots, figures, diagrams
│   └── attachments/           logs, exports, data files
└── closed/{id}/               closed issue, moved unchanged from open/
```

## 2. ISSUES.md

Title, then `Next ID: **1**. Rules: [README.md](README.md).`, then one table sorted by ID. The ID is the link to the
issue, so there is no separate path column:

```markdown
| ID | Status | Difficulty | Stage | Description |
|----|--------|------------|-------|-------------|
| [1](open/1/README.md) | Open | Standard | 2 Pilot | One-line title |
```

## 3. TEMPLATE.md

Exactly this, with no guidance comments (they would be copied into every issue):

```markdown
# #{id} {Title}

**Status:** Open · **Difficulty:** {Light|Standard|Heavy|Ultra} · **Stage:** {n Name} · **Created:** {YYYY-MM-DD HH:mm} · **Closed:** -

## Description

{The problem or required outcome, and its context: source, requirement IDs, relative links. Label inferences.}

## Acceptance

- [ ] {criterion}

## Related

{Parent: #N · Blocked by: #N · Blocking: #N · See: #N}

## Files

None.

## Comments

### {YYYY-MM-DD HH:mm} - {author}

Created.
```

## 4. README.md content

Opening: links to ISSUES.md and TEMPLATE.md; "To find an issue, read only ISSUES.md; open an issue's README.md only to
work on it." Then the layout (§1) and:

**Fields**
- **ID:** sequential integer, never reused or renumbered.
- **Status:** `Open` | `Closed`, equal to the folder.
- **Difficulty:** capability needed, not priority; err higher when core abstractions or core logic change. Add one line
  of project-specific signals to each level:
  `Light` docs, typos, an obvious local fix · `Standard` one member or feature in 1-2 files and its tests ·
  `Heavy` several layers, host integration, cross-cutting concerns · `Ultra` algorithms, architecture, migrations,
  deep domain reasoning.
- **Stage:** the project's phases as `{n} {Name}`, linked to where they are defined.
- **Description:** one line, the same as the issue title.

**Workflow** (timestamps local `YYYY-MM-DD HH:mm`; a header change is mirrored in the ISSUES.md row in the same edit)
- **Create:** take the next ID from ISSUES.md and increment it; write `open/{id}/README.md` from the template,
  dropping Acceptance and Related when empty; add the registry row in ID order.
- **Comment:** append `### {timestamp} - {author}` at the end of Comments; never edit earlier entries. A changed header
  field or a corrected wrong claim is explained in a comment, with the evidence.
- **Attach:** file in `images/` or `attachments/`, plus `- [images/x.png](images/x.png) - {what} ({date})` in Files.
  No credentials or uncleared client data; generated reports stay outside the issue (git-ignored) and are only described.
- **Plan** (only on request): `Implementation Plan.md` with the steps, the files and members to touch, the tests that
  prove each step, and what is out of scope. Add it to Files.
- **Close:** (1) comment starting `**Resolution:**`: outcome (done, won't do, duplicate of #N), changed files, tests
  and commands run, verification (or `not run - see #N`), follow-ups as new issues; (2) header `Closed` with the
  timestamp; (3) move `open/{id}` to `closed/{id}` (`git mv` when tracked); (4) ISSUES.md row `Closed`, link
  `closed/{id}/README.md`.
- **Reopen:** the reverse of closing, with a comment giving the reason.

**Rules**
- Verify the premises before implementing: open the code or document the issue names; reproduce a failure first.
- Project rules apply: link the project's AI guidelines and name the one or two that matter most for issues.
- Reference issues as bare `#N`, never by path; ISSUES.md resolves them, so moving a folder breaks no link. An issue's
  links to its own files and to the documentation survive the move (`open/` and `closed/` are at the same depth).
- Blocking: `Blocked by #N` / `Blocking #N` under Related of both issues. A blocked issue is not started; closing a
  blocker does not close its dependents: comment on each.
- Multi-workstream feature: a parent (shared design, decisions, end-to-end acceptance, children in dependency order)
  and one self-contained child per workstream (`Parent: #N`, its own difficulty). One level only; the parent closes
  last.
- Out-of-scope work becomes a new issue, never an extension of the current one.
- Format: relative links with spaces as `%20`; UTF-8 without BOM; no blank line inside a table.
- The implementation plan is kept on closing (Deviation: DiGi deletes it).
- Closing line: adapted from DiGi.Maintenance `GitHub - Issues.md`, `GitHub - Labels.md` (Difficulty is the `ai:`
  tier) and `GitHub - Sub-Issues.md`; `gh` commands, labels and the dependency API are dropped.

## 5. Deliverables

1. Create the layout with README.md, ISSUES.md, TEMPLATE.md and the two `.gitkeep` files; match the project's line
   endings.
2. Register the folder where the project lists its documents, briefly: one row in the docs index, one bullet in the
   project AI guidelines ("follow issues/README.md; find issues through ISSUES.md; open an issue's README only to work
   on it"), and the solution or project documentation folder if docs are listed there.
3. Create no issues.
