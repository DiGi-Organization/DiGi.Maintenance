# AI Guidelines: Authoring & Propagating AI Guidelines (Skills)

`DiGi.Maintenance/documentation/AI Guidelines/` is the **single source of truth**. Every `.agents/skills/*/SKILL.md` in every
`DiGi.*` repository — and the machine-global `AGENTS.md` when `GLOBAL_AGENTS_FILE` is set — is generated from it; editing a
generated file is always wrong (it is deleted and regenerated). A new, renamed or removed guideline is **not done** until
the source, its `Guidelines.json` entry and the hand-written targets (§2) are updated and the generator has run once.
History of the five hand-synced targets this replaced: [Evidence](evidence.md).

## Checklist
Read this first; open a section only when its line applies to the change.
- One file per task trigger; stable `§n` anchors (grep before renumbering); relative paths; UTF-8 no BOM, stored LF (§1.1–1.4).
- Content: rule, one-clause why, symptom, detection, one example; one canonical home per rule, elsewhere a pointer (§1.5–1.6).
- Files above ~8 KB open with `## Checklist`; paragraph-sized incidents go to `Evidence/<same name>.md` (§1.7–1.8).
- Prove every edit lossless with `CheckGuidelineLossless.ps1`; retire a fact into Evidence, never delete it (§1.9).
- New, renamed or removed file: `Guidelines.json` entry (`description` = `Use when …`, one line; `route`) and the hand-written targets — never edit a generated block (§2).
- Every description is paid by every session: task first, a few traps, no tail (§2).
- Publishing an edited (not added, renamed or removed) guideline: `PublishGuidelines.ps1` runs §3–§4 in one go (`-WhatIf` first, `-Push` on request). By hand: regenerate once; neither script pushes (§3). Verify and measure (§4).
- A guideline that concerns one repository only lives in that repository, with its own hand-written index (§5).

## 1. Authoring
1. **One file per task trigger**, `Category - Topic.md`, always with ` - ` after the category: one of `categories` in
   `Guidelines.json` (`Coding`, `GitHub`, `Maintenance`). Split task-specific bulk out of a frequently
   loaded file, merge small files that are always loaded together. The skill name is derived by `UpdateAgents.ps1`: lower
   case, ` - ` and spaces → `-` (`Coding - WebAPI GLTF.md` → `coding-webapi-gltf`, `GitHub - Wiki.md` →
   `github-wiki`). `README.md` is the index and never a skill.
2. **Stable anchors:** code comments across the workspace cite guidelines as `File.md §n` (grep the workspace before
   renaming a file or renumbering a section). Moving a section leaves a one-line pointer under the old number.
3. Relative paths only — never `C:\Users\...`; cross-repository paths are workspace-relative and say so.
4. UTF-8 without BOM, stored LF, staged with a plain `git add` (`Maintenance - Scripts.md` §6). `UpdateAgents.ps1` writes
   CRLF itself; a stray `\r\r\n` in any source **fails the whole sync** (pre-flight guard) — fix it byte-level first.
5. **Content:** the rule, its *why*, the failure symptom, a detection recipe (`rg`/`grep`), one canonical example. Dense and
   task-shaped; **one canonical home per rule** — elsewhere a one-line pointer by file name and section, never a restatement.
6. **What deserves a guideline:** a trap that fails silently, a workflow an agent must reproduce exactly, a per-machine
   fact. Not a style preference already covered, not a one-off finding.
7. **Checklist first (files above ~8 KB).** The first heading is `## Checklist`: one line per actionable rule, each naming
   its section (`(§3)`), so an agent reads ~1 KB and opens only the section its change touches. The numbered sections
   follow unchanged. The generator ships such a guideline as a small `SKILL.md` (introduction + checklist) plus the
   whole text as `guideline.md` beside it — a skill body loads whole, the sections on demand. A file without
   `## Checklist` ships whole; do not add one to a small file (it only adds bytes).
8. **Incidents and measurements go to `Evidence/<same name>.md`** when they are paragraph-sized: keyed by the section
   number, linked once from the guideline's introduction, read only when a rule is disputed or changed. The rule keeps
   a one-clause why and its symptom. The generator copies it beside the skill as `evidence.md`.
9. **Prove an edit lost nothing:** `CheckGuidelineLossless.ps1 -BaseRef HEAD -Name "<File>.md"` — every code line,
   backticked span, issue reference, date, number and numbered section of the base version must still exist in the
   guideline, its evidence file, or (reported as *moved*) another guideline. A fact that is deliberately retired moves
   to the evidence file with a note, it is not deleted.

## 2. The manifest and the hand-written targets
`documentation/AI Guidelines/Guidelines.json` lists every guideline once, in routing order:

| Field | Becomes |
|---|---|
| `file` | the guideline file name; the skill name is derived from it |
| `category` | the heading it is listed under (one of `categories`) |
| `description` | the `SKILL.md` frontmatter, the `.agents/AGENTS.md` bullet and the `README.md` index cell — `Use when <task> - <key traps>`, one line, ≤ ~35 words |
| `route` (+ optional `routeNote`) | the task cell of the `DiGi/CLAUDE.md` routing table (and a suffix after the file name) |

`UpdateAgents.ps1` rewrites the blocks between `<!-- guidelines:begin -->` and `<!-- guidelines:end -->` in
`documentation/AI Guidelines/README.md`, `DiGi.Maintenance/.agents/AGENTS.md` and `DiGi/CLAUDE.md` (workspace root, in no
repository) — never edit inside them. It **fails before writing anything** when a guideline file has no entry, an entry
has no file, a description does not start with `Use`, or `files/README - Coding Guidelines.md` does not name a file.

Still hand-written:
| Target | Update | Failure if skipped |
|---|---|---|
| `files/README - Coding Guidelines.md` | **Always** a row in the Full Guideline Set table; an always-applicable rule also into the condensed block (a parallel document, not a concatenation). Its first line stays the `## 💻 Coding Guidelines…` marker (`UpdateReadmes.ps1` hard-fails otherwise) | The generator fails (file not named); the condensed block drifts silently |
| `DiGi/CLAUDE.md` outside the routing table | Re-sync any always-apply essential | Claude Code misses an always-apply rule |
| `DiGi.Maintenance/.agents/AGENTS.md` above the skill list | Priorities and always-apply lines | Other agents miss them |

Also update references to a renamed **skill** in `DiGi/.opencode/agents/*.md` ("Load the <skill> skill").

**The description is all an agent sees before loading a skill:** open with `Use when <doing X>` (a task, not a topic),
then the concrete traps as comma-separated fragments, one line. Every description is loaded by every session of a
skill-aware agent, so each word is paid thousands of times — `MeasureAgentContext.ps1` shows the total. The script
emits a double-quoted YAML scalar (escaping `\` and `"`), so `': '`, `' #'` and leading special characters are safe —
never hand-edit generated frontmatter. In the JSON a literal `"` is `\"` and a literal `\` is `\\`.

**Workflow skills** (`DiGi.Maintenance/files/skills/<name>/SKILL.md`, hand-written, ≤ ~40 lines) call the maintenance
scripts and point at guideline checklists instead of restating rules. The generator copies them into every
`.agents/skills` and into `DiGi/.claude/skills` (Claude Code); a name colliding with a guideline skill fails the run.

## 3. Regenerate — once, deliberately
**`PublishGuidelines.ps1 -MessageFile <file> [-Push]`** does this section and §4 for modified sources: lossless check per
changed guideline, no CR in a changed source, refreshes the generated blocks, commits the sources (nothing else may be
staged), runs `UpdateAgents.ps1 -Summary` with a sync message citing the source commit and repeating its trailers,
verifies `.agents` clean everywhere, pushes with `-Push`, prints the always-loaded KB before → after. `-WhatIf` runs the
checks only. A removed or renamed guideline stops it — use the commands below and `CheckGuidelineLossless.ps1 -Detail`.
```powershell
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateAgents.ps1" -Repo "DiGi.Maintenance" -NoCommit   # generated blocks + one repository, to review
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateAgents.ps1"            # commits per repository
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateReadmes.ps1"           # only when the README block changed
```
`UpdateAgents.ps1` commits whatever `.agents` change `git status` shows, so a `-NoCommit` review run may precede the
committing run (the dry-run trap of `Maintenance - Scripts.md` §3 is `UpdateReadmes.ps1`'s). Per `DiGi.*`
repository (and `templates/DiGi.Template`) `UpdateAgents.ps1` rewrites `.agents/AGENTS.md`, **deletes every folder under
`.agents/` other than `skills/`**, deletes and re-creates `.agents/skills/` (renamed or removed guidelines leave no stale
skills), writes each `SKILL.md` (and `guideline.md`, `evidence.md`) as UTF-8 no BOM + CRLF, then
`git -c core.autocrlf=false add .agents` and commits unless `-NoCommit`. It refreshes `GLOBAL_AGENTS_FILE` when
configured. Neither script pushes. The generated blocks of the three source files are committed by hand.

## 4. Verify
1. Source: the file exists, `Guidelines.json` and `files/README - Coding Guidelines.md` carry it, no `\r\r\n`,
   `git ls-files --eol` unchanged (`i/lf`), `CheckGuidelineLossless.ps1` green.
2. `.agents/skills/<skill-name>/SKILL.md` has the right `name:` and `description:`; a checklist guideline has
   `guideline.md` beside it.
3. After a committing run: `git -C <repo> status --porcelain .agents` clean in every repository, nothing unrelated staged.
4. `MeasureAgentContext.ps1`: the always-loaded totals did not grow without a reason.

## 5. Repository guidelines
A guideline that concerns **one repository only** (or a product with one main repository) lives in
`<Repository>/documentation/AI Guidelines/`; a rule that a second, unrelated repository needs belongs in
`DiGi.Maintenance`. The folder is optional: a repository without such guidelines has none.
1. The folder holds `README.md`, the hand-written index (a `File | Read when` table), and the guideline files. **A file
   the index does not list is not found**, because agents are sent to the index, not to the folder. Example:
   `DiGi.Node/documentation/AI Guidelines/README.md`.
2. Agents reach it through one rule, stated in the `README.md` of this folder, `DiGi/CLAUDE.md`, `.agents/AGENTS.md` and
   `files/README - Coding Guidelines.md`: for every repository in scope, open that index too when it exists. Nothing is
   registered per repository, so a new folder needs no change in `DiGi.Maintenance`.
3. They apply **in addition to** the workspace guidelines and never restate them; a workspace guideline that names one says which repository holds it. A deliberate exception names the
   workspace guideline and section it departs from.
4. §1 applies to them, the file name included. The categories are the same, and none repeats the repository name
   (`Maintenance - Release Keys.md` in `DiGi.Node`). §2–§4 do not: no `Guidelines.json` entry, no generated skill, no regeneration; commit them in their
   own repository. Links inside the repository are relative, links to another repository are GitHub URLs.
   Scripts of one repository follow the same pattern in `<Repository>/Scripts/` (`Maintenance - Scripts.md` §8).
5. Which repositories have one: `Get-ChildItem "DiGi.*\documentation\AI Guidelines\README.md"` from the workspace root.
