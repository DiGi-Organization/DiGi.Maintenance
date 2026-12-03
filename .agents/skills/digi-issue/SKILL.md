---
name: digi-issue
description: "Use when listing, reading, creating, commenting on, closing or linking DiGi GitHub issues - FilterIssues, IssueContext and IssueWrite scripts with the mandatory checks built in, instead of raw gh."
---

# Issues with compact output

From `DiGi.Maintenance/Scripts` (`PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\<Script>.ps1" ...`):
```powershell
# List: two lines per issue (label shorthands: standard, high, bug ...)
.\FilterIssues.ps1 -Repo "<Repo>" -Labels "ai: standard, priority: high"
.\FilterIssues.ps1 -Labels "high" -Search "<keyword>"
# One issue you will work on: missing labels, blocked by / blocking + states, startable, body, last 5 comments
.\IssueContext.ps1 "<Repo>#<n>"                       # -Comments 0|N|-1, -NoBody, -Json
# Writes: body from a UTF-8 file (checked, LF-normalised), labels + assignee enforced, dependencies verified; -WhatIf first
.\IssueWrite.ps1 Create -Repo "<Repo>" -Title "<Title>" -BodyFile <path> -Type <type> -Priority <priority> -Ai <tier> [-BlockedBy "<Repo>#<n>"]
.\IssueWrite.ps1 Comment -Issue "<Repo>#<n>" -BodyFile <path>
.\IssueWrite.ps1 Close -Issue "<Repo>#<n>" -BodyFile <resolution.md>   # lists the dependents it unblocks
.\IssueWrite.ps1 Block -Issue "<dependent>#<n>" -BlockedBy "<blocker>#<n>"
```
`FilterIssues.ps1 -Detail`/`-Full` still preview or print one body; `IssueContext.ps1` replaces them when you start work.
Editing an existing body stays the `.py` route of `GitHub - Issues.md` section 1.

Before acting, read the Checklist of `GitHub - Issues.md` (and `GitHub - Labels.md` for the tier). The checks that
are never skipped:
- **Verify the issue's premises** against the code before implementing it.
- **Blocked?** A blocked issue is not started - `IssueContext.ps1` prints `startable`, from the dependency API, not
  the body text.
- **New issue:** Type + Priority + one `ai:` label, assignee `ZiolkowskiJakub` (`IssueWrite.ps1` enforces both).
- **Closing:** a resolution comment; a production run still owed becomes a follow-up issue. Closing an issue is
  not a request to bump a version.
