<#
.SYNOPSIS
    Packs a release of DiGi Node: installer, full package, delta package and feed. It is not signed yet.

.DESCRIPTION
    Runs PublishNode.ps1 and gives the folder to vpk (the version pinned in .config\dotnet-tools.json). The result is
    DiGi.Node.UI\releases\stable (git-ignored). Keep that folder: the next delta is made from the package in it.
    SignNodeRelease.ps1 comes next. Nothing is uploaded.

    The version is the one of DiGi.Node.UI\Directory.Build.props. Refused are a version that is not higher than the
    newest in the folder, uncommitted changes in DiGi.Node or DiGi.Node.UI, a missing dependency, and a .NET inside that
    is not the newest 10.0.x (DiGi.Node D47, D91): Windows does not patch it, only a release does.

    Build everything with BuildAll.ps1 first: libraries are taken as they are built.
    Exit codes: 0 packed, 1 a step failed, 2 refused.

.PARAMETER Trial
    Packs a trial instead: its own package id DiGi.Node.Trial in releases\trial, trusting only the key of -TrialKey,
    with a data folder, registry values and node keys of its own, so it can be installed beside the real one.
    SignNodeRelease.ps1 never signs it as a release. The checks for uncommitted changes and the newest .NET are left out.

.PARAMETER Version
    The version of a trial, as x.y.z.

.PARAMETER TrialKey
    The public half of a trial key, as NewNodeReleaseKey.ps1 prints it: trial-<name>|<public key>.

.PARAMETER TrialFeed
    Where the trial looks for updates, http://localhost:<port>/. Serve releases\trial there.

.PARAMETER TrialServer
    The development server the trial talks to: http://localhost:<port>/, or http://<address>:<port>/ with a private IPv4
    address (10.x, 172.16-31.x, 192.168.x) for a laptop or a virtual machine. The connection is not encrypted, so use a
    test database and a network you trust. Without it the trial talks to the real server. A release never has this address.

.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PackNode.ps1"
#>
param (
    [switch]$Trial,
    [string]$Version,
    [string]$TrialKey,
    [string]$TrialFeed = "http://localhost:5199/",
    [string]$TrialServer
)

$ErrorActionPreference = "Stop"

$root = (Resolve-Path "$PSScriptRoot\..\..").Path
$repository = Join-Path $root "DiGi.Node.UI"
$packageId = if ($Trial) { "DiGi.Node.Trial" } else { "DiGi.Node" }
$directory = Join-Path $repository $(if ($Trial) { "releases\trial" } else { "releases\stable" })
$directory_Publish = Join-Path $repository "publish"

function Stop-Refused {
    param([string]$Message)

    Write-Host $Message -ForegroundColor Red
    exit 2
}

$properties = @()
if ($Trial) {
    if ($Version -notmatch '\A(\d+)\.(\d+)\.(\d+)\z') {
        Stop-Refused "A trial needs -Version x.y.z."
    }

    $properties = @("-p:Major=$($Matches[1])", "-p:Minor=$($Matches[2])", "-p:Build=$($Matches[3])")
    if ($TrialKey -cnotmatch '\Atrial-[a-z0-9-]+\|[A-Za-z0-9+/=]+\z') {
        Stop-Refused "A trial needs -TrialKey trial-<name>|<public key>."
    }

    # A trial never looks for updates anywhere but on this computer.
    if ($TrialFeed -cnotmatch '\Ahttp://localhost:\d{1,5}/\z') {
        Stop-Refused "The feed of a trial is http://localhost:<port>/."
    }

    # Never another public server: what a trial sends is not encrypted.
    if ($TrialServer) {
        $address = $null
        $isAddress = $TrialServer -cmatch '\Ahttp://(localhost|(?:\d{1,3}\.){3}\d{1,3}):\d{1,5}/\z'
        $isPrivate = $isAddress -and ($Matches[1] -ceq "localhost" -or ([System.Net.IPAddress]::TryParse($Matches[1], [ref]$address) -and $address.ToString() -ceq $Matches[1] -and $Matches[1] -match '\A(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)'))
        if (-not $isPrivate -or -not [System.Uri]::IsWellFormedUriString($TrialServer, [System.UriKind]::Absolute)) {
            Stop-Refused "The server of a trial is http://localhost:<port>/ or http://<private IPv4 address>:<port>/."
        }
    }

    $properties += "-p:NodeTrialKey=$TrialKey"
    $properties += "-p:NodeTrialFeed=$TrialFeed"
    if ($TrialServer) {
        $properties += "-p:NodeTrialServer=$TrialServer"
    }
}
else {
    if ($Version -or $TrialKey -or $TrialServer) {
        Stop-Refused "-Version, -TrialKey and -TrialServer are only for -Trial. The version of a release is the one of Directory.Build.props."
    }

    [xml]$props = Get-Content (Join-Path $repository "Directory.Build.props") -Raw
    $group = $props.Project.PropertyGroup | Where-Object { $_.Major } | Select-Object -First 1
    $Version = "$($group.Major).$($group.Minor).$($group.Build)"

    foreach ($name in @("DiGi.Node", "DiGi.Node.UI")) {
        $status = & git -C (Join-Path $root $name) status --porcelain
        if ($LASTEXITCODE -ne 0 -or $status) {
            Stop-Refused "$name has uncommitted changes. A release is made from what is committed."
        }
    }
}

$versions = @(Get-ChildItem $directory -Filter "$packageId-*-stable-full.nupkg" -ErrorAction SilentlyContinue | ForEach-Object { [version]($_.Name -replace "^$([regex]::Escape($packageId))-(.+)-stable-full\.nupkg$", '$1') } | Sort-Object)
if ($versions.Count -gt 0 -and [version]$Version -le $versions[-1]) {
    Stop-Refused "Version $Version is not higher than $($versions[-1]), the newest one in $directory."
}

try {
    & "$PSScriptRoot\PublishNode.ps1" -Properties $properties
    if ($LASTEXITCODE -ne 0) {
        throw "DiGi Node could not be published."
    }

    $runtime = (Get-Content (Join-Path $directory_Publish "DiGi.Node.UI.runtimeconfig.json") -Raw | ConvertFrom-Json).runtimeOptions.includedFrameworks[0].version
    if (-not $Trial) {
        $runtime_Latest = (Invoke-RestMethod "https://builds.dotnet.microsoft.com/dotnet/release-metadata/10.0/releases.json" -TimeoutSec 30)."latest-runtime"
        if ($runtime -ne $runtime_Latest) {
            throw ".NET $runtime is inside, the newest is $runtime_Latest. Install the newest .NET 10 SDK first."
        }

        foreach ($unit in @("DiGi.Node.UI", "DiGi.Node.Worker")) {
            & "$PSScriptRoot\CheckHostDependencies.ps1" -Unit $unit -FailOnMissing
            if ($LASTEXITCODE -ne 0) {
                throw "$unit misses a dependency."
            }
        }
    }

    New-Item -ItemType Directory -Path $directory -Force | Out-Null

    Push-Location (Split-Path $PSScriptRoot)
    try {
        & dotnet tool restore -v q
        if ($LASTEXITCODE -ne 0) {
            throw "vpk could not be restored."
        }

        # Build 22000 is the first Windows 11. vpk 1.2.161 writes it down, but its installer does not compare it yet (DiGi.Node D148).
        & dotnet vpk pack --packId $packageId --packVersion $Version --packDir $directory_Publish --mainExe "DiGi.Node.UI.exe" --packTitle $(if ($Trial) { "DiGi Node Trial" } else { "DiGi Node" }) --packAuthors "DiGi" --icon (Join-Path $repository "DiGi.Node.UI\Resources\DiGi.Node.ico") --channel stable --runtime "win10.0.22000-x64" --shortcuts StartMenuRoot --aumid "$packageId.UI" --noPortable --outputDir $directory
        if ($LASTEXITCODE -ne 0) {
            throw "vpk could not pack the release."
        }
    }
    finally {
        Pop-Location
    }

    # The name the download page links to (DiGi.Node D147).
    Move-Item (Join-Path $directory "$packageId-stable-Setup.exe") (Join-Path $directory "$packageId-win-Setup.exe") -Force

    Get-ChildItem $directory -File | Where-Object { $_.Name -like "*-$Version-*" -or $_.Name -like "*Setup.exe" } | ForEach-Object { Write-Host ("  {0}  {1:N1} MB" -f $_.Name, ($_.Length / 1MB)) }
    Write-Host "Packed $packageId $Version with .NET $runtime. It is not signed yet: SignNodeRelease.ps1 is next." -ForegroundColor Green
    exit 0
}
catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
