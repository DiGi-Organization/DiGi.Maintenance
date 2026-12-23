# DiGi Maintenance Scripts

This directory contains PowerShell maintenance scripts for managing, building, synchronizing, and setting up DiGi solution repositories.

## Configuration

Configuration settings for maintenance scripts are stored in relative configuration files under the `user files/` directory:

### `user files/Directories.conf`
Copy `files/Directories.conf` to `user files/Directories.conf` and configure the target path variables:
- `SOFTWARE_DIRECTORY`: Target directory for software output binary synchronization (used by `Deploy.ps1`).
- `USER_FILES_BACKUP_DIRECTORY`: Target directory for copying and restoring repository `user files` folders (used by `CopyUserFiles.ps1`).
- `GLOBAL_AGENTS_FILE`: Path to a machine-global `AGENTS.md` outside the workspace, refreshed from the AI Guidelines by `UpdateAgents.ps1`. Leave empty to skip that step.
- `INCLUDE_YEAR_BUILT_PREDICTION_EXTENSION`: Opt-in (`true`, `1` or `yes`; anything else is off). Assembles the Year Built prediction runner and its `model.pt` into the tray application's bin (`Deploy.ps1`). Set it only on a machine that deploys to an ML-capable host.
- `INCLUDE_LAYA_MODELS`: Opt-in, parsed the same way. Deploys the Laya runtime package and released checkpoints to `SOFTWARE_DIRECTORY\DiGi.Laya` with `DeployLaya.ps1` after the software syncs (`Deploy.ps1`).
- `LAYA_MODELS_DIRECTORY`: Released Laya checkpoints on this machine, outside the workspace — one subfolder per model, with an optional `<name>.calibration.json` beside it.

### `user files/LocalModelServer.conf`
Optional. Copy `files/LocalModelServer.conf` to `user files/LocalModelServer.conf` to configure `LocalModelServer.ps1`. Precedence: script parameter > environment variable of the same name > this file > built-in default.
- `LMS_BASE`: LM Studio endpoint (default `http://localhost:1234`). A non-loopback address is machine-specific — keep it here, never in a committed file.
- `LMS_MODEL`: model key (default `qwen/qwen3.8-27b`).
- `LMS_CPU_THREADS`: CPU thread pool written by `profile apply` (default 8).
- `LMS_CLIENT_PROMPT_BUDGET`, `LMS_OUTPUT_RESERVE`, `LMS_OVERHEAD`: the agent client's max prompt, max output and fixed per-request overhead (defaults 114688 / 16384 / 40800).
- `LMS_SESSION_ROOT`: folder of per-session `events.jsonl` read by `sessions` (default `%USERPROFILE%\.copilot\session-state`).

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

### Publish DiGi Node
Publishes the tray, the worker and the package of the self-check self-contained (`win-x64`, the .NET runtime inside) into the git-ignored `DiGi.Node.UI\publish`, without touching `DiGi.Node.UI\bin`. Run `BuildAll.ps1` first: the libraries are taken as they are built. The folder is what the installer packs, and the facts of `DiGi.Node.UI.xUnit` that need the shipped worker read it.
```powershell
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PublishNode.ps1"
```

### Release DiGi Node
Three steps, only on the owner's request. `PackNode.ps1` makes the installer, the full and the delta package in the git-ignored `DiGi.Node.UI\releases\stable` (keep that folder: the next delta needs it) with the pinned `vpk` of `.config\dotnet-tools.json`. `SignNodeRelease.ps1` signs it with the USB drive of a release key connected, writes `release-index.json` and `release.json`, and refuses what an installed tray would refuse. `NewNodeReleaseKey.ps1` makes a key once. The two scripts with a key need PowerShell 7, are run by hand by the owner, and ask for the passphrase. Checklist: DiGi.Node, document 09, section 2.1.
```powershell
# Once per key, each on an encrypted USB drive of its own
pwsh -NoProfile -ExecutionPolicy Bypass -File ".\NewNodeReleaseKey.ps1" -KeyId "release-2027-a" -Directory E:\

# Pack the version of DiGi.Node.UI\Directory.Build.props, then sign it
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PackNode.ps1"
pwsh -NoProfile -ExecutionPolicy Bypass -File ".\SignNodeRelease.ps1" -KeyFile "E:\release-2027-a.pem"

# Sign a list of server keys instead
pwsh -NoProfile -ExecutionPolicy Bypass -File ".\SignNodeRelease.ps1" -KeyFile "E:\release-2027-a.pem" -KeyList "C:\Temp\keys.json"

# A trial that talks to a development server (a test database only: the connection is not encrypted)
pwsh -NoProfile -ExecutionPolicy Bypass -File ".\NewNodeReleaseKey.ps1" -KeyId "trial-dev" -Directory C:\Temp
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PackNode.ps1" -Trial -Version 0.0.1 -TrialKey "trial-dev|<public key>" -TrialServer "http://localhost:5297/"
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
The settings of DiGi Node (`extensions\node\Node.json`, `NodeAdmin.json`) never reach the software directory: they belong to the server. It gets the committed files as `*.default.json`, the script `Scripts\UpdateWebAPIService.ps1`, and `DiGi.WebAPI.WindowsService.sha256`, the list of the service's files. When a file or an extension did not arrive whole, no list is written.

### Publish a Release of DiGi Node
`Deploy.ps1 -NodeRelease` copies only the signed release from `DiGi.Node.UI\releases\stable` to `SOFTWARE_DIRECTORY\DiGi.Node.Releases`; it builds nothing and synchronizes nothing else. `PublishNodeRelease.ps1` then runs **on the server** and copies it into `ReleasesDirectory` of the service's `Node.json`. Both check size and SHA-256 of the installer and of every package of the version first, copy only files the release names, and copy `release.json` last. Refused are an incomplete folder, a trial, an older version, and other content for a published package.
```powershell
# Build computer
pwsh -NoProfile -ExecutionPolicy Bypass -File ".\Deploy.ps1" -NodeRelease

# Server: check, then publish
powershell -NoProfile -ExecutionPolicy Bypass -File ".\PublishNodeRelease.ps1" -Preview
powershell -NoProfile -ExecutionPolicy Bypass -File ".\PublishNodeRelease.ps1"
```

### Build a Package of DiGi Node
`PublishNodePackage.ps1` builds a system package with `dotnet publish`, compares it with its `.deps.json`, runs `CheckNodePackage.ps1` on it, writes the manifest and packs `<repository>\packages\<name>-<version>.zip` (git-ignored). What the project cannot say (kind, entry point, sandbox, limits, …) is in `NodePackage.json` beside the project; an unknown field is refused. The version is the one of the project. The same commit and the same libraries give the same file. Uncommitted changes are refused, except with `-Trial`. Exit codes: 0 packed, 1 a step failed, 2 refused.

`CheckNodePackage.ps1` is the closure check: every reference of every assembly is in the package or in `Microsoft.NETCore.App`, every assembly loads with all its types, and the entry point can be created. It names an assembly that is missing (the `HintPath` trap) or that belongs to ASP.NET Core or Windows Desktop.
```powershell
# Build the libraries first: they are taken as they are built
pwsh -NoProfile -ExecutionPolicy Bypass -File ".\PublishNodePackage.ps1" -Project "..\..\DiGi.Node.UI\DiGi.Node.Canary\DiGi.Node.Canary.csproj"
```

### Sign and Upload a Package of DiGi Node
`SignNodePackage.ps1` is run by the owner with the release key connected. It signs the exact bytes of `manifest.json`, checks the result as a server and a node do, and writes `<package>.signature.json` beside the package. Remove the drive afterwards. `UploadNodePackage.ps1` checks both again, sends them to `POST node/admin/packages`, and never prints the operator key. The same package again is no error; the same version with other content is (409).

The operator key is in `user files/Node_WebAPI.conf`, for one server; `-HostUri` has to name the same one:
```
HostUri=https://api.example.com
Key=<Key of extensions\node\NodeAdmin.json on that server>
```
On the server, `NodeAdmin.json` needs `"Enabled": true`, this `Key`, and the public halves of the release keys in `ReleaseKeys` (`KeyId` and `PublicKey`).
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File ".\SignNodePackage.ps1" -Package "..\..\DiGi.Node.UI\packages\digi.canary-0.1.0.zip" -KeyFile "E:\key-1.pem"
pwsh -NoProfile -ExecutionPolicy Bypass -File ".\UploadNodePackage.ps1" -Package "..\..\DiGi.Node.UI\packages\digi.canary-0.1.0.zip" -HostUri "https://api.example.com"
```

### Update the Web API Service on a Server
`UpdateWebAPIService.ps1` runs **on the server**, as administrator, in Windows PowerShell 5.1 or PowerShell 7, from the `Scripts` folder of the synchronized software directory. It refuses a folder that does not match its list (synchronization not finished), stops the service, copies new and changed files, removes old program files, starts the service and checks that it answers. `Node.json`, `NodeAdmin.json`, logs, data and folders that exist only on the server stay; every other settings file in the deployed folder (`*.conf`, `appsettings.json`) replaces the one of the server and is named in the output.
```powershell
# See what would change
powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebAPIService.ps1" -Preview

# Update
powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebAPIService.ps1"
```

### Deploy Laya Models
Deploys the Laya runtime package (`requirements.txt`, `InstallPythonEnvironment.ps1`) and released checkpoints to `<SoftwareDirectory>\DiGi.Laya\`. `Deploy.ps1` calls it when `INCLUDE_LAYA_MODELS` is set; consumer deploy scripts (bodyplan) call it directly. Each checkpoint is copied from an allowlist of the checkpoint layout (everything else is printed on the `Not deployed:` line), its `<name>.calibration.json` is copied beside it, and `models\<name>.manifest.json` is written beside the folder - never inside it, because DiGi.Laya identifies a checkpoint by the SHA-256 of its whole folder. An unchanged model is skipped; a deployed model is removed only by `-Remove`. Exits with code 1 when a model failed. See `Coding - Laya.md`.
```powershell
# Deploy every model in the released checkpoints directory
PowerShell -ExecutionPolicy Bypass -File ".\DeployLaya.ps1" -SoftwareDirectory "<SoftwareDirectory>" -ModelsDirectory "<LayaModelsDirectory>"

# Deploy one model and remove another from the software directory
PowerShell -ExecutionPolicy Bypass -File ".\DeployLaya.ps1" -SoftwareDirectory "<SoftwareDirectory>" -ModelsDirectory "<LayaModelsDirectory>" -ModelNames "recipe_classification" -Remove "recipe_classification_old"
```

### Install the Laya Python Environment (on a host)
Run on each host that runs Laya - never by `Deploy.ps1`. Creates the virtual environment, installs torch from the PyTorch CPU or CUDA (`cu128` by default) wheel index, then `requirements.txt`, and writes `environment.json`. A re-run with the same requirements and torch variant is a no-op. Put the environment **outside** the synced software directory: it is several GB and specific to the host.

Host procedure:
1. Install CPython 3.10 or newer, readable and executable by the account of the service that runs the consumer (`DiGi.WebAPI.WindowsService` on the database server).
2. Run the script below from the deployed `DiGi.Laya` folder.
3. Set the consumer's conf: `PythonPath` = the printed venv `python.exe`, `ModelPath` = `<SoftwareDirectory>\DiGi.Laya\models\<name>`, `CalibrationPath` = `<SoftwareDirectory>\DiGi.Laya\models\<name>.calibration.json`.
4. Run the consumer's preflight (`Query.LayaEnvironmentResult`, e.g. bodyplan's `--check`).
```powershell
PowerShell -ExecutionPolicy Bypass -File ".\InstallPythonEnvironment.ps1" -PythonPath "<python.exe>" -RequirementsPath ".\requirements.txt" -Destination "<VenvDirectoryOutsideSoftwareDirectory>" -Torch cpu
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

### Explain the OrtoDatas Retire Statement (on the database server)
Diagnoses the poison-row retirement of the OrtoDatas download queue against the production queue table
(DiGi.GIS.PostgreSQL#145). Runs on the database server, against the Storage database the GIS Web API reads
(`GIS_PostgreSQL_Storage.conf`): lists the queue entries of a county part with their `attempts`, checks that
the column is NOT NULL and which indexes the table carries, prints the plan of the retirement as it shipped
before the fix (unsargable `COALESCE`) and of the fixed statement (`attempts >= 5`), and measures the fixed
statement inside transactions that are rolled back. Everything is read-only or rolled back - `EXPLAIN` without
`ANALYZE` never executes the DELETE - and the password is passed to psql through the process environment only.
Output: `OrtoDatas_Retire_Explain.txt` in the output directory, describing that server's database only, never a
development one (`Coding - PostgreSQL.md` section 6). Exits 0 when the run completed, 1 when psql failed, 2 on
an invalid invocation.
```powershell
# Find GIS_PostgreSQL_Storage.conf under a software directory
PowerShell -ExecutionPolicy Bypass -File ".\ExplainOrtoDatasRetire.ps1" -Root "<software directory>" -OutputDirectory "<folder>"

# Explicit conf and county part (default 17371 - the part of DiGi.GIS.PostgreSQL#145)
PowerShell -ExecutionPolicy Bypass -File ".\ExplainOrtoDatasRetire.ps1" -ConfPath "<path>\GIS_PostgreSQL_Storage.conf" -CountyId 17371
```

### Setup the node_main Database (one-time, per server)
Creates what DiGi.Node needs before any table exists (DiGi.Maintenance#23): the database `node_main`, the
schema `node` inside it and the role `digi_node` that owns both. Nothing else - no tables (the converter of
DiGi.Node#5 creates them), no grants anywhere, and not one statement against the user database: `digi_node`
gets every right from ownership alone. The connection comes from a `Node_PostgreSQL_Main.conf` (production)
or `Node_PostgreSQL_Test.conf` (the facts) with the keys `HOST`, `PORT`, `USERNAME`, `PASSWORD`, `DATABASE`;
without `-ConfPath` every `user files` folder under the workspace is searched for one. A conf naming another
user or database is refused before a connection is opened, so pointing the script at the user-database conf
exits 2. `PASSWORD` is read from the conf and passed to psql through the process environment only - never
printed, never written to a file; the privileged password (default user `postgres`) is prompted for, hidden,
and only when something is missing. The script asks for a confirmation naming the server first and is never
run against production without the owner. It keeps every object it finds - an existing database, schema or
role is never recreated or dropped, and a wrong owner or an over-privileged role is reported with the
command that fixes it (exit 1, nothing changed). Idempotent: a second run changes nothing and needs no
privileged password. Exits 0 on success or a user cancel, 1 when the server refused or an object is wrong,
2 on an invalid invocation. Needs psql 15 or newer.
```powershell
# Test server - the conf the facts read, kept in the git-ignored DiGi.Test/user files/
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\SetupNodeDatabase.ps1" -ConfPath "<workspace>\DiGi.Test\user files\Node_PostgreSQL_Test.conf"

# Production - in person, with the owner; the conf is written by the owner
PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\SetupNodeDatabase.ps1" -ConfPath "<workspace>\DiGi.Node\user files\Node_PostgreSQL_Main.conf"
```

