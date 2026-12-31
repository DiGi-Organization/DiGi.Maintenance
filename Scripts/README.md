# DiGi Maintenance Scripts

This directory contains PowerShell maintenance scripts for managing, building, synchronizing, and setting up DiGi solution repositories.

## Configuration

Configuration settings for maintenance scripts are stored in relative configuration files under the `user files/` directory:

### `user files/Directories.conf`
Copy `files/Directories.conf` to `user files/Directories.conf` and configure the target path variables:
- `SOFTWARE_DIRECTORY`: Target directory for software output binary synchronization (used by `Deploy.ps1`, `DiGi.Node/Scripts/DeployNodeRelease.ps1` and `DeployNodeWorkflow.ps1`).
- `USER_FILES_BACKUP_DIRECTORY`: Target directory for copying and restoring repository `user files` folders (used by `CopyUserFiles.ps1`).
- `NODE_RELEASE_BACKUP_DIRECTORY`: Where `DiGi.Node/Scripts/DeployNodeRelease.ps1` keeps a copy of each DiGi Node release, one folder per version. Choose a folder that leaves the machine, outside `SOFTWARE_DIRECTORY`. Empty or missing: a warning and no backup.
- `GLOBAL_AGENTS_FILE`: Path to a machine-global `AGENTS.md` outside the workspace, refreshed from the AI Guidelines by `UpdateAgents.ps1`. Leave empty to skip that step.
- `INCLUDE_YEAR_BUILT_PREDICTION_EXTENSION`: Opt-in (`true`, `1` or `yes`; anything else is off). Assembles the Year Built prediction runner and its `model.pt` into the tray application's bin (`Deploy.ps1`). Set it only on a machine that deploys to an ML-capable host.
- `INCLUDE_LAYA_MODELS`: Opt-in, parsed the same way. Deploys the Laya runtime package and released checkpoints to `SOFTWARE_DIRECTORY\DiGi.Laya` with `DiGi.Laya/Scripts/DeployLaya.ps1` after the software syncs (`Deploy.ps1`).
- `LAYA_MODELS_DIRECTORY`: Released Laya checkpoints on this machine, outside the workspace — one subfolder per model, with an optional `<name>.calibration.json` beside it.

### `user files/LocalModelServer.conf`
Optional. Copy `files/LocalModelServer.conf` to `user files/LocalModelServer.conf` to configure `LocalModelServer.ps1`. Precedence: script parameter > environment variable of the same name > this file > built-in default.
- `LMS_BASE`: LM Studio endpoint (default `http://localhost:1234`). A non-loopback address is machine-specific — keep it here, never in a committed file.
- `LMS_MODEL`: model key (default `qwen/qwen3.8-27b`).
- `LMS_CPU_THREADS`: CPU thread pool written by `profile apply` (default 8).
- `LMS_CLIENT_PROMPT_BUDGET`, `LMS_OUTPUT_RESERVE`, `LMS_OVERHEAD`: the agent client's max prompt, max output and fixed per-request overhead (defaults 114688 / 16384 / 40800).
- `LMS_SESSION_ROOT`: folder of per-session `events.jsonl` read by `sessions` (default `%USERPROFILE%\.copilot\session-state`).

---

## Scripts of One Repository

A script that concerns one repository only lives in `<Repository>/Scripts/`, with a `README.md` that says when and how to
run it (`Maintenance - Scripts.md` §8). Paths are relative to the workspace root.

| Index | Scripts |
|---|---|
| `DiGi.Laya/Scripts/README.md` | `DeployLaya.ps1`, `InstallPythonEnvironment.ps1` |
| `DiGi.WebAPI.WindowsService/Scripts/README.md` | `DeployWebAPIService.ps1`, `UpdateWebAPIService.ps1` |
| `DiGi.GIS.WebAPI/Scripts/README.md` | `CheckBuildingDataColumns.ps1`, `SummarizeAddressPointImportLog.ps1` |
| `DiGi.Node/Scripts/README.md` | `CheckNodePackage.ps1`, `DeployNodeRelease.ps1`, `DeployNodeWorkflow.ps1`, `NewNodeReleaseKey.ps1`, `PackNode.ps1`, `PublishNode.ps1`, `PublishNodePackage.ps1`, `PublishNodeRelease.ps1`, `PublishNodeWorkflow.ps1`, `SetupNodeDatabase.ps1`, `SignNodePackage.ps1`, `SignNodeRelease.ps1`, `SignNodeWorkflow.ps1`, `UploadNodePackage.ps1` |
| `DiGi.GIS.PostgreSQL/Scripts/README.md` | `ExplainAddressPointSearch.ps1`, `ExplainOrtoDatasRetire.ps1` |

---

## Execution Commands

### Build All Solutions
Builds all DiGi solution repositories in Release configuration. Pass `-CheckDependencies` to run
`CheckHostDependencies.ps1` against the produced output once every solution has built, failing when
a host is missing an assembly its libraries reference. Rebuilding a single solution with
`--no-incremental` can delete `DiGi.Core\bin` before compiling against it (`Coding - Host Dependencies.md` §6): build incrementally, or `DiGi.Core` first.
```powershell
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\BuildAll.ps1" -Configuration Release

# Build, then audit the host outputs for unresolvable assembly references
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\BuildAll.ps1" -Configuration Release -CheckDependencies

# Summary mode: no MSBuild log - only FAIL/WARN solutions with de-duplicated 'error CS0000 file:line message' lines
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\BuildAll.ps1" -Summary

# One solution of the build order (an unknown name exits with code 2)
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\BuildAll.ps1" -Configuration Debug -Summary -Solution "DiGi.Core"
```

### Agent Context Scripts (compact output instead of raw files and logs)
Read-only scripts whose output is meant to be read by an AI agent (or a person in a hurry): one line per finding,
nothing for what is fine, `-Json` as one compressed line. Use them before reading files or logs
(`Maintenance - Scripts.md` §7).
```powershell
# Which repositories need attention: branch (and the expected version branch), uncommitted files, ahead/behind
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\StatusAllRepos.ps1"
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\StatusAllRepos.ps1" -Repo "DiGi.Core" -All

# Signature + summary of the public members matching a regular expression, from documentation/API
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\GetApi.ps1" -Assembly "DiGi.Core" -Match "Query\.Clone"

# Build the changed library first (HintPath: dotnet test never rebuilds it), run the facts, print counts + failures only
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\TestSummary.ps1" -Library "..\..\DiGi.Core\DiGi.Core\DiGi.Core.csproj" -Project "..\..\DiGi.Core\DiGi.Core.xUnit"
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\TestSummary.ps1" -Project "..\..\DiGi.Core\DiGi.Core.xUnit" -Filter "FullyQualifiedName~SerializationCheck"

# The coding rules no analyzer enforces (one public method per Query/Modify/Create file, no private methods there,
# Get prefix in Query, using Xunit, TODO without [Marker], machine paths in markdown, .gitignore, .editorconfig)
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CheckGuidelineRules.ps1" -Repo "DiGi.Core" -Changed
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CheckGuidelineRules.ps1" -Repo "DiGi.Core" -FailOnViolation

# What every agent session loads (CLAUDE.md, AGENTS.md, skill descriptions) and what each guideline costs when read
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\MeasureAgentContext.ps1"

# After editing a guideline: no code line, backticked identifier, issue reference, date, number or numbered
# section of the base version may be lost (it may move to the guideline's Evidence file or another guideline)
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CheckGuidelineLossless.ps1" -BaseRef HEAD
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CheckGuidelineLossless.ps1" -BaseRef HEAD -Name "Coding - General.md" -Detail

# Everything to start on one issue: labels it lacks, blocked by / blocking with states, startable, body, last comments
# (native gh output decoded as UTF-8, so no mojibake); -Comments 0|N|-1, -NoBody, -Json
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueContext.ps1" "DiGi.GIS.PostgreSQL#171"

# Is the deployed WebAPI current? One line per repository with code commits after its build (by build stamp, or by
# the built commit hash with the diagnostics key), a version differing from Directory.Build.props, or dirty files
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CheckDeployed.ps1"
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CheckDeployed.ps1" -Repo "DiGi.GIS.PostgreSQL"
```

### Write GitHub Issues (`IssueWrite.ps1`)
Creates, comments on, closes and links issues with the mandatory checks built in (`GitHub - Issues.md`): `Create` requires one `type:`, `priority:` and `ai:` value and assigns `ZiolkowskiJakub`; every body comes from a file, must be valid UTF-8 without mojibake, is normalised to LF and sent as a JSON payload (no shell quoting); dependencies (`-BlockedBy`) are set by issue id and verified with the blocker's `blocking` list; `Close` warns about open blockers and lists each dependent it unblocks. `-WhatIf` prints the plan without writing. Exit 2 = invalid invocation.
```powershell
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueWrite.ps1" Create -Repo "DiGi.Core" -Title "Title" -BodyFile "C:\path\body.md" -Type bug -Priority high -Ai standard -BlockedBy "DiGi.Core#5"
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueWrite.ps1" Comment -Issue "DiGi.Core#7" -BodyFile "C:\path\comment.md"
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueWrite.ps1" Close -Issue "DiGi.Core#7" -BodyFile "C:\path\resolution.md"
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueWrite.ps1" Block -Issue "DiGi.GLTF#1" -BlockedBy "DiGi.Analytical#3"
```

### Local Model Server (LM Studio)
PowerShell 7 CLI for the local LM Studio server used by agent and sub-agent sessions (`Maintenance - Local Model Server.md`). Exit codes: 0 OK, 1 a check or request failed, 2 usage error. `profile apply` and `preflight -Fix` rewrite the model's per-model defaults (backup first) and reload it, which interrupts running requests. `reasoning <tokens>|off` rewrites the same file without a reload (backup first), and `chat` changes it temporarily when thinking leaves no answer (loopback base only). `chat`, `tokens -Exact` and `e2e` send file contents to `LMS_BASE`.
```powershell
pwsh -NoProfile -File ".\LocalModelServer.ps1" help
pwsh -NoProfile -File ".\LocalModelServer.ps1" status                     # model, context, slots/KV, VRAM, budgets
pwsh -NoProfile -File ".\LocalModelServer.ps1" preflight                  # gate before local children; -Fix applies Agent131k
pwsh -NoProfile -File ".\LocalModelServer.ps1" profile list               # show | apply <Name> [-WhatIf]
pwsh -NoProfile -File ".\LocalModelServer.ps1" logs -Errors -Since (Get-Date).AddHours(-1)
pwsh -NoProfile -File ".\LocalModelServer.ps1" tokens "..\documentation\AI Guidelines\*.md"   # -Exact asks the server
pwsh -NoProfile -File ".\LocalModelServer.ps1" reasoning show             # thinking budget per response; <tokens> | off [-WhatIf]
pwsh -NoProfile -File ".\LocalModelServer.ps1" chat -Prompt "Summarise" -Path ".\GetApi.ps1" -MaxTokens 4096   # -Reasoning budget|none
pwsh -NoProfile -File ".\LocalModelServer.ps1" e2e                        # -ReferencePath <docs> to test with another corpus
pwsh -NoProfile -File ".\LocalModelServer.ps1" sessions -Last 5 -Errors
pwsh -NoProfile -File ".\LocalModelServer.ps1" draft -Kind test -Prompt "<task>" -Out <Facts\X.cs> -Project <test csproj> -Style <fact file>   # build/facts/rule gate, retries
pwsh -NoProfile -File ".\LocalModelServer.ps1" ledger                     # draft outcomes per kind; -Id <id> -Verdict accepted|edited|discarded
pwsh -NoProfile -File ".\LocalModelServer.ps1" mdcheck "..\documentation\AI Guidelines\Maintenance - Local Model Server.md"
```

### Check Host Dependencies
Audits the build output of every deployed host for assembly references that cannot be resolved at
runtime. DiGi repositories reference each other by `HintPath`, which is opaque to NuGet, so a
library's transitive NuGet dependencies never reach a host that consumes it that way — the host
builds clean, the tests pass, and the assembly is missing only at runtime, usually as a *partial
result* rather than an error. Requires a prior build; reviewed exceptions are declared per unit
inside the script. `DiGi.WebAPI.WindowsService` is audited together with `bin\extensions\*`, because
they share one probing set.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\CheckHostDependencies.ps1"

# Audit a single deployment unit (an unknown name exits with code 2 and lists the known units,
# rather than auditing nothing and passing). Units include the bodyplan hosts bodyplan.Importer
# and bodyplan.WebAPI.UI, deployed by bodyplan\Scripts\Deploy.ps1.
PowerShell -ExecutionPolicy Bypass -File ".\CheckHostDependencies.ps1" -Unit "DiGi.GIS.WebAPI.UI"

# The digi.digiproject.uk host (JSON 3D View) is a unit of its own.
PowerShell -ExecutionPolicy Bypass -File ".\CheckHostDependencies.ps1" -Unit "DiGi.WebAPI.UI"

# The worker of DiGi Node, apart from the tray whose folder it shares.
PowerShell -ExecutionPolicy Bypass -File ".\CheckHostDependencies.ps1" -Unit "DiGi.Node.Worker"

# Exit with code 1 when a gap is found (for use in automation)
PowerShell -ExecutionPolicy Bypass -File ".\CheckHostDependencies.ps1" -FailOnMissing
```

### Sync Output Directories
Builds every solution with `BuildAll.ps1` (unless `-SkipBuild` is specified; a failed build stops before anything is copied), then synchronizes output binary directories across web services and the configured software output directory (`SOFTWARE_DIRECTORY` in `user files/Directories.conf`). By default, purges `logs` directories and log files from software output folders unless `-RemoveLogs:$false` is specified.
```powershell
# Build, sync directories and clean logs in software destinations (default)
PowerShell -ExecutionPolicy Bypass -File ".\Deploy.ps1"

# Sync the bin folders as last built, without building
PowerShell -ExecutionPolicy Bypass -File ".\Deploy.ps1" -SkipBuild

# Build in Debug, then sync
PowerShell -ExecutionPolicy Bypass -File ".\Deploy.ps1" -Configuration Debug

# Sync directories preserving log files
PowerShell -ExecutionPolicy Bypass -File ".\Deploy.ps1" -RemoveLogs:$false

# Trial: another folder instead of SOFTWARE_DIRECTORY
PowerShell -ExecutionPolicy Bypass -File ".\Deploy.ps1" -SkipBuild -SoftwareDirectory "<Folder>"
```
The Web API service is copied by `DiGi.WebAPI.WindowsService/Scripts/DeployWebAPIService.ps1`, which bodyplan's `Deploy.ps1` calls too: it keeps the settings of DiGi Node out and lists the files for the update on the server (`DiGi.WebAPI.WindowsService/Scripts/README.md`).

A signed release of DiGi Node is no part of this script: `DiGi.Node/Scripts/DeployNodeRelease.ps1`.

`WriteFileList.ps1` is called by the deploy scripts, never by hand: it checks that a copied folder is whole and writes `<folder>.sha256`, the list the update scripts on the servers compare with. It waits up to two minutes for files that Nextcloud locks. A folder that is not whole gets no list, and the server then refuses it.

### Scripts in the Software Folder
`Scripts` of the software folder has one folder per machine, named after it: `ALIWAVA` (PostgreSQL server and Web API service), `AWOW` (web server) and `Dell`. A script that runs on one machine goes into its folder; one that runs anywhere, or on another machine, goes into `General`. Nothing lies in `Scripts` itself. A script that looks for the software folder finds it two folders above its own.

### Update the IIS Sites (on the web server)
`UpdateWebSites.ps1` installs `DiGi.GIS.WebAPI.UI`, `DiGi.WebAPI.UI` and `bodyplan.WebAPI.UI` from the synchronized software folder. `Deploy.ps1` puts it into `Scripts\AWOW` there. It runs **on the web server**, as administrator (`-Preview` too), in Windows PowerShell 5.1 or PowerShell 7 - only by the owner or on the owner's request, `-Preview` first. It finds the folder and the application pool of each site in IIS, refuses everything while one site does not match its list (synchronization not finished), and then, for each changed site: stops the pool, copies new and changed files, removes old program files, starts the pool and asks the site for its first page. An unchanged site is not restarted. Logs, files that exist only on the server and everything in `wwwroot` stay. The deployed settings (`*.conf`, `web.config`, `Harness*.json`) replace the ones of the server and are named in the output; `-Keep` leaves a file as the server has it. A first installation is still made by hand. Exit codes: 0 updated or previewed, 1 failed, 2 refused before anything was changed.
```powershell
# See what would change
powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebSites.ps1" -Preview

# Update all sites
powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebSites.ps1"

# Only one site, and its Harness.json stays as it is on the server
powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebSites.ps1" -Name "DiGi.GIS.WebAPI.UI" -Keep "Harness.json"
```

### Check the IIS Sites (on the web server)
`CheckWebSites.ps1` answers after an update whether `DiGi.GIS.WebAPI.UI` and `DiGi.WebAPI.UI` are whole and end a session as `Coding - Web Sessions.md` asks. Read-only. `Deploy.ps1` puts it into `Scripts\AWOW` beside `UpdateWebSites.ps1`, whose `-Preview` it uses to compare the files; it also lists the dates of the setting files, asks the pages over the public address and counts the errors in the logs. As administrator, except with `-SkipFiles`, which runs anywhere. Exit codes: 0 passed, 1 a check failed, 2 a check could not be made or has to be read by a person.
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\CheckWebSites.ps1"

# Only the pages, from any computer
powershell -NoProfile -ExecutionPolicy Bypass -File ".\CheckWebSites.ps1" -SkipFiles
```

### Copy User Files
Backs up each DiGi repository's `user files` folder to the destination as `<destination>\<repository>\user files`, or restores them from the destination into the workspace with `-Reverse` (alias `-Restore`). It iterates the top-level `DiGi.*` repositories under the workspace root, so a nested `bin\user files` is never touched; repositories without a `user files` folder are skipped; the top-level `reports` folder is never copied. It is a copy, not a mirror - files deleted at the source remain at the destination. The destination is `-Destination`, or `USER_FILES_BACKUP_DIRECTORY` in `user files/Directories.conf` when the parameter is omitted (neither set exits 1). On restore, a destination folder for a repository that is not in the workspace (for example bodyplan) is reported, not created. Exit codes: 0 success, 1 nothing was copied or restored or a copy failed, 2 invalid invocation (no `DiGi.*` repository under `-Root`).
```powershell
# Back up every repository's 'user files' to USER_FILES_BACKUP_DIRECTORY
PowerShell -ExecutionPolicy Bypass -File ".\CopyUserFiles.ps1"

# Back up to an explicit destination: <destination>\<repo>\user files
PowerShell -ExecutionPolicy Bypass -File ".\CopyUserFiles.ps1" -Destination "<BackupDirectory>"

# Restore 'user files' from the backup into the workspace
PowerShell -ExecutionPolicy Bypass -File ".\CopyUserFiles.ps1" -Reverse
```

### Pull Branches Across All Repositories
Synchronizes all DiGi repositories to their highest SemVer branch and pulls remote changes.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\PullBranchesAllRepos.ps1"
```

### Sync Branches Across All Repositories
Merges active version branch to main, bumps patch version, creates a new branch, and pushes across all repositories.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\SyncBranchesAllRepos.ps1"
```

### Commit All Repositories
Commits pending changes across all DiGi repositories.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\CommitAllRepos.ps1" -Message "Update"
```

### Push All Repositories
Pushes commits across all DiGi repositories, including `templates/DiGi.Template`. `-Summary` skips repositories with nothing ahead of their upstream, captures git's output and prints one line per pushed or failed repository plus a count line (exit 1 when a push failed).
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\PushAllRepos.ps1"
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PushAllRepos.ps1" -Summary
```

### Commit and Push Current Branch
Commits and pushes current branch across all DiGi repositories.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\CommitAndPushCurrentBranch.ps1" -Message "Update"
```

### Sync Wiki
Synchronizes local documentation and Wiki pages with GitHub wikis.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\SyncWiki.ps1"
```

### Check Wiki Pages
Verifies and checks structure of GitHub wiki pages.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\CheckWikiPages.ps1"
```

### Update AI Agents & Guidelines
Regenerates `.agents/AGENTS.md` and `.agents/skills/*/SKILL.md` across all DiGi repositories (and `templates/DiGi.Template`) from `DiGi.Maintenance/documentation/AI Guidelines`, and refreshes the machine-global `AGENTS.md` when `GLOBAL_AGENTS_FILE` is configured. The manifest `documentation/AI Guidelines/Guidelines.json` is the one list of guidelines (category, skill description, `CLAUDE.md` routing cell): the script rewrites the blocks between `<!-- guidelines:begin -->` and `<!-- guidelines:end -->` in the guidelines `README.md`, `.agents/AGENTS.md` and the workspace `CLAUDE.md` from it, copies each guideline's `Evidence/<same name>.md` beside its skill as `evidence.md`, copies the workflow skills in `files/skills/` into every `.agents/skills` and the workspace `.claude/skills`, and writes a workspace `.ignore` so searches skip the generated copies. A guideline that opens with `## Checklist` ships as a small `SKILL.md` (introduction + checklist) with the whole text beside it as `guideline.md`. Changes are committed per repository unless `-NoCommit` is passed. Fails before writing anything if the manifest and the guideline files disagree (a file not listed, a listed file missing, a file `files/README - Coding Guidelines.md` does not name), or if a source file carries a stray `\r\r\n` line ending - the sequence its own normalisation would otherwise propagate silently.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\UpdateAgents.ps1"

# Update the files without creating commits
PowerShell -ExecutionPolicy Bypass -File ".\UpdateAgents.ps1" -NoCommit

# Refresh the generated blocks and one repository only (an unknown name exits with code 2)
PowerShell -ExecutionPolicy Bypass -File ".\UpdateAgents.ps1" -Repo "DiGi.Maintenance"

# Compact: only the repositories whose .agents changed, then one count line (exit 1 when a commit failed)
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateAgents.ps1" -Summary
```
`-Message` may span lines (body, `Co-Authored-By:` trailers) when the script is called in-process; it is committed through a message file.

### Publish an AI Guidelines Change (`PublishGuidelines.ps1`)
The whole propagation of an edited guideline in one run (`Maintenance - AI Guidelines Propagation.md` §3-§4): lossless check of every modified guideline, no CR byte in a changed source, generated blocks refreshed, the sources (`documentation/AI Guidelines`, `files/skills`, `files/README - Coding Guidelines.md`) committed with the given message, `UpdateAgents.ps1 -Summary` in every repository with a sync message citing the source commit and repeating its trailers, `.agents` verified clean everywhere, an optional push, and the always-loaded context before -> after. Refuses when anything else is staged in DiGi.Maintenance, and stops on a removed or renamed guideline (manual flow). `-WhatIf` runs the checks only.
```powershell
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PublishGuidelines.ps1" -WhatIf
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PublishGuidelines.ps1" -MessageFile "C:\path\message.txt" -Push
```

### Update Solution READMEs
Replaces the shared `## 💻 Coding Guidelines for Developers & AI Agents` block at the end of every `DiGi.*/README.md` with the canonical block from `files/README - Coding Guidelines.md`, preserving the repository-specific content above it. Changes are committed per repository unless `-NoCommit` is passed.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\UpdateReadmes.ps1"

# Update the files without creating commits
PowerShell -ExecutionPolicy Bypass -File ".\UpdateReadmes.ps1" -NoCommit
```

### Set the Wiki Sync Secret
Sets `WIKI_SYNC_PAT` once as a **DiGi-Organization** secret (visibility: all), which every repository's `sync-wiki.yml` uses to push the API pages to its wiki - `GITHUB_TOKEN` cannot push to a wiki. Use a classic personal access token with the `public_repo` scope. The script checks the token with the GitHub API before storing it and takes it from a hidden prompt or the clipboard, never from the command line. Needs `gh auth refresh -h github.com -s admin:org`.
```powershell
# Copy the token, then:
pwsh -File ".\SetSecretsAllRepos.ps1" -FromClipboard

# Also delete stale repository-level copies, which would override the organization secret
pwsh -File ".\SetSecretsAllRepos.ps1" -FromClipboard -RemoveRepositorySecrets
```

### Sync GitHub Workflows to Main
Synchronizes GitHub Actions workflows to `main` branch across all repositories.
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\SyncWorkflowToMain.ps1"
```

### Apply Documentation Setup
Writes `Directory.Build.targets`, `DefaultDocumentation.json` and `.github/workflows/sync-wiki.yml` into every `DiGi.*` repository (no commit). A `Directory.Build.targets` that carries the `CopyFiles`/`CopyUserFiles` targets is replaced by `templates/DiGi.Template/Directory.Build.targets` instead, so the runtime-asset copy is kept. `-Root` points it at another workspace root (e.g. a scratch copy for a dry run).
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\ApplyDocumentationSetup.ps1"
```

### Filter GitHub Issues by Labels
Searches, filters, and inspects GitHub issues across a single repository or all DiGi repositories by labels, repository, state, and search terms with token-efficient output. Automatically normalizes shorthand label names (`standard`, `high`, `bug`, etc.) to standard DiGi taxonomy names.
```powershell
# Filter issues in a specific repository by labels
PowerShell -ExecutionPolicy Bypass -File ".\FilterIssues.ps1" -Repo "DiGi.Core" -Labels "ai: standard, priority: high"

# Filter issues across all repositories using label shorthands
PowerShell -ExecutionPolicy Bypass -File ".\FilterIssues.ps1" -Labels "standard, high"

# Search keyword in titles/descriptions
PowerShell -ExecutionPolicy Bypass -File ".\FilterIssues.ps1" -Repo "DiGi.GIS.PostgreSQL" -Search "subdivision"

# Inspect specific issue with description preview
PowerShell -ExecutionPolicy Bypass -File ".\FilterIssues.ps1" -Repo "DiGi.GIS.PostgreSQL" -Issue 42 -Detail

# Output clean JSON for programmatic processing
PowerShell -ExecutionPolicy Bypass -File ".\FilterIssues.ps1" -Labels "critical" -Json
```

### Sync GitHub Labels Across All Repositories
Synchronizes the standardized 21-label taxonomy across all DiGi repositories on GitHub.
```powershell
# Preview label sync changes across all repositories
PowerShell -ExecutionPolicy Bypass -File ".\SyncLabelsAllRepos.ps1" -DryRun

# Sync labels for a single target repository
PowerShell -ExecutionPolicy Bypass -File ".\SyncLabelsAllRepos.ps1" -Repo "DiGi.Core"

# Sync labels across all DiGi repositories
PowerShell -ExecutionPolicy Bypass -File ".\SyncLabelsAllRepos.ps1"
```
