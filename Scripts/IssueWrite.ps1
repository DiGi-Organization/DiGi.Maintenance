<#
.SYNOPSIS
    Creates, comments on, closes or links GitHub issues with the DiGi rules enforced: bodies from a file only,
    normalized to UTF-8 without BOM and LF, mandatory labels and assignee, verified issue dependencies.
.DESCRIPTION
    Actions:
      Create   New issue. Requires -Title, -BodyFile, -Type, -Priority and -Ai ('GitHub - Labels.md'); the assignee
               defaults to ZiolkowskiJakub. -BlockedBy adds dependencies right after creation.
      Comment  Adds -BodyFile as a comment to -Issue.
      Close    Posts -BodyFile as the resolution comment ('GitHub - Issues.md' section 3), closes -Issue
               (-Reason completed|not_planned), then reports every issue it was blocking: unblocked now, or still
               blocked by what. Closing without a comment needs -NoComment.
      Block    Adds -BlockedBy dependencies to an existing -Issue.
    Every dependency is verified with the blocker's 'blocking' GET ('GitHub - Issues.md' section 5), never reported
    from the POST alone.

    The body file is read here, never passed through a PowerShell pipeline: it must decode as strict UTF-8; a BOM is
    dropped; CRLF, CR CR LF and lone CR become LF (the cause of blank lines that split GitHub tables); text holding
    mojibake (U+FFFD, a broken em dash) is refused. Title and body travel to 'gh api --input' as a JSON file, so no
    quoting rule of the shell can mangle them.
.PARAMETER Action
    Create, Comment, Close or Block.
.PARAMETER Repo
    'DiGi.Core', 'bodyplan' or 'owner/name'; a bare name resolves from the local clone's origin, else
    DiGi-Organization. Defaults to the repository of the current directory.
.PARAMETER Issue
    The issue number for Comment, Close and Block; '<repo>#<number>' sets -Repo too.
.PARAMETER Title
    Create only.
.PARAMETER BodyFile
    Markdown file holding the body or comment.
.PARAMETER Type
    Create only: bug, feature, enhancement, performance, refactor, breaking-change, documentation, test, maintenance.
.PARAMETER Priority
    Create only: critical, high, medium, low.
.PARAMETER Ai
    Create only: light, standard, heavy, ultra ('GitHub - Labels.md' section 3).
.PARAMETER Labels
    Extra labels for Create (e.g. 'status: blocked').
.PARAMETER Assignee
    Create only; default ZiolkowskiJakub.
.PARAMETER BlockedBy
    Blockers as '<repo>#<number>', '<owner>/<repo>#<number>' or '#<number>' (same repository).
.PARAMETER Reason
    Close only: completed (default) or not_planned.
.PARAMETER NoComment
    Close without a resolution comment.
.PARAMETER WhatIf
    Validate everything and print what would be sent; change nothing.
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueWrite.ps1" Create -Repo "DiGi.Core" -Title "Range: culture-invariant key" -BodyFile "C:\Temp\body.md" -Type bug -Priority high -Ai standard -BlockedBy "DiGi.Geometry#9"
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\IssueWrite.ps1" Close -Issue "DiGi.Core#5" -BodyFile "C:\Temp\resolution.md"
#>
param (
    [Parameter(Position = 0)]
    [string]$Action = "",

    [string]$Repo = "",

    [string]$Issue = "",

    [string]$Title = "",

    [string]$BodyFile = "",

    [string]$Type = "",

    [string]$Priority = "",

    [string]$Ai = "",

    [string[]]$Labels = @(),

    [string]$Assignee = "ZiolkowskiJakub",

    [string[]]$BlockedBy = @(),

    [ValidateSet("completed", "not_planned")]
    [string]$Reason = "completed",

    [switch]$NoComment,

    [switch]$WhatIf
)

$ErrorActionPreference = "Stop"

$baseDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$gitHubRoot = Split-Path $baseDir -Parent

$types = @("bug", "feature", "enhancement", "performance", "refactor", "breaking-change", "documentation", "test", "maintenance")
$priorities = @("critical", "high", "medium", "low")
$tiers = @("light", "standard", "heavy", "ultra")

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

function Resolve-IssueReference {
    param ([string]$Reference, [string]$DefaultRepository)

    if ($Reference -match '^#?(\d+)$') {
        return [pscustomobject]@{ Repository = $DefaultRepository; Number = [int]$Matches[1] }
    }
    if ($Reference -match '^(.+)#(\d+)$') {
        return [pscustomobject]@{ Repository = (Resolve-Repository -Name $Matches[1]); Number = [int]$Matches[2] }
    }
    return $null
}

function Read-BodyFile {
    param ([string]$Path)

    if ($Path -eq "" -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Write-Host "Body file not found: '$Path' (bodies come from a file only)." -ForegroundColor Red
        exit 2
    }
    $bytes = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).Path)
    $strict = New-Object System.Text.UTF8Encoding($false, $true)
    try {
        $text = $strict.GetString($bytes)
    } catch {
        Write-Host "Body file is not valid UTF-8: $Path - save it as UTF-8 without BOM." -ForegroundColor Red
        exit 1
    }
    $text = $text.TrimStart([char]0xFEFF)
    while ($text.Contains("`r`r`n")) {
        $text = $text.Replace("`r`r`n", "`n")
    }
    $text = $text.Replace("`r`n", "`n").Replace("`r", "`n")
    if ($text.Trim() -eq "") {
        Write-Host "Body file is empty: $Path" -ForegroundColor Red
        exit 2
    }
    $mojibake = [regex]::Match($text, '\uFFFD|\u00E2\u20AC|\u00D4\u00C7|\u00C3[\u0080-\u00BF]')
    if ($mojibake.Success) {
        $lineNumber = ($text.Substring(0, $mojibake.Index) -split "`n").Count
        Write-Host "Body file holds mojibake at line ${lineNumber}: recover the text from the original source (GitHub keeps every revision - 'GitHub - Issues.md' section 1)." -ForegroundColor Red
        exit 1
    }
    return $text
}

function Invoke-GhJson {
    param ([string]$Method, [string]$Path, [hashtable]$Payload, [string]$Filter)

    $payloadFile = Join-Path ([System.IO.Path]::GetTempPath()) ("IssueWrite_" + [guid]::NewGuid().ToString("N") + ".json")
    try {
        $json = ConvertTo-Json -InputObject $Payload -Depth 5 -Compress
        [System.IO.File]::WriteAllText($payloadFile, $json, (New-Object System.Text.UTF8Encoding($false)))
        $arguments = @("api", "-X", $Method, $Path, "--input", $payloadFile)
        if ($Filter -ne "") {
            $arguments += @("--jq", $Filter)
        }
        return Invoke-Gh -Arguments $arguments
    } finally {
        Remove-Item -LiteralPath $payloadFile -Force -ErrorAction SilentlyContinue
    }
}

function Get-Dependencies {
    param ([string]$Repository, [int]$Number, [string]$Direction)

    # jq string literals need double quotes, which Windows PowerShell 5.1 cannot pass to a native command intact:
    # emit plain arrays and filter here.
    $result = Invoke-Gh -Arguments @("api", "repos/$Repository/issues/$Number/dependencies/$Direction", "--paginate", "--jq", '.[] | [.repository.full_name, .number, .state]')
    $entries = @()
    foreach ($line in $result.Lines) {
        if ($line.Trim() -eq "") {
            continue
        }
        $values = $line | ConvertFrom-Json
        $entries += [pscustomobject]@{ Issue = "$($values[0])#$($values[1])"; State = [string]$values[2] }
    }
    return [pscustomobject]@{ Ok = ($result.ExitCode -eq 0); Error = $result.Error; Entries = $entries }
}

function Add-Dependencies {
    param ([string]$Repository, [int]$Number, [string[]]$References)

    $failed = 0
    foreach ($reference in $References) {
        $blocker = Resolve-IssueReference -Reference $reference -DefaultRepository $Repository
        $label = "$($blocker.Repository)#$($blocker.Number)"
        if ($WhatIf) {
            Write-Host "would add: $Repository#$Number blocked by $label" -ForegroundColor DarkGray
            continue
        }
        $idResult = Invoke-Gh -Arguments @("api", "repos/$($blocker.Repository)/issues/$($blocker.Number)", "--jq", ".id")
        if ($idResult.ExitCode -ne 0) {
            Write-Host "blocked by ${label}: blocker not found ($($idResult.Error))" -ForegroundColor Red
            $failed++
            continue
        }
        $postResult = Invoke-Gh -Arguments @("api", "-X", "POST", "repos/$Repository/issues/$Number/dependencies/blocked_by", "-F", "issue_id=$($idResult.Text.Trim())")
        if ($postResult.ExitCode -ne 0 -and $postResult.Error -notmatch 'already') {
            Write-Host "blocked by ${label}: POST failed ($($postResult.Error))" -ForegroundColor Red
            $failed++
            continue
        }
        $verify = Get-Dependencies -Repository $blocker.Repository -Number $blocker.Number -Direction "blocking"
        if (@($verify.Entries | Where-Object { $_.Issue -eq "$Repository#$Number" }).Count -gt 0) {
            Write-Host "blocked by ${label}: set, verified" -ForegroundColor Green
        } else {
            Write-Host "blocked by ${label}: NOT verified - the blocker's 'blocking' list lacks $Repository#$Number" -ForegroundColor Red
            $failed++
        }
    }
    return $failed
}

# --- validate the invocation ---
$Action = $Action.ToLower()
if (@("create", "comment", "close", "block") -notcontains $Action) {
    Write-Host "First argument: Create, Comment, Close or Block." -ForegroundColor Red
    exit 2
}

if ($Issue -match '^(.+)#(\d+)$') {
    if ($Repo -eq "") {
        $Repo = $Matches[1]
    }
    $Issue = $Matches[2]
}
$Issue = $Issue.TrimStart('#')

$repository = Resolve-Repository -Name $Repo
if ($repository -eq "") {
    Write-Host "No -Repo given and the current directory has no GitHub origin." -ForegroundColor Red
    exit 2
}

if ($Action -ne "create" -and $Issue -notmatch '^\d+$') {
    Write-Host "$Action needs -Issue <number> or '<repo>#<number>'." -ForegroundColor Red
    exit 2
}

# 'PowerShell -File' hands a list parameter over as one comma-joined string
$BlockedBy = @($BlockedBy | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
$Labels = @($Labels | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })

foreach ($reference in $BlockedBy) {
    if ($null -eq (Resolve-IssueReference -Reference $reference -DefaultRepository $repository)) {
        Write-Host "-BlockedBy '$reference': expected '<repo>#<number>', '<owner>/<repo>#<number>' or '#<number>'." -ForegroundColor Red
        exit 2
    }
}

$previousEncoding = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch {
    $previousEncoding = $null
}

try {
    switch ($Action) {
        "create" {
            $problems = @()
            if ($Title.Trim() -eq "") { $problems += "-Title" }
            if ($types -notcontains $Type) { $problems += "-Type ($($types -join '|'))" }
            if ($priorities -notcontains $Priority) { $problems += "-Priority ($($priorities -join '|'))" }
            if ($tiers -notcontains $Ai) { $problems += "-Ai ($($tiers -join '|'))" }
            if ($Assignee.Trim() -eq "") { $problems += "-Assignee" }
            if ($problems.Count -gt 0) {
                Write-Host "Create needs: $($problems -join ', ')." -ForegroundColor Red
                exit 2
            }
            $body = Read-BodyFile -Path $BodyFile
            $labelNames = @("type: $Type", "priority: $Priority", "ai: $Ai") + @($Labels | Where-Object { $_.Trim() -ne "" })
            if ($WhatIf) {
                Write-Host "would create in ${repository}: '$Title' [$($labelNames -join ', ')] assignee $Assignee, body $($body.Length) chars" -ForegroundColor DarkGray
                $null = Add-Dependencies -Repository $repository -Number 0 -References $BlockedBy
                exit 0
            }
            $payload = @{ title = $Title; body = $body; labels = $labelNames; assignees = @($Assignee) }
            $result = Invoke-GhJson -Method "POST" -Path "repos/$repository/issues" -Payload $payload -Filter '.number'
            if ($result.ExitCode -ne 0) {
                Write-Host "Create failed: $($result.Error)" -ForegroundColor Red
                exit 1
            }
            $number = [int]$result.Text.Trim()
            Write-Host "created $repository#$number  https://github.com/$repository/issues/$number" -ForegroundColor Green
            $failed = Add-Dependencies -Repository $repository -Number $number -References $BlockedBy
            if ($failed -gt 0) {
                exit 1
            }
            exit 0
        }
        "comment" {
            $body = Read-BodyFile -Path $BodyFile
            if ($WhatIf) {
                Write-Host "would comment on $repository#${Issue}: $($body.Length) chars" -ForegroundColor DarkGray
                exit 0
            }
            $result = Invoke-GhJson -Method "POST" -Path "repos/$repository/issues/$Issue/comments" -Payload @{ body = $body } -Filter '.html_url'
            if ($result.ExitCode -ne 0) {
                Write-Host "Comment failed: $($result.Error)" -ForegroundColor Red
                exit 1
            }
            Write-Host "commented $repository#$Issue  $($result.Text.Trim())" -ForegroundColor Green
            exit 0
        }
        "block" {
            if ($BlockedBy.Count -eq 0) {
                Write-Host "Block needs -BlockedBy." -ForegroundColor Red
                exit 2
            }
            $failed = Add-Dependencies -Repository $repository -Number ([int]$Issue) -References $BlockedBy
            if ($failed -gt 0) {
                exit 1
            }
            exit 0
        }
        "close" {
            $body = ""
            if (-not $NoComment) {
                if ($BodyFile -eq "") {
                    Write-Host "Close posts a resolution comment: pass -BodyFile, or -NoComment to close without one." -ForegroundColor Red
                    exit 2
                }
                $body = Read-BodyFile -Path $BodyFile
            }

            $openBlockers = @((Get-Dependencies -Repository $repository -Number ([int]$Issue) -Direction "blocked_by").Entries | Where-Object { $_.State -eq "open" } | ForEach-Object { $_.Issue })
            if ($openBlockers.Count -gt 0) {
                Write-Host "warning: still blocked by $($openBlockers -join ', ') - explain in the comment and DELETE the dependency ('GitHub - Issues.md' section 5)." -ForegroundColor Yellow
            }

            if ($WhatIf) {
                Write-Host "would close $repository#$Issue as $Reason with a $($body.Length)-char comment" -ForegroundColor DarkGray
                exit 0
            }
            if (-not $NoComment) {
                $comment = Invoke-GhJson -Method "POST" -Path "repos/$repository/issues/$Issue/comments" -Payload @{ body = $body } -Filter '.html_url'
                if ($comment.ExitCode -ne 0) {
                    Write-Host "Resolution comment failed, issue left open: $($comment.Error)" -ForegroundColor Red
                    exit 1
                }
                Write-Host "commented $($comment.Text.Trim())"
            }
            $close = Invoke-GhJson -Method "PATCH" -Path "repos/$repository/issues/$Issue" -Payload @{ state = "closed"; state_reason = $Reason } -Filter '.state'
            if ($close.ExitCode -ne 0) {
                Write-Host "Close failed: $($close.Error)" -ForegroundColor Red
                exit 1
            }
            Write-Host "closed $repository#$Issue ($Reason)" -ForegroundColor Green

            # Closing a blocker does not close or resume its dependents - report each one
            $dependents = @((Get-Dependencies -Repository $repository -Number ([int]$Issue) -Direction "blocking").Entries | Where-Object { $_.State -eq "open" } | ForEach-Object { $_.Issue })
            foreach ($dependent in $dependents) {
                $reference = Resolve-IssueReference -Reference $dependent -DefaultRepository $repository
                $others = @((Get-Dependencies -Repository $reference.Repository -Number $reference.Number -Direction "blocked_by").Entries | Where-Object { $_.State -eq "open" } | ForEach-Object { $_.Issue })
                if ($others.Count -eq 0) {
                    Write-Host "unblocked: $dependent - resume it or comment on it" -ForegroundColor Cyan
                } else {
                    Write-Host "still blocked: $dependent by $($others -join ', ')"
                }
            }
            exit 0
        }
    }
} finally {
    if ($null -ne $previousEncoding) {
        [Console]::OutputEncoding = $previousEncoding
    }
}
