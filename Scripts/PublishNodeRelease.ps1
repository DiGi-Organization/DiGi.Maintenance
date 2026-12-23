<#
.SYNOPSIS
    Copies a signed release of DiGi Node into a release folder, in the order that never announces a missing file.

.DESCRIPTION
    Used twice: Deploy.ps1 -NodeRelease copies from DiGi.Node.UI\releases\stable into the synchronized software
    directory, and the owner runs it on the server from there into the folder the service serves. Windows PowerShell 5.1
    is enough.

    1. Checks the whole release before the first copy: the versions belong together, and the installer and every package
       of the version have the size and SHA-256 that release.json and the signed index state. A folder that is still
       being synchronized is refused.
    2. Copies packages and the installer, keylist.json when it is newer, release-index.json, and release.json last: with
       that file the service starts to tell every tray about the version. Each file appears whole or not at all.

    Only files the release names are copied, so nothing else that lies in the folder gets out. Older packages stay.
    Refused are a trial, a version below the published one, and other content for a file that is published already.

    The signature itself is not checked here: SignNodeRelease.ps1 did, and every tray does before it installs anything.
    Exit codes: 0 published or previewed, 1 a copy failed (run it again), 2 refused before anything was changed.

.PARAMETER Source
    The folder with the signed release. Default: DiGi.Node.Releases beside the folder of this script.

.PARAMETER Destination
    The release folder. Default: ReleasesDirectory of the installed service's extensions\node\Node.json.

.PARAMETER ServiceDirectory
    The folder of the installed service, used only for the default of -Destination.

.PARAMETER Preview
    Checks the release, shows what would be copied and changes nothing.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File ".\PublishNodeRelease.ps1" -Preview

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File ".\PublishNodeRelease.ps1"
#>
param (
    [string]$Source = "",
    [string]$Destination = "",
    [string]$ServiceDirectory = "$env:ProgramData\DiGi\DiGi.WebAPI.WindowsService",
    [switch]$Preview
)

$ErrorActionPreference = "Stop"

$packageId = "DiGi.Node"
$name_Setup = "$packageId-win-Setup.exe"
$name_Index = "release-index.json"
$name_Release = "release.json"
$name_KeyList = "keylist.json"

function Stop-Refused {
    param([string]$Message)

    Write-Host "Nothing was changed. $Message" -ForegroundColor Red
    exit 2
}

function Read-Json {
    param([string]$Path)

    try {
        return ConvertFrom-Json ([System.IO.File]::ReadAllText($Path))
    }
    catch {
        Stop-Refused "$Path cannot be read."
    }
}

# The document inside a signed file.
function Read-SignedJson {
    param([string]$Path)

    $signed = Read-Json $Path
    if (-not $signed.Content -or -not $signed.Signature.KeyId) {
        Stop-Refused "$Path is not signed."
    }

    if ($signed.Signature.KeyId.StartsWith("trial-", [System.StringComparison]::OrdinalIgnoreCase)) {
        Stop-Refused "$Path is signed with a trial key. It is no release."
    }

    try {
        return ConvertFrom-Json ([System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($signed.Content)))
    }
    catch {
        Stop-Refused "$Path cannot be read."
    }
}

function Test-File {
    param([string]$Path, [long]$Size, [string]$Sha256)

    return (Test-Path -LiteralPath $Path -PathType Leaf) -and (Get-Item -LiteralPath $Path).Length -eq $Size -and (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -eq $Sha256
}

# Whole or not at all. The service may be sending the old file right now, so a file in use is tried again.
function Copy-Whole {
    param([string]$Name)

    $path = Join-Path $Destination $Name
    Copy-Item -LiteralPath (Join-Path $Source $Name) -Destination "$path.new" -Force
    if ((Get-FileHash -LiteralPath "$path.new" -Algorithm SHA256).Hash -ne $hashes[$Name]) {
        throw "$Name changed while it was copied."
    }

    for ($attempt = 1; ; $attempt++) {
        try {
            if (Test-Path -LiteralPath $path) {
                [System.IO.File]::Replace("$path.new", $path, [System.Management.Automation.Language.NullString]::Value)
            }
            else {
                [System.IO.File]::Move("$path.new", $path)
            }

            Write-Host "  copied: $Name"
            return
        }
        catch {
            if ($attempt -ge 15) {
                throw
            }

            Start-Sleep -Seconds 2
        }
    }
}

# --- The two folders ---
if (-not $Source) {
    $Source = Join-Path (Split-Path $PSScriptRoot -Parent) "DiGi.Node.Releases"
}

if (-not $Destination) {
    $path_Settings = Join-Path $ServiceDirectory "extensions\node\Node.json"
    if (-not (Test-Path -LiteralPath $path_Settings)) {
        Stop-Refused "There is no $path_Settings to read the release folder from. Name it with -Destination."
    }

    $Destination = (Read-Json $path_Settings).ReleasesDirectory
    if (-not $Destination) {
        Stop-Refused "ReleasesDirectory is not set in $path_Settings."
    }
}

foreach ($directory in @($Source, $Destination)) {
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        Stop-Refused "There is no folder $directory."
    }
}

$Source = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd("\")
$Destination = (Resolve-Path -LiteralPath $Destination).ProviderPath.TrimEnd("\")
if ($Source -eq $Destination) {
    Stop-Refused "Both folders are the same."
}

# --- Is the release whole? ---
foreach ($name in @($name_Release, $name_Index)) {
    if (-not (Test-Path -LiteralPath (Join-Path $Source $name))) {
        Stop-Refused "There is no $name in $Source. Is the release signed, and the synchronization finished?"
    }
}

# Their hashes first, so a file that is exchanged from here on is noticed.
$hashes = @{}
foreach ($name in @($name_Release, $name_Index, $name_KeyList)) {
    if (Test-Path -LiteralPath (Join-Path $Source $name)) {
        $hashes[$name] = (Get-FileHash -LiteralPath (Join-Path $Source $name) -Algorithm SHA256).Hash
    }
}

$release = Read-Json (Join-Path $Source $name_Release)
$index = Read-SignedJson (Join-Path $Source $name_Index)
$version = $release.Version
if ($version -notmatch '\A\d+\.\d+\.\d+\z' -or $index.Version -ne $version) {
    Stop-Refused "$name_Release ($version) and $name_Index ($($index.Version)) do not belong together. Wait for the synchronization, or sign again."
}

if ($release.FileName -ne $name_Setup -or -not (Test-File (Join-Path $Source $name_Setup) $release.Size $release.Sha256)) {
    Stop-Refused "$name_Setup is missing or is not the one of version $version. Wait for the synchronization."
}

$hashes[$name_Setup] = $release.Sha256
$assets = @((ConvertFrom-Json $index.Feed).Assets)
if (@($assets | Where-Object { $_.Version -eq $version -and $_.Type -eq "Full" }).Count -ne 1) {
    Stop-Refused "The signed index names no full package of version $version."
}

$names_Package = New-Object System.Collections.Generic.List[string]
foreach ($asset in $assets) {
    $name = $asset.FileName
    if ($asset.PackageId -ne $packageId -or $name -notmatch "\A$([regex]::Escape($packageId))-\d+\.\d+\.\d+-stable-(full|delta)\.nupkg\z") {
        Stop-Refused "The signed index names $name, which is no package of $packageId."
    }

    $isPublished = Test-Path -LiteralPath (Join-Path $Destination $name)
    if ($isPublished) {
        # Computers keep a package for good, so its content never changes.
        if (-not (Test-File (Join-Path $Destination $name) $asset.Size $asset.SHA256)) {
            Stop-Refused "$name is in $Destination already, with other content."
        }
    }

    if (Test-File (Join-Path $Source $name) $asset.Size $asset.SHA256) {
        if (-not $isPublished) {
            $hashes[$name] = $asset.SHA256
            $names_Package.Add($name)
        }
    }
    elseif ($asset.Version -eq $version) {
        Stop-Refused "$name is missing or is not the signed one. Wait for the synchronization."
    }
    elseif (-not $isPublished) {
        Write-Host "  The older $name is in neither folder. Computers with an old version then load the full package." -ForegroundColor Yellow
    }
}

# --- What is published already? ---
$path_Published = Join-Path $Destination $name_Release
if (Test-Path -LiteralPath $path_Published) {
    $release_Published = Read-Json $path_Published
    if ([version]$release_Published.Version -gt [version]$version) {
        Stop-Refused "Version $($release_Published.Version) is published, $version is older. Computers never go back."
    }

    if ($release_Published.Version -eq $version -and $release_Published.Sha256 -ne $release.Sha256) {
        Stop-Refused "Version $version is published with another installer. Release a higher version."
    }
}

$names = @($names_Package) + @($name_Setup)
if ($hashes.ContainsKey($name_KeyList)) {
    $serial = [long](Read-SignedJson (Join-Path $Source $name_KeyList)).Serial
    $path_KeyList = Join-Path $Destination $name_KeyList
    if (-not (Test-Path -LiteralPath $path_KeyList) -or [long](Read-SignedJson $path_KeyList).Serial -lt $serial) {
        $names += $name_KeyList
    }
}

$names += @($name_Index, $name_Release)
$names = @($names | Where-Object { -not (Test-Path -LiteralPath (Join-Path $Destination $_)) -or (Get-FileHash -LiteralPath (Join-Path $Destination $_) -Algorithm SHA256).Hash -ne $hashes[$_] })

Write-Host "$packageId $version`: $Source -> $Destination"
if ($names.Count -eq 0) {
    Write-Host "Version $version is there already." -ForegroundColor Green
    exit 0
}

if ($Preview) {
    $names | ForEach-Object { Write-Host "  would be copied: $_" }
    Write-Host "Preview: nothing was changed." -ForegroundColor Cyan
    exit 0
}

try {
    foreach ($name in $names) {
        Copy-Whole $name
    }
}
catch {
    Write-Host "Stopped: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Run the script again. $name_Release is copied last, so an unfinished release is not announced." -ForegroundColor Red
    exit 1
}
finally {
    Get-ChildItem -LiteralPath $Destination -Filter "*.new" -File | Where-Object { $names -contains $_.BaseName } | Remove-Item -Force -ErrorAction SilentlyContinue
}

Write-Host "Version $version is in $Destination." -ForegroundColor Green
exit 0
