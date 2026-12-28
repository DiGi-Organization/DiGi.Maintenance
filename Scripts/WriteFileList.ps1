<#
.SYNOPSIS
    Checks that a deployed folder arrived whole and lists its files with their SHA-256 beside it.

.DESCRIPTION
    Called by the deploy scripts after SyncDirectory.ps1. The list '<Destination>.sha256' has one line per file,
    '<SHA-256> <relative path>'. The update scripts on the servers (UpdateWebSites.ps1, UpdateWebAPIService.ps1 of
    DiGi.WebAPI.WindowsService) install nothing that differs from it, so a folder that is still being synchronized is never
    installed.

    1. Removes the old list.
    2. Compares every file of the source with the destination by length. Logs and a top-level 'reports' folder are no part
       of a deploy. With -CheckOnly it stops here.
    3. Lists every file of the destination. The synchronization client locks each file it uploads, i.e. the ones just
       copied: they are waited for, all together no longer than -TimeoutSeconds.

    A folder that is not whole gets no list, and the server then refuses it.

    Exit codes: 0 whole (and listed), 1 not whole or not listed, 2 invalid invocation.

.PARAMETER Source
    The folder that was copied.

.PARAMETER Destination
    The folder it was copied to.

.PARAMETER ExcludePath
    Relative paths that were not copied on purpose.

.PARAMETER CheckOnly
    Compares only, and touches no list.

.PARAMETER TimeoutSeconds
    How long locked files are waited for.
#>
param (
    [string]$Source = "",
    [string]$Destination = "",
    [string[]]$ExcludePath = @(),
    [switch]$CheckOnly,
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = "Stop"

foreach ($directory in @($Source, $Destination)) {
    if ([string]::IsNullOrWhiteSpace($directory) -or -not (Test-Path -LiteralPath $directory -PathType Container)) {
        Write-Host "There is no folder '$directory'." -ForegroundColor Red
        exit 2
    }
}

# The SHA-256 of a file, waiting while another process locks it. Throws after the deadline.
function Get-UnlockedFileHash {
    param([string]$Path, [datetime]$Deadline)

    while ($true) {
        try {
            return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
        }
        catch {
            if ((Get-Date) -ge $Deadline) {
                throw
            }

            Start-Sleep -Milliseconds 500
        }
    }
}

try {
    $Source = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd("\")
    $Destination = (Resolve-Path -LiteralPath $Destination).ProviderPath.TrimEnd("\")
    $path_List = "$Destination.sha256"
    if (-not $CheckOnly) {
        Remove-Item -LiteralPath $path_List -Force -ErrorAction SilentlyContinue
    }

    $missing = @(foreach ($file in Get-ChildItem -LiteralPath $Source -Recurse -File -Force) {
        $relativePath = $file.FullName.Substring($Source.Length + 1)
        if ($ExcludePath -contains $relativePath -or $relativePath -match '(\A|\\)logs\\|\Areports\\' -or $relativePath -like "*.log") {
            continue
        }

        $file_Destination = Get-Item -LiteralPath (Join-Path $Destination $relativePath) -Force -ErrorAction SilentlyContinue
        if ($null -eq $file_Destination -or $file_Destination.Length -ne $file.Length) {
            $relativePath
        }
    })
    if ($missing.Count -gt 0) {
        throw "$($missing.Count) file(s) are missing or differ, for example $($missing[0])."
    }

    if ($CheckOnly) {
        exit 0
    }

    # Never a line without a hash: the scripts on the servers refuse such a list.
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $lines = @(Get-ChildItem -LiteralPath $Destination -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
        "$(Get-UnlockedFileHash -Path $_.FullName -Deadline $deadline) $($_.FullName.Substring($Destination.Length + 1))"
    })
    [System.IO.File]::WriteAllLines($path_List, [string[]]$lines)
}
catch {
    Write-Host "$Destination is not whole: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "No server can be updated from it. Once the cause is gone, deploy again (-SkipBuild is enough)." -ForegroundColor Red
    exit 1
}

Write-Host "Listed $($lines.Count) files in $path_List." -ForegroundColor Green
exit 0
