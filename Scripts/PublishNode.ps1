<#
.SYNOPSIS
    Publishes DiGi Node self-contained: the tray, the worker and the package of the self-check in one folder.

.DESCRIPTION
    Writes DiGi.Node.UI\publish (git-ignored): win-x64, with the .NET runtime inside, English resources only, not
    trimmed (DiGi.Node D47). The build output DiGi.Node.UI\bin stays framework-dependent: this script builds in a
    temporary folder and never writes there. The libraries referenced by HintPath are taken as they are built, so run
    BuildAll.ps1 first for a release.

    The worker goes first and the tray over it: both bring a WindowsBase.dll, and only the one of the tray is whole.

    The packaging of DiGi.Node#9 starts from this folder, and the facts of DiGi.Node.UI.xUnit that need the shipped
    worker read it. The folder is emptied first.
    Exit codes: 0 published, 1 a step failed.

.PARAMETER Configuration
    Build configuration. Default: Release.

.PARAMETER Properties
    Further MSBuild properties, for example "-p:Build=1". Only PackNode.ps1 -Trial passes some.

.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PublishNode.ps1"
#>
param (
    [string]$Configuration = "Release",
    [string[]]$Properties = @()
)

$ErrorActionPreference = "Stop"

$repository = Join-Path (Resolve-Path "$PSScriptRoot\..\..").Path "DiGi.Node.UI"
$directory = Join-Path $repository "publish"
$temporary = Join-Path ([System.IO.Path]::GetTempPath()) ("digi-node-publish-" + [System.Guid]::NewGuid().ToString("N"))

function Invoke-Publish {
    param([string]$Name, [string[]]$Arguments)

    Write-Host "Publishing $Name" -ForegroundColor Cyan

    # Its own output and intermediate folders: the runtime identifier would otherwise change bin and obj of the repository.
    $project = Join-Path $repository "$Name\$Name.csproj"
    $log = & dotnet $Arguments[0] $project -c $Configuration --artifacts-path "$temporary\$Name" "-p:OutputPath=$temporary\$Name\out\" "-p:DisableDefaultDocumentation=true" "-p:SatelliteResourceLanguages=en" "-p:PublishDocumentationFiles=false" "-p:PublishReferencesDocumentationFiles=false" -m:1 -v q --nologo @Properties $Arguments[1..($Arguments.Length)]
    if ($LASTEXITCODE -ne 0) {
        $log | Select-String -Pattern "error" | Select-Object -Unique -First 20 | ForEach-Object { Write-Host $_ -ForegroundColor Red }
        throw "$Name could not be published."
    }
}

try {
    if (Test-Path $directory) {
        Remove-Item $directory -Recurse -Force
    }

    New-Item -ItemType Directory -Path $directory | Out-Null

    Invoke-Publish "DiGi.Node.Worker" @("publish", "-r", "win-x64", "--self-contained", "-o", $directory)
    Invoke-Publish "DiGi.Node.UI" @("publish", "-r", "win-x64", "--self-contained", "-o", $directory)

    # A package for the worker, not a program: only the assembly itself.
    Invoke-Publish "DiGi.Node.Canary" @("build")
    Copy-Item "$temporary\DiGi.Node.Canary\out\DiGi.Node.Canary.dll" $directory

    foreach ($name in @("DiGi.Node.UI.exe", "DiGi.Node.Worker.exe", "DiGi.Node.Worker.dll", "DiGi.Node.Runtime.dll", "DiGi.Node.Canary.dll", "coreclr.dll", "hostfxr.dll", "PresentationFramework.dll")) {
        if (-not (Test-Path (Join-Path $directory $name))) {
            throw "$name is missing in the published folder."
        }
    }

    $files = Get-ChildItem $directory -Recurse -File
    $runtime = (Get-Content (Join-Path $directory "DiGi.Node.Worker.runtimeconfig.json") -Raw | ConvertFrom-Json).runtimeOptions.includedFrameworks[0].version
    Write-Host ("Published {0} files, {1:N0} MB, .NET {2}: DiGi.Node.UI\publish" -f $files.Count, (($files | Measure-Object Length -Sum).Sum / 1MB), $runtime) -ForegroundColor Green
    exit 0
}
catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
finally {
    if (Test-Path $temporary) {
        Remove-Item $temporary -Recurse -Force -ErrorAction SilentlyContinue
    }
}
