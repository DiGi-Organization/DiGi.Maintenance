---
name: github-branches-and-commits
description: "Use before the first edit and every commit - commit on the active version branch (no branch, worktree or PR unless asked), pre-commit sweep, push and release only when asked."
---

# AI Guidelines: Branches and Commits

**Default for every task: commit on the current active version branch — no feature branch, worktree or pull request
unless the user explicitly asks for that task.** A *version branch* is a bare SemVer name (`0.8.5`, `1.12.0`) — not
`main`, `v0.8.5`, `feature/*` or `0.8.5-beta`; the *active* one is the numerically highest. (DiGi.Maintenance itself has
no version branch and works on `main`.)

## Checklist
Read this first; open a section only when its line applies.
- Commit on the active version branch; an issue number is no reason to branch; `main` is never a working branch (§1).
- Every task: `git branch --show-current`, `git pull --ff-only` when behind, leave other sessions' changes unstaged; pull before rebuilding after a merge or deploy (§2).
- Pre-commit sweep: delete plan/scratch `*.md`; stage explicit paths, never `git add .`; check `git diff --stat`; the message names the issue (§3).
- Push, PR and merge only when asked (§3). Version bump / release only on an explicit request — closing an issue is not one (§4).
- Pull every repository only when asked: `PullBranchesAllRepos.ps1` with a ≥ 180 s timeout (§5).
- Plans live outside every working tree; delete a plan when its issue closes (§6).

**Sections (rules in full, code, traps):** [guideline.md](guideline.md) - before changing code a checklist line covers, read the section it names.
