<#
.SYNOPSIS
    Installs a deployed DiGi.WebAPI.WindowsService on the server and leaves the server's own settings alone.

.DESCRIPTION
    Runs on the server, as administrator, in Windows PowerShell 5.1 or PowerShell 7. Deploy.ps1 puts this script and the
    service into the software directory, with a list of its files (DiGi.WebAPI.WindowsService.sha256).

    0. Refuses to go on until every listed file is there and unchanged, so a folder that is still being synchronized
       is never installed. A file that is not in the list is ignored.
    1. Lists what changes. With -Preview it stops here.
    2. Stops the service.
    3. Copies the new and changed files.
    4. Removes old program files (*.dll, *.exe, *.pdb, *.xml, *.deps.json, *.runtimeconfig.json) that the new version
       does not have, only in folders it has too. Nothing else is ever removed: settings, logs and data that exist only
       on the server stay, and so does a folder of its own, such as another extension.
    5. Starts the service, also after a failure, and asks it for its version.

    Never copied over are extensions\node\Node.json and NodeAdmin.json: only the owner changes them, on the server
    (DiGi.Node D98). A server without them gets the default files, in which DiGi Node is switched off. Every other
    settings file that the deployed folder holds (*.conf, appsettings.json) replaces the one of the server.

    Exit codes: 0 updated or previewed, 1 failed, 2 refused before anything was changed.

.PARAMETER Source
    The deployed service. Default: DiGi.WebAPI.WindowsService beside the folder of this script.

.PARAMETER Destination
    The folder of the installed service.

.PARAMETER ServiceName
    The Windows service.

.PARAMETER Uri
    The address that answers with the version.

.PARAMETER Preview
    Shows what would change and changes nothing.

.PARAMETER NoService
    Copies the files and touches no service: for a trial in another folder.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebAPIService.ps1" -Preview

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebAPIService.ps1"
#>
param (
    [string]$Source = "",
    [string]$Destination = "$env:ProgramData\DiGi\DiGi.WebAPI.WindowsService",
    [string]$ServiceName = "DiGi.WebAPI.WindowsService",
    [string]$Uri = "http://localhost:5010/information/version",
    [switch]$Preview,
    [switch]$NoService
)

$ErrorActionPreference = "Stop"

function Stop-Refused {
    param([string]$Message)

    Write-Host "Nothing was changed. $Message" -ForegroundColor Red
    exit 2
}

# The files below a folder by their relative path. 'logs' belongs to the machine that wrote it.
function Get-RelativeFiles {
    param([string]$Directory)

    $files = @{}
    foreach ($file in Get-ChildItem -LiteralPath $Directory -Recurse -File -Force) {
        $relativePath = $file.FullName.Substring($Directory.Length).TrimStart("\")
        if ($relativePath -notmatch '(\A|\\)logs\\') {
            $files[$relativePath] = $file
        }
    }

    return $files
}

if (-not $Source) {
    $Source = Join-Path (Split-Path $PSScriptRoot -Parent) "DiGi.WebAPI.WindowsService"
}

if (-not (Test-Path -LiteralPath (Join-Path $Source "DiGi.WebAPI.WindowsService.exe"))) {
    Stop-Refused "There is no deployed service in $Source."
}

if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
    Stop-Refused "There is no folder $Destination. Create it for a first installation."
}

$Source = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd("\")
$Destination = (Resolve-Path -LiteralPath $Destination).ProviderPath.TrimEnd("\")
if ("$Source\".StartsWith("$Destination\", [System.StringComparison]::OrdinalIgnoreCase) -or "$Destination\".StartsWith("$Source\", [System.StringComparison]::OrdinalIgnoreCase)) {
    Stop-Refused "The deployed and the installed service are in the same folder."
}

$service = $null
if (-not $NoService -and -not $Preview) {
    $principal = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Stop-Refused "Start PowerShell as administrator."
    }

    $service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($null -eq $service) {
        Stop-Refused "There is no service $ServiceName. For a first installation use -NoService, then register it."
    }
}

# --- Is the deployed service whole? ---
$path_List = "$Source.sha256"
if (-not (Test-Path -LiteralPath $path_List)) {
    Stop-Refused "There is no list $path_List. Wait for the synchronization, or deploy again."
}

$hashes = @{}
foreach ($line in [System.IO.File]::ReadAllLines($path_List)) {
    if ($line -match '\A([0-9A-Fa-f]{64}) (.+)\z') {
        $hashes[$Matches[2]] = $Matches[1]
    }
}

if (-not $hashes.ContainsKey("DiGi.WebAPI.WindowsService.exe")) {
    Stop-Refused "The list $path_List is not complete."
}

$files_Source = @{}
$incomplete = New-Object System.Collections.Generic.List[string]
foreach ($relativePath in $hashes.Keys) {
    $path = Join-Path $Source $relativePath
    if ((Test-Path -LiteralPath $path -PathType Leaf) -and (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $hashes[$relativePath]) {
        $files_Source[$relativePath] = Get-Item -LiteralPath $path -Force
    }
    else {
        $incomplete.Add($relativePath)
    }
}

if ($incomplete.Count -gt 0) {
    Stop-Refused "$($incomplete.Count) deployed file(s) are missing or differ from the list, for example $($incomplete[0]). Wait for the synchronization, or deploy again."
}

# --- What changes ---
$settings = @("extensions\node\Node.json", "extensions\node\NodeAdmin.json")
$files_Destination = Get-RelativeFiles $Destination

$copies = New-Object System.Collections.Generic.List[string]
foreach ($relativePath in $files_Source.Keys) {
    if ($settings -contains $relativePath) {
        continue
    }

    $file = $files_Source[$relativePath]
    $file_Old = $files_Destination[$relativePath]
    if ($null -eq $file_Old -or $file_Old.Length -ne $file.Length -or (Get-FileHash -LiteralPath $file_Old.FullName -Algorithm SHA256).Hash -ne $hashes[$relativePath]) {
        $copies.Add($relativePath)
    }
}

$settings_New = @($settings | Where-Object { -not $files_Destination.ContainsKey($_) -and $files_Source.ContainsKey(($_ -replace '\.json$', '.default.json')) })

$directories = @($files_Source.Keys | ForEach-Object { Split-Path $_ -Parent } | Select-Object -Unique)
$removals = New-Object System.Collections.Generic.List[string]
$directories_Unknown = @{}
foreach ($relativePath in $files_Destination.Keys) {
    if ($files_Source.ContainsKey($relativePath)) {
        continue
    }

    $directory = Split-Path $relativePath -Parent
    if ($directories -notcontains $directory) {
        $directories_Unknown[$directory] = $true
        continue
    }

    if ($relativePath -match '\.(dll|exe|pdb|xml|deps\.json|runtimeconfig\.json)$') {
        $removals.Add($relativePath)
    }
}

$copies.Sort()
$removals.Sort()
Write-Host "$Source -> $Destination"
Write-Host "To copy: $($copies.Count). Old program files to remove: $($removals.Count)."
foreach ($relativePath in $copies | Where-Object { $_ -match '\.conf$|\\?appsettings[^\\]*\.json$' }) {
    Write-Host "  settings replaced or added: $relativePath" -ForegroundColor Yellow
}

foreach ($relativePath in $removals) {
    Write-Host "  removed: $relativePath"
}

foreach ($relativePath in $settings) {
    if ($files_Destination.ContainsKey($relativePath)) {
        Write-Host "  kept: $relativePath" -ForegroundColor Green
    }
    elseif ($settings_New -contains $relativePath) {
        Write-Host "  created from the default: $relativePath" -ForegroundColor Yellow
    }
}

foreach ($directory in $directories_Unknown.Keys | Sort-Object) {
    Write-Host "  only on the server and left alone: $directory" -ForegroundColor Yellow
}

if ($Preview) {
    Write-Host "Preview: nothing was changed." -ForegroundColor Cyan
    exit 0
}

# --- The update ---
$isFailed = $false
try {
    if ($null -ne $service) {
        Write-Host "Stopping $ServiceName..."
        Stop-Service -Name $ServiceName -Force
        $service.WaitForStatus("Stopped", [System.TimeSpan]::FromSeconds(60))
    }

    foreach ($relativePath in $copies) {
        $path = Join-Path $Destination $relativePath
        $directory = Split-Path $path -Parent
        if (-not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }

        Copy-Item -LiteralPath $files_Source[$relativePath].FullName -Destination $path -Force
    }

    foreach ($relativePath in $settings_New) {
        Copy-Item -LiteralPath $files_Source[($relativePath -replace '\.json$', '.default.json')].FullName -Destination (Join-Path $Destination $relativePath)
    }

    foreach ($relativePath in $removals) {
        Remove-Item -LiteralPath (Join-Path $Destination $relativePath) -Force
    }
}
catch {
    $isFailed = $true
    Write-Host "The update stopped half way: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Run the script again once the cause is gone." -ForegroundColor Red
}

if ($null -ne $service) {
    try {
        Write-Host "Starting $ServiceName..."
        Start-Service -Name $ServiceName
    }
    catch {
        Write-Host "The service did not start: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }

    $isAnswered = $false
    $deadline = (Get-Date).AddSeconds(60)
    while (-not $isAnswered -and (Get-Date) -lt $deadline) {
        try {
            $isAnswered = (Invoke-WebRequest -Uri $Uri -UseBasicParsing -TimeoutSec 5).StatusCode -eq 200
        }
        catch {
            Start-Sleep -Seconds 2
        }
    }

    if (-not $isAnswered) {
        Write-Host "The service runs, but $Uri did not answer within 60 s. Read its log." -ForegroundColor Red
        exit 1
    }

    Write-Host "The service answers at $Uri."
}

if ($isFailed) {
    exit 1
}

Write-Host "Updated." -ForegroundColor Green
exit 0
