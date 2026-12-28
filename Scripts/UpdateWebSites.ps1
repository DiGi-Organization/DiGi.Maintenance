<#
.SYNOPSIS
    Updates the IIS sites on the web server from the synchronized software folder.

.DESCRIPTION
    Runs on the web server, as administrator, in Windows PowerShell 5.1 or PowerShell 7. Deploy.ps1 puts this script into
    'Scripts\AWOW' of the software directory; it and bodyplan's Deploy.ps1 put a list of files ('<site>.sha256') beside each site.

    0. Finds the folder of each site in IIS: the application whose folder holds '<site>.dll'. A site that IIS does not
       have is skipped.
    1. Refuses to go on until every listed file of every site is there and unchanged, so a folder that is still being
       synchronized is never installed.
    2. Lists what changes. With -Preview it stops here. A site without a change is not restarted.
    3. For one site after the other: stops its application pool, waits until no file to be changed is in use (when one stays
       in use, nothing is changed), copies the new and changed files and compares them with the
       list, removes old program files (*.dll, *.exe, *.pdb, *.deps.json, *.runtimeconfig.json) that the new version does not
       have, starts the pool again, also after a failure, and asks the site for its first page on this server.

    Nothing else is ever removed: logs, files that exist only on the server and everything below 'wwwroot' stay. Settings
    that the deployed folder holds (*.conf, web.config, Harness*.json) replace the ones of the server, unless -Keep names them.

    Exit codes: 0 updated or previewed, 1 failed, 2 refused before anything was changed.

.PARAMETER Name
    The sites, separated by commas. Default: all three. A site named here has to be in IIS.

.PARAMETER Keep
    Files, separated by commas, that are not replaced when the server has them, for example "Harness.json".

.PARAMETER Source
    The software directory. Default: two folders above this script's folder.

.PARAMETER AppCmd
    IIS's appcmd.exe. Another path is for a trial with a stand-in, which needs no administrator.

.PARAMETER Preview
    Shows what would change and changes nothing.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebSites.ps1" -Preview

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File ".\UpdateWebSites.ps1" -Name "DiGi.GIS.WebAPI.UI" -Keep "Harness.json"
#>
[CmdletBinding()]                            # An unknown switch is an error, never an update
param (
    [string[]]$Name = @(),
    [string[]]$Keep = @(),
    [string]$Source = "",
    [string]$AppCmd = "",
    [switch]$Preview
)

$ErrorActionPreference = "Stop"

function Stop-Refused {
    param([string]$Message)

    Write-Host "Nothing was changed. $Message" -ForegroundColor Red
    exit 2
}

# The elements appcmd lists: VDIR, APP or SITE.
function Get-AppCmdElements {
    param([string]$Type)

    $xml = [xml]((& $AppCmd list $Type.ToLowerInvariant() /xml) -join "`n")
    if ($xml.appcmd.SelectSingleNode("ERROR")) {
        throw "appcmd cannot list $Type`: $($xml.appcmd.SelectSingleNode('ERROR').GetAttribute('message'))"
    }

    return @($xml.appcmd.SelectNodes($Type))
}

function Get-PoolState {
    param([string]$Pool)

    return [string](& $AppCmd list apppool "/apppool.name:$Pool" /text:state | Select-Object -First 1)
}

# Stopped is not enough: a worker process that still ends its last requests holds the files.
function Stop-Pool {
    param([string]$Pool)

    & $AppCmd stop apppool "/apppool.name:$Pool" | Out-Null
    $deadline = (Get-Date).AddSeconds(120)
    while ((Get-PoolState $Pool) -ne "Stopped" -or (& $AppCmd list wp "/apppool.name:$Pool" /text:WP.NAME)) {
        if ((Get-Date) -ge $deadline) {
            throw "The application pool '$Pool' did not stop within 120 s."
        }

        Start-Sleep -Milliseconds 500
    }
}

# Throws while a file to be changed is in use, after waiting for it: a program that says it has stopped can hold its files
# a little longer. Checked before the first change, so that no mix of old and new files is left behind.
function Wait-Unlocked {
    param([string]$Directory, [string[]]$RelativePaths)

    $deadline = (Get-Date).AddSeconds(60)
    $paths = @($RelativePaths | ForEach-Object { Join-Path $Directory $_ } | Where-Object { Test-Path -LiteralPath $_ })
    while ($true) {
        $paths = @($paths | Where-Object {
            $path = $_
            try {
                [System.IO.File]::Open($path, "Open", "Write", "None").Dispose()
                $false
            }
            catch [System.IO.IOException] {
                $true
            }
            catch [System.UnauthorizedAccessException] {
                -not (Get-Item -LiteralPath $path -Force).IsReadOnly
            }
        })
        if ($paths.Count -eq 0) {
            return
        }

        if ((Get-Date) -ge $deadline) {
            $names = @(Get-Process | Where-Object { @($_.Path) + @($_.Modules.FileName) -like "$([WildcardPattern]::Escape($Directory))\*" } | ForEach-Object { "$($_.ProcessName) ($($_.Id))" })
            throw "$($paths.Count) file(s) are in use, for example $($paths[0]). Programs that run from this folder: $(if ($names) { $names -join ', ' } else { 'none found' })."
        }

        Start-Sleep -Milliseconds 500
    }
}

# The files below a folder by their relative path. 'logs' belongs to the machine that wrote it.
function Get-RelativeFiles {
    param([string]$Directory)

    $files = @{}
    foreach ($file in Get-ChildItem -LiteralPath $Directory -Recurse -File -Force) {
        $relativePath = $file.FullName.Substring($Directory.Length + 1)
        if ($relativePath -notmatch '(\A|\\)logs\\') {
            $files[$relativePath] = $file
        }
    }

    return $files
}

# The status the site answers with on this server, past every proxy. The certificate is not checked. 0: no answer.
function Get-SiteStatus {
    param([string]$Binding, [string]$Path)

    if ($Binding -notmatch '\A(https?)/(.*):(\d+):([^:]*)\z') {
        return 0
    }

    $scheme, $address, $port, $hostName = $Matches[1], $Matches[2], $Matches[3], $Matches[4]
    if (-not $address -or $address -eq "*") {
        $address = "127.0.0.1"
    }

    if (-not $hostName -or $hostName.Contains("*")) {
        $hostName = "localhost"
    }

    return [int](& curl.exe -s -k -o NUL -w "%{http_code}" --max-time 30 --resolve "${hostName}:${port}:$address" "${scheme}://${hostName}:$port$Path")
}

# --- Parameters ---
# -File hands "a,b" over as one text.
$Name = @($Name | ForEach-Object { $_ -split "," } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$Keep = @($Keep | ForEach-Object { $_ -split "," } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$names_Known = @("DiGi.GIS.WebAPI.UI", "DiGi.WebAPI.UI", "bodyplan.WebAPI.UI")
$isNamed = $Name.Count -gt 0
foreach ($name_Site in $Name) {
    if ($names_Known -notcontains $name_Site) {
        Stop-Refused "There is no site '$name_Site'. Known are: $($names_Known -join ', ')."
    }
}

if (-not $isNamed) {
    $Name = $names_Known
}

if (-not $Source) {
    $Source = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
}

if (-not $AppCmd) {
    $AppCmd = "$env:windir\System32\inetsrv\appcmd.exe"
    $principal = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Stop-Refused "Start PowerShell as administrator. IIS shows its sites to nobody else, so -Preview needs it too."
    }
}

if (-not (Test-Path -LiteralPath $AppCmd)) {
    Stop-Refused "There is no $AppCmd. Is this the web server?"
}

# --- What changes ---
$updates = New-Object System.Collections.Generic.List[object]
try {
    $Source = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd("\")
    $apps = Get-AppCmdElements "APP"
    $sites = Get-AppCmdElements "SITE"

    # The folder of each application by its name.
    $directories = @{}
    foreach ($vdir in Get-AppCmdElements "VDIR") {
        if ($vdir.GetAttribute("path") -eq "/" -and $vdir.GetAttribute("physicalPath")) {
            $directories[$vdir.GetAttribute("APP.NAME")] = [System.Environment]::ExpandEnvironmentVariables($vdir.GetAttribute("physicalPath")).TrimEnd("\")
        }
    }

    foreach ($name_Site in $Name) {
        $names_App = @($directories.Keys | Where-Object { Test-Path -LiteralPath "$($directories[$_])\$name_Site.dll" })
        $directories_Site = @($names_App | ForEach-Object { $directories[$_].ToLowerInvariant() } | Select-Object -Unique)
        if ($directories_Site.Count -eq 0) {
            if ($isNamed) {
                Stop-Refused "No site in IIS has $name_Site.dll in its folder. Copy the files by hand for a first installation."
            }

            Write-Host "$name_Site`: no site in IIS has it - skipped." -ForegroundColor Yellow
            continue
        }

        if ($directories_Site.Count -gt 1) {
            Stop-Refused "$name_Site is in several folders of IIS: $($directories_Site -join ', ')."
        }

        $directory_Source = "$Source\$name_Site"
        $directory = $directories[$names_App[0]]
        if ("$directory\".StartsWith("$Source\", [System.StringComparison]::OrdinalIgnoreCase) -or "$Source\".StartsWith("$directory\", [System.StringComparison]::OrdinalIgnoreCase)) {
            Stop-Refused "IIS serves $name_Site from the synchronized folder itself, $directory."
        }

        # Is the deployed site whole?
        $path_List = "$directory_Source.sha256"
        if (-not (Test-Path -LiteralPath $path_List)) {
            Stop-Refused "There is no list $path_List. Wait for the synchronization, or deploy again."
        }

        $hashes = @{}
        foreach ($line in [System.IO.File]::ReadAllLines($path_List)) {
            if ($line -notmatch '\A([0-9A-Fa-f]{64}) (.+)\z') {
                Stop-Refused "The list $path_List has a line without a hash or a path: '$line'. Deploy again."
            }

            $hashes[$Matches[2]] = $Matches[1]
        }

        if (-not $hashes.ContainsKey("$name_Site.dll")) {
            Stop-Refused "The list $path_List is not complete."
        }

        $incomplete = @($hashes.Keys | Where-Object { -not (Test-Path -LiteralPath "$directory_Source\$_" -PathType Leaf) -or (Get-FileHash -LiteralPath "$directory_Source\$_" -Algorithm SHA256).Hash -ne $hashes[$_] })
        if ($incomplete.Count -gt 0) {
            Stop-Refused "$name_Site`: $($incomplete.Count) deployed file(s) are missing or differ from the list, for example $($incomplete[0]). Wait for the synchronization, or deploy again."
        }

        $files = Get-RelativeFiles $directory
        $kept = @($hashes.Keys | Where-Object { $Keep -contains $_ -and $files.ContainsKey($_) } | Sort-Object)
        $copies = @($hashes.Keys | Where-Object {
            $kept -notcontains $_ -and $_ -notmatch '(\A|\\)logs\\' -and
            (-not $files.ContainsKey($_) -or $files[$_].Length -ne (Get-Item -LiteralPath "$directory_Source\$_" -Force).Length -or (Get-FileHash -LiteralPath $files[$_].FullName -Algorithm SHA256).Hash -ne $hashes[$_])
        } | Sort-Object)

        $folders = @($hashes.Keys | ForEach-Object { Split-Path $_ -Parent } | Select-Object -Unique)
        $removals = @($files.Keys | Where-Object {
            -not $hashes.ContainsKey($_) -and $_ -notmatch '\Awwwroot\\' -and $folders -contains (Split-Path $_ -Parent) -and
            $_ -match '\.(dll|exe|pdb|deps\.json|runtimeconfig\.json)$'
        } | Sort-Object)

        $pools = @($apps | Where-Object { $names_App -contains $_.GetAttribute("APP.NAME") } | ForEach-Object { $_.GetAttribute("APPPOOL.NAME") } | Select-Object -Unique)
        $updates.Add([pscustomobject]@{ Name = $name_Site; Source = $directory_Source; Directory = $directory; Apps = $names_App; Pools = $pools; Hashes = $hashes; Copies = $copies; Removals = $removals })

        Write-Host "$name_Site`: $directory_Source -> $directory"
        Write-Host "  To copy: $($copies.Count). Old program files to remove: $($removals.Count). Application pool: $($pools -join ', ')."
        foreach ($relativePath in $copies | Where-Object { $_ -match '\A[^\\]+\.(conf|config)$|\A(appsettings|Harness)[^\\]*\.json$' }) {
            Write-Host "  settings replaced or added: $relativePath" -ForegroundColor Yellow
        }

        $removals | ForEach-Object { Write-Host "  removed: $_" }
        $kept | ForEach-Object { Write-Host "  kept: $_" -ForegroundColor Green }

        $names_Shared = @($apps | Where-Object { $pools -contains $_.GetAttribute("APPPOOL.NAME") -and $names_App -notcontains $_.GetAttribute("APP.NAME") } | ForEach-Object { $_.GetAttribute("APP.NAME") })
        if ($names_Shared.Count -gt 0) {
            Write-Host "  the same application pool runs, and stops, too: $($names_Shared -join ', ')" -ForegroundColor Yellow
        }
    }
}
catch {
    Stop-Refused $_.Exception.Message
}

if ($updates.Count -eq 0) {
    Stop-Refused "IIS has none of the sites."
}

if ($Preview) {
    Write-Host "Preview: nothing was changed." -ForegroundColor Cyan
    exit 0
}

# --- The update ---
$names_Failed = @()
foreach ($update in $updates) {
    if ($update.Copies.Count -eq 0 -and $update.Removals.Count -eq 0) {
        Write-Host "$($update.Name): up to date, not restarted." -ForegroundColor Green
        continue
    }

    # A pool that was stopped before stays so.
    $isFailed = $false
    $isChanged = $false
    $pools_Started = @()
    try {
        $pools_Started = @($update.Pools | Where-Object { (Get-PoolState $_) -eq "Started" })
        Write-Host "$($update.Name): stopping the application pool $($update.Pools -join ', ')..."
        $update.Pools | ForEach-Object { Stop-Pool $_ }
        Wait-Unlocked -Directory $update.Directory -RelativePaths ($update.Copies + $update.Removals)
        $isChanged = $true

        foreach ($relativePath in $update.Copies) {
            $path = Join-Path $update.Directory $relativePath
            $folder = Split-Path $path -Parent
            if (-not (Test-Path -LiteralPath $folder)) {
                New-Item -ItemType Directory -Path $folder -Force | Out-Null
            }

            Copy-Item -LiteralPath (Join-Path $update.Source $relativePath) -Destination $path -Force
            if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $update.Hashes[$relativePath]) {
                throw "$relativePath changed while it was copied."
            }
        }

        foreach ($relativePath in $update.Removals) {
            Remove-Item -LiteralPath (Join-Path $update.Directory $relativePath) -Force
        }
    }
    catch {
        $isFailed = $true
        Write-Host "$($update.Name): $(if ($isChanged) { 'the update stopped half way' } else { 'nothing was changed' }): $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "Run the script again once the cause is gone." -ForegroundColor Red
    }

    foreach ($pool in $pools_Started) {
        & $AppCmd start apppool "/apppool.name:$pool" | Out-Null
        if ((Get-PoolState $pool) -ne "Started") {
            $isFailed = $true
            Write-Host "$($update.Name): the application pool '$pool' did not start. Start it in the IIS Manager." -ForegroundColor Red
        }
    }

    if ($pools_Started.Count -lt $update.Pools.Count) {
        Write-Host "$($update.Name): an application pool was stopped before and stays so. The site is not asked." -ForegroundColor Yellow
    }
    elseif (Test-Path -LiteralPath "$($update.Directory)\app_offline.htm") {
        Write-Host "$($update.Name): app_offline.htm in its folder keeps the site offline. The site is not asked." -ForegroundColor Yellow
    }
    elseif (-not $isFailed) {
        foreach ($name_App in $update.Apps) {
            $app = @($apps | Where-Object { $_.GetAttribute("APP.NAME") -eq $name_App })[0]
            $site = @($sites | Where-Object { $_.GetAttribute("SITE.NAME") -eq $app.GetAttribute("SITE.NAME") })[0]
            $bindings = @($site.GetAttribute("bindings") -split "," | Where-Object { $_ -match '\Ahttps?/' } | Sort-Object -Descending)
            $binding = $bindings | Select-Object -First 1
            $status = 0
            $deadline = (Get-Date).AddSeconds(90)
            do {
                $status = Get-SiteStatus $binding "$($app.GetAttribute('path').TrimEnd('/'))/"
                if ($status -ge 200 -and $status -lt 500) {
                    break
                }

                Start-Sleep -Seconds 2
            } while ((Get-Date) -lt $deadline)

            if ($status -ge 200 -and $status -lt 500) {
                Write-Host "$($update.Name): $name_App answers ($status)."
            }
            else {
                $isFailed = $true
                Write-Host "$($update.Name): $name_App did not answer properly within 90 s (status $status, binding $binding). Read its log and the event log." -ForegroundColor Red
            }
        }
    }

    if ($isFailed) {
        $names_Failed += $update.Name
    }
    else {
        Write-Host "$($update.Name): updated." -ForegroundColor Green
    }
}

if ($names_Failed.Count -gt 0) {
    Write-Host "Failed: $($names_Failed -join ', ')." -ForegroundColor Red
    exit 1
}

exit 0
