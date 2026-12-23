<#
.SYNOPSIS
    Builds a system package of DiGi Node, checks that nothing is missing from it, and packs it. It is not signed yet.

.DESCRIPTION
    1. dotnet publish (Release, win-x64) into a folder of its own. DiGi.Node.Runtime stays out: the worker brings it.
    2. Compares the output with its .deps.json, and runs CheckNodePackage.ps1 on it: DiGi projects reference each other by
       HintPath, which drops NuGet packages, and a missing one would show only as a partial result (DiGi.Node, 06 section 7).
    3. Writes the manifest from NodePackage.json, checks it with the rules of the server and the tray, and packs
       <repository>\packages\<name>-<version>.zip (git-ignored).

    Build the libraries with BuildAll.ps1 first: they are taken as they are built.

    NodePackage.json lies beside the project and holds what the project cannot say: Name, Kind (Step, Task, Library or
    Tool), EntryPoint, Capabilities, Sandbox (Lpac or AppContainer), Parameters (a JSON schema), Execution, Requirements,
    Resources, Limits, and optionally RuntimeApi and SolverVersion. An unknown field is refused. The version is the one of
    the project, and the files and their hashes come from the build.

    A version that is published never changes, so uncommitted changes in the repository of the package are refused.
    Exit codes: 0 packed, 1 a step failed, 2 refused.

.PARAMETER Project
    The project file of the package.

.PARAMETER Trial
    For a try: uncommitted changes are allowed, and the package goes to packages\trial.

.PARAMETER Output
    Another folder for the package.

.EXAMPLE
    pwsh -NoProfile -ExecutionPolicy Bypass -File ".\PublishNodePackage.ps1" -Project "..\..\DiGi.Node.UI\DiGi.Node.Canary\DiGi.Node.Canary.csproj"
#>
param (
    [Parameter(Mandatory = $true)]
    [string]$Project,

    [switch]$Trial,
    [string]$Output = ""
)

$ErrorActionPreference = "Stop"

$root = (Resolve-Path "$PSScriptRoot\..\..").Path
$directory_Node = Join-Path $root "DiGi.Node\bin"
$temporary = Join-Path ([System.IO.Path]::GetTempPath()) "digi-node-package-$([System.Guid]::NewGuid().ToString("N"))"

class RefusedException : System.Exception {
    RefusedException([string]$message) : base($message) { }
}

# The fields of an object of NodePackage.json. A mistyped name would otherwise lose a limit without a word.
function Assert-Fields {
    param($Value, [string]$Name, [string[]]$Fields)

    foreach ($key in @($Value.Keys)) {
        if ($Fields -cnotcontains $key) {
            throw [RefusedException]::new("NodePackage.json: $Name has no field '$key'. It has $($Fields -join ', ').")
        }
    }
}

function Get-MachineRequirement {
    param($Value, [string]$Name)

    if ($null -eq $Value) {
        return $null
    }

    Assert-Fields $Value $Name @("LogicalProcessors", "MemoryMiB", "FreeDiskGiB", "Gpu", "GpuMemoryMiB", "BenchmarkMultiThread", "DownKbps", "AllowOnBattery")
    return [DiGi.Node.Classes.MachineRequirement]::new($Value.LogicalProcessors, $Value.MemoryMiB, $Value.FreeDiskGiB, $Value.Gpu, $Value.GpuMemoryMiB, $Value.BenchmarkMultiThread, $Value.DownKbps, $Value.AllowOnBattery)
}

function Get-EnumValue {
    param([type]$Type, $Value, [string]$Name)

    if ($Value -isnot [string] -or [System.Enum]::GetNames($Type) -cnotcontains $Value -or $Value -ceq "Undefined") {
        throw [RefusedException]::new("NodePackage.json: $Name is one of $(([System.Enum]::GetNames($Type) | Where-Object { $_ -cne 'Undefined' }) -join ', ').")
    }

    return [System.Enum]::Parse($Type, $Value)
}

function Test-Managed {
    param([string]$Path)

    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $peReader = [System.Reflection.PortableExecutable.PEReader]::new($stream)
        try {
            return $peReader.HasMetadata
        }
        catch [System.BadImageFormatException] {
            return $false
        }
        finally {
            $peReader.Dispose()
        }
    }
    finally {
        $stream.Dispose()
    }
}

try {
    if (-not (Test-Path -LiteralPath $Project -PathType Leaf)) {
        throw [RefusedException]::new("There is no project $Project.")
    }

    if ([System.AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -ceq "DiGi.Node" }) {
        throw [RefusedException]::new("This PowerShell has DiGi Node loaded from a run before. Start the script in a new one, as in the example.")
    }

    foreach ($name in @("DiGi.Core", "DiGi.Node")) {
        [void][System.Reflection.Assembly]::LoadFrom((Join-Path $directory_Node "$name.dll"))
    }

    $Project = (Resolve-Path -LiteralPath $Project).ProviderPath
    $directory_Project = Split-Path $Project -Parent
    $path_Description = Join-Path $directory_Project "NodePackage.json"
    if (-not (Test-Path -LiteralPath $path_Description)) {
        throw [RefusedException]::new("There is no NodePackage.json beside the project.")
    }

    # --- The repository ---
    $repository = & git -C $directory_Project rev-parse --show-toplevel 2>$null
    if (-not $Trial) {
        if (-not $repository) {
            throw [RefusedException]::new("The project is in no Git repository.")
        }

        if (& git -C $repository status --porcelain) {
            throw [RefusedException]::new("There are uncommitted changes in $repository. Commit them first, or use -Trial.")
        }
    }

    # The build stamps the time into the assembly. The time of the commit gives the same package again.
    $revision = if ($repository) { & git -C $repository log -1 --format=%cd --date=format-local:%Y%m%d%H%M%S } else { "20000101000000" }

    # --- What the package says about itself ---
    try {
        $description = ConvertFrom-Json ([System.IO.File]::ReadAllText($path_Description)) -AsHashtable
    }
    catch {
        throw [RefusedException]::new("NodePackage.json cannot be read. $($_.Exception.Message)")
    }

    Assert-Fields $description "the package" @("Name", "Kind", "RuntimeApi", "EntryPoint", "Capabilities", "Sandbox", "Parameters", "Execution", "Requirements", "Resources", "Limits", "SolverVersion")
    if ($description.Name -cnotmatch '\A[a-z0-9]+(\.[a-z0-9]+)+\z') {
        throw [RefusedException]::new("NodePackage.json: Name is lower case with dots, such as digi.solar.buildingradiation.")
    }

    $packageKind = Get-EnumValue ([DiGi.Node.Enums.PackageKind]) $description.Kind "Kind"
    $nodeSandboxMode = Get-EnumValue ([DiGi.Node.Enums.NodeSandboxMode]) $description.Sandbox "Sandbox"

    $packageEntryPoint = $null
    if ($description.EntryPoint) {
        Assert-Fields $description.EntryPoint "EntryPoint" @("Assembly", "Type")
        $packageEntryPoint = [DiGi.Node.Classes.PackageEntryPoint]::new($description.EntryPoint.Assembly, $description.EntryPoint.Type)
    }

    foreach ($capability in $description.Capabilities) {
        if (-not [DiGi.Node.Query]::IsCapabilityAllowed($capability, [DiGi.Node.Enums.PackageTrust]::System)) {
            throw [RefusedException]::new("NodePackage.json: the capability '$capability' is unknown or not allowed.")
        }
    }

    $packageExecution = $null
    if ($description.Execution) {
        $fields = @("Idempotent", "Deterministic", "MaxAttempts", "Checkpoints")
        Assert-Fields $description.Execution "Execution" $fields
        if ($description.Execution.Count -ne $fields.Count) {
            throw [RefusedException]::new("NodePackage.json: Execution needs all of $($fields -join ', ').")
        }

        $packageExecution = [DiGi.Node.Classes.PackageExecution]::new($description.Execution.Idempotent, $description.Execution.Deterministic, $description.Execution.MaxAttempts, $description.Execution.Checkpoints)
    }

    $packageRequirements = $null
    if ($description.Requirements) {
        Assert-Fields $description.Requirements "Requirements" @("Minimum", "Recommended")
        $packageRequirements = [DiGi.Node.Classes.PackageRequirements]::new((Get-MachineRequirement $description.Requirements.Minimum "Minimum"), (Get-MachineRequirement $description.Requirements.Recommended "Recommended"))
    }

    $packageResources = $null
    if ($description.Resources) {
        Assert-Fields $description.Resources "Resources" @("MinThreads", "PreferredThreads", "Processes")
        $packageResources = [DiGi.Node.Classes.PackageResources]::new($description.Resources.MinThreads, $description.Resources.PreferredThreads, $description.Resources.Processes)
    }

    $packageLimits = $null
    if ($description.Limits) {
        Assert-Fields $description.Limits "Limits" @("WallClockMinutes", "MemoryMiB", "MemoryMaxMiB", "OutputMiB")
        $packageLimits = [DiGi.Node.Classes.PackageLimits]::new($description.Limits.WallClockMinutes, $description.Limits.MemoryMiB, $description.Limits.MemoryMaxMiB, $description.Limits.OutputMiB)
    }

    # --- Build ---
    $properties = & dotnet msbuild $Project -getProperty:TargetFramework -getProperty:Version -getProperty:AssemblyName -p:Configuration=Release
    if ($LASTEXITCODE -ne 0) {
        throw "The project cannot be read. $properties"
    }

    $properties = ($properties | Out-String | ConvertFrom-Json).Properties
    if ($properties.TargetFramework -cne "net10.0") {
        throw [RefusedException]::new("The project targets '$($properties.TargetFramework)'. A package targets net10.0.")
    }

    $version = $properties.Version
    if ($version -notmatch '\A\d+\.\d+\.\d+\z') {
        throw [RefusedException]::new("The version of the project, '$version', is not x.y.z.")
    }

    Write-Host "Building $($description.Name) $version" -ForegroundColor Cyan
    $directory_Publish = "$temporary\publish"
    $log = & dotnet publish $Project -c Release -r win-x64 --no-self-contained -o $directory_Publish --artifacts-path "$temporary\build" "-p:OutputPath=$temporary\build\out\" "-p:DisableDefaultDocumentation=true" "-p:Revision=$revision" "-p:DebugType=none" "-p:SatelliteResourceLanguages=en" "-p:PublishDocumentationFiles=false" "-p:PublishReferencesDocumentationFiles=false" -m:1 -v q --nologo
    if ($LASTEXITCODE -ne 0) {
        $log | Select-String -Pattern "error" | Select-Object -Unique -First 20 | ForEach-Object { Write-Host $_ -ForegroundColor Red }
        throw "The project could not be published."
    }

    # --- The files, laid out as in the package ---
    $path_Dependencies = Join-Path $directory_Publish "$($properties.AssemblyName).deps.json"
    if (-not (Test-Path -LiteralPath $path_Dependencies)) {
        throw [RefusedException]::new("The build made no $($properties.AssemblyName).deps.json, so its dependencies cannot be checked.")
    }

    $files = @(Get-ChildItem -LiteralPath $directory_Publish -Recurse -File)
    foreach ($library in (ConvertFrom-Json ([System.IO.File]::ReadAllText($path_Dependencies)) -AsHashtable).targets.Values.Values) {
        foreach ($asset in @(@($library.runtime.Keys) + @($library.native.Keys) | Where-Object { $_ })) {
            if ($files.Name -notcontains (Split-Path $asset -Leaf)) {
                throw [RefusedException]::new("$(Split-Path $asset -Leaf) is in the .deps.json and not in the output of the build.")
            }
        }
    }

    $directory_Package = "$temporary\package"
    foreach ($file in $files) {
        $relativePath = $file.FullName.Substring($directory_Publish.Length + 1)
        if ($file.Name -match '\.(pdb|xml|deps\.json)\z' -or $relativePath -ieq "DiGi.Node.Runtime.dll") {
            continue
        }

        if ($file.Extension -ieq ".dll") {
            $relativePath = if (Test-Managed $file.FullName) { "lib\$relativePath" } else { "runtimes\win-x64\native\$($file.Name)" }
        }
        else {
            # The worker hands a package its libraries only, so nothing could open this file.
            throw [RefusedException]::new("$relativePath is no library. A package cannot open other files; embed it as a resource, or make it an input.")
        }

        $path = Join-Path $directory_Package $relativePath
        New-Item -ItemType Directory -Path (Split-Path $path -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $file.FullName -Destination $path
    }

    $arguments = @("-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", (Join-Path $PSScriptRoot "CheckNodePackage.ps1"), "-Directory", $directory_Package, "-RuntimePath", (Join-Path $directory_Node "DiGi.Node.Runtime.dll"))
    if ($packageEntryPoint) {
        $arguments += @("-EntryAssembly", $description.EntryPoint.Assembly, "-EntryType", $description.EntryPoint.Type)
    }

    & ([System.Environment]::ProcessPath) @arguments
    if ($LASTEXITCODE -eq 2) {
        throw [RefusedException]::new("The package is not complete.")
    }
    elseif ($LASTEXITCODE -ne 0) {
        throw "The closure check did not run."
    }

    # --- The manifest ---
    $packageFiles = [System.Collections.Generic.List[DiGi.Node.Classes.PackageFile]]::new()
    $relativePaths = [string[]]@(Get-ChildItem -LiteralPath $directory_Package -Recurse -File | ForEach-Object { $_.FullName.Substring($directory_Package.Length + 1).Replace("\", "/") })
    [System.Array]::Sort($relativePaths, [System.StringComparer]::Ordinal)
    foreach ($relativePath in $relativePaths) {
        $path = Join-Path $directory_Package $relativePath
        $packageFiles.Add([DiGi.Node.Classes.PackageFile]::new($relativePath, (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant(), (Get-Item -LiteralPath $path).Length))
    }

    $parametersJson = if ($description.Parameters) { [System.Text.Json.Nodes.JsonNode]::Parse([System.IO.File]::ReadAllText($path_Description))["Parameters"].ToJsonString() } else { $null }
    $runtimeApi = if ($null -ne $description.RuntimeApi) { $description.RuntimeApi } else { 1 }
    $packageManifest = [DiGi.Node.Classes.PackageManifest]::new($description.Name, $version, [DiGi.Node.Enums.PackageTrust]::System, $packageKind, $runtimeApi, "net10.0", [string[]]@("Microsoft.NETCore.App"), $packageEntryPoint, [string[]]@($description.Capabilities | Where-Object { $_ }), $nodeSandboxMode, $parametersJson, $packageFiles, $packageExecution, $packageRequirements, $packageResources, $packageLimits, $description.SolverVersion)

    $bytes = [DiGi.Node.Convert]::ToSystem_Bytes($packageManifest)
    if ($null -eq $bytes) {
        throw [RefusedException]::new("The manifest has a value that cannot be signed, such as a number with decimals.")
    }

    $message = [DiGi.Node.Query]::RejectionMessage($packageManifest)
    if ($message) {
        throw [RefusedException]::new("The server would refuse the manifest: $message.")
    }

    # --- The package: fixed order and time, so the same input gives the same file ---
    $name_Package = "$($description.Name)-$version.zip"
    $path_New = Join-Path $temporary $name_Package
    $archive = [System.IO.Compression.ZipFile]::Open($path_New, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($relativePath in @("manifest.json") + $relativePaths) {
            $entry = $archive.CreateEntry($relativePath, [System.IO.Compression.CompressionLevel]::Optimal)
            $entry.LastWriteTime = [System.DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [System.TimeSpan]::Zero)
            $content = if ($relativePath -ceq "manifest.json") { $bytes } else { [System.IO.File]::ReadAllBytes((Join-Path $directory_Package $relativePath)) }
            $stream = $entry.Open()
            try {
                $stream.Write($content, 0, $content.Length)
            }
            finally {
                $stream.Dispose()
            }
        }
    }
    finally {
        $archive.Dispose()
    }

    $size = (Get-Item -LiteralPath $path_New).Length
    if ($size -gt [DiGi.Node.Constants.Limit]::SystemPackageBytes) {
        throw [RefusedException]::new(("The package has {0:N1} MiB, more than the {1:N0} allowed." -f ($size / 1MB), ([DiGi.Node.Constants.Limit]::SystemPackageBytes / 1MB)))
    }

    $stream = [System.IO.File]::OpenRead($path_New)
    try {
        $message = [DiGi.Node.Query]::RejectionMessage($packageManifest, $bytes, $stream)
    }
    finally {
        $stream.Dispose()
    }

    if ($message) {
        throw "The package is damaged: $message."
    }

    if (-not $Output) {
        $Output = Join-Path $(if ($repository) { $repository } else { $directory_Project }) $(if ($Trial) { "packages\trial" } else { "packages" })
    }

    New-Item -ItemType Directory -Path $Output -Force | Out-Null
    $path_Package = Join-Path (Resolve-Path -LiteralPath $Output).ProviderPath $name_Package
    $sha256 = (Get-FileHash -LiteralPath $path_New -Algorithm SHA256).Hash.ToLowerInvariant()
    if ((Test-Path -LiteralPath $path_Package) -and (Get-FileHash -LiteralPath $path_Package -Algorithm SHA256).Hash -ne $sha256) {
        Write-Host "  It differs from the $name_Package that was there. If that one is published, raise the version." -ForegroundColor Yellow
    }

    Move-Item -LiteralPath $path_New -Destination $path_Package -Force
    Write-Host ("Packed {0} files, {1:N2} MiB: {2}" -f $relativePaths.Count, ($size / 1MB), $path_Package) -ForegroundColor Green
    Write-Host "SHA-256 $sha256"
    exit 0
}
catch [RefusedException] {
    Write-Host "Not packed. $($_.Exception.Message)" -ForegroundColor Red
    exit 2
}
catch {
    Write-Host "Not packed. $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    Remove-Item $temporary -Recurse -Force -ErrorAction SilentlyContinue
}
