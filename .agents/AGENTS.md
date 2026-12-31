# AI General Rules & Priorities

**Relative paths only** in every markdown file (guidelines, READMEs, CLAUDE.md, …) — never `C:\Users\...`.

## Priorities (unless the prompt says otherwise)
1. **Quality & guideline adherence:** correctness, architecture, explicit typing, English-only code — never compromised.
2. **Token efficiency:** no filler; output only what was asked; read only the guideline the task needs.
3. **Speed:** sacrificed for quality and reasoning.

Always:
- **Repository guidelines:** for every repository in scope also open `<Repository>/documentation/AI Guidelines/README.md`
  when it exists; its rules apply in addition to the skills below. Its own scripts: `<Repository>/Scripts/README.md`.
- The C# codebase is many **separate** projects, not one solution.
- **API docs before source:** `documentation/API/<AssemblyName>/<Namespace>.md` holds every public signature and
  `<summary>` (rebuild to refresh); look a member up with `GetApi.ps1`, never read a page whole; open `.cs` only to edit
  it or read internal logic.
- **Scripts before reading** (`DiGi.Maintenance/Scripts`): `StatusAllRepos.ps1`, `GetApi.ps1`, `TestSummary.ps1` (builds
  the library, failures only), `BuildAll.ps1 -Summary`, `CheckGuidelineRules.ps1 -Changed`; workflow skills `digi-verify`,
  `digi-status`, `digi-api`, `digi-issue`, `digi-guideline-change`.
- **Local model first** for one-file xUnit facts, XML docs and pattern code when LM Studio has the model loaded:
  `LocalModelServer.ps1 draft` (build/facts/rule gate) and a `ledger` verdict (`maintenance-local-model-server` §8).

## Skills — load the one matching the task (`skills/<name>/SKILL.md`)
A skill opens with its **Checklist**; read only the `guideline.md` section a line names (incidents: `evidence.md`).

<!-- guidelines:begin -->
### Coding
- **coding-general:** Use when writing or editing any C# - no var, naming, parameter lines, CancellationToken last, Query/Modify/Create/Convert, cheap constructors, null-tolerant API, enums, constants, logging, TODO [Marker].
- **coding-serialization:** Use when creating or changing a SerializableObject or *Options type, or debugging a JSON round trip - three constructors, [JsonInclude] fields, Clone overrides, SerializationCheck plus copy facts.
- **coding-host-dependencies:** Use when adding a NuGet package, or a host throws FileNotFoundException, returns a partial result or hits CS0012/CS0246 - HintPath drops transitive packages, stale deps.json.
- **coding-project-setup:** Use when creating a project or repository from templates/ or changing build configuration - Directory.Build.props, analyzers, .editorconfig overrides only under [*.cs].
- **coding-automatic-tests:** Use when writing xUnit facts - fixtures in DiGi.Test/files, build the library before dotnet test, Short/Medium/Long attributes, reproduce-first, *_Test.conf databases.
- **coding-performance:** Use when optimizing or measuring code - no caching unless allowed, isolated warmed-up benchmark facts, A/B on the intended binary, parity tests, wiki Benchmark.md.
- **coding-references:** Use when comparing, matching or keying an IReference/IUniqueReference - == on interfaces compares instances; use Core.Query.Equals.
- **coding-geometry:** Use when orienting, closing, triangulating, hashing or sweeping DiGi.Geometry/DiGi.Solar geometry - SunDirection points away from the sun, Vector3D.Unit never null, IsClosed not monotonic.
- **coding-grasshopper:** Use when writing a Grasshopper/Rhino component (DiGi.*.Rhino) - fixed ComponentGuid, name-based parameter lookup, Goo/Param pairs, .gha setup.
- **coding-background-tasks:** Use when writing a tray background task (DiGi.GIS.PostgreSQL.UI) - ReportableBackgroundTask<long>, Error log before return false, UI<Task> dialogs on a copy, registration.
- **coding-wpf-deferred-loading:** Use when a WPF window needs slow data, or its layout must be checked without the host - open at once, background read, cancel on Closed, STA facts, off-screen render.
- **coding-yolo:** Use when working on the YOLO Year Built detector - model.pt SHA-256, training data and scratch outside the workspace, allowlisted runner deploy.
- **coding-laya:** Use when working on the Laya decision model - DirectorySHA256 checkpoint identity, fine-tune and calibrate, LAYA_MODELS_DIRECTORY, DiGi.Laya/Scripts/DeployLaya.ps1, host venv.
- **coding-webapi-gltf:** Use when building a Web API on DiGi.GLTF - IGLTFNodeConverter in WORLD coordinates, batched payloads, gltf-viewer-core.js and the shared web assets (digi-web.css, json-tree.js, gltf-viewer-panels.js) edited only in their owner.
- **coding-webapi-contracts:** Use when changing a WebAPI route, parameter, controller or extension, or writing its HTTP client - silent renames, omitted parameters, failure statuses, Content(...) not Ok(x).
- **coding-webapi-simple-authorization:** Use when implementing or auditing API-key tiered WebAPI authorization - deny by default, key header, constant-time compare, fail-closed factory, host auth pipeline.
- **coding-webapi-access-tokens:** Use when accepting or using a personal access token (digi_pat_) - opt-in per route and scope, hash-only storage, Settings page copy fallback, never print, create or put one in a URL.
- **coding-web-sessions:** Use when a web page or site needs a signed-in visitor, or a page script saves something - RequireSessionAsync not the cookie, no-store, one ended-session notice, unsaved work kept, return after sleep.
- **coding-ui-styles:** Use when adding or changing a message, banner, warning or details pane in a DiGi web page or the DiGi Node tray - blue informs, amber warns (waiting included), red only for errors and failures.
- **coding-settings-pages:** Use when adding or renaming a tab of a settings page (Account/Integrations/Nodes) or writing a link to one - a sub-tab's hash is its label kebab-cased (#ai-models, #access-tokens) and its panel's id; internal hooks stay namespaced.
- **coding-ai-assistant:** Use when building or extending the AI Assistant (DiGi.Harness tools, browser client tools, generated code, users' own models) - the model is no security boundary, access is set per account (off by default), host-only sign-in cookie, sandbox only.
- **coding-deployed-webapi:** Use when checking a change against api.digiproject.uk or deciding which server runs what - per-prefix Swagger, build lag, cold-partition timeouts, log locations; manual curl only.
- **coding-browser-testing:** Use when verifying front-end behaviour or rendered output in a real browser - Playwright, phone layouts, screenshot statistics; host shell only.
- **coding-gis-administrative-data:** Use when touching administrative_areal_2d, building_2d or anything keyed by a county code or id - a code is not a key (406 parts, 380 counties), fallbackByReference, Subdivision layer.
- **coding-postgresql:** Use when writing Npgsql/PostgreSQL code - NULLS NOT DISTINCT keys, batching, forwarded timeouts and tokens, partition pruning, whitelisted identifiers, *_Test.conf databases.
- **coding-postgresql-distributed-queue-processing:** Use when designing or maintaining a PostgreSQL claim/acknowledge update queue - SKIP LOCKED, attempts and poison rows, lease vs batch time, observation vs coverage.
- **coding-xml-documentation:** Use when reading a public API (documentation/API before .cs) or writing XML doc comments - every public member, params in signature order, one summary.

### GitHub
- **github-branches-and-commits:** Use before the first edit and every commit - commit on the active version branch (no branch, worktree or PR unless asked), pre-commit sweep, push and release only when asked.
- **github-issues:** Use when creating, commenting on, filtering or closing GitHub issues - --body-file encoding, mandatory labels and assignee ZiolkowskiJakub, verified premises, FilterIssues/IssueContext/IssueWrite.ps1, blocked_by.
- **github-labels:** Use when applying or syncing GitHub labels or choosing an issue's 'ai: *' tier - the 21-label taxonomy, tier criteria, SyncLabelsAllRepos.ps1.
- **github-sub-issues:** Use when splitting a feature into sub-issues - a tracking issue plus one self-contained sub-issue per repository, sibling order as blocked_by.
- **github-workspace-setup:** Use when setting up a machine or changing the folder layout - one folder per owner, SetupWorkspace.ps1, restoring user files, AI-app root files, WIKI_SYNC_PAT.
- **github-wiki:** Use when editing a GitHub wiki page or Home.md - clones under DiGi/wiki, generated API pages never hand-edited, every page linked from Home, SyncWiki.ps1.

### Maintenance
- **maintenance-scripts:** Use when running or writing maintenance scripts (DiGi.Maintenance or a repository's own Scripts) or scripted edits - context scripts first, conf keys, *AllRepos sweeps and the -NoCommit trap, BuildAll order, line endings.
- **maintenance-local-model-server:** Use when delegating to a local LM Studio model, drafting one file behind a build gate or sizing a sub-agent task - draft and ledger, client limit under server context, one slot, thinking budget.
- **maintenance-ai-guidelines-propagation:** Use when adding, splitting, renaming or removing an AI Guideline or regenerating .agents/skills - Guidelines.json, checklist-first layout, Evidence files, UpdateAgents.ps1.
<!-- guidelines:end -->
