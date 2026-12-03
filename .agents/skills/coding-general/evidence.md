# Evidence: Coding - General.md

Incidents, measurements and history behind the rules of [Coding - General.md](../Coding%20-%20General.md), keyed by its
section numbers. Read only when a rule is disputed or being changed; the rule itself lives in the guideline.

## §1.8 `CancellationToken` last, named arguments after a skipped default
DiGi.PostgreSQL `7cd4937` inserted `int maxGroups` before `commandTimeout`, and every positional caller's timeout became
the group cap (`cd88e7a`, #16).

## §1.9 Same-named extension methods bind by `using`
`column.UniqueId()` returns the content hash wherever `DiGi.Core.IO` is not imported — a projection built from hashes
matched no column, and a regressor fitted a full-looking 174-column table of zeros.

## §1.12 Temporary code markers
`TerrainCuttingMaxBuildingCount = 250` said "temporary" in prose only and outlived its cause; correct form:
`TODO [TerrainCuttingCap]: remove once DiGi-Organization/DiGi.Geometry#2 ships the triangulator fix.`

## §1.13 Hand-fixes to generated code
One regeneration of `DiGi.GIS.ML/OrtoBuildingDetectionModel.*.cs` reverted five at once: explicit `Plotly.NET`
`LinearAxis.init` type arguments, `<paramref>` instead of a `<param>` in prose, initialisers for non-nullable members, a
deployment-aware model path resolver, a qualified `Query.UniqueId` (§1.9).

## §1.15 A check that skips absent input fails open
`YOLOEnvironmentResult` probed the weights only `if (!string.IsNullOrWhiteSpace(path_Model))`, so a `null` `ModelPath`
passed the preflight, exported 55 366 images over 4.5 minutes and failed on the first real open (`DiGi.GIS.YOLO.UI#6`).

## §1.16 Options defaults are the contract
`YearBuiltPredictionPipelineOptions.ModelPath` defaulted to `null` (its `<summary>` promised a search that no longer
existed), fatal to every tray run, whose dialog offers no weights control (`DiGi.GIS.PostgreSQL.UI#9`).

## §1.17 Extension receivers box
In `DiGi.Core#5` the issue, the implementation summary and the review draft disagreed about the binding; a 40-line probe
showed the issue right and nothing ambiguous.

## §1.18 Reflection by name
`type.GetMethod(nameof(RuleData))` forbids hiding `RuleData` with `new` — the `DiGi.Typology.Visual` rules had to be
re-parented onto `TypologyFilterRule`.

## §1.3, §1.23, §1.24, §2 Pattern survey of `DiGi.Core`, `DiGi.Geometry`, `DiGi.Analytical` (2026-12-03)
Counted over the library projects (tests excluded) to turn conventions the code already follows into written rules:
- Extension receivers: 655 declared `this T?`, 109 non-nullable (mostly primitives and structs). `throw` appears 37
  times, 7 of them `NotImplementedException` stubs; the rest are BCL contracts (`CopyTo`, `Stream` base constructors,
  `switch` arms) and two `InvalidOperationException`s on states the code treats as impossible.
- Collections: 205 public static methods take `IEnumerable<T>`, 31 take `List<T>`, none `IList<T>`; 157 return
  `List<T>`, none returns `IEnumerable<T>`; `yield return` occurs 4 times, 3 of them in `Cluster` enumerators.
- Suffixes: `_1` 2 316 and `_2` 2 100 occurrences, `_Temp` 1 409; then `_Start`/`_End`, `_Min`/`_Max`, `_X`/`_Y`,
  `_Existing`, `_New`, `_Above`/`_Below`.
- Tolerance: 273 public static methods end with `double tolerance = …Tolerance.X`; one puts optional flags after it
  (`Spatial.Query.Intersect(IPolygonalFace3D?, Segment3D?, double, bool, bool)`); `Core.Query.Round`/`Compare` take it
  required.
- `Try` methods: 58; of the 54 with a one-line signature, 51 assign an `out` parameter as the first statement (38 of
  them `result = …`); the other 3 open with the null guard (2 are the `BuildingModel.TrySplit` overloads, which have no
  `out`).
- Braceless `if` bodies: 5 (`Core.Query.TryParseDouble`, `Core.IO` `Table`, `BoundingBox3D`).
- Behavior classes: solvers in `DiGi.Geometry` (`Core`/`Planar`/`Spatial` `Classes/Solver`) and `DiGi.Analytical`
  (`Classes/Solver`, with `Delegates/` and `Classes/EventArgs/`), updaters in `DiGi.Geometry` and
  `DiGi.Analytical.Building` (`Classes/Updater`); `BuildingModel` exposes 12 `Assign`, 9 `Update`, 9 `Remove` and generic
  `GetX<T>` members returning clones.

## §3 Solution assets
- **`user files/` ships:** 1.17 GB of model variants once rode along on every deploy (`Coding - YOLO.md` §3).
- **Never print a conf:** a `sed -E 's/(Password|pwd)=[^;]*/…/'` written for `Key=value;` matched nothing in a conf shaped
  `PASSWORD="value"` and the password reached the transcript.
- **Build-copied assets:** the overwrite looked like a mysterious revert in `DiGi.GIS.WebAPI.UI#58`; bodyplan `94aa1b6`
  lost its #123 fix.
