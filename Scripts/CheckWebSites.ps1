<#
.SYNOPSIS
    Checks on the web server that the updated IIS sites are whole and that their sessions end as they should.

.DESCRIPTION
    Read-only: it changes no file, no setting and no application pool, and signs nobody in or out. Runs on the web server,
    as administrator, in Windows PowerShell 5.1 or PowerShell 7, from 'Scripts\AWOW' beside UpdateWebSites.ps1.

    1. Files: 'UpdateWebSites.ps1 -Preview' finds the folder of each site in IIS and compares it with the deployed one.
    2. Settings: which setting files each site has and when they were written, and whether the key file of the AI models
       is there. No content is read or shown.
    3. Pages, over the public address: private pages without a session and with a made-up one, the sign-in notices, the
       public pages, and whether the scripts and styles a page links are the deployed ones.
    4. Logs: errors each site has written since its program was updated. E-mail addresses are masked.

    What needs a signed-in person, a phone or a computer that sleeps is listed at the end; no script can answer it.

    Exit codes: 0 everything passed, 1 a check failed, 2 a check could not be made.

.PARAMETER Source
    The software directory. Default: two folders above this script's folder.

.PARAMETER SkipFiles
    Only the checks over the public address, which need no administrator and run on any computer.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File ".\CheckWebSites.ps1"

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File ".\CheckWebSites.ps1" -SkipFiles
#>
[CmdletBinding()]
param (
    [string]$Source = "",
    [switch]$SkipFiles
)

$ErrorActionPreference = "Stop"

$counts = @{ Passed = 0; Failed = 0; Unknown = 0 }

function Write-Check {
    param([ValidateSet("Passed", "Failed", "Unknown")][string]$Result, [string]$Text)

    $counts[$Result]++
    $label, $color = switch ($Result) {
        "Passed" { "[ OK ]", "Green" }
        "Failed" { "[FAIL]", "Red" }
        "Unknown" { "[ ?? ]", "Yellow" }
    }

    Write-Host "$label $Text" -ForegroundColor $color
}

# One request, no redirect followed. Status 0: no answer.
function Get-Page {
    param([string]$Uri, [string]$Token = "")

    $path_Body = [System.IO.Path]::GetTempFileName()
    $path_Headers = [System.IO.Path]::GetTempFileName()
    try {
        $arguments = @("-s", "--max-time", "30", "-D", $path_Headers, "-o", $path_Body, "-w", "%{http_code}")
        if ($Token) {
            $arguments += @("-H", "Cookie: digi_user_token=$Token")
        }

        $status = [int](& curl.exe @arguments $Uri)
        $headers = @([System.IO.File]::ReadAllLines($path_Headers))
        return [pscustomobject]@{
            Status = $status
            Location = [string](@($headers | Where-Object { $_ -match '\ALocation:' } | ForEach-Object { ($_ -split ":", 2)[1].Trim() }) | Select-Object -First 1)
            Cookies = @($headers | Where-Object { $_ -match '\ASet-Cookie:' })
            IsStored = @($headers | Where-Object { $_ -match '\ACache-Control:.*no-store' }).Count -eq 0
            Body = [System.IO.File]::ReadAllText($path_Body)
        }
    }
    finally {
        Remove-Item -LiteralPath $path_Body, $path_Headers -Force
    }
}

# Line endings and a byte order mark do not count.
function Get-Normalized {
    param([string]$Text)

    return $Text.TrimStart([char]0xFEFF).Replace("`r", "")
}

$sites = @(
    [pscustomobject]@{
        Name = "DiGi.GIS.WebAPI.UI"
        Uri = "https://gis.digiproject.uk"
        Private = @("/settings/account", "/settings/integrations", "/settings/nodes", "/ortodata", "/ortodata?countyid=1465&reference=PL.1%2F2", "/buildingshape", "/nodes/map?id=aaaaaaaa-1111-4111-8111-111111111111", "/assistant")
        Public = @("/", "/about", "/typology")
        Scripts = @("js/ortodata.js", "js/ortodata-area.js", "js/building-shape.js", "js/results-map.js", "js/harness-chat.js", "js/user-models.js")
    },
    [pscustomobject]@{
        Name = "DiGi.WebAPI.UI"
        Uri = "https://digi.digiproject.uk"
        Private = @("/settings/account", "/settings/integrations", "/settings/nodes")
        Public = @("/", "/about", "/view3d")
        Scripts = @("js/user-models.js")
    }
)

$directories = @{}

if (-not $Source) {
    $Source = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
}

# --- 1. Files ---
if (-not $SkipFiles) {
    Write-Host "`n1. Files" -ForegroundColor Cyan
    $path_Update = Join-Path $PSScriptRoot "UpdateWebSites.ps1"
    if (-not (Test-Path -LiteralPath $path_Update)) {
        Write-Check Unknown "UpdateWebSites.ps1 is not beside this script, so the files were not compared."
    }
    else {
        foreach ($site in $sites) {
            $shell = (Get-Process -Id $PID).Path
            $lines = @(& $shell -NoProfile -ExecutionPolicy Bypass -File $path_Update -Name $site.Name -Source $Source -Preview | ForEach-Object { [string]$_ })
            $exitCode = $LASTEXITCODE
            $text = $lines -join "`n"

            if ($text -match "(?m)^$([regex]::Escape($site.Name)): .+ -> (.+?)\s*$") {
                $directories[$site.Name] = $Matches[1]
            }

            if ($exitCode -ne 0 -or $text -notmatch 'To copy: (\d+)\. Old program files to remove: (\d+)\.') {
                Write-Check Unknown "$($site.Name): the comparison did not run."
                $lines | Where-Object { $_.Trim() } | ForEach-Object { Write-Host "         $_" }
                continue
            }

            $copies, $removals = [int]$Matches[1], [int]$Matches[2]
            if ($copies + $removals -eq 0) {
                Write-Check Passed "$($site.Name): every file is the deployed one."
            }
            else {
                Write-Check Failed "$($site.Name): $copies file(s) differ from the deployed ones, $removals old program file(s) are left."
                $lines | Where-Object { $_ -match '\A  (settings|removed)' } | ForEach-Object { Write-Host "       $_" }
            }
        }
    }

    # --- 2. Settings ---
    Write-Host "`n2. Settings (names and dates only)" -ForegroundColor Cyan
    foreach ($site in $sites | Where-Object { $directories.ContainsKey($_.Name) }) {
        Write-Host "  $($site.Name)"
        Get-ChildItem -LiteralPath $directories[$site.Name] -File -Force |
            Where-Object { $_.Name -match '\.(conf|config)$|\A(appsettings|Harness).*\.json$' } |
            Sort-Object Name |
            ForEach-Object { Write-Host ("    {0:yyyy-MM-dd HH:mm}  {1}" -f $_.LastWriteTime, $_.Name) }
    }

    $path_Keys = [System.Environment]::GetEnvironmentVariable("DIGI_MODEL_KEYS_PATH", "Machine")
    if (-not $path_Keys) {
        Write-Check Unknown "DIGI_MODEL_KEYS_PATH is not set for this machine. Own AI models cannot be stored without it."
    }
    elseif (-not (Test-Path -LiteralPath $path_Keys -PathType Leaf)) {
        Write-Check Failed "The key file DIGI_MODEL_KEYS_PATH names is not there. Restore it from its backup; never create a new one."
    }
    elseif (@($directories.Values | Where-Object { $path_Keys.StartsWith("$_\", [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0) {
        Write-Check Failed "The key file of the AI models lies inside a site's folder. It belongs outside."
    }
    else {
        Write-Check Passed ("The key file of the AI models is there, outside the sites, last written {0:yyyy-MM-dd HH:mm}." -f (Get-Item -LiteralPath $path_Keys -Force).LastWriteTime)
    }
}

# --- 3. Pages ---
Write-Host "`n3. Pages" -ForegroundColor Cyan
foreach ($site in $sites) {
    $problems = @()
    foreach ($path in $site.Private) {
        $location = "/login?returnUrl=" + [System.Uri]::EscapeDataString($path)

        $page = Get-Page "$($site.Uri)$path"
        if ($page.Status -ne 302 -or $page.Location -cne $location) {
            $problems += "$path without a session: $($page.Status) $($page.Location)"
        }

        $page = Get-Page "$($site.Uri)$path" "made-up"
        if ($page.Status -ne 302 -or $page.Location -cne "$location&reason=ended") {
            $problems += "$path with a made-up session: $($page.Status) $($page.Location)"
        }
        elseif (@($page.Cookies | Where-Object { $_ -match 'digi_user_token=;.*1970' }).Count -eq 0) {
            $problems += "$path with a made-up session: the cookie is not deleted"
        }
    }

    if ($problems.Count -eq 0) {
        Write-Check Passed "$($site.Name): $($site.Private.Count) private addresses lead to the sign-in page, and a dead cookie is deleted."
    }
    else {
        Write-Check Failed "$($site.Name): private pages"
        $problems | ForEach-Object { Write-Host "         $_" }
    }

    $body_Ended = (Get-Page "$($site.Uri)/login?reason=ended").Body
    $body_SignedOut = (Get-Page "$($site.Uri)/login?reason=signedout").Body
    $page_Other = Get-Page "$($site.Uri)/login?reason=other"
    $isNoticed = $body_Ended.Contains("Your session has ended. Sign in to continue.") -and $body_SignedOut.Contains("You have been logged out.") -and $page_Other.Status -eq 200 -and -not $page_Other.Body.Contains("digi-session-reason")
    Write-Check $(if ($isNoticed) { "Passed" } else { "Failed" }) "$($site.Name): the sign-in page says why the visitor is there."

    $page_Session = Get-Page "$($site.Uri)/user/session" "made-up"
    Write-Check $(if ($page_Session.Status -eq 401 -and -not $page_Session.IsStored) { "Passed" } else { "Failed" }) "$($site.Name): a made-up session is refused and the answer is not stored (status $($page_Session.Status))."

    # The pages link their files with a version. The bare address may still give an old copy of the proxy.
    $links = @()
    $problems = @()
    foreach ($path in $site.Public) {
        $page = Get-Page "$($site.Uri)$path"
        if ($page.Status -ne 200) {
            $problems += "$path answers $($page.Status)"
        }

        if (-not $page.Body.Contains("/css/session.css?v=")) {
            $problems += "$path does not link css/session.css"
        }

        $links += @([regex]::Matches($page.Body, '(?:src|href)="/((?:js|css)/[^"?]+\?v=[^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    }

    Write-Check $(if ($problems.Count -eq 0) { "Passed" } else { "Failed" }) "$($site.Name): public pages open$(if ($problems) { ': ' + ($problems -join '; ') })."

    $directory = $directories[$site.Name]
    if (-not $directory) {
        Write-Check Unknown "$($site.Name): the folder of the site is not known, so its scripts were not compared."
        continue
    }

    $links = @($links | Select-Object -Unique)
    $stamp = [System.Guid]::NewGuid().ToString("N")
    $links += @($site.Scripts | ForEach-Object { "$_`?check=$stamp" })
    $problems = @($links | Where-Object {
        $path_File = Join-Path "$directory\wwwroot" (($_ -split "\?")[0].Replace("/", "\"))
        -not (Test-Path -LiteralPath $path_File) -or (Get-Normalized (Get-Page "$($site.Uri)/$_").Body) -cne (Get-Normalized ([System.IO.File]::ReadAllText($path_File)))
    } | ForEach-Object { ($_ -split "\?")[0] })
    Write-Check $(if ($problems.Count -eq 0) { "Passed" } else { "Failed" }) "$($site.Name): $($links.Count) scripts and styles reach the visitor as deployed$(if ($problems) { ', except ' + ($problems -join ', ') })."
}

# --- 4. Logs ---
if (-not $SkipFiles) {
    Write-Host "`n4. Logs" -ForegroundColor Cyan
    foreach ($site in $sites | Where-Object { $directories.ContainsKey($_.Name) }) {
        $directory = $directories[$site.Name]

        # A copied file keeps the time of its build, so errors of the old version between the build and the update count too.
        $since = (Get-Item -LiteralPath "$directory\$($site.Name).dll").LastWriteTime

        # By the day in the name: Windows lists an old time for a file the site still holds open. The newest one of an
        # earlier day is read too, for the time of the last entry.
        $files_All = @(Get-ChildItem -LiteralPath "$directory\logs" -Filter "log-*.txt" -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '\Alog-\d{8}' } | Sort-Object Name)
        $files = @($files_All | Where-Object { $_.Name.Substring(4, 8) -ge $since.ToString("yyyyMMdd") })
        if ($files.Count -eq 0) {
            $files = @($files_All | Select-Object -Last 1)
        }

        if ($files.Count -eq 0) {
            Write-Check Unknown "$($site.Name): there is no log at all. May its application pool write to the folder 'logs'?"
            continue
        }

        $errors = @()
        $last = $null
        foreach ($file in $files) {
            # The site may be writing the file.
            $stream = New-Object System.IO.FileStream($file.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $reader = New-Object System.IO.StreamReader($stream)
            try {
                while ($null -ne ($line = $reader.ReadLine())) {
                    if ($line -notmatch '\A(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\S* \S+ \[(\w{3})\]') {
                        continue
                    }

                    $level = $Matches[2]
                    $time = [datetime]::ParseExact($Matches[1], "yyyy-MM-dd HH:mm:ss", [cultureinfo]::InvariantCulture)
                    if ($null -eq $last -or $time -gt $last) {
                        $last = $time
                    }

                    if ($time -ge $since -and $level -in "ERR", "FTL") {
                        $errors += $line -replace '[\w.+-]+@[\w-]+\.[\w.-]+', '<e-mail>'
                    }
                }
            }
            finally {
                $reader.Dispose()
            }
        }

        if ($errors.Count -eq 0) {
            Write-Check Passed "$($site.Name): no error since the build of $($since.ToString('yyyy-MM-dd HH:mm')). Last entry: $(if ($last) { $last.ToString('yyyy-MM-dd HH:mm') } else { 'none' })."
        }
        else {
            Write-Check Unknown "$($site.Name): $($errors.Count) error(s) since the build of $($since.ToString('yyyy-MM-dd HH:mm')). The last ones, to be read by a person:"
            $errors | Select-Object -Last 5 | ForEach-Object { Write-Host "         $($_.Substring(0, [Math]::Min(220, $_.Length)))" }
        }
    }
}

Write-Host "`nBy hand, in a browser with a test account" -ForegroundColor Cyan
@(
    "Log out and Back on every private page of both sites",
    "Two tabs: a log out in one ends the other",
    "Unsaved work: a note, an outline, an edit in the 3D View",
    "The same on a phone",
    "More than an hour of work without being signed out",
    "A private page open while the computer sleeps for two hours"
) | ForEach-Object { Write-Host "  - $_" }

Write-Host "`nPassed: $($counts.Passed). Failed: $($counts.Failed). Not checked or to be read: $($counts.Unknown)."
if ($counts.Failed -gt 0) {
    exit 1
}

if ($counts.Unknown -gt 0) {
    exit 2
}

exit 0
