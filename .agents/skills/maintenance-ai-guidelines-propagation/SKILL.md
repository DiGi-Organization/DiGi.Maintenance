---
name: maintenance-ai-guidelines-propagation
description: "Use when adding, splitting, renaming or removing an AI Guideline or regenerating .agents/skills - Guidelines.json, checklist-first layout, Evidence files, UpdateAgents.ps1."
---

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

**Sections (rules in full, code, traps):** [guideline.md](guideline.md) - before changing code a checklist line covers, read the section it names.
