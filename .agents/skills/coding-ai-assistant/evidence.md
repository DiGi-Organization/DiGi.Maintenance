# Evidence: Coding - AI Assistant.md

Incidents, measurements and history behind the rules of [Coding - AI Assistant.md](../Coding%20-%20AI%20Assistant.md),
keyed by its section numbers. Read this only when a rule is disputed or being changed; the rule itself lives in the guideline.

## Review of the planned assistant work (2026-12-14)
The three issues were read against the 0.8.0 branches of DiGi.Harness, DiGi.Harness.WebAPI, DiGi.GIS.WebAPI.UI,
DiGi.GLTF.WebAPI and DiGi.WebAPI.UI:
- DiGi.GIS.WebAPI.UI#98: scripted DiGi objects (parked), with the plan review comment of 2026-11-30.
- DiGi.Harness.WebAPI#3: browser-side client tools.
- DiGi.WebAPI.UI#5: the 3D View agent (parked).

Paths are workspace-relative.

### Premises that hold
| Claim | Where it is confirmed |
|---|---|
| Tool calls of one step run in parallel | `DiGi.Harness/DiGi.Harness/Modify/RunTurnAsync.cs` L166 `Task.WhenAll` |
| `ToolCallStartedEvent` is emitted before the tool runs | `RunTurnAsync.cs` L228, before `tool.InvokeAsync` |
| The provider sees only id, text and `IsError` of a tool result | `DiGi.Harness/DiGi.Harness/Convert/ToAnthropic/JsonObject.cs` L99–104 |
| `ToolCallCompletedEvent` has 7 constructor parameters (an 8th trips `DIGI0001`) | `Classes/Events/ToolCallCompletedEvent.cs` L39 |
| `SystemPromptAsync` is per host, cached, and receives no user | `DiGi.Harness.WebAPI/DiGi.Harness.WebAPI/Interfaces/IHarnessHost.cs`; `GISHarnessHost.DocumentAsync` |
| `ToolsAsync` receives no session (#98 G1) | `HarnessChatController.cs` L343 |
| `VisibleHarnessEvent` passes any event it does not know | `Query/VisibleHarnessEvent.cs`, `default:` branch |
| Script inputs are substituted with `CurrentCulture`, and messages are read in `CurrentUICulture` (#98 G6) | `DiGi.Scripting/DiGi.Scripting.CSharp/Classes/Script.cs` L129, L156 |
| `call_endpoint` acts as the user | `CallEndpointTool.cs` L117–119: the user's token as `Bearer`, fixed base URI, host, port and prefix checked after building |
| The chat widget renders no HTML or images, and only http(s) links | `harness-chat-core.js` header comment, `createLink` L84–104 |
| The edit framework's `runTool` returns `{ ok, result }` or `{ ok: false, error }` and validates input; unknown ids fail | `DiGi.GLTF.WebAPI/DiGi.GLTF.WebAPI/wwwroot/js/gltf-edit-core.js` L1341–1380; `gltf-edit-commands.js` `requireObjects` |
| No agent tool replaces the whole document | No command with a `toolName` calls `setView3D`, so the undo history is never cleared by the agent |

### Findings (each one became a rule)
| § | Finding | Evidence |
|---|---|---|
| 3.2 | `IsAllowed` treats an empty `AllowedUserIds` as "everyone". #98 omission 1 specifies "empty = nobody" for the scripting config: the same key name with the opposite meaning | `DiGi.Harness/DiGi.Harness/Query/IsAllowed.cs` L21 |
| 3.4 | `digi_user_token` has no `Domain`, so it is a host-only cookie of gis.digiproject.uk. DiGi.WebAPI.UI has no sign-in, cookie handling or authentication in `Program.cs`. #5 asks to "verify first"; the answer is that a login for that host has to be built | `DiGi.GIS.WebAPI.UI/DiGi.GIS.WebAPI.UI/Create/UserTokenCookieOptions.cs`; `DiGi.WebAPI.UI/DiGi.WebAPI.UI/Program.cs` |
| 5.1 | #3 lets the page declare `{ name, description, input_schema }`. The host filters by name only, so the client's description text reaches the model's tool list | DiGi.Harness.WebAPI#3 §1 |
| 5.2 | `ITool.InvokeAsync` gets no event emitter. Reusing `ToolCallStartedEvent` races, because it is emitted before the pending call could be registered. The controller's `WriteAsync` has its own write lock, so a `ClientTool` built with it is safe | `RunTurnAsync.cs` L228; `HarnessChatController.cs` L364 |
| 5.3 | `MessageAsync` holds `chatSession.SemaphoreSlim` for the whole turn | `HarnessChatController.cs` L334 |
| 5.4 | `SemaphoreSlim` documents no FIFO order, so events of parallel calls can reach the page out of model order. #3's page queue also starts every 120 s timer at once, so a call queued behind slow booleans can time out unrun | `RunTurnAsync.cs` `EmitAsync` |
| 5.5 | `ChatSessionStore.Add` evicts the oldest sessions with `TryRemove` and does not check for a running turn. `Remove` (DELETE) does not either. Only `RemoveExpired` skips running sessions. Nothing would ever complete a pending call on a removed session | `Modify/Add.cs` L36; `Modify/Remove.cs`; `Modify/RemoveExpired.cs` |
| 5.6 | #5 passes `window.digiEdit.runTool` unbound. `runTool` reads `this.registry`, and a refusal comes back as `{ ok: false }`, which #3's widget would post as a success, because it sets `IsError` only when `run` throws | `gltf-edit-core.js` L1341–1349; DiGi.WebAPI.UI#5 Scope |
| 5.7 | With no `objectIds`, `select_objects` selects every object, and `delete_objects` uses the selection. `undo` reaches the user's own commits. `export_view3d` returns the whole document | `gltf-edit-commands.js` L529–545, L570, L671, L683 |
| 5.8 | `runTool` calls `runner.cancel(true)`, abandoning the user's interactive command | `gltf-edit-core.js` L1349 |
| 6.6 | `RunTurnAsync` rebuilds the result after truncation, so any extra payload is lost. #98 G1's "no interface change" also needs this line changed | `RunTurnAsync.cs` L269 `new(toolUseContent.Id, text, toolResultContent.IsError)` |
| 8 | No per-user turn rate or token budget exists. The only bounds are sessions per user, the message length and `MaxToolIterations` per turn | `HarnessChatController.MessageAsync`; `Constants/Default.cs` |
| 8 | The View3D edit endpoints answer 503 at once while the shared gate is held, and a model tends to retry at once | `DiGi.WebAPI.UI/DiGi.WebAPI.UI/Controllers/View3DEditController.cs` L82–84, L154–156 |

### Sign-in for digi.digiproject.uk (DiGi.WebAPI.UI#6, 2026-12-14)
§3.4 used to read "Today that host has no sign-in at all". The relay was moved out of DiGi.GIS.WebAPI.UI (its
`UserController`, `Create.UserTokenCookieOptions`, `UserLoginParameter`, `Query.TokenString`, the `User*Uri` constants
and `user.js`) into the new repository DiGi.User.WebAPI.UI, and both hosts reference it.
| § | Finding | Evidence |
|---|---|---|
| 3.5 | The GIS `RefreshAsync` and `LogoutAsync` had no body and no `[Consumes]`, so a cross-site form POST reached them. With `[Consumes("application/json")]` added, a POST with no `Content-Type` still reached `LoginAsync` (answered 401 from the empty body instead of 415). The JSON-only fact failed until `HasJsonContentType()` was checked in every POST action | `DiGi.User.WebAPI.UI/DiGi.User.WebAPI.UI/Classes/Controller/UserController.cs`; `DiGi.Test/DiGi.User.WebAPI.UI.xUnit/Facts/UserController_JsonOnly.cs` |
| 3.4 | The GIS resolver read the session by itself and swallowed every exception, so a requested cancellation read as "not signed in". `Query.UserEmailAsync` rethrows it; a pre-cancelled token was not observed by the stub handler until the request path called `ThrowIfCancellationRequested()` | `DiGi.User.WebAPI.UI/DiGi.User.WebAPI.UI/Query/UserServiceResponseAsync.cs`; `DiGi.Test/DiGi.GIS.WebAPI.UI.xUnit/Facts/GISHarnessHost.cs` |

### Not re-verified
The #98 claims about the sandbox (AppContainer under the IIS app-pool identity, ACL loss in `SyncDirectory.ps1`, worker
memory) are untested by design: they are Phase 0 of #98 and need the production web server (#98 R19).

## Rules retired by users' own models (2026-12-23, DiGi-Organization/DiGi.Maintenance#26)
Replaced, not disputed: DiGi.Harness.WebAPI#5 and DiGi.GIS.WebAPI.UI#106 changed the code these described.
| § | Retired rule |
|---|---|
| 3.2 | "**`IsAllowed` trap:** `Harness.json` with an empty or missing `AllowedUserIds` allows **every signed-in user**. A new host ships `Harness.json` with an explicit list, and opens it to everyone only by decision." |
| 8 | "Turns and tokens per user: **Missing today**. Add a per-user turn rate and a daily token budget before opening a host beyond an explicit allowlist." |
| 9 | "A capability that sends new kinds of data has a provider allowlist in its config (#98 omission 6). The panel shows one disclosure line naming the provider." (D120) |
| 11 | DiGi.WebAPI.UI#5: "Add an explicit `AllowedUserIds` and a per-user budget (§3.2, §8)." |
