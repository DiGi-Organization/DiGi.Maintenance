<#
.SYNOPSIS
    Pushes the current branch of every DiGi repository (and templates/DiGi.Template).
.DESCRIPTION
    Runs 'git push' per repository with a .git directory. Push only on an explicit request
    ('GitHub - Branches and Commits.md').
    With -Summary a repository with nothing ahead of its upstream is skipped without contacting the remote, git's
    own output is captured, and the run prints one line per pushed or failed repository plus one count line; a
    branch with no upstream is reported, not pushed. Exits 1 when any push failed.
.PARAMETER Summary
    Compact output (see above) instead of git's push log per repository.
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PushAllRepos.ps1" -Summary
#>
param (
    [switch]$Summary
)

$baseDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$targetDirectories = @(Get-ChildItem -Path $baseDir -Directory -Filter "DiGi.*")

# The repository template is swept by UpdateAgents.ps1 too, so it collects commits that need pushing
$templateDir = Join-Path $baseDir "templates\DiGi.Template"
if (Test-Path $templateDir) {
    $targetDirectories += Get-Item $templateDir
}

if (-not $Summary) {
    foreach ($dir in $targetDirectories) {
        $dirPath = $dir.FullName
        $dirName = $dir.Name

        if (Test-Path (Join-Path $dirPath ".git")) {
            Push-Location $dirPath

            # Attempt to push to the remote branch
            Write-Host "Pushing changes in: $dirName" -ForegroundColor Cyan
            git push

            Pop-Location
        }
    }

    Write-Host "All pushes completed!" -ForegroundColor Green
    exit 0
}

# Native stderr is captured with 2>&1; keep error records from becoming terminating errors
$ErrorActionPreference = "Continue"

$pushed = 0
$upToDate = 0
$failed = 0
$noUpstream = 0
foreach ($dir in $targetDirectories) {
    $dirPath = $dir.FullName
    $dirName = $dir.Name
    if (-not (Test-Path (Join-Path $dirPath ".git"))) {
        continue
    }

    $branch = [string](& git -C $dirPath rev-parse --abbrev-ref HEAD 2>$null)
    $ahead = [string](& git -C $dirPath rev-list --count "@{u}..HEAD" 2>$null)
    if ($LASTEXITCODE -ne 0) {
        $noUpstream++
        Write-Host "$dirName [$branch]: no upstream - not pushed" -ForegroundColor Yellow
        continue
    }
    if ([int]$ahead -eq 0) {
        $upToDate++
        continue
    }

    $output = @(& git -C $dirPath push 2>&1 | ForEach-Object { [string]$_ })
    if ($LASTEXITCODE -eq 0) {
        $pushed++
        Write-Host "$dirName [$branch]: pushed $ahead commit(s)" -ForegroundColor Cyan
    } else {
        $failed++
        $reason = @($output | Where-Object { $_ -match '^(error|fatal|hint: Updates were rejected|\s*! \[)' } | Select-Object -First 3) -join " | "
        if ($reason -eq "") {
            $reason = @($output | Select-Object -Last 2) -join " | "
        }
        Write-Host "$dirName [$branch]: FAILED - $reason" -ForegroundColor Red
    }
}

$color = "Green"
if ($failed -gt 0) {
    $color = "Red"
} elseif ($noUpstream -gt 0) {
    $color = "Yellow"
}
Write-Host ("PushAllRepos: {0} pushed, {1} up to date, {2} no upstream, {3} failed." -f $pushed, $upToDate, $noUpstream, $failed) -ForegroundColor $color
if ($failed -gt 0) {
    exit 1
}
exit 0
