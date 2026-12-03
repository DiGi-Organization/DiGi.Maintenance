<#
.SYNOPSIS
    Everything needed to start work on one GitHub issue, in one compact, UTF-8-safe read.
.DESCRIPTION
    Read-only. Prints, for one issue:
      - repository, number, state, title, labels, assignees, last update;
      - the mandatory metadata it lacks on an open issue ('type:', 'priority:', 'ai:' labels, an assignee -
        'GitHub - Issues.md' section 1);
      - its GitHub issue dependencies, both directions, with each issue's state and title, and whether the issue is
        startable (no open 'blocked_by' entry - 'GitHub - Issues.md' section 5);
      - the body and the last comments.
    Replaces 'gh issue view', the two dependency GETs and the comments call. Native 'gh' output is decoded as UTF-8
    here, so em dashes, section signs and Polish letters arrive intact (in a plain PowerShell pipeline they turn into
    mojibake - never save text read that way; edit bodies as 'GitHub - Issues.md' section 1 describes).
.PARAMETER Issue
    The issue number. Also accepted as '<repo>#<number>' or '<owner>/<repo>#<number>'.
.PARAMETER Repo
    'DiGi.Core', 'bodyplan' or 'DiGi-Organization/DiGi.Core'. A bare name is resolved from the local clone's origin
    (workspace root, templates, then every owner folder beside it), else DiGi-Organization. Defaults to the
    repository of the current directory.
.PARAMETER Comments
    How many of the latest comments to print in full (default 5; 0 = none; -1 = all).
.PARAMETER NoBody
    Omit the body (metadata, dependencies and comments only).
.PARAMETER Json
    Emit one compressed JSON object instead of text.
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueContext.ps1" -Repo "DiGi.GIS.PostgreSQL" -Issue 171
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueContext.ps1" "DiGi.Analytical#3" -Comments 0
#>
param (
    [Parameter(Position = 0)]
    [string]$Issue = "",

    [string]$Repo = "",

    [int]$Comments = 5,

    [switch]$NoBody,

    [switch]$Json
)

$ErrorActionPreference = "Stop"

$baseDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$gitHubRoot = Split-Path $baseDir -Parent

function Get-OriginRepository {
    param ([string]$Path)

    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $url = [string](& git -C $Path config --get remote.origin.url 2>$null)
    } finally {
        $ErrorActionPreference = $previous
    }
    if ($url -match 'github\.com[:/]([^/]+)/([^/]+?)(\.git)?/?$') {
        return "$($Matches[1])/$($Matches[2])"
    }
    return ""
}

function Resolve-Repository {
    param ([string]$Name)

    if ($Name -eq "") {
        return Get-OriginRepository -Path (Get-Location).Path
    }
    if ($Name.Contains("/")) {
        return $Name
    }
    $candidates = @((Join-Path $baseDir $Name), (Join-Path (Join-Path $baseDir "templates") $Name))
    foreach ($ownerFolder in @(Get-ChildItem -Path $gitHubRoot -Directory -ErrorAction SilentlyContinue)) {
        $candidates += (Join-Path $ownerFolder.FullName $Name)
    }
    foreach ($candidate in $candidates) {
        if (Test-Path (Join-Path $candidate ".git")) {
            $origin = Get-OriginRepository -Path $candidate
            if ($origin -ne "") {
                return $origin
            }
        }
    }
    return "DiGi-Organization/$Name"
}

function Invoke-Gh {
    param ([string[]]$Arguments)

    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & gh @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    $lines = @()
    $errors = @()
    foreach ($item in $output) {
        if ($item -is [System.Management.Automation.ErrorRecord]) {
            $errors += $item.ToString()
        } else {
            $lines += [string]$item
        }
    }
    return [pscustomobject]@{ ExitCode = $exitCode; Lines = $lines; Text = ($lines -join "`n"); Error = ($errors -join " ") }
}

# '<repo>#<n>' / '<owner>/<repo>#<n>' in the positional argument
if ($Issue -match '^(.+)#(\d+)$') {
    if ($Repo -eq "") {
        $Repo = $Matches[1]
    }
    $Issue = $Matches[2]
}
$Issue = $Issue.TrimStart('#')
if ($Issue -notmatch '^\d+$') {
    Write-Host "Pass the issue as -Issue <number> (with -Repo) or '<repo>#<number>'." -ForegroundColor Red
    exit 2
}
$number = [int]$Issue

$repository = Resolve-Repository -Name $Repo
if ($repository -eq "") {
    Write-Host "No -Repo given and the current directory has no GitHub origin." -ForegroundColor Red
    exit 2
}

$previousEncoding = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch {
    $previousEncoding = $null
}

try {
    # No double quotes inside a jq filter: Windows PowerShell 5.1 does not escape them for a native command and the
    # argument splits ('accepts 1 arg(s), received 17').
    $issueFilter = '{n: .number, t: .title, s: .state, r: .state_reason, b: .body, l: [.labels[].name], a: [.assignees[].login], u: .updated_at[0:10], c: .comments, pr: (.pull_request != null)}'
    $result = Invoke-Gh -Arguments @("api", "repos/$repository/issues/$number", "--jq", $issueFilter)
    if ($result.ExitCode -ne 0) {
        Write-Host "Cannot read $repository#${number}: $($result.Error)" -ForegroundColor Red
        exit 1
    }
    $data = $result.Text | ConvertFrom-Json
    if ($null -eq $data.r) {
        $data.r = ""
    }
    if ($null -eq $data.b) {
        $data.b = ""
    }

    $dependencyFilter = '.[] | {r: .repository.full_name, n: .number, s: .state, t: .title}'
    $dependencies = [ordered]@{ BlockedBy = @(); Blocking = @() }
    $dependencyError = ""
    foreach ($direction in @("blocked_by", "blocking")) {
        $dependencyResult = Invoke-Gh -Arguments @("api", "repos/$repository/issues/$number/dependencies/$direction", "--paginate", "--jq", $dependencyFilter)
        if ($dependencyResult.ExitCode -ne 0) {
            $dependencyError = $dependencyResult.Error
            continue
        }
        $entries = @()
        foreach ($line in $dependencyResult.Lines) {
            if ($line.Trim() -ne "") {
                $entries += ($line | ConvertFrom-Json)
            }
        }
        if ($direction -eq "blocked_by") {
            $dependencies.BlockedBy = $entries
        } else {
            $dependencies.Blocking = $entries
        }
    }
    $openBlockers = @($dependencies.BlockedBy | Where-Object { $_.s -eq "open" })

    $commentEntries = @()
    if ($Comments -ne 0 -and $data.c -gt 0) {
        $commentResult = Invoke-Gh -Arguments @("api", "repos/$repository/issues/$number/comments", "--paginate", "--jq", '.[] | {u: .user.login, t: .created_at[0:16], b: .body}')
        if ($commentResult.ExitCode -eq 0) {
            foreach ($line in $commentResult.Lines) {
                if ($line.Trim() -ne "") {
                    $commentEntries += ($line | ConvertFrom-Json)
                }
            }
        }
    }
    $shownComments = $commentEntries
    if ($Comments -gt 0 -and $commentEntries.Count -gt $Comments) {
        $shownComments = $commentEntries[($commentEntries.Count - $Comments)..($commentEntries.Count - 1)]
    }

    $missing = @()
    if ($data.s -eq "open" -and -not $data.pr) {
        foreach ($prefix in @("type:", "priority:", "ai:")) {
            if (@($data.l | Where-Object { $_.StartsWith($prefix) }).Count -eq 0) {
                $missing += "'$prefix' label"
            }
        }
        if (@($data.a).Count -eq 0) {
            $missing += "assignee"
        }
    }

    if ($Json) {
        $output = [ordered]@{
            Repository = $repository
            Number     = $data.n
            Title      = $data.t
            State      = $data.s
            Reason     = $data.r
            Labels     = @($data.l)
            Assignees  = @($data.a)
            Updated    = $data.u
            Missing    = $missing
            BlockedBy  = @($dependencies.BlockedBy | ForEach-Object { [ordered]@{ Issue = "$($_.r)#$($_.n)"; State = $_.s; Title = $_.t } })
            Blocking   = @($dependencies.Blocking | ForEach-Object { [ordered]@{ Issue = "$($_.r)#$($_.n)"; State = $_.s; Title = $_.t } })
            Startable  = ($data.s -eq "open" -and $openBlockers.Count -eq 0 -and $dependencyError -eq "")
            Body       = $(if ($NoBody) { $null } else { $data.b })
            Comments   = @($shownComments | ForEach-Object { [ordered]@{ Author = $_.u; Created = $_.t; Body = $_.b } })
            CommentCount = $data.c
        }
        Write-Output (ConvertTo-Json -InputObject $output -Depth 5 -Compress)
        exit 0
    }

    $kind = "issue"
    if ($data.pr) {
        $kind = "pull request"
    }
    $state = $data.s.ToUpper()
    if ($data.r -ne "") {
        $state += " ($($data.r))"
    }
    Write-Host "$repository#$($data.n)  $state  $($data.t)" -ForegroundColor Cyan
    $assignees = "none"
    if (@($data.a).Count -gt 0) {
        $assignees = @($data.a) -join ", "
    }
    Write-Host "$kind; labels: $(@($data.l) -join ', '); assignee: $assignees; updated $($data.u)"
    if ($missing.Count -gt 0) {
        Write-Host "missing: $($missing -join ', ')" -ForegroundColor Yellow
    }

    if ($dependencyError -ne "") {
        Write-Host "dependencies: unavailable ($dependencyError)" -ForegroundColor Yellow
    } else {
        foreach ($pair in @(@("blocked by", $dependencies.BlockedBy), @("blocking", $dependencies.Blocking))) {
            $entries = @($pair[1])
            if ($entries.Count -eq 0) {
                Write-Host "$($pair[0]): none"
                continue
            }
            Write-Host "$($pair[0]):"
            foreach ($entry in $entries) {
                Write-Host "  $($entry.r)#$($entry.n) $($entry.s.ToUpper())  $($entry.t)"
            }
        }
        if ($data.s -eq "open") {
            if ($openBlockers.Count -eq 0) {
                Write-Host "startable: yes" -ForegroundColor Green
            } else {
                Write-Host "startable: no - $($openBlockers.Count) open blocker(s)" -ForegroundColor Yellow
            }
        }
    }

    if (-not $NoBody) {
        Write-Host "--- body ---" -ForegroundColor DarkGray
        Write-Host $data.b
    }

    if ($Comments -ne 0) {
        if ($commentEntries.Count -eq 0) {
            Write-Host "--- no comments ---" -ForegroundColor DarkGray
        } else {
            Write-Host "--- comments: last $(@($shownComments).Count) of $($commentEntries.Count) ---" -ForegroundColor DarkGray
            foreach ($comment in $shownComments) {
                Write-Host "[$($comment.t) $($comment.u)]" -ForegroundColor DarkGray
                Write-Host $comment.b
            }
        }
    }
    exit 0
} finally {
    if ($null -ne $previousEncoding) {
        [Console]::OutputEncoding = $previousEncoding
    }
}
