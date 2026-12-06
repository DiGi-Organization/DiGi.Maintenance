# Evidence: Coding - WebAPI GLTF.md

Incidents, measurements and history behind the rules of [Coding - WebAPI GLTF.md](../Coding%20-%20WebAPI%20GLTF.md), keyed
by its section numbers. Read only when a rule is disputed or being changed; the rule itself lives in the guideline.

## §4 The single-file core copy (retired by DiGi.GIS.WebAPI.UI#99)
Until DiGi.GIS.WebAPI.UI#99 (2026-12-06) gis copied only the engine script, with this target; `CopyGLTFViewerAssets` now
copies the whole `DiGi.GLTF.WebAPI` `wwwroot` (core, panels, CSS) instead:
```xml
<Target Name="CopyGLTFViewerCore" BeforeTargets="Build">
  <Copy SourceFiles="$(ProjectDir)..\..\DiGi.GLTF.WebAPI\DiGi.GLTF.WebAPI\wwwroot\js\gltf-viewer-core.js" DestinationFolder="$(ProjectDir)wwwroot\js\" SkipUnchangedFiles="true" />
</Target>
```
The switch was proven by a pixel regression over 34 gis screenshots: 0 differing pixels on every page except render and
timestamp noise (< 0.02 %) and the Selection Export modal, which moved to `showJsonModal` on purpose.
