# AI Guidelines — Index

> [!IMPORTANT]
> **Portability Rule:** all markdown files use **relative paths**; never an absolute machine path (`C:\Users\...`).

Entry points: `DiGi/CLAUDE.md` (Claude Code) and `.agents/AGENTS.md` (other agents) carry the always-apply rules and route
here. **Repository guidelines:** for every repository in scope of the task (the one an issue belongs to and each one the
change touches) also open `<Repository>/documentation/AI Guidelines/README.md` (relative to the workspace root), when it
exists. It is an index like this one, for rules of that repository only, and they apply **in addition to** these. Its
scripts are indexed the same way in `<Repository>/Scripts/README.md`, when that exists
([Maintenance - Scripts.md](Maintenance%20-%20Scripts.md) §8).

Files are **read on demand**, one per task; each becomes a generated skill. Maintaining this folder:
[Maintenance - AI Guidelines Propagation.md](Maintenance%20-%20AI%20Guidelines%20Propagation.md).

<!-- guidelines:begin -->
## Coding
| File | Read when |
|------|-----------|
| [Coding - General.md](Coding%20-%20General.md) | Writing or editing any C# - no var, naming, parameter lines, CancellationToken last, Query/Modify/Create/Convert, cheap constructors, null-tolerant API, enums, constants, logging, TODO [Marker]. |
| [Coding - Serialization.md](Coding%20-%20Serialization.md) | Creating or changing a SerializableObject or *Options type, or debugging a JSON round trip - three constructors, [JsonInclude] fields, Clone overrides, SerializationCheck plus copy facts. |
| [Coding - Host Dependencies.md](Coding%20-%20Host%20Dependencies.md) | Adding a NuGet package, or a host throws FileNotFoundException, returns a partial result or hits CS0012/CS0246 - HintPath drops transitive packages, stale deps.json. |
| [Coding - Project Setup.md](Coding%20-%20Project%20Setup.md) | Creating a project or repository from templates/ or changing build configuration - Directory.Build.props, analyzers, .editorconfig overrides only under [*.cs]. |
| [Coding - Automatic Tests.md](Coding%20-%20Automatic%20Tests.md) | Writing xUnit facts - fixtures in DiGi.Test/files, build the library before dotnet test, Short/Medium/Long attributes, reproduce-first, *_Test.conf databases. |
| [Coding - Performance.md](Coding%20-%20Performance.md) | Optimizing or measuring code - no caching unless allowed, isolated warmed-up benchmark facts, A/B on the intended binary, parity tests, wiki Benchmark.md. |
| [Coding - References.md](Coding%20-%20References.md) | Comparing, matching or keying an IReference/IUniqueReference - == on interfaces compares instances; use Core.Query.Equals. |
| [Coding - Geometry.md](Coding%20-%20Geometry.md) | Orienting, closing, triangulating, hashing or sweeping DiGi.Geometry/DiGi.Solar geometry - SunDirection points away from the sun, Vector3D.Unit never null, IsClosed not monotonic. |
| [Coding - Grasshopper.md](Coding%20-%20Grasshopper.md) | Writing a Grasshopper/Rhino component (DiGi.*.Rhino) - fixed ComponentGuid, name-based parameter lookup, Goo/Param pairs, .gha setup. |
| [Coding - Background Tasks.md](Coding%20-%20Background%20Tasks.md) | Writing a tray background task (DiGi.GIS.PostgreSQL.UI) - ReportableBackgroundTask<long>, Error log before return false, UI<Task> dialogs on a copy, registration. |
| [Coding - WPF Deferred Loading.md](Coding%20-%20WPF%20Deferred%20Loading.md) | A WPF window needs slow data, or its layout must be checked without the host - open at once, background read, cancel on Closed, STA facts, off-screen render. |
| [Coding - YOLO.md](Coding%20-%20YOLO.md) | Working on the YOLO Year Built detector - model.pt SHA-256, training data and scratch outside the workspace, allowlisted runner deploy. |
| [Coding - Laya.md](Coding%20-%20Laya.md) | Working on the Laya decision model - DirectorySHA256 checkpoint identity, fine-tune and calibrate, LAYA_MODELS_DIRECTORY, DiGi.Laya/Scripts/DeployLaya.ps1, host venv. |
| [Coding - WebAPI GLTF.md](Coding%20-%20WebAPI%20GLTF.md) | Building a Web API on DiGi.GLTF - IGLTFNodeConverter in WORLD coordinates, batched payloads, gltf-viewer-core.js and the shared web assets (digi-web.css, json-tree.js, gltf-viewer-panels.js) edited only in their owner. |
| [Coding - WebAPI Contracts.md](Coding%20-%20WebAPI%20Contracts.md) | Changing a WebAPI route, parameter, controller or extension, or writing its HTTP client - silent renames, omitted parameters, failure statuses, Content(...) not Ok(x). |
| [Coding - WebAPI Simple Authorization.md](Coding%20-%20WebAPI%20Simple%20Authorization.md) | Implementing or auditing API-key tiered WebAPI authorization - deny by default, key header, constant-time compare, fail-closed factory, host auth pipeline. |
| [Coding - WebAPI Access Tokens.md](Coding%20-%20WebAPI%20Access%20Tokens.md) | Accepting or using a personal access token (digi_pat_) - opt-in per route and scope, hash-only storage, Settings page copy fallback, never print, create or put one in a URL. |
| [Coding - Web Sessions.md](Coding%20-%20Web%20Sessions.md) | A web page or site needs a signed-in visitor, or a page script saves something - RequireSessionAsync not the cookie, no-store, one ended-session notice, unsaved work kept, return after sleep. |
| [Coding - UI Styles.md](Coding%20-%20UI%20Styles.md) | Adding or changing a message, banner, warning or details pane in a DiGi web page or the DiGi Node tray - blue informs, amber warns (waiting included), red only for errors and failures. |
| [Coding - Settings Pages.md](Coding%20-%20Settings%20Pages.md) | Adding or renaming a tab of a settings page (Account/Integrations/Nodes) or writing a link to one - a sub-tab's hash is its label kebab-cased (#ai-models, #access-tokens) and its panel's id; internal hooks stay namespaced. |
| [Coding - AI Assistant.md](Coding%20-%20AI%20Assistant.md) | Building or extending the AI Assistant (DiGi.Harness tools, browser client tools, generated code, users' own models) - the model is no security boundary, access is set per account (off by default), host-only sign-in cookie, sandbox only. |
| [Coding - Deployed WebAPI.md](Coding%20-%20Deployed%20WebAPI.md) | Checking a change against api.digiproject.uk or deciding which server runs what - per-prefix Swagger, build lag, cold-partition timeouts, log locations; manual curl only. |
| [Coding - Browser Testing.md](Coding%20-%20Browser%20Testing.md) | Verifying front-end behaviour or rendered output in a real browser - Playwright, phone layouts, screenshot statistics; host shell only. |
| [Coding - GIS Administrative Data.md](Coding%20-%20GIS%20Administrative%20Data.md) | Touching administrative_areal_2d, building_2d or anything keyed by a county code or id - a code is not a key (406 parts, 380 counties), fallbackByReference, Subdivision layer. |
| [Coding - PostgreSQL.md](Coding%20-%20PostgreSQL.md) | Writing Npgsql/PostgreSQL code - NULLS NOT DISTINCT keys, batching, forwarded timeouts and tokens, partition pruning, whitelisted identifiers, *_Test.conf databases. |
| [Coding - PostgreSQL Distributed Queue Processing.md](Coding%20-%20PostgreSQL%20Distributed%20Queue%20Processing.md) | Designing or maintaining a PostgreSQL claim/acknowledge update queue - SKIP LOCKED, attempts and poison rows, lease vs batch time, observation vs coverage. |
| [Coding - XML Documentation.md](Coding%20-%20XML%20Documentation.md) | Reading a public API (documentation/API before .cs) or writing XML doc comments - every public member, params in signature order, one summary. |

## GitHub
| File | Read when |
|------|-----------|
| [GitHub - Branches and Commits.md](GitHub%20-%20Branches%20and%20Commits.md) | Before the first edit and every commit - commit on the active version branch (no branch, worktree or PR unless asked), pre-commit sweep, push and release only when asked. |
| [GitHub - Issues.md](GitHub%20-%20Issues.md) | Creating, commenting on, filtering or closing GitHub issues - --body-file encoding, mandatory labels and assignee ZiolkowskiJakub, verified premises, FilterIssues/IssueContext/IssueWrite.ps1, blocked_by. |
| [GitHub - Labels.md](GitHub%20-%20Labels.md) | Applying or syncing GitHub labels or choosing an issue's 'ai: *' tier - the 21-label taxonomy, tier criteria, SyncLabelsAllRepos.ps1. |
| [GitHub - Sub-Issues.md](GitHub%20-%20Sub-Issues.md) | Splitting a feature into sub-issues - a tracking issue plus one self-contained sub-issue per repository, sibling order as blocked_by. |
| [GitHub - Workspace Setup.md](GitHub%20-%20Workspace%20Setup.md) | Setting up a machine or changing the folder layout - one folder per owner, SetupWorkspace.ps1, restoring user files, AI-app root files, WIKI_SYNC_PAT. |
| [GitHub - Wiki.md](GitHub%20-%20Wiki.md) | Editing a GitHub wiki page or Home.md - clones under DiGi/wiki, generated API pages never hand-edited, every page linked from Home, SyncWiki.ps1. |

## Maintenance
| File | Read when |
|------|-----------|
| [Maintenance - Scripts.md](Maintenance%20-%20Scripts.md) | Running or writing maintenance scripts (DiGi.Maintenance or a repository's own Scripts) or scripted edits - context scripts first, conf keys, *AllRepos sweeps and the -NoCommit trap, BuildAll order, line endings. |
| [Maintenance - Local Model Server.md](Maintenance%20-%20Local%20Model%20Server.md) | Delegating to a local LM Studio model, drafting one file behind a build gate or sizing a sub-agent task - draft and ledger, client limit under server context, one slot, thinking budget. |
| [Maintenance - AI Guidelines Propagation.md](Maintenance%20-%20AI%20Guidelines%20Propagation.md) | Adding, splitting, renaming or removing an AI Guideline or regenerating .agents/skills - Guidelines.json, checklist-first layout, Evidence files, UpdateAgents.ps1. |
<!-- guidelines:end -->
