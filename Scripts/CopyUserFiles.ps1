<#
.SYNOPSIS
    Copies each DiGi repository's "user files" folder to a destination directory, or restores it from there.

.DESCRIPTION
    Iterates the top-level DiGi.* repositories under the workspace root. For each repository that has a "user files"
    subfolder, copies its contents to <Destination>\<repository>\user files. A nested folder such as bin\user files
    is never touched. The top-level "reports" subfolder is never copied. This is a copy, not a mirror: files deleted
    at the source remain at the destination.

    With -Reverse (alias -Restore), restores "user files" from the destination back into the workspace repositories.
    A destination folder for a repository that is not under the workspace root (for example bodyplan) is reported,
    not created.

    The destination is the -Destination parameter, or USER_FILES_BACKUP_DIRECTORY from
    DiGi.Maintenance\user files\Directories.conf when the parameter is empty. Neither set: exit code 1.

    Exit codes: 0 success, 1 nothing was copied or restored or a copy failed, 2 invalid invocation (the root does
    not exist, or no DiGi.* repository is found under it).

.PARAMETER Destination
    Root directory of the backup. Each repository is stored as <Destination>\<repository>\user files.

.PARAMETER Reverse
    Restores "user files" from the destination into the workspace instead of copying to it.

.PARAMETER Root
    Workspace root containing the DiGi.* repositories. Defaults to the parent of DiGi.Maintenance.

.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CopyUserFiles.ps1"

.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CopyUserFiles.ps1" -Destination "D:\backup"

.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CopyUserFiles.ps1" -Reverse -Destination "D:\backup"
#>
param (
    [string]$Destination = "",

    [string]$Root = "",

    [Alias("Restore")]
    [switch]$Reverse
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Root)) {
    $Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}
if (-not (Test-Path -LiteralPath $Root)) {
    Write-Host "Workspace root does not exist: $Root" -ForegroundColor Red
    exit 2
}
$Root = (Resolve-Path -LiteralPath $Root).Path

# Destination: the -Destination parameter, otherwise USER_FILES_BACKUP_DIRECTORY from the conf.
$confPath = Join-Path $PSScriptRoot "..\user files\Directories.conf"
if ([string]::IsNullOrWhiteSpace($Destination) -and (Test-Path -LiteralPath $confPath)) {
    foreach ($line in Get-Content -LiteralPath $confPath) {
        $line = $line.Trim()
        if ($line.StartsWith("#") -or $line -eq "") { continue }
        $index = $line.IndexOf("=")
        if ($index -le 0) { continue }
        $key = $line.Substring(0, $index).Trim()
        $value = $line.Substring($index + 1).Trim()
        if ($value.StartsWith('"') -and $value.EndsWith('"') -and $value.Length -ge 2) {
            $value = $value.Substring(1, $value.Length - 2)
        }
        if ($key -eq "USER_FILES_BACKUP_DIRECTORY" -and $value.Length -gt 0) {
            $Destination = $value
        }
    }
}
if ([string]::IsNullOrWhiteSpace($Destination)) {
    Write-Host "USER_FILES_BACKUP_DIRECTORY is not set in '$confPath' and -Destination was not provided." -ForegroundColor Red
    Write-Host "Copy 'Directories.conf' from DiGi.Maintenance\files to DiGi.Maintenance\user files and set USER_FILES_BACKUP_DIRECTORY, or pass -Destination." -ForegroundColor Yellow
    exit 1
}
# A relative destination resolves against the current directory; report and use the full path.
$Destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)

$repositories = @(Get-ChildItem -LiteralPath $Root -Directory -Filter "DiGi.*" | Sort-Object Name)
if ($repositories.Count -eq 0) {
    Write-Host "No DiGi.* repositories found under: $Root" -ForegroundColor Red
    exit 2
}

Write-Host "==================================================" -ForegroundColor Cyan
if ($Reverse) {
    Write-Host "Restoring 'user files' from: $Destination" -ForegroundColor Cyan
}
else {
    Write-Host "Copying 'user files' to:     $Destination" -ForegroundColor Cyan
}
Write-Host "Workspace root:              $Root" -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan

$processed = 0
$skipped = 0
$failed = 0

foreach ($repo in $repositories) {
    $repoName = $repo.Name
    if ($Reverse) {
        $source = Join-Path $Destination (Join-Path $repoName "user files")
        $target = Join-Path $repo.FullName "user files"
    }
    else {
        $source = Join-Path $repo.FullName "user files"
        $target = Join-Path $Destination (Join-Path $repoName "user files")
    }

    if (-not (Test-Path -LiteralPath $source)) {
        $skipped++
        continue
    }

    Write-Host "$repoName" -ForegroundColor White
    Write-Host "   $source" -ForegroundColor Gray
    Write-Host "   $target" -ForegroundColor Gray

    try {
        if (-not (Test-Path -LiteralPath $target)) {
            New-Item -ItemType Directory -Path $target -Force | Out-Null
        }

        $count = 0
        foreach ($item in (Get-ChildItem -LiteralPath $source -Force | Where-Object { $_.Name -ne "reports" })) {
            Copy-Item -LiteralPath $item.FullName -Destination $target -Recurse -Force -ErrorAction Stop
            $count++
        }

        if ($count -eq 0) {
            Write-Host "   (no items - 'user files' is empty or contains only 'reports')" -ForegroundColor Yellow
        }
        $processed++
    }
    catch {
        $failed++
        Write-Host "   FAILED: $($_.Exception.Message)" -ForegroundColor Red
    }
}

# Reverse only: report destination folders that belong to no repository in the workspace (for example bodyplan).
$unknown = @()
if ($Reverse -and (Test-Path -LiteralPath $Destination)) {
    $repoNames = @{}
    foreach ($repo in $repositories) { $repoNames[$repo.Name] = $true }
    foreach ($folder in (Get-ChildItem -LiteralPath $Destination -Directory)) {
        if (-not $repoNames.ContainsKey($folder.Name) -and (Test-Path -LiteralPath (Join-Path $folder.FullName "user files"))) {
            $unknown += $folder.Name
        }
    }
}

Write-Host "--------------------------------------------------" -ForegroundColor Gray
Write-Host "Processed: $processed, skipped: $skipped, failed: $failed" -ForegroundColor Cyan
foreach ($name in $unknown) {
    Write-Host "'$name' has 'user files' in the destination but is not a repository under '$Root' - restore it manually." -ForegroundColor Yellow
}

if ($failed -gt 0) {
    Write-Host "FAILED: $failed copy operation(s) failed." -ForegroundColor Red
    exit 1
}
if ($processed -eq 0) {
    if ($Reverse) {
        Write-Host "Nothing was restored: no '<repository>\user files' folder was found in '$Destination'." -ForegroundColor Red
    }
    else {
        Write-Host "Nothing was copied: no repository under '$Root' has a 'user files' folder." -ForegroundColor Red
    }
    exit 1
}

if ($Reverse) {
    Write-Host "Completed: restored $processed 'user files' folder(s) from '$Destination'." -ForegroundColor Green
}
else {
    Write-Host "Completed: copied $processed 'user files' folder(s) to '$Destination'." -ForegroundColor Green
}
exit 0
