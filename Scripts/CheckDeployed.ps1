<#
.SYNOPSIS
    Is the deployed WebAPI current? Compares every DiGi assembly the host reports with the local repositories.
.DESCRIPTION
    Read-only. Fetches '/information/version' from the host, maps each DiGi assembly (service, WebAPI and every
    extension) onto the local repository whose project builds it, and reports per repository:
      - deployed version and build time (UTC, the 'Revision' stamp of 'Directory.Build.props');
      - the local version, when 'Directory.Build.props' now says something else;
      - code commits on the local branch made after that build (commits touching only '.agents/', 'documentation/',
        'Scripts/', '.config/' or '*.md' are ignored - they never change what ships). With a key the host also reports the built commit
        hash, and the count becomes exact ('<hash>..HEAD');
      - uncommitted files.
    Third-party assemblies (no 14-digit build stamp) are ignored. By default only repositories that need attention
    are listed, then one summary line. Replaces the '/information/version' call plus a 'git log' per repository.
.PARAMETER Repo
    Detail for one repository ('DiGi.GIS.PostgreSQL', 'bodyplan'): every assembly it ships and the commits since
    the build.
.PARAMETER HostUri
    The WebAPI host (default https://api.digiproject.uk).
.PARAMETER Key
    API key for the 'key' header; adds the built commit hash. Defaults to 'Key' in
    'user files/WebAPI_Diagnostics.conf' when that file exists. Never printed.
.PARAMETER All
    List every deployed repository, current ones included.
.PARAMETER Json
    Emit one compressed JSON array instead of text.
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CheckDeployed.ps1"
.EXAMPLE
    PowerShell -NoProfile -ExecutionPolicy Bypass -File ".\CheckDeployed.ps1" -Repo "DiGi.GIS.PostgreSQL"
#>
param (
    [string]$Repo = "",

    [string]$HostUri = "https://api.digiproject.uk",

    [string]$Key = "",

    [switch]$All,

    [switch]$Json
)

$ErrorActionPreference = "Stop"

$baseDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$gitHubRoot = Split-Path $baseDir -Parent
$maintenanceDir = (Resolve-Path "$PSScriptRoot\..").Path

function Invoke-Git {
    param ([string]$Path, [string[]]$Arguments)

    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & git -C $Path @Arguments 2>$null
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ ExitCode = $exitCode; Lines = @($output | ForEach-Object { [string]$_ } | Where-Object { $_ -ne "" }) }
}

function Get-LocalVersion {
    param ([string]$Path)

    $propsPath = Join-Path $Path "Directory.Build.props"
    if (-not (Test-Path $propsPath)) {
        return ""
    }
    $text = [System.IO.File]::ReadAllText($propsPath)
    $parts = @()
    foreach ($name in @("Major", "Minor", "Build")) {
        if ($text -match "<$name>\s*(\d+)\s*</$name>") {
            $parts += $Matches[1]
        } else {
            return ""
        }
    }
    return $parts -join "."
}

# --- the key (never printed) ---
if ($Key -eq "") {
    $confPath = Join-Path $maintenanceDir "user files\WebAPI_Diagnostics.conf"
    if (Test-Path $confPath) {
        foreach ($line in [System.IO.File]::ReadAllLines($confPath)) {
            if ($line -match '^\s*Key\s*=\s*"?([^"]*)"?\s*$') {
                $Key = $Matches[1].Trim()
            }
        }
    }
}

# --- deployed versions ---
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
}
$headers = @{}
if ($Key -ne "") {
    $headers["key"] = $Key
}
$uri = $HostUri.TrimEnd('/') + "/information/version"
try {
    $response = Invoke-WebRequest -Uri $uri -Headers $headers -UseBasicParsing -TimeoutSec 60
    $information = [System.Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray()) | ConvertFrom-Json
} catch {
    Write-Host "Cannot read ${uri}: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$assemblies = @()
$assemblies += [pscustomobject]@{ Name = "DiGi.WebAPI.WindowsService"; Version = [string]$information.ServiceInformationalVersion }
$assemblies += [pscustomobject]@{ Name = "DiGi.WebAPI"; Version = [string]$information.WebAPIInformationalVersion }
foreach ($extension in @($information.Extensions)) {
    $assemblies += [pscustomobject]@{ Name = [string]$extension.Name; Version = [string]$extension.InformationalVersion }
}

# --- project name -> repository folder (DiGi repositories two levels deep, owner folders' repositories three) ---
$repositoryRoots = @(Get-ChildItem -Path $baseDir -Directory | Where-Object { Test-Path (Join-Path $_.FullName ".git") })
foreach ($ownerFolder in @(Get-ChildItem -Path $gitHubRoot -Directory | Where-Object { $_.FullName -ne $baseDir })) {
    $repositoryRoots += @(Get-ChildItem -Path $ownerFolder.FullName -Directory | Where-Object { Test-Path (Join-Path $_.FullName ".git") })
}
$projectIndex = @{}
foreach ($root in $repositoryRoots) {
    foreach ($pattern in @("*\*.csproj", "*\*\*.csproj")) {
        foreach ($project in @(Get-ChildItem -Path (Join-Path $root.FullName $pattern) -ErrorAction SilentlyContinue)) {
            if (-not $projectIndex.ContainsKey($project.BaseName)) {
                $projectIndex[$project.BaseName] = $root.FullName
            }
        }
    }
}

# --- group deployed DiGi assemblies by repository ---
$versionPattern = '^(\d+\.\d+\.\d+)\.(\d{14})(?:\+([0-9a-fA-F]{7,40}))?'
$groups = [ordered]@{}
$unmapped = @()
foreach ($assembly in $assemblies) {
    if ($assembly.Version -notmatch $versionPattern) {
        continue
    }
    $entry = [pscustomobject]@{ Name = $assembly.Name; Version = $Matches[1]; Stamp = $Matches[2]; Hash = $Matches[3] }
    if (-not $projectIndex.ContainsKey($assembly.Name)) {
        $unmapped += $entry
        continue
    }
    $path = $projectIndex[$assembly.Name]
    if (-not $groups.Contains($path)) {
        $groups[$path] = @()
    }
    $groups[$path] += $entry
}

if ($Repo -ne "") {
    $selected = @($groups.Keys | Where-Object { (Split-Path $_ -Leaf) -eq $Repo })
    if ($selected.Count -eq 0) {
        Write-Host "'$Repo' ships nothing the host reports (deployed: $((@($groups.Keys | ForEach-Object { Split-Path $_ -Leaf }) | Sort-Object) -join ', '))." -ForegroundColor Red
        exit 2
    }
    $paths = $selected
} else {
    $paths = @($groups.Keys)
}

$excludes = @(".", ":(exclude).agents", ":(exclude)documentation", ":(exclude)Scripts", ":(exclude).config", ":(exclude)*.md")
$results = @()
foreach ($path in $paths) {
    $entries = @($groups[$path])
    $oldest = @($entries | Sort-Object Stamp)[0]
    $deployedVersions = @($entries | ForEach-Object { $_.Version } | Sort-Object -Unique)
    $hashes = @($entries | Where-Object { $_.Hash } | ForEach-Object { $_.Hash } | Sort-Object -Unique)
    $built = [DateTime]::ParseExact($oldest.Stamp, "yyyyMMddHHmmss", [Globalization.CultureInfo]::InvariantCulture)
    $builtText = $built.ToString("yyyy-MM-dd HH:mm") + "Z"

    $branch = (Invoke-Git -Path $path -Arguments @("rev-parse", "--abbrev-ref", "HEAD")).Lines -join ""
    $localVersion = Get-LocalVersion -Path $path
    $dirty = @((Invoke-Git -Path $path -Arguments @("status", "--porcelain")).Lines).Count

    $basis = "time"
    $commits = @()
    if ($hashes.Count -eq 1 -and (Invoke-Git -Path $path -Arguments @("cat-file", "-e", "$($hashes[0])^{commit}")).ExitCode -eq 0) {
        $basis = "hash"
        $commits = (Invoke-Git -Path $path -Arguments (@("log", "--format=%h %cs %s", "$($hashes[0])..HEAD", "--") + $excludes)).Lines
    } else {
        $since = $built.ToString("yyyy-MM-ddTHH:mm:ss") + "Z"
        $commits = (Invoke-Git -Path $path -Arguments (@("log", "--format=%h %cs %s", "--since=$since", "HEAD", "--") + $excludes)).Lines
    }

    $issues = @()
    if ($deployedVersions.Count -gt 1) {
        $issues += "mixed versions $($deployedVersions -join '/')"
    }
    if ($localVersion -ne "" -and $deployedVersions -notcontains $localVersion) {
        $issues += "local $localVersion"
    }
    if ($commits.Count -gt 0) {
        $issues += "$($commits.Count) code commit(s) after build"
    }
    if ($dirty -gt 0) {
        $issues += "$dirty uncommitted"
    }

    $results += [pscustomobject]@{
        Repository = (Split-Path $path -Leaf)
        Path       = $path
        Branch     = $branch
        Deployed   = ($deployedVersions -join "/")
        Built      = $builtText
        Hash       = ($hashes -join "/")
        Local      = $localVersion
        Basis      = $basis
        Commits    = $commits
        Dirty      = $dirty
        Issues     = $issues
        Assemblies = $entries
    }
}
$results = @($results | Sort-Object Repository)
$attention = @($results | Where-Object { $_.Issues.Count -gt 0 })
$unmappedDiGi = @($unmapped | Where-Object { $_.Name -like "DiGi*" -or $_.Name -like "bodyplan*" })

if ($Json) {
    $output = @($results | ForEach-Object {
        [ordered]@{
            Repository = $_.Repository; Branch = $_.Branch; Deployed = $_.Deployed; Built = $_.Built; Hash = $_.Hash
            Local = $_.Local; Basis = $_.Basis; Commits = @($_.Commits); Dirty = $_.Dirty; Issues = @($_.Issues)
            Assemblies = @($_.Assemblies | ForEach-Object { $_.Name })
        }
    })
    Write-Output (ConvertTo-Json -InputObject @{ Host = $HostUri; Repositories = $output; Unmapped = @($unmappedDiGi | ForEach-Object { $_.Name }) } -Depth 5 -Compress)
    exit 0
}

if ($Repo -ne "") {
    $result = $results[0]
    $color = "Green"
    if ($result.Issues.Count -gt 0) {
        $color = "Yellow"
    }
    Write-Host "$($result.Repository) [$($result.Branch)]  deployed $($result.Deployed) built $($result.Built)" -ForegroundColor Cyan
    if ($result.Hash -ne "") {
        Write-Host "built from: $($result.Hash)"
    }
    if ($result.Issues.Count -eq 0) {
        Write-Host "current" -ForegroundColor $color
    } else {
        Write-Host ($result.Issues -join "; ") -ForegroundColor $color
    }
    Write-Host "assemblies: $(@($result.Assemblies | ForEach-Object { "$($_.Name) $($_.Version).$($_.Stamp)" }) -join ', ')"
    if ($result.Commits.Count -gt 0) {
        Write-Host "--- code commits after the build (by $($result.Basis)) ---" -ForegroundColor DarkGray
        foreach ($line in @($result.Commits | Select-Object -First 30)) {
            Write-Host "  $line"
        }
        if ($result.Commits.Count -gt 30) {
            Write-Host "  ... $($result.Commits.Count - 30) more" -ForegroundColor DarkGray
        }
    }
    exit 0
}

$shown = $attention
if ($All) {
    $shown = $results
}
foreach ($result in $shown) {
    $line = "{0,-28} {1,-8} built {2}" -f $result.Repository, $result.Deployed, $result.Built
    if ($result.Issues.Count -eq 0) {
        Write-Host "$line  current" -ForegroundColor Green
    } else {
        Write-Host "$line  $($result.Issues -join '; ')" -ForegroundColor Yellow
    }
}
foreach ($entry in $unmappedDiGi) {
    Write-Host "$($entry.Name) $($entry.Version): no local project builds it" -ForegroundColor DarkGray
}
$basisText = "build time"
if (@($results | Where-Object { $_.Basis -eq "hash" }).Count -gt 0) {
    $basisText = "built commit"
}
Write-Host "$($results.Count) deployed repositories: $($results.Count - $attention.Count) current, $($attention.Count) need attention (compared by $basisText; host $HostUri)."
exit 0
