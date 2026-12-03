<#
.SYNOPSIS
    Publishes an AI Guidelines change end to end: checks, source commit, regeneration in every repository, verify,
    optional push, context measurement.
.DESCRIPTION
    The whole of 'Maintenance - AI Guidelines Propagation.md' sections 3-4 in one run, from DiGi.Maintenance:
      1. Collects the changed sources: 'documentation/AI Guidelines/**', 'files/skills/**' and
         'files/README - Coding Guidelines.md'. Fails when anything else is staged in DiGi.Maintenance.
      2. Checks them: 'CheckGuidelineLossless.ps1' for every modified, deleted or renamed guideline, and no CR byte
         in a changed source (sources are stored LF).
      3. Refreshes the generated blocks ('UpdateAgents.ps1 -Repo DiGi.Maintenance -NoCommit') and commits the sources
         with -Message (plain 'git add' of the explicit paths - LF, never autocrlf).
      4. Runs 'UpdateAgents.ps1 -Summary' over every repository; each commits its '.agents' with the sync message
         'Sync rules and skills (.agents) with latest AI Guidelines (<subject>: <hash>)' plus the trailer lines of
         -Message.
      5. Verifies that '.agents' and the sources are clean everywhere.
      6. With -Push: 'PushAllRepos.ps1 -Summary'.
      7. Prints the always-loaded context per agent before -> after ('MeasureAgentContext.ps1').
    With no changed source, steps 2-3 are skipped and only the regeneration runs (its sync message then cites the
    current DiGi.Maintenance HEAD).
.PARAMETER Message
    Commit message of the source commit: subject, optionally a blank line and a body; trailer lines
    ('Co-Authored-By: ...') at its end are repeated on every sync commit. Multi-line text needs an in-process call
    ('& .\PublishGuidelines.ps1 -Message "subject`n`nbody"') or -MessageFile. Required when sources changed.
.PARAMETER MessageFile
    Read -Message from a UTF-8 file instead.
.PARAMETER Push
    Push every repository after a successful run.
.PARAMETER WhatIf
    Run the checks and list what would be committed; write nothing.
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PublishGuidelines.ps1" -WhatIf
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\PublishGuidelines.ps1" -MessageFile "..\user files\reports\message.txt" -Push
#>
param (
    [string]$Message = "",

    [string]$MessageFile = "",

    [switch]$Push,

    [switch]$WhatIf
)

$ErrorActionPreference = "Stop"

$maintenanceDir = (Resolve-Path "$PSScriptRoot\..").Path
$baseDir = Split-Path $maintenanceDir -Parent
$sourcePaths = @("documentation/AI Guidelines", "files/skills", "files/README - Coding Guidelines.md")

function Invoke-Git {
    param ([string[]]$Arguments)

    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & git -C $maintenanceDir @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ ExitCode = $exitCode; Lines = @($output | ForEach-Object { [string]$_ }) }
}

function Get-ChangedSources {
    # -z: paths arrive unquoted; a rename is 'R  <new>' followed by '<old>'
    $result = Invoke-Git -Arguments (@("status", "--porcelain", "-z", "-uall", "--") + $sourcePaths)
    $items = @((($result.Lines -join "`n") -split [char]0) | Where-Object { $_ -ne "" })
    $changes = @()
    for ($index = 0; $index -lt $items.Count; $index++) {
        $code = $items[$index].Substring(0, 2)
        $path = $items[$index].Substring(3)
        $oldPath = ""
        if ($code.Contains("R")) {
            $index++
            $oldPath = $items[$index]
        }
        $changes += [pscustomobject]@{ Code = $code; Path = $path; OldPath = $oldPath }
    }
    return $changes
}

function Get-AlwaysLoaded {
    $json = & PowerShell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "MeasureAgentContext.ps1") -Json
    $totals = [ordered]@{}
    # Windows PowerShell 5.1 emits a JSON array from ConvertFrom-Json as one object: assign it, then enumerate
    $rows = ($json -join "") | ConvertFrom-Json
    foreach ($row in $rows) {
        if (@("ClaudeCode", "OpenCode", "Generic") -contains $row.Group) {
            if (-not $totals.Contains($row.Group)) {
                $totals[$row.Group] = 0
            }
            $totals[$row.Group] += [long]$row.Bytes
        }
    }
    return $totals
}

# --- message ---
if ($MessageFile -ne "") {
    if (-not (Test-Path $MessageFile)) {
        Write-Host "Message file not found: $MessageFile" -ForegroundColor Red
        exit 2
    }
    $Message = (New-Object System.Text.UTF8Encoding($false, $true)).GetString([System.IO.File]::ReadAllBytes((Resolve-Path $MessageFile).Path)).TrimStart([char]0xFEFF)
}
$Message = ($Message -replace "`r", "").Trim()
$messageLines = @($Message -split "`n")
$subject = $messageLines[0].Trim()
$trailers = @()
for ($index = $messageLines.Count - 1; $index -gt 0; $index--) {
    if ($messageLines[$index] -match '^[A-Za-z-]+: \S') {
        $trailers = @($messageLines[$index]) + $trailers
    } else {
        # A trailer block is the last paragraph: it must follow a blank line
        if ($messageLines[$index].Trim() -ne "") {
            $trailers = @()
        }
        break
    }
}

# --- 1. changed sources ---
$staged = @((Invoke-Git -Arguments @("diff", "--cached", "--name-only")).Lines | Where-Object { $_ -ne "" })
$changes = @(Get-ChangedSources)
$sourceSet = @($changes | ForEach-Object { $_.Path; if ($_.OldPath -ne "") { $_.OldPath } })
$foreignStaged = @($staged | Where-Object { $sourceSet -notcontains $_ })
if ($foreignStaged.Count -gt 0) {
    Write-Host "DiGi.Maintenance has staged files outside the guideline sources - commit or unstage them first: $($foreignStaged -join ', ')" -ForegroundColor Red
    exit 1
}
if ($changes.Count -gt 0 -and $subject -eq "") {
    Write-Host "$($changes.Count) changed source(s) - pass -Message or -MessageFile for the source commit." -ForegroundColor Red
    exit 2
}

if ($changes.Count -eq 0) {
    Write-Host "No changed guideline source - regeneration only." -ForegroundColor DarkGray
} else {
    Write-Host "Sources ($($changes.Count)):" -ForegroundColor Cyan
    foreach ($change in $changes) {
        $line = "  $($change.Code) $($change.Path)"
        if ($change.OldPath -ne "") {
            $line += " (from $($change.OldPath))"
        }
        Write-Host $line
    }

    # --- 2. checks ---
    $problems = 0
    $guidelinePattern = '^documentation/AI Guidelines/([^/]+\.md)$'
    $checkedNames = @()
    foreach ($change in $changes) {
        if ($change.Path -notmatch $guidelinePattern -and $change.OldPath -notmatch $guidelinePattern) {
            continue
        }
        if ($change.Code -match 'D|R') {
            # The lossless check reports a vanished file as lost; a removal or rename proves its facts moved by hand
            $problems++
            Write-Host "  removed or renamed guideline: $($change.Path) - use the manual flow ('Maintenance - AI Guidelines Propagation.md' section 2, 'CheckGuidelineLossless.ps1 -Detail')" -ForegroundColor Red
        } elseif ($change.Code.Contains("M")) {
            $checkedNames += ($change.Path -replace '^documentation/AI Guidelines/', '')
        }
    }
    foreach ($name in @($checkedNames | Sort-Object -Unique)) {
        $previous = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        $output = @(& PowerShell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "CheckGuidelineLossless.ps1") -BaseRef HEAD -Name $name 2>&1 | ForEach-Object { [string]$_ })
        $exitCode = $LASTEXITCODE
        $ErrorActionPreference = $previous
        if ($exitCode -eq 0) {
            Write-Host "  lossless: $name" -ForegroundColor Green
        } else {
            $problems++
            Write-Host "  LOSSY: $name" -ForegroundColor Red
            $output | Where-Object { $_ -match '^\s+\S' } | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
        }
    }
    foreach ($change in $changes) {
        $fullPath = Join-Path $maintenanceDir ($change.Path -replace '/', '\')
        if ((Test-Path $fullPath -PathType Leaf) -and ([System.IO.File]::ReadAllBytes($fullPath) -contains 13)) {
            $problems++
            Write-Host "  CR bytes (sources are stored LF): $($change.Path)" -ForegroundColor Red
        }
    }
    if ($problems -gt 0) {
        Write-Host "PublishGuidelines: $problems check(s) failed - nothing written." -ForegroundColor Red
        exit 1
    }
}

if ($WhatIf) {
    Write-Host "WhatIf: checks passed; would commit the sources above as '$subject', regenerate every repository$(if ($Push) { ', push' })." -ForegroundColor Green
    exit 0
}

$before = Get-AlwaysLoaded

# --- 3. generated blocks + source commit ---
if ($changes.Count -gt 0) {
    & (Join-Path $PSScriptRoot "UpdateAgents.ps1") -Repo "DiGi.Maintenance" -NoCommit -Summary 6>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "UpdateAgents.ps1 (generated blocks) failed - nothing committed." -ForegroundColor Red
        exit 1
    }
    $changes = @(Get-ChangedSources)
    $paths = @($changes | ForEach-Object { $_.Path; if ($_.OldPath -ne "") { $_.OldPath } } | Sort-Object -Unique)
    $result = Invoke-Git -Arguments (@("add", "-A", "--") + $paths)
    if ($result.ExitCode -ne 0) {
        Write-Host "git add failed: $($result.Lines -join ' ')" -ForegroundColor Red
        exit 1
    }
    $sourceMessageFile = Join-Path ([System.IO.Path]::GetTempPath()) ("PublishGuidelines-" + [guid]::NewGuid().ToString("N") + ".txt")
    [System.IO.File]::WriteAllText($sourceMessageFile, $Message + "`n", (New-Object System.Text.UTF8Encoding($false)))
    $result = Invoke-Git -Arguments @("commit", "-F", $sourceMessageFile)
    Remove-Item $sourceMessageFile -Force
    if ($result.ExitCode -ne 0) {
        Write-Host "Source commit failed: $($result.Lines -join ' ')" -ForegroundColor Red
        exit 1
    }
}
$sourceHash = ((Invoke-Git -Arguments @("rev-parse", "--short", "HEAD")).Lines -join "").Trim()
if ($changes.Count -gt 0) {
    Write-Host "source commit: $sourceHash $subject" -ForegroundColor Cyan
}

# --- 4. regeneration in every repository ---
$syncSubject = "Sync rules and skills (.agents) with latest AI Guidelines"
if ($subject -ne "") {
    $syncSubject += " ($subject`: $sourceHash)"
} else {
    $syncSubject += " ($sourceHash)"
}
$syncMessage = $syncSubject
if ($trailers.Count -gt 0) {
    $syncMessage += "`n`n" + ($trailers -join "`n")
}
& (Join-Path $PSScriptRoot "UpdateAgents.ps1") -Message $syncMessage -Summary
if ($LASTEXITCODE -ne 0) {
    Write-Host "UpdateAgents.ps1 failed - see above; nothing pushed." -ForegroundColor Red
    exit 1
}

# --- 5. verify ---
$dirty = @()
$repositories = @(Get-ChildItem -Path $baseDir -Directory -Filter "DiGi.*")
$templateDir = Join-Path $baseDir "templates\DiGi.Template"
if (Test-Path $templateDir) {
    $repositories += Get-Item $templateDir
}
foreach ($repository in $repositories) {
    if (-not (Test-Path (Join-Path $repository.FullName ".git"))) {
        continue
    }
    $status = @(& git -C $repository.FullName status --porcelain .agents 2>$null)
    if ($status.Count -gt 0) {
        $dirty += $repository.Name
    }
}
if (@(Get-ChangedSources).Count -gt 0) {
    $dirty += "DiGi.Maintenance (sources)"
}
if ($dirty.Count -gt 0) {
    Write-Host "Not clean after the run: $($dirty -join ', ') - nothing pushed." -ForegroundColor Red
    exit 1
}
Write-Host "verify: .agents and sources clean in $($repositories.Count) repositories" -ForegroundColor Green

# --- 6. push ---
if ($Push) {
    & PowerShell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "PushAllRepos.ps1") -Summary
    if ($LASTEXITCODE -ne 0) {
        exit 1
    }
}

# --- 7. measure ---
$after = Get-AlwaysLoaded
$parts = @()
foreach ($group in $after.Keys) {
    $old = 0
    if ($before.Contains($group)) {
        $old = $before[$group]
    }
    $parts += [string]::Format([Globalization.CultureInfo]::InvariantCulture, "{0} {1:N1} -> {2:N1} KB", $group, ($old / 1024.0), ($after[$group] / 1024.0))
}
Write-Host "always loaded: $($parts -join '; ')"
exit 0
