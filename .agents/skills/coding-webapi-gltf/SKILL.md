---
name: coding-webapi-gltf
description: "Use when building a Web API on DiGi.GLTF - IGLTFNodeConverter in WORLD coordinates, batched payloads, gltf-viewer-core.js and the shared web assets (digi-web.css, json-tree.js, gltf-viewer-panels.js) edited only in their owner."
---

# Coding — WebAPI glTF

ASP.NET Core Web APIs on the `DiGi.GLTF` 3D framework (engine `DiGi.GLTF.WebAPI`, consumers `DiGi.GIS.WebAPI.UI` and
`DiGi.WebAPI.UI`) and the shared front-end assets of the web hosts (§4); retired targets in
[Evidence](evidence.md). Scaffold
from `DiGi.WebAPI.GLTF.Template` (`Coding - Project Setup.md` §1).

## Checklist
Read this first; open a section only when its line applies to the change.
- Solution folder under the workspace root; references `DiGi.Core`, `DiGi.Geometry`, `DiGi.GLTF`, `NetTopologySuite`, `SharpGLTF.Toolkit`?
- `DiGi.GLTF.Modify.Register(typeof(Program).Assembly)`; response compression for `model/gltf-binary`?
- New types via `IGLTFNodeConverter` in the consumer, emitting WORLD coordinates?
- `ToSystem_Bytes(scene, batched: true)`?
- `gltf-viewer-core.js` edited only in `DiGi.GLTF.WebAPI`, synced and committed in every consumer?
- Shared front-end assets edited only in their owner (`DiGi.WebAPI` / `DiGi.GLTF.WebAPI` `wwwroot`), copied by
  `CopyDiGiWebAssets` / `CopyGLTFViewerAssets`, the copies committed in every consumer (§4)?
- Marquee selection live in both directions; nothing reads payload normals; `shadowSide` pinned when `side` changes?

**Sections (rules in full, code, traps):** [guideline.md](guideline.md) - before changing code a checklist line covers, read the section it names.
