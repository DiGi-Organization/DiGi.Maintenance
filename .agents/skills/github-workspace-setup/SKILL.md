---
name: github-workspace-setup
description: "Use when setting up a machine or changing the folder layout - one folder per owner, SetupWorkspace.ps1, restoring user files, AI-app root files, WIKI_SYNC_PAT."
---

# GitHub - Workspace Setup

> [!IMPORTANT]
> Relative paths and `%USERPROFILE%`-style placeholders only — never an absolute user path.

## Checklist
Read this first; open a section only when its line applies.
- One folder per GitHub owner under the GitHub root; DiGi repositories stay siblings (relative `HintPath`s); outside `DiGi\` reach DiGi through the GitHub root (§1).
- The root `DiGi\` holds only AI-app files and shared clones, in no repository — cloning does not restore them; reports go in a repository's `user files/` (§1, §2.5).
- New machine: `gh` in both organizations, `pwsh`; `SetupWorkspace.ps1 -WhatIf`, then without; newest version branch everywhere (§2.1–2.2).
- Restore `user files/` with `CopyUserFiles.ps1 -Reverse` or from the per-repository table; build with `BuildAll.ps1`; check (§2.3–2.4, §2.6).
- Claude Code memory is keyed by the launch folder — start sessions in `DiGi\` (§2.5).
- A machine still on the pre-2026-10-14 layout (`GitHub\DigiProject\DiGi.*`): migration steps (§3).
- Wiki pushes failing: one organization secret `WIKI_SYNC_PAT`, renewed with `SetSecretsAllRepos.ps1 -FromClipboard`; a wiki exists only after its first page (§4).

**Sections (rules in full, code, traps):** [guideline.md](guideline.md) - before changing code a checklist line covers, read the section it names.
