#Requires -Version 7.0
<#
.SYNOPSIS
    LocalModelServer.ps1 - helper CLI for a local LM Studio model server used by agent and sub-agent (child) sessions.

.DESCRIPTION
    Wraps the checks and operations described in documentation/AI Guidelines/Maintenance - Local Model Server.md:

      status      Loaded model, context, parallel slots, KV mode, VRAM, budgets, per-model defaults.
      preflight   Pass/fail gate before starting local agent/child sessions (-Fix reloads the default profile).
      profile     list | show | apply <Name>   Named load profiles (writes per-model defaults, reloads, verifies).
      logs        Shared read of the (locked) LM Studio server log: context errors, timings, slot config.
      tokens      Estimate tokens for files/globs (content-aware heuristic, ~+/-10%); -Exact asks the server.
      reasoning   show | <tokens> | off   Server-side thinking budget per response (no reload needed).
      chat        One request with optional file context; prints answer, token usage and speed.
      e2e         End-to-end test: preflight, agent-sized request (Markdown output), 2 concurrent child requests.
      sessions    Token accounting / compactions / errors from Copilot-style session events (read-only).
      mdcheck     Validate Markdown files (one H1, balanced fences, table columns, internal anchors).

    Exit codes: 0 = OK, 1 = a check/request failed, 2 = usage error.
    Read-only except three writers of the LM Studio per-model defaults:
      - `profile apply` (and `preflight -Fix`) writes a timestamped backup and reloads the model - this interrupts
        running local sessions.
      - `reasoning <tokens>|off` writes a timestamped backup. No reload.
      - `chat`, when thinking leaves no answer on a loopback base, sets a temporary thinking budget, retries once and
        restores the file.
    The per-model defaults are a file on THIS machine: with a non-loopback LMS_BASE they do not describe the server.

    Settings: a parameter wins over an environment variable, which wins over `user files\LocalModelServer.conf`
    (template: `files\LocalModelServer.conf`), which wins over the built-in default. Keys: LMS_BASE, LMS_MODEL,
    LMS_CPU_THREADS, LMS_CLIENT_PROMPT_BUDGET, LMS_OUTPUT_RESERVE, LMS_OVERHEAD, LMS_SESSION_ROOT.
    `chat`, `tokens -Exact` and `e2e` send file contents to LMS_BASE - a non-loopback base prints a warning.

.EXAMPLE
    pwsh -NoProfile -File .\LocalModelServer.ps1 status
    pwsh -NoProfile -File .\LocalModelServer.ps1 preflight -Fix
    pwsh -NoProfile -File .\LocalModelServer.ps1 profile apply Agent160k -WhatIf
    pwsh -NoProfile -File .\LocalModelServer.ps1 logs -Errors -Since (Get-Date).AddHours(-2)
    pwsh -NoProfile -File .\LocalModelServer.ps1 tokens "..\documentation\AI Guidelines\*.md"
    pwsh -NoProfile -File .\LocalModelServer.ps1 chat -Prompt "Summarise this class" -Path .\Foo.cs -MaxTokens 4096
    pwsh -NoProfile -File .\LocalModelServer.ps1 reasoning 6144
    pwsh -NoProfile -File .\LocalModelServer.ps1 e2e -ReferencePath "..\documentation\AI Guidelines"
    pwsh -NoProfile -File .\LocalModelServer.ps1 sessions -Last 5 -Errors
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    # Validated in the final switch (not ValidateSet) so an unknown command exits 2 like every other usage error.
    [Parameter(Position = 0)]
    [string]$Command = 'help',

    [Parameter(Position = 1, ValueFromRemainingArguments)]
    [string[]]$Target = @(),

    [string]$Base,
    [string]$Model,
    [int]$OutputReserve = 0,
    [int]$ClientPromptBudget = 0,
    [int]$Overhead = 0,
    [int]$CpuThreads = 0,
    [int]$Need = 0,
    [switch]$Fix,
    [switch]$Json,

    [switch]$Errors,
    [switch]$Timings,
    [switch]$Slots,
    [Nullable[datetime]]$Since,
    [int]$Tail = 40,
    [int]$Files = 1,

    [string[]]$Path = @(),
    [switch]$Recurse,
    [switch]$Exact,
    [string]$Prompt,
    [string]$System = 'You are a concise senior software engineer.',
    [int]$MaxTokens = 4096,
    # budget | none - validated in Invoke-Chat so a bad value exits 2.
    [string]$Reasoning = 'budget',
    [double]$Temperature = 0.2,
    [string]$Out,
    [switch]$ShowReasoning,
    [switch]$Force,

    [string]$OutDir = (Join-Path ([IO.Path]::GetTempPath()) 'LocalModelServer-e2e'),
    [string[]]$ReferencePath = @(),

    [string]$Id,
    [int]$Last = 10,
    [switch]$AllModels,
    [string]$SessionRoot,

    # draft / ledger - validated in Invoke-Draft and Invoke-Ledger so a bad value exits 2.
    [string]$Kind,
    [string]$Style,
    [string[]]$Api = @(),
    [string[]]$Guideline = @(),
    [string]$Project,
    [string]$TestFilter,
    [int]$Retries = 2,
    [string]$Verdict,
    [string]$Note,

    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\user files\LocalModelServer.conf')
)

$ErrorActionPreference = 'Stop'
$script:ExitCode = 0
$script:Cmdlet = $PSCmdlet
$script:Bound = $PSBoundParameters

# Settings: parameter > environment variable > user files\LocalModelServer.conf > built-in default.
$Conf = @{}
if (Test-Path -LiteralPath $ConfigPath) {
    foreach ($confLine in Get-Content -LiteralPath $ConfigPath) {
        $trimmed = $confLine.Trim()
        if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
        $eq = $trimmed.IndexOf('=')
        if ($eq -lt 1) { continue }
        $Conf[$trimmed.Substring(0, $eq).Trim()] = $trimmed.Substring($eq + 1).Trim().Trim('"')
    }
} elseif ($Command -ne 'help') {
    Write-Host "No $ConfigPath - using environment variables and built-in defaults (template: files\LocalModelServer.conf)." -ForegroundColor DarkGray
}

function Get-Setting([string]$Key, $Default) {
    $envValue = [Environment]::GetEnvironmentVariable($Key)
    if ($envValue) { return $envValue }
    if ($Conf[$Key]) { return $Conf[$Key] }
    $Default
}

if (-not $Base) { $Base = Get-Setting 'LMS_BASE' 'http://localhost:1234' }
if (-not $Model) { $Model = Get-Setting 'LMS_MODEL' 'qwen/qwen3.8-27b' }
if ($OutputReserve -le 0) { $OutputReserve = [int](Get-Setting 'LMS_OUTPUT_RESERVE' 16384) }
if ($ClientPromptBudget -le 0) { $ClientPromptBudget = [int](Get-Setting 'LMS_CLIENT_PROMPT_BUDGET' 114688) }
if ($Overhead -le 0) { $Overhead = [int](Get-Setting 'LMS_OVERHEAD' 40800) }
if ($CpuThreads -le 0) { $CpuThreads = [int](Get-Setting 'LMS_CPU_THREADS' 8) }
if (-not $SessionRoot) { $SessionRoot = Get-Setting 'LMS_SESSION_ROOT' (Join-Path $env:USERPROFILE '.copilot\session-state') }
$Base = $Base.TrimEnd('/')

$LmsHome = Join-Path $env:USERPROFILE '.lmstudio'
$LmsExe = Join-Path $LmsHome 'bin\lms.exe'
$LogRoot = Join-Path $LmsHome 'server-logs'
$CfgRoot = Join-Path $LmsHome '.internal\user-concrete-model-default-config'
$BackupRoot = Join-Path $LmsHome '.internal\lmserver-backups'
$DefaultReferenceDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\documentation\AI Guidelines'))

$ReContextError = 'exceeds the available context|Context size has been exceeded|failed to find free space in the KV cache|context_limit'
$ReLogError = "$ReContextError|out of memory|failed to allocate|error loading model|CUDA error"

# Named load profiles. $null = key removed from the per-model defaults (LM Studio default applies).
# Reasoning = server-side thinking budget per response (llm.prediction.reasoning.budgetTokens); $null = unlimited.
$Profiles = [ordered]@{
    Agent131k = @{ Ctx = 131072; Parallel = 1; Unified = $null; Kv = 'q8_0'; Fa = $true; Reasoning = 2048
        Note = 'Default. 1 slot, full speed per request.' }
    Agent160k = @{ Ctx = 163840; Parallel = 1; Unified = $null; Kv = 'q8_0'; Fa = $true; Reasoning = 2048
        Note = 'Long sessions / large analysis. Needs more VRAM headroom.' }
    Agent192k = @{ Ctx = 196608; Parallel = 1; Unified = $null; Kv = 'q8_0'; Fa = $true; Reasoning = 2048
        Note = 'Max practical; close other GPU apps first.' }
    Dual98k   = @{ Ctx = 98304; Parallel = 2; Unified = $false; Kv = 'q8_0'; Fa = $true; Reasoning = 2048
        Note = '2 truly parallel children, each a full 98k slot. Set client max prompt <= 86016.' }
    Legacy90k = @{ Ctx = 90112; Parallel = 4; Unified = $null; Kv = $null; Fa = $null; Reasoning = $null
        Note = 'LM Studio defaults: 4 slots share one 90k pool, f16 KV, unlimited thinking - the failing layout. Rollback/repro only.' }
}
$DefaultProfile = 'Agent131k'
$DefaultReasoningBudget = 2048
$ReasoningKey = 'llm.prediction.reasoning.budgetTokens'

#region helpers ---------------------------------------------------------------------------------------

function Write-Info([string]$Message, [string]$Color = 'Gray') {
    if (-not $Json) { Write-Host $Message -ForegroundColor $Color }
}

function Exit-Usage([string]$Message) {
    Write-Host "Usage error: $Message  (run: .\LocalModelServer.ps1 help)" -ForegroundColor Red
    exit 2
}

function Test-LoopbackBase {
    $hostName = try { ([Uri]$Base).Host } catch { '' }
    $hostName -in 'localhost', '127.0.0.1', '::1', '[::1]'
}

# File contents sent to a non-loopback base leave this machine (and may land in that server's logs).
function Write-RemoteWarning {
    if (-not (Test-LoopbackBase)) {
        Write-Host "WARNING: $Base is not loopback - file contents are sent over the network. Never send secrets or third-party confidential files." -ForegroundColor Yellow
    }
}

function Invoke-Lms([string[]]$Arguments) {
    $exe = if (Test-Path $LmsExe) { $LmsExe } else { (Get-Command lms -ErrorAction SilentlyContinue).Source }
    if (-not $exe) { throw "lms.exe not found ($LmsExe). Is LM Studio installed?" }
    $ErrorActionPreference = 'Continue'
    $out = & $exe @Arguments 2>&1 | ForEach-Object { "$_" }
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($out -join "`n") }
}

function Get-LoadedModels {
    $r = Invoke-Lms @('ps', '--json')
    if ($r.ExitCode -ne 0) { return @() }
    $jsonText = ($r.Output -split "`n" | Where-Object { $_ -match '^\s*[\[{]' }) -join "`n"
    try { @($jsonText | ConvertFrom-Json) } catch { @() }
}

function Test-ServerReachable {
    try { $null = Invoke-RestMethod "$Base/v1/models" -TimeoutSec 10; $true } catch { $false }
}

function Get-ModelInfo {
    try { Invoke-RestMethod "$Base/api/v0/models/$Model" -TimeoutSec 15 } catch { $null }
}

function Get-Vram {
    try {
        $l = (& nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader,nounits | Select-Object -First 1) -split ',\s*'
        [pscustomobject]@{ UsedMiB = [int]$l[0]; TotalMiB = [int]$l[1]; FreeMiB = [int]$l[1] - [int]$l[0] }
    } catch { $null }
}

function Read-SharedText([string]$File) {
    $fs = [IO.File]::Open($File, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try { ([IO.StreamReader]::new($fs)).ReadToEnd() } finally { $fs.Dispose() }
}

function Get-LogLines([string]$Pattern, [int]$FileCount = 1) {
    if (-not (Test-Path $LogRoot)) { return }
    $logFiles = Get-ChildItem $LogRoot -Recurse -Filter *.log -File |
        Sort-Object LastWriteTime -Descending | Select-Object -First $FileCount | Sort-Object LastWriteTime
    foreach ($f in $logFiles) {
        $t = [datetime]::MinValue
        foreach ($line in (Read-SharedText $f.FullName) -split "`r?`n") {
            if ($line.Length -gt 21 -and $line[0] -eq '[' -and $line -match '^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\]') {
                $t = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', $null)
            }
            if ($line -match $Pattern) { [pscustomobject]@{ Time = $t; File = $f.Name; Text = $line.Trim() } }
        }
    }
}

function ConvertTo-SlotConfig($LogLine) {
    if ($LogLine -and $LogLine.Text -match "n_slots = (\d+), n_ctx_slot = (\d+), kv_unified = '(\w+)'") {
        [pscustomobject]@{ Time = $LogLine.Time; Slots = [int]$Matches[1]; CtxPerSlot = [int]$Matches[2]; KvUnified = $Matches[3] -eq 'true' }
    }
}

function Get-SlotConfig { ConvertTo-SlotConfig (Get-LogLines 'n_ctx_slot' 2 | Select-Object -Last 1) }

function Get-ModelConfigPath { Join-Path $CfgRoot (($Model -replace '/', '\') + '.json') }

function Get-ModelDefaults {
    $p = Get-ModelConfigPath
    if (-not (Test-Path $p)) { return @() }
    $doc = Get-Content $p -Raw | ConvertFrom-Json
    foreach ($f in @(@($doc.load.fields) + @($doc.operation.fields) | Where-Object { $_ })) {
        $v = if ($f.value -is [pscustomobject] -and $null -ne $f.value.checked) {
            if ($f.value.checked) { $f.value.value } else { 'off' }
        } else { $f.value }
        [pscustomobject]@{ Key = $f.key -replace '^llm\.(load|prediction)\.(llama\.)?', ''; Value = $v }
    }
}

# Server-side thinking budget (tokens) from the per-model defaults; $null = unlimited (not set or unchecked).
function Get-ReasoningBudget {
    $p = Get-ModelConfigPath
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    $f = @((Get-Content -LiteralPath $p -Raw | ConvertFrom-Json).operation.fields) |
        Where-Object { $_.key -eq $ReasoningKey } | Select-Object -First 1
    if ($f -and $f.value.checked) { [int]$f.value.value }
}

function Format-Budget($Tokens) { if ($null -ne $Tokens) { "$Tokens" } else { 'unlimited' } }

function Backup-ModelConfig {
    $cfg = Get-ModelConfigPath
    if (-not (Test-Path -LiteralPath $cfg)) { return }
    New-Item -ItemType Directory -Force $BackupRoot | Out-Null
    $bak = Join-Path $BackupRoot ("{0}.{1:yyyyMMdd-HHmmss-fff}.json" -f ($Model -replace '[\\/]', '_'), (Get-Date))
    Copy-Item -LiteralPath $cfg $bak -Force
    Write-Info "Backup: $bak"
}

# Writes only the operation (inference) section; LM Studio applies it to the next request without a reload.
function Set-ReasoningBudget([Nullable[int]]$Tokens) {
    $cfg = Get-ModelConfigPath
    if (Test-Path -LiteralPath $cfg) { $doc = Get-Content -LiteralPath $cfg -Raw | ConvertFrom-Json -AsHashtable }
    else {
        New-Item -ItemType Directory -Force (Split-Path $cfg) | Out-Null
        $doc = [ordered]@{ preset = ''; operation = @{ fields = @() }; load = @{ fields = @() } }
    }
    if (-not $doc.operation) { $doc.operation = @{ fields = @() } }
    $fields = [Collections.Generic.List[object]]::new()
    foreach ($f in @($doc.operation.fields)) { if ($f -and $f.key -ne $ReasoningKey) { $fields.Add($f) } }
    if ($null -ne $Tokens) { $fields.Add([ordered]@{ key = $ReasoningKey; value = [ordered]@{ checked = $true; value = $Tokens } }) }
    $doc.operation.fields = $fields.ToArray()
    Set-Content -LiteralPath $cfg -Value ($doc | ConvertTo-Json -Depth 10) -Encoding utf8NoBOM
}

# Fitted against exact Qwen3 counts on repo .md/.cs/.ps1 files (within ~10%). Digits tokenize one by one, so
# number-heavy tables run ~2 chars/token while prose runs ~3.8; a flat chars/token ratio underestimates them by up to 45%.
function Get-EstimatedTokens([string]$Text) {
    if (-not $Text) { return 0 }
    $est = [regex]::Matches($Text, '[A-Za-z]+').Count + 1.75 * [regex]::Matches($Text, '\d').Count +
    0.7 * [regex]::Matches($Text, '[^\w\s]').Count + 4 * [regex]::Matches($Text, '[^\x00-\x7F]').Count +
    4.5 * [regex]::Matches($Text, '[ \t]{2,}').Count
    [int][Math]::Ceiling($est * 1.05)
}

# .NET calls ([IO.Path], [IO.File]) resolve a relative path against the process directory, which Set-Location does not
# move - a path typed by the user is made absolute against the PowerShell location before .NET sees it.
function Resolve-UserPath([string]$Value) {
    try { [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Value)) }
    catch { Exit-Usage "cannot resolve path '$Value': $($_.Exception.Message)" }
}

$SkipDirPattern ='[\\/](bin|obj|\.git|\.vs|\.idea|node_modules|packages|TestResults)[\\/]'

$BinaryExtPattern = '^\.(pdf|png|jpe?g|gif|bmp|ico|webp|zip|7z|gz|dll|exe|pdb|rvt|rfa|rte|xlsx?|docx?|pptx?|msi|nupkg|snk|pfx)$'

function Test-TextFile([IO.FileInfo]$File) {
    if ($File.Length -eq 0) { return $true }
    if ($File.Extension -match $BinaryExtPattern) { return $false }
    try {
        $fs = [IO.File]::Open($File.FullName, 'Open', 'Read', 'ReadWrite')
        try { $buf = [byte[]]::new([Math]::Min(8192, $File.Length)); $n = $fs.Read($buf, 0, $buf.Length) } finally { $fs.Dispose() }
        return -not ($buf[0..($n - 1)] -contains 0)
    } catch { return $false }
}

function Resolve-InputFiles([string[]]$Items) {
    foreach ($p in $Items) {
        if (-not $p) { continue }
        if (Test-Path -LiteralPath $p -PathType Leaf) { Get-Item -LiteralPath $p; continue }
        $found = if (Test-Path -LiteralPath $p -PathType Container) { @(Get-ChildItem -LiteralPath $p -File -Recurse:$Recurse) }
        else { @(Get-ChildItem -Path $p -File -Recurse:$Recurse -ErrorAction SilentlyContinue) }
        # Expanded dirs/globs: skip build output and binaries (explicit file paths are always honoured).
        $kept = @($found | Where-Object { $_.FullName -notmatch $SkipDirPattern -and (Test-TextFile $_) })
        if ($found.Count -gt $kept.Count) { Write-Info "Skipped $($found.Count - $kept.Count) binary/build-output file(s) under $p" DarkGray }
        if (-not $kept) { Write-Warning "No text files match: $p" }
        $kept
    }
}

function ConvertTo-LocalTime($Value) {
    if ($null -eq $Value) { return $null }
    if ($Value -is [datetime]) { return $Value.ToLocalTime() }
    [datetime]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture).ToLocalTime()
}

function Get-MarkdownSlug([string]$Heading) {
    (($Heading.Trim().ToLowerInvariant()) -replace '[^\w\- ]', '') -replace ' ', '-'
}

function Test-MarkdownText([string]$Text) {
    $issues = [Collections.Generic.List[string]]::new()
    $lines = $Text -split "`r?`n"
    $inFence = $false; $fences = 0; $h1 = 0; $tables = 0; $tableCols = $null
    $anchors = [Collections.Generic.HashSet[string]]::new()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l -match '^\s*(```|~~~)') { $fences++; $inFence = -not $inFence; $tableCols = $null; continue }
        if ($inFence) { continue }
        if ($l -match '^(#{1,6})\s+(.+?)\s*#*\s*$') {
            if ($Matches[1].Length -eq 1) { $h1++ }
            $null = $anchors.Add((Get-MarkdownSlug $Matches[2]))
        }
        if ($l.StartsWith('|')) {
            $cols = ([regex]::Matches(($l -replace '`[^`]*`', ''), '(?<!\\)\|')).Count
            if ($null -eq $tableCols) { $tableCols = $cols; $tables++ }
            elseif ($cols -ne $tableCols) { $issues.Add("line $($i + 1): table has $cols pipes, expected $tableCols") }
        } else { $tableCols = $null }
    }
    if ($inFence) { $issues.Add('unbalanced code fence') }
    if ($h1 -ne 1) { $issues.Add("expected exactly one H1, found $h1") }
    if (-not $Text.Trim()) { $issues.Add('empty') }
    foreach ($m in [regex]::Matches($Text, '\]\(#([^)]+)\)')) {
        if (-not $anchors.Contains($m.Groups[1].Value)) { $issues.Add("broken anchor #$($m.Groups[1].Value)") }
    }
    [pscustomobject]@{
        Valid = $issues.Count -eq 0; Bytes = [Text.Encoding]::UTF8.GetByteCount($Text); H1 = $h1
        Headings = $anchors.Count; Tables = $tables; Fences = $fences; Issues = ($issues -join '; ')
    }
}

# Self-contained (no script-scope references) so it can run inside ForEach-Object -Parallel.
function Invoke-LmChat {
    param([string]$BaseUrl, [string]$ModelId, [object[]]$Messages, [int]$MaxTokens = 4096,
        [object[]]$ToolDefs, [double]$Temperature = 0.2, [string]$Label = 'chat', [int]$TimeoutSec = 1800,
        [string]$ReasoningEffort)
    $body = [ordered]@{ model = $ModelId; messages = $Messages; max_tokens = $MaxTokens; temperature = $Temperature; stream = $false }
    if ($ReasoningEffort) { $body.reasoning_effort = $ReasoningEffort }
    if ($ToolDefs) { $body.tools = $ToolDefs; $body.tool_choice = 'none' }
    $bytes = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 20 -Compress))
    $rec = [ordered]@{ label = $Label; http_status = $null; wall_s = $null; started = (Get-Date).ToString('HH:mm:ss') }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $content = $null; $reasoning = $null
    try {
        $r = Invoke-RestMethod -Method Post -Uri "$BaseUrl/v1/chat/completions" -ContentType 'application/json; charset=utf-8' `
            -Body $bytes -TimeoutSec $TimeoutSec
        $rec.http_status = 200
        $msg = $r.choices[0].message
        $content = [string]$msg.content
        $reasoning = [string]$msg.reasoning_content
        $rec.prompt_tokens = $r.usage.prompt_tokens
        $rec.completion_tokens = $r.usage.completion_tokens
        $rec.reasoning_tokens = $r.usage.completion_tokens_details.reasoning_tokens
        $rec.finish_reason = $r.choices[0].finish_reason
        $rec.content_chars = $content.Length
    } catch {
        $code = $_.Exception.Response.StatusCode.value__
        $rec.http_status = if ($code) { [int]$code } else { 0 }
        $rec.error = if ($_.ErrorDetails.Message) { $_.ErrorDetails.Message } else { $_.Exception.Message }
    }
    $rec.wall_s = [Math]::Round($sw.Elapsed.TotalSeconds, 1)
    try { $rec.gpu_used_mib = [int](& nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | Select-Object -First 1) } catch { <# nvidia-smi is optional #> }
    [pscustomobject]@{ Record = [pscustomobject]$rec; Content = $content; Reasoning = $reasoning }
}

function Get-SessionSummaries([int]$Max = 10, [string]$IdPrefix, [switch]$All, [switch]$CollectErrors) {
    if (-not (Test-Path $SessionRoot)) { return }
    $dirs = Get-ChildItem $SessionRoot -Directory -Filter "$IdPrefix*"
    $evFiles = $dirs | ForEach-Object { Get-Item (Join-Path $_.FullName 'events.jsonl') -ErrorAction SilentlyContinue } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 400
    $shortModel = ($Model -split '/')[-1]
    $filterModel = -not $All -and -not $IdPrefix
    $count = 0
    $reType = '^\{"type":"session\.(start|usage_record|compaction_complete|error)"'
    foreach ($f in $evFiles) {
        if ($count -ge $Max) { break }
        $text = Read-SharedText $f.FullName
        if ($filterModel -and -not $text.Contains($shortModel)) { continue }
        $s = [ordered]@{ Id = $f.Directory.Name.Substring(0, 8); Started = $null; Model = $null; Requests = 0; FirstIn = $null
            PeakIn = 0; OutTok = 0; ClientLimit = $null; Tools = $null; ToolTok = $null; CompactOk = 0; CompactFail = 0
            Errors = 0; CtxErrors = 0; LastError = $null; FullId = $f.Directory.Name }
        $errs = [Collections.Generic.List[object]]::new()
        foreach ($line in $text -split "`n") {
            if (-not $line.StartsWith('{"type":"session.') -or $line -notmatch $reType) { continue }
            $kind = $Matches[1]
            $e = $line | ConvertFrom-Json
            $d = $e.data
            if ($kind -eq 'start') {
                $s.Started = ConvertTo-LocalTime $d.startTime
                $s.Model = $d.selectedModel -replace '^[0-9a-f]{8}-[0-9a-f-]{27}/', ''
            } elseif ($kind -eq 'usage_record') {
                $u = $d.usage
                if ($filterModel -and $u.model -notlike "*$shortModel") { continue }
                $s.Requests++
                if ($null -eq $s.FirstIn) { $s.FirstIn = $u.inputTokens }
                $s.PeakIn = [Math]::Max($s.PeakIn, [int]$u.inputTokens)
                $s.OutTok += [int]$u.outputTokens
                if ($u.maxPromptTokens) { $s.ClientLimit = $u.maxPromptTokens }
                if ($u.availableToolCount) { $s.Tools = $u.availableToolCount }
                if ($u.toolTokenCount) { $s.ToolTok = $u.toolTokenCount }
            } elseif ($kind -eq 'compaction_complete') {
                if ($d.success) { $s.CompactOk++ } else {
                    $s.CompactFail++
                    if ($CollectErrors) { $errs.Add([pscustomobject]@{ Session = $s.Id; Time = ConvertTo-LocalTime $e.timestamp; Type = 'compaction'; Message = ($d.error -replace '\s+', ' ') }) }
                }
            } elseif ($kind -eq 'error') {
                $s.Errors++
                if ($d.message -match $ReContextError) { $s.CtxErrors++ }
                $s.LastError = ($d.message -replace '\s+', ' ')
                if ($CollectErrors) { $errs.Add([pscustomobject]@{ Session = $s.Id; Time = ConvertTo-LocalTime $e.timestamp; Type = $d.errorType; Message = $s.LastError }) }
            }
        }
        if ($filterModel -and $s.Requests -eq 0) { continue }
        $count++
        [pscustomobject]@{ Summary = [pscustomobject]$s; Errors = $errs.ToArray() }
    }
}

function Write-Result($Object, [scriptblock]$Human) {
    if ($Json) { $Object | ConvertTo-Json -Depth 8 } else { & $Human }
}

#endregion

#region commands --------------------------------------------------------------------------------------

function Invoke-Status {
    $info = Get-ModelInfo
    $ps = Get-LoadedModels
    $row = $ps | Where-Object { $_.identifier -eq $Model -or $_.modelKey -eq $Model } | Select-Object -First 1
    $slot = Get-SlotConfig
    $vram = Get-Vram
    $client = Get-SessionSummaries -Max 1 | Select-Object -First 1
    $ctx = $info.loaded_context_length
    $o = [ordered]@{
        Base              = $Base
        Model             = $Model
        ServerReachable   = [bool]($info -or (Test-ServerReachable))
        State             = $info.state
        LoadedContext     = $ctx
        MaxContext        = $info.max_context_length
        Parallel          = $row.parallel
        Queued            = $row.queued
        SlotConfigFromLog = if ($slot) { "n_slots=$($slot.Slots) n_ctx_slot=$($slot.CtxPerSlot) kv_unified=$($slot.KvUnified.ToString().ToLower()) @ $($slot.Time.ToString('yyyy-MM-dd HH:mm:ss'))" }
        VramUsedMiB       = $vram.UsedMiB
        VramTotalMiB      = $vram.TotalMiB
        VramFreeMiB       = $vram.FreeMiB
        SafePromptBudget  = if ($ctx) { $ctx - $OutputReserve }
        WorkingBudget     = if ($ctx) { $ctx - $OutputReserve - $Overhead }
        ReasoningBudget   = (Format-Budget (Get-ReasoningBudget)) + $(if (-not (Test-LoopbackBase)) { ' (local file - may not describe the remote server)' })
        ClientLimitSeen   = $client.Summary.ClientLimit
        OtherLoadedModels = (($ps | Where-Object { $_.identifier -ne $Model -and $_.type -eq 'llm' }).identifier -join ', ')
        ModelDefaults     = ((Get-ModelDefaults | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join '; ')
    }
    if (-not $o.ServerReachable) { $script:ExitCode = 1 }
    Write-Result $o { [pscustomobject]$o | Format-List | Out-String -Width 200 }
}

function Get-PreflightChecks([int]$Required) {
    $checks = [Collections.Generic.List[object]]::new()
    function Add-Check($Name, $Status, $Detail) { $checks.Add([pscustomobject]@{ Check = $Name; Status = $Status; Detail = $Detail }) }

    if (-not (Test-ServerReachable)) { Add-Check 'server' 'FAIL' "$Base/v1/models not reachable - start the LM Studio server"; return $checks }
    Add-Check 'server' 'OK' $Base

    $info = Get-ModelInfo
    if (-not $info -or $info.state -ne 'loaded') { Add-Check 'model' 'FAIL' "$Model state=$($info.state) - load it (LocalModelServer.ps1 profile apply $DefaultProfile)"; return $checks }
    Add-Check 'model' 'OK' "$Model loaded"

    $ctx = [int]$info.loaded_context_length
    if ($ctx -lt $Required) { Add-Check 'context' 'FAIL' "loaded $ctx < required $Required (client prompt $ClientPromptBudget + output $OutputReserve)" }
    else { Add-Check 'context' 'OK' "loaded $ctx >= required $Required" }

    $slot = Get-SlotConfig
    if (-not $slot) { Add-Check 'kv-pool' 'WARN' 'no n_ctx_slot line found in local server log' }
    elseif ($slot.CtxPerSlot -ne $ctx) { Add-Check 'kv-pool' 'WARN' "log shows n_ctx_slot=$($slot.CtxPerSlot) but REST reports $ctx (remote server or stale log?)" }
    elseif ($slot.Slots -gt 1 -and $slot.KvUnified) { Add-Check 'kv-pool' 'FAIL' "$($slot.Slots) slots share ONE $($slot.CtxPerSlot)-token KV pool (unified) - concurrent children will overflow it" }
    else { Add-Check 'kv-pool' 'OK' "n_slots=$($slot.Slots), n_ctx_slot=$($slot.CtxPerSlot), kv_unified=$($slot.KvUnified.ToString().ToLower())" }

    $vram = Get-Vram
    if (-not $vram) { Add-Check 'vram' 'WARN' 'nvidia-smi not available' }
    elseif ($vram.FreeMiB -lt 2048) { Add-Check 'vram' 'WARN' "only $($vram.FreeMiB) MiB free of $($vram.TotalMiB) - close GPU apps or use a smaller profile" }
    else { Add-Check 'vram' 'OK' "$($vram.FreeMiB) MiB free of $($vram.TotalMiB)" }

    $others = @(Get-LoadedModels | Where-Object { $_.type -eq 'llm' -and $_.identifier -ne $Model })
    if ($others) { Add-Check 'other-models' 'WARN' "also loaded: $($others.identifier -join ', ') (VRAM + JIT unload risk)" }
    else { Add-Check 'other-models' 'OK' 'none' }

    $budget = Get-ReasoningBudget
    if (-not (Test-LoopbackBase)) { Add-Check 'reasoning' 'WARN' "$Base is not loopback - check the thinking budget on the server machine ('reasoning show' there)" }
    elseif ($null -eq $budget) { Add-Check 'reasoning' 'WARN' "thinking is unlimited - one answer can spend 15k+ tokens thinking; run: LocalModelServer.ps1 reasoning $DefaultReasoningBudget" }
    elseif ($budget -gt $OutputReserve / 2) { Add-Check 'reasoning' 'WARN' "thinking budget $budget > half the output reserve $OutputReserve" }
    else { Add-Check 'reasoning' 'OK' "thinking budget $budget tokens per response" }

    $client = (Get-SessionSummaries -Max 1 | Select-Object -First 1).Summary
    if (-not $client -or -not $client.ClientLimit) { Add-Check 'client-limit' 'OK' 'no recent session for this model' }
    elseif ($client.ClientLimit -gt $ctx) { Add-Check 'client-limit' 'FAIL' "client max prompt $($client.ClientLimit) > server context $ctx (session $($client.Id)) - set the provider model limits" }
    elseif ($client.ClientLimit + $OutputReserve -gt $ctx) { Add-Check 'client-limit' 'WARN' "client max prompt $($client.ClientLimit) + output $OutputReserve > $ctx (session $($client.Id)); set provider max prompt <= $($ctx - $OutputReserve)" }
    else { Add-Check 'client-limit' 'OK' "client max prompt $($client.ClientLimit)" }
    $checks
}

function Invoke-Preflight {
    $required = if ($Need -gt 0) { $Need } else { $ClientPromptBudget + $OutputReserve }
    $checks = Get-PreflightChecks $required
    $fixable = $checks | Where-Object { $_.Status -eq 'FAIL' -and $_.Check -in 'model', 'context', 'kv-pool' }
    if ($Fix -and $fixable) {
        Write-Info "Fixing: applying profile $DefaultProfile ..." Yellow
        $null = Invoke-ProfileApply $DefaultProfile
        $checks = Get-PreflightChecks $required
    }
    $failed = @($checks | Where-Object Status -eq 'FAIL').Count
    if ($failed) { $script:ExitCode = 1 }
    $result = [ordered]@{ Passed = ($failed -eq 0); Required = $required; Checks = $checks }
    Write-Result $result {
        $checks | Format-Table -AutoSize -Wrap | Out-String -Width 220
        Write-Info ($(if ($failed) { "PREFLIGHT FAILED ($failed)" } else { 'PREFLIGHT PASSED' })) $(if ($failed) { 'Red' } else { 'Green' })
    }
}

function Invoke-ProfileApply([string]$Name) {
    $key = $Profiles.Keys | Where-Object { $_ -eq $Name } | Select-Object -First 1
    if (-not $key) { Exit-Usage "unknown profile '$Name'. Known: $($Profiles.Keys -join ', ')" }
    $p = $Profiles[$key]
    $cfg = Get-ModelConfigPath
    if (-not $script:Cmdlet.ShouldProcess($Model, "apply profile $key (ctx=$($p.Ctx), parallel=$($p.Parallel)); rewrite $cfg and reload")) { return }

    Backup-ModelConfig
    if (Test-Path $cfg) {
        $doc = Get-Content $cfg -Raw | ConvertFrom-Json -AsHashtable
    } else {
        New-Item -ItemType Directory -Force (Split-Path $cfg) | Out-Null
        $doc = [ordered]@{ preset = ''; operation = @{ fields = @() }; load = @{ fields = @() } }
    }
    $managed = [ordered]@{
        'llm.load.contextLength'                   = $p.Ctx
        'llm.load.llama.acceleration.offloadRatio' = 1
        'llm.load.llama.cpuThreadPoolSize'         = $CpuThreads
        'llm.load.llama.flashAttention'            = $p.Fa
        'llm.load.llama.kCacheQuantizationType'    = if ($p.Kv) { [ordered]@{ checked = $true; value = $p.Kv } }
        'llm.load.llama.vCacheQuantizationType'    = if ($p.Kv) { [ordered]@{ checked = $true; value = $p.Kv } }
        'llm.load.numParallelSessions'             = $p.Parallel
        'llm.load.useUnifiedKvCache'               = $p.Unified
    }
    $fields = [Collections.Generic.List[object]]::new()
    foreach ($f in @($doc.load.fields)) { if (-not $managed.Contains($f.key)) { $fields.Add($f) } }
    foreach ($k in $managed.Keys) { if ($null -ne $managed[$k]) { $fields.Add([ordered]@{ key = $k; value = $managed[$k] }) } }
    $doc.load.fields = $fields.ToArray()
    Set-Content -Path $cfg -Value ($doc | ConvertTo-Json -Depth 10) -Encoding utf8NoBOM
    Set-ReasoningBudget $p.Reasoning
    Write-Info "Wrote per-model defaults: $cfg (reasoning budget: $(Format-Budget $p.Reasoning))"

    $before = Get-Date
    Write-Info "Reloading $Model (ctx=$($p.Ctx), parallel=$($p.Parallel)) ..." Yellow
    $null = Invoke-Lms @('unload', $Model)
    $load = Invoke-Lms @('load', $Model, '-c', "$($p.Ctx)", '--parallel', "$($p.Parallel)", '--gpu', 'max', '-y')
    if ($load.ExitCode -ne 0) {
        Write-Info $load.Output Red; $script:ExitCode = 1
        return [pscustomobject]@{ Profile = $key; Applied = $false; Error = $load.Output }
    }

    $slot = $null
    for ($i = 0; $i -lt 10 -and -not $slot; $i++) {
        $slot = Get-LogLines 'n_ctx_slot' 2 | Where-Object { $_.Time -ge $before.AddSeconds(-5) } |
            Select-Object -Last 1 | ForEach-Object { ConvertTo-SlotConfig $_ }
        if (-not $slot) { Start-Sleep -Seconds 1 }
    }
    $row = Get-LoadedModels | Where-Object { $_.identifier -eq $Model } | Select-Object -First 1
    $vram = Get-Vram
    $ok = $row -and $row.contextLength -eq $p.Ctx -and $row.parallel -eq $p.Parallel -and
        (-not $slot -or ($slot.CtxPerSlot -eq $p.Ctx -and $slot.Slots -eq $p.Parallel))
    if (-not $ok) { $script:ExitCode = 1 }
    Write-Info ($(if ($ok) { "Profile $key applied and verified." } else { "Profile $key NOT verified - check 'LocalModelServer.ps1 logs -Slots'." })) $(if ($ok) { 'Green' } else { 'Red' })
    [pscustomobject][ordered]@{
        Profile = $key; Applied = [bool]$ok; Context = $row.contextLength; Parallel = $row.parallel
        LogSlots = $slot.Slots; LogCtxPerSlot = $slot.CtxPerSlot; LogKvUnified = $slot.KvUnified
        VramUsedMiB = $vram.UsedMiB; VramFreeMiB = $vram.FreeMiB
        LoadMessage = ($load.Output -split "`n" | Where-Object { $_ -match 'success' } | Select-Object -Last 1)
    }
}

function Invoke-Profile {
    $action = if ($Target.Count) { $Target[0].ToLowerInvariant() } else { 'list' }
    switch ($action) {
        'list' {
            $rows = foreach ($k in $Profiles.Keys) {
                $p = $Profiles[$k]
                [pscustomobject][ordered]@{ Name = $k; Context = $p.Ctx; Parallel = $p.Parallel
                    UnifiedKv = if ($null -eq $p.Unified) { 'default' } else { $p.Unified }
                    KvCache = if ($p.Kv) { $p.Kv } else { 'f16' }
                    FlashAttn = if ($null -eq $p.Fa) { 'default' } else { $p.Fa }
                    Reasoning = Format-Budget $p.Reasoning; Note = $p.Note }
            }
            Write-Result $rows { $rows | Format-Table -AutoSize -Wrap | Out-String -Width 220 }
        }
        'show' {
            $row = Get-LoadedModels | Where-Object { $_.identifier -eq $Model } | Select-Object -First 1
            $match = $Profiles.Keys | Where-Object { $row -and $Profiles[$_].Ctx -eq $row.contextLength -and $Profiles[$_].Parallel -eq $row.parallel } | Select-Object -First 1
            $o = [pscustomobject][ordered]@{ ConfigFile = Get-ModelConfigPath; Loaded = [bool]$row; Context = $row.contextLength
                Parallel = $row.parallel; MatchesProfile = $match; Defaults = @(Get-ModelDefaults) }
            Write-Result $o {
                $o | Select-Object * -ExcludeProperty Defaults | Format-List | Out-String
                $o.Defaults | Format-Table -AutoSize | Out-String
            }
        }
        'apply' {
            if ($Target.Count -lt 2) { Exit-Usage "profile apply <Name>. Known: $($Profiles.Keys -join ', ')" }
            $r = Invoke-ProfileApply $Target[1]
            if ($r) { Write-Result $r { $r | Format-List | Out-String } }
        }
        default { Exit-Usage 'profile list | show | apply <Name>' }
    }
}

function Invoke-Reasoning {
    $argument = if ($Target.Count) { $Target[0].ToLowerInvariant() } else { 'show' }
    $old = Get-ReasoningBudget
    $written = $false
    if ($argument -ne 'show') {
        $number = 0
        if ($argument -in 'off', 'unlimited') { $new = $null }
        elseif ([int]::TryParse($argument, [ref]$number) -and $number -gt 0) { $new = $number }
        else { Exit-Usage 'reasoning show | <tokens> | off' }
        if ($script:Cmdlet.ShouldProcess($Model, "set reasoning budget $(Format-Budget $new) in $(Get-ModelConfigPath)")) {
            Backup-ModelConfig
            Set-ReasoningBudget $new
            $written = $true
        }
    }
    $now = Get-ReasoningBudget
    $o = [ordered]@{ Model = $Model; Previous = $old; ReasoningBudget = $now; ConfigFile = Get-ModelConfigPath }
    if (-not (Test-LoopbackBase) -and -not $Json) {
        Write-Host "WARNING: $Base is not loopback - this is the per-model defaults file of THIS machine, not the server's." -ForegroundColor Yellow
    }
    Write-Result $o {
        $suffix = if ($written) { " (was $(Format-Budget $old); applies to the next request, no reload)" }
        $unit = if ($null -ne $now) { ' tokens per response' }
        Write-Info "Reasoning budget for ${Model}: $(Format-Budget $now)$unit$suffix" $(if ($null -ne $now) { 'Green' } else { 'Yellow' })
    }
}

function Invoke-Logs {
    $parts = @()
    $all = -not ($Errors -or $Timings -or $Slots)
    if ($Errors -or $all) { $parts += $ReLogError }
    if ($Timings -or $all) { $parts += 'print_timing: .*(prompt eval time|\|\s+eval time)' }
    if ($Slots -or $all) { $parts += 'n_ctx_slot' }
    $lines = @(Get-LogLines ($parts -join '|') $Files | Where-Object { $_.Text -notmatch '^"' })
    if ($Since) { $lines = @($lines | Where-Object { $_.Time -ge $Since }) }
    $rows = @(foreach ($l in $lines) {
            $kind = 'other'; $tokens = $null; $rate = $null; $task = $null
            if ($l.Text -match $ReLogError) { $kind = 'ERROR' }
            elseif ($l.Text -match 'n_ctx_slot') { $kind = 'slots' }
            elseif ($l.Text -match 'task (\d+) \| prompt eval time =\s*[\d.]+ ms /\s*(\d+) tokens.*?([\d.]+) tokens per second') { $kind = 'prefill'; $task = $Matches[1]; $tokens = [int]$Matches[2]; $rate = [double]$Matches[3] }
            elseif ($l.Text -match 'task (\d+) \|\s+eval time =\s*[\d.]+ ms /\s*(\d+) tokens.*?([\d.]+) tokens per second') { $kind = 'decode'; $task = $Matches[1]; $tokens = [int]$Matches[2]; $rate = [double]$Matches[3] }
            $text = $l.Text -replace '^\[[^\]]+\]\[\w+\]\s*', ''
            [pscustomobject][ordered]@{ Time = $l.Time.ToString('MM-dd HH:mm:ss'); Kind = $kind; Task = $task; Tokens = $tokens; TokPerSec = $rate
                Text = if ($text.Length -gt 150) { $text.Substring(0, 150) + '...' } else { $text } }
        })
    $errCount = @($rows | Where-Object Kind -eq 'ERROR').Count
    $shown = @($rows | Select-Object -Last $Tail)
    $logNames = @((Get-ChildItem $LogRoot -Recurse -Filter *.log -File | Sort-Object LastWriteTime -Descending | Select-Object -First $Files).Name)
    $summary = [ordered]@{ LogFiles = $logNames; Since = $Since; Matched = $rows.Count; Errors = $errCount; Shown = $shown }
    if ($errCount -and ($Errors -or $Since)) { $script:ExitCode = 1 }
    Write-Result $summary {
        $shown | Format-Table Time, Kind, Task, Tokens, TokPerSec, Text -AutoSize | Out-String -Width 260
        Write-Info ("Matched {0} lines in {1}; errors: {2}" -f $rows.Count, ($logNames -join ', '), $errCount) $(if ($errCount) { 'Yellow' } else { 'Green' })
    }
}

function Invoke-Tokens {
    $items = @($Target) + @($Path) | Where-Object { $_ }
    if (-not $items) { Exit-Usage 'tokens <file|dir|glob> [...] [-Recurse] [-Exact]' }
    $fileList = @(Resolve-InputFiles $items | Sort-Object FullName -Unique)
    if (-not $fileList) { $script:ExitCode = 1; return }
    $working = $ClientPromptBudget - $Overhead
    $rows = @(foreach ($f in $fileList) {
            $content = Read-SharedText $f.FullName; $chars = $content.Length
            $est = Get-EstimatedTokens $content
            [pscustomobject][ordered]@{ File = (Resolve-Path -Relative $f.FullName); KB = [Math]::Round($f.Length / 1KB, 1); Chars = $chars
                EstTokens = $est; PctOfWorking = [Math]::Round(100 * $est / $working, 1) }
        })
    $total = ($rows | Measure-Object EstTokens -Sum).Sum
    $pct = [Math]::Round(100 * $total / $working, 1)
    $verdict = if ($pct -le 25) { 'OK for a single child' } elseif ($pct -le 60) { 'Large - split across children or read ranges' } else { 'Too large - search first and use view_range' }
    $result = [ordered]@{ Files = $rows; TotalEstTokens = $total; WorkingBudget = $working; PctOfWorking = $pct; Verdict = $verdict }

    if ($Exact) {
        $info = Get-ModelInfo
        $ctx = [int]$info.loaded_context_length
        if (-not $ctx) { Write-Info 'Model not loaded - cannot count exactly.' Red; $script:ExitCode = 1 }
        elseif ($total -gt $ctx - 2048 -and -not $Force) { Write-Info "Estimated $total tokens exceeds loaded context $ctx - not sending (use -Force to try)." Red; $script:ExitCode = 1 }
        else {
            $text = ($fileList | ForEach-Object { "### File: $($_.Name)`n" + (Read-SharedText $_.FullName) }) -join "`n`n"
            Write-RemoteWarning
            Write-Info "Counting exactly via $Base (prefill of ~$total tokens, ~$([Math]::Ceiling($total / 3000)) s) ..."
            $empty = Invoke-LmChat -BaseUrl $Base -ModelId $Model -Messages @(@{ role = 'user'; content = '.' }) -MaxTokens 1 -Label 'baseline'
            $full = Invoke-LmChat -BaseUrl $Base -ModelId $Model -Messages @(@{ role = 'user'; content = $text }) -MaxTokens 1 -Label 'exact'
            if ($full.Record.http_status -ne 200) { Write-Info "Exact count failed: $($full.Record.error)" Red; $script:ExitCode = 1 }
            else {
                $exactTokens = [int]$full.Record.prompt_tokens - [int]$empty.Record.prompt_tokens
                $result.ExactTokens = $exactTokens
                $result.CharsPerToken = [Math]::Round($text.Length / [Math]::Max(1, $exactTokens), 2)
                $result.ExactPctOfWorking = [Math]::Round(100 * $exactTokens / $working, 1)
            }
        }
    }
    $effectivePct = if ($result.Contains('ExactPctOfWorking')) { $result.ExactPctOfWorking } else { $pct }
    if ($effectivePct -gt 100) { $script:ExitCode = 1 }
    Write-Result $result {
        $rows | Format-Table -AutoSize | Out-String -Width 220
        Write-Info ("Total ~{0:N0} tokens = {1}% of working budget {2:N0} (client prompt {3:N0} - overhead {4:N0}) -> {5}" -f $total, $pct, $working, $ClientPromptBudget, $Overhead, $verdict) $(if ($pct -le 25) { 'Green' } elseif ($pct -le 60) { 'Yellow' } else { 'Red' })
        if ($result.Contains('ExactTokens')) { Write-Info ("Exact: {0:N0} tokens ({1} chars/token, {2}% of working budget)" -f $result.ExactTokens, $result.CharsPerToken, $result.ExactPctOfWorking) Cyan }
    }
}

function Invoke-Chat {
    if (-not $Prompt) { Exit-Usage 'chat -Prompt <text> [-Path files] [-System text] [-MaxTokens N] [-Reasoning budget|none] [-Out file.md] [-ShowReasoning]' }
    if ($Reasoning -notin 'budget', 'none') { Exit-Usage '-Reasoning budget | none' }
    $items = @($Target) + @($Path) | Where-Object { $_ }
    $user = $Prompt
    if ($items) {
        foreach ($f in @(Resolve-InputFiles $items | Sort-Object FullName -Unique)) {
            $ext = $f.Extension.TrimStart('.')
            $user += "`n`n### File: $(Resolve-Path -Relative $f.FullName)`n``````$ext`n$(Read-SharedText $f.FullName)`n``````"
        }
    }
    $est = (Get-EstimatedTokens ($System + "`n" + $user)) + 50
    $info = Get-ModelInfo
    $ctx = [int]$info.loaded_context_length
    if (-not $ctx) { Write-Info "$Model is not loaded on $Base (a JIT load will use its per-model defaults)." Yellow }
    elseif ($est + $MaxTokens -gt $ctx -and -not $Force) {
        Write-Info "Estimated prompt $est + max output $MaxTokens > loaded context $ctx. Reduce input or use -Force." Red
        $script:ExitCode = 1; return
    }
    Write-RemoteWarning
    $thinking = if ($Reasoning -eq 'none') { 'none' } elseif (Test-LoopbackBase) { "budget $(Format-Budget (Get-ReasoningBudget))" } else { 'server budget' }
    Write-Info "Sending ~$est prompt tokens (max output $MaxTokens, reasoning $thinking) to $Base ..."
    $chatArgs = @{ BaseUrl = $Base; ModelId = $Model; MaxTokens = $MaxTokens; Temperature = $Temperature; Label = 'chat'
        Messages = @(@{ role = 'system'; content = $System }, @{ role = 'user'; content = $user }) }
    $effort = if ($Reasoning -eq 'none') { 'none' } else { '' }
    $r = Invoke-LmChat @chatArgs -ReasoningEffort $effort
    # Thinking used the whole output budget and left no answer: retry once with a temporary server-side thinking budget
    # (reasoning_effort=none is unreliable - the model then reasons inside the answer and can still hit the cap).
    # Loopback only: the budget lives in this machine's per-model defaults.
    if ($Reasoning -ne 'none' -and (Test-LoopbackBase) -and $r.Record.finish_reason -eq 'length' -and -not "$($r.Content)".Trim()) {
        $temporary = [Math]::Max(256, [Math]::Min($DefaultReasoningBudget, [int]($MaxTokens / 3)))
        $current = Get-ReasoningBudget
        # A retry only helps when it lowers the budget.
        if ($null -eq $current -or $temporary -lt $current) {
            Write-Info "Thinking used all $MaxTokens output tokens ($($r.Record.reasoning_tokens) reasoning) with no answer - retrying with a temporary thinking budget of $temporary ..." Yellow
            $cfg = Get-ModelConfigPath
            $original = if (Test-Path -LiteralPath $cfg) { [IO.File]::ReadAllBytes($cfg) }
            try { Set-ReasoningBudget $temporary; $r = Invoke-LmChat @chatArgs }
            finally {
                if ($null -ne $original) { [IO.File]::WriteAllBytes($cfg, $original) }
                else { Remove-Item -LiteralPath $cfg -ErrorAction SilentlyContinue }
            }
        }
    }
    $rec = $r.Record
    if ($rec.http_status -ne 200) { Write-Info "Request failed (HTTP $($rec.http_status)): $($rec.error)" Red; $script:ExitCode = 1 }
    $md = $null
    if ($Out -and $r.Content) {
        Set-Content -Path $Out -Value ($r.Content.Trim() + "`n") -Encoding utf8NoBOM -NoNewline
        if ($Out -match '\.md$') { $md = Test-MarkdownText (Get-Content $Out -Raw) }
    }
    if ($md -and -not $md.Valid) { $script:ExitCode = 1 }
    if ($Json) {
        [ordered]@{ Record = $rec; EstimatedPrompt = $est; Content = $r.Content; Reasoning = $(if ($ShowReasoning) { $r.Reasoning }); OutFile = $Out; Markdown = $md } |
            ConvertTo-Json -Depth 6
        return
    }
    if ($ShowReasoning -and $r.Reasoning) { Write-Host "--- reasoning ---`n$($r.Reasoning)`n--- answer ---" -ForegroundColor DarkGray }
    if ($r.Content) { $r.Content }
    if ($rec.http_status -eq 200) {
        Write-Info ("prompt={0:N0} (est {1:N0})  completion={2:N0}  reasoning={3:N0}  finish={4}  wall={5}s  vram={6} MiB" -f `
                $rec.prompt_tokens, $est, $rec.completion_tokens, $rec.reasoning_tokens, $rec.finish_reason, $rec.wall_s, $rec.gpu_used_mib) Cyan
        if ($rec.finish_reason -eq 'length') { Write-Info "WARNING: output truncated at -MaxTokens $MaxTokens (reasoning counts toward it). With no answer, lower the thinking budget ('reasoning <N>') - a higher -MaxTokens only lets the model think longer." Yellow }
    }
    if ($Out) { Write-Info "Saved: $Out$(if ($md) { "  markdown valid=$($md.Valid) $($md.Issues)" })" }
}

function Invoke-E2E {
    $toolSpecs = @(
        @('powershell', 'Runs a PowerShell command and returns its output.', @('command', 'description')),
        @('view', 'View a file or directory. Use view_range for large files.', @('path', 'view_range')),
        @('grep', 'Search file contents with ripgrep.', @('pattern', 'paths', 'glob')),
        @('glob', 'Find files by glob pattern.', @('pattern', 'paths')),
        @('edit', 'Replace exactly one occurrence of old_str with new_str.', @('path', 'old_str', 'new_str')),
        @('create', 'Create a new file with content.', @('path', 'file_text'))
    )
    $tools = @(foreach ($t in $toolSpecs) {
            $props = [ordered]@{}; foreach ($pn in $t[2]) { $props[$pn] = @{ type = 'string'; description = $pn } }
            @{ type = 'function'; function = [ordered]@{ name = $t[0]; description = $t[1]
                    parameters = [ordered]@{ type = 'object'; properties = $props; required = @($t[2][0]) } } }
        })
    # Reference material: -ReferencePath files/dirs/globs, default the DiGi AI Guidelines (+ Evidence). The files are
    # concatenated into one corpus and sliced by estimated tokens, so any repository's docs reproduce the same sizes.
    $refItems = if ($ReferencePath) { $ReferencePath } else { @($DefaultReferenceDir) }
    $refFiles = @(Resolve-InputFiles $refItems | Where-Object { $_.Extension -in '.md', '.cs', '.ps1', '.txt', '.json' } | Sort-Object FullName -Unique)
    if (-not $refFiles) { Exit-Usage "e2e: no reference files under $($refItems -join ', ')" }
    $corpus = ($refFiles | ForEach-Object { "### File: $($_.Name)`n" + (Read-SharedText $_.FullName) }) -join "`n`n"
    $corpusTokens = Get-EstimatedTokens $corpus
    function Get-CorpusSlice([int]$StartTokens, [int]$Tokens) {
        $charsPerToken = $corpus.Length / [Math]::Max(1, $corpusTokens)
        $start = [Math]::Min($corpus.Length - 1, [int]($StartTokens * $charsPerToken))
        $length = [Math]::Min($corpus.Length - $start, [int]($Tokens * $charsPerToken))
        $corpus.Substring($start, $length)
    }
    Write-Info "E2E reference: $($refFiles.Count) file(s), ~$corpusTokens tokens"
    if ($corpusTokens -lt 100000) { Write-Info "Reference corpus is below ~100k tokens - T3 slices overlap and stay smaller than the 55k + 44k target." Yellow }
    Write-RemoteWarning
    New-Item -ItemType Directory -Force $OutDir | Out-Null
    $results = [ordered]@{ base = $Base; model = $Model; started = (Get-Date).ToString('s'); gpu_used_mib_idle = (Get-Vram).UsedMiB }
    $errorsFound = [Collections.Generic.List[string]]::new()

    # T1 preflight
    $info = Get-ModelInfo
    if (-not $info -or $info.state -ne 'loaded') { Write-Info "T1 FAIL: $Model not loaded on $Base" Red; $script:ExitCode = 1; return }
    $ctx = [int]$info.loaded_context_length
    $results.T1_preflight = [ordered]@{ state = $info.state; loaded_context_length = $ctx; max_context_length = $info.max_context_length; safe_prompt_budget = $ctx - $OutputReserve }
    Write-Info "T1 preflight: loaded ctx=$ctx, safe prompt budget=$($ctx - $OutputReserve)" Green

    # T2 single agent-sized request -> Markdown file
    $sys = "You are a senior C#/.NET engineer. Reference material follows.`n`n" + (Get-CorpusSlice 0 42000)
    $ask = "Do not call tools. Using ONLY the reference material above, write a concise Markdown 'Local Model Quick Reference Card' " +
        "for a developer who delegates work to a local 27B model: one H1 title, an H2 'Do', an H2 'Don't' (5 bullets each), and an H2 " +
        "'Budget table' containing a Markdown table with columns Task | Max input tokens | Max output tokens for 4 task types. " +
        'Max 350 words. Output only the Markdown.'
    Write-Info "T2 single agent-sized request (~$(Get-EstimatedTokens ($sys + $ask)) tokens) ..."
    $t2 = Invoke-LmChat -BaseUrl $Base -ModelId $Model -Messages @(@{ role = 'system'; content = $sys }, @{ role = 'user'; content = $ask }) `
        -MaxTokens 6144 -ToolDefs $tools -Label 'T2_single_agent_sized'
    $results.T2_single = $t2.Record
    $mdFile = Join-Path $OutDir 'model-test-output.md'
    if ($t2.Record.http_status -eq 200 -and $t2.Content) {
        $mdText = (($t2.Content.Trim() -replace '^```(markdown|md)?\s*\n', '') -replace '\n```\s*$', '') + "`n"
        Set-Content -Path $mdFile -Value $mdText -Encoding utf8NoBOM -NoNewline
        $results.T2_markdown = Test-MarkdownText $mdText
        if (-not $results.T2_markdown.Valid) { $errorsFound.Add("T2 markdown invalid: $($results.T2_markdown.Issues)") }
    } else { $errorsFound.Add("T2 failed: HTTP $($t2.Record.http_status) $($t2.Record.error)") }
    $results.T2_output_file = $mdFile

    # T3 two concurrent child-sized requests
    # Together the two slices exceed a 90,112-token shared KV pool - the overflow this test exists to catch.
    $startB = [Math]::Max(0, [Math]::Min(55000, $corpusTokens - 44000))
    $sysA = "Reference A:`n`n" + (Get-CorpusSlice 0 55000)
    $sysB = "Reference B:`n`n" + (Get-CorpusSlice $startB 44000)
    $ask3 = 'Do not call tools. In at most 5 bullet points, summarise the reference material above.'
    Write-Info "T3 two concurrent child requests (~$(Get-EstimatedTokens ($sysA + $sysB)) tokens combined) ..."
    $fnDef = ${function:Invoke-LmChat}.ToString()
    $jobs = @(@{ Label = 'T3_child_A'; Sys = $sysA; DelayMs = 0 }, @{ Label = 'T3_child_B'; Sys = $sysB; DelayMs = 500 })
    $t3 = @($jobs | ForEach-Object -ThrottleLimit 2 -Parallel {
            ${function:Invoke-LmChat} = $using:fnDef
            Start-Sleep -Milliseconds $_.DelayMs
            (Invoke-LmChat -BaseUrl $using:Base -ModelId $using:Model -MaxTokens 1536 -ToolDefs $using:tools -Label $_.Label `
                -Messages @(@{ role = 'system'; content = $_.Sys }, @{ role = 'user'; content = $using:ask3 })).Record
        } | Sort-Object label)
    $results.T3_concurrent = $t3
    $results.T3_sum_prompt_tokens = ($t3 | ForEach-Object { [int]$_.prompt_tokens } | Measure-Object -Sum).Sum
    foreach ($r in $t3) { if ($r.http_status -ne 200) { $errorsFound.Add("$($r.label) failed: HTTP $($r.http_status) $($r.error)") } }

    $results.errors = $errorsFound.Count
    $results.error_messages = $errorsFound.ToArray()
    $resFile = Join-Path $OutDir 'e2e-results.json'
    $results | ConvertTo-Json -Depth 8 | Set-Content $resFile -Encoding utf8NoBOM
    if ($errorsFound.Count) { $script:ExitCode = 1 }

    $table = @($results.T2_single) + $t3
    Write-Result $results {
        $table | Format-Table label, http_status, wall_s, prompt_tokens, completion_tokens, reasoning_tokens, finish_reason, gpu_used_mib -AutoSize | Out-String -Width 200
        if ($results.T2_markdown) { Write-Info ('T2 Markdown: valid={0} bytes={1} H1={2} tables={3} {4}' -f $results.T2_markdown.Valid, $results.T2_markdown.Bytes, $results.T2_markdown.H1, $results.T2_markdown.Tables, $results.T2_markdown.Issues) }
        Write-Info "T3 combined prompt tokens: $($results.T3_sum_prompt_tokens)"
        foreach ($e in $errorsFound) { Write-Info "ERROR: $e" Red }
        Write-Info "Results: $resFile`nOutput:  $mdFile"
        Write-Info "ERRORS: $($errorsFound.Count)" $(if ($errorsFound.Count) { 'Red' } else { 'Green' })
    }
}

function Invoke-Sessions {
    $prefix = if ($Id) { $Id } elseif ($Target.Count) { $Target[0] } else { $null }
    $data = @(Get-SessionSummaries -Max $Last -IdPrefix $prefix -All:$AllModels -CollectErrors:$Errors)
    $sums = @($data | ForEach-Object { $_.Summary } | Sort-Object Started -Descending)
    $errs = @($data | ForEach-Object { $_.Errors } | Where-Object { $_ } | Sort-Object Time)
    $ctx = (Get-ModelInfo).loaded_context_length
    $result = [ordered]@{ ServerContext = $ctx; Sessions = $sums; Errors = $errs }
    Write-Result $result {
        if (-not $sums) { Write-Info "No sessions found for $(if ($AllModels) { 'any model' } else { $Model })$(if ($prefix) { " with id $prefix*" })." Yellow; return }
        $sums | Format-Table Id, @{ n = 'Started'; e = { if ($_.Started) { $_.Started.ToString('MM-dd HH:mm') } } }, Model, Requests, FirstIn, PeakIn, OutTok,
            ClientLimit, Tools, ToolTok, @{ n = 'Compact ok/fail'; e = { "$($_.CompactOk)/$($_.CompactFail)" } }, Errors, CtxErrors -AutoSize | Out-String -Width 240
        $over = @($sums | Where-Object { $ctx -and $_.ClientLimit -gt $ctx })
        if ($over) { Write-Info "WARNING: $($over.Count) session(s) used a client limit above the current server context $ctx (client/server mismatch)." Yellow }
        if ($Errors) {
            if ($errs) {
                $errs | Format-Table Session, @{ n = 'Time'; e = { $_.Time.ToString('MM-dd HH:mm:ss') } }, Type,
                    @{ n = 'Message'; e = {
                            $m = $_.Message; $cause = if ($m -match $ReContextError) { "[$($Matches[0])] " } else { '' }
                            $cause + $(if ($m.Length -gt 140) { $m.Substring(0, 140) + '...' } else { $m }) } } -AutoSize -Wrap | Out-String -Width 240
            } else { Write-Info 'No session errors.' Green }
        }
    }
    if ($Errors -and $errs) { $script:ExitCode = 1 }
}

function Invoke-MdCheck {
    $items = @($Target) + @($Path) | Where-Object { $_ }
    if (-not $items) { Exit-Usage 'mdcheck <file.md> [...]' }
    $rows = @(foreach ($f in @(Resolve-InputFiles $items)) {
            Test-MarkdownText (Read-SharedText $f.FullName) | Add-Member -NotePropertyName File -NotePropertyValue $f.Name -PassThru
        })
    if (-not $rows -or @($rows | Where-Object { -not $_.Valid }).Count) { $script:ExitCode = 1 }
    Write-Result $rows { $rows | Format-Table File, Valid, Bytes, H1, Headings, Tables, Fences, Issues -AutoSize -Wrap | Out-String -Width 220 }
}

# --- draft and ledger ('Maintenance - Local Model Server.md' section 8) ---------------------------------

$WorkspaceRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$LedgerPath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\user files\reports\local-model-drafts.csv'))
$DraftFailedDir = Join-Path ([IO.Path]::GetTempPath()) 'LocalModelServer-drafts'
$PwshExe = (Get-Process -Id $PID).Path
# Code = C# output gated by the build; Rules = CheckGuidelineRules.ps1 on the target's repository.
$DraftKinds = [ordered]@{
    test   = @{ Guidelines = @('Coding - General.md', 'Coding - Automatic Tests.md'); Code = $true; Rules = $true }
    xmldoc = @{ Guidelines = @('Coding - XML Documentation.md'); Code = $true; Rules = $true }
    code   = @{ Guidelines = @('Coding - General.md'); Code = $true; Rules = $true }
    text   = @{ Guidelines = @(); Code = $false; Rules = $false }
}
$LedgerColumns = 'Id', 'Time', 'Kind', 'Target', 'Model', 'Attempts', 'Gate', 'PromptTokens', 'CompletionTokens', 'WallSeconds', 'Verdict', 'Note'
$Verdicts = 'accepted', 'edited', 'discarded'

function Get-GuidelineChecklist([string]$Name) {
    $file = Join-Path $DefaultReferenceDir $Name
    if (-not (Test-Path -LiteralPath $file)) { Exit-Usage "no guideline '$Name' in $DefaultReferenceDir" }
    $text = Read-SharedText $file
    $m = [regex]::Match($text, '(?ms)^## Checklist[^\n]*\n(.*?)(?=^## |\z)')
    $body = if ($m.Success) { $m.Groups[1].Value.Trim() } else { (($text -split "`r?`n") | Select-Object -First 40) -join "`n" }
    "### $Name`n$body"
}

# The always-apply C# and architecture rules, from the workspace CLAUDE.md (absent on a machine without it).
function Get-WorkspaceCodingRules {
    $file = Join-Path $WorkspaceRoot 'CLAUDE.md'
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    $text = Read-SharedText $file
    $parts = foreach ($heading in '## C# ', '## Architecture') {
        $m = [regex]::Match($text, "(?ms)^$([regex]::Escape($heading)).*?(?=^## |\z)")
        if ($m.Success) { $m.Value.Trim() }
    }
    $parts -join "`n`n"
}

function Get-ApiContext([string[]]$Specs) {
    foreach ($spec in $Specs) {
        $assembly, $match = $spec -split ':', 2
        if (-not $assembly -or -not $match) { Exit-Usage "-Api '<Assembly>:<Match>', got '$spec'" }
        $text = & $PwshExe -NoProfile -File (Join-Path $PSScriptRoot 'GetApi.ps1') -Assembly $assembly -Match $match 2>&1 | Out-String
        "### $assembly ~ $match`n$($text.Trim())"
    }
}

# The longest fenced block of an answer (the file); $null when the answer has none. A fence that does not open its line
# is accepted second; a bare C# answer (no fence, but a namespace declaration) third.
function Get-FencedBlock([string]$Text, [bool]$Code) {
    if (-not $Text) { return $null }
    foreach ($pattern in '(?ms)^[ \t]*(`{3,}|~{3,})[^\n]*\n(.*?)\n[ \t]*\1[ \t]*\r?$', '(?s)(`{3,}|~{3,})[^\n]*\n(.*?)\n[ \t]*\1') {
        $blocks = @([regex]::Matches($Text, $pattern))
        if ($blocks) { return ($blocks | Sort-Object { $_.Groups[2].Length } -Descending | Select-Object -First 1).Groups[2].Value }
    }
    if ($Code -and $Text -match '(?m)^\s*namespace\s+[\w.]+') { return $Text.Trim() }
    $null
}

function Get-RepositoryName([string]$FullPath) {
    $relative = [IO.Path]::GetRelativePath($WorkspaceRoot, $FullPath)
    $first = ($relative -split '[\\/]')[0]
    if ($first -like 'DiGi.*' -and (Test-Path -LiteralPath (Join-Path $WorkspaceRoot "$first\.git"))) { $first }
}

# The folders 'dotnet build $ProjectFile' compiles: its own first, then those of every project it references, directly
# or through another. A ProjectReference counts whatever its Condition says.
function Get-CompiledDirectory([string]$ProjectFile) {
    $pending = [Collections.Generic.Queue[string]]::new()
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $pending.Enqueue($ProjectFile)
    while ($pending.Count) {
        $file = $pending.Dequeue()
        if (-not $seen.Add($file) -or -not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        $directory = Split-Path $file -Parent
        $directory
        foreach ($reference in ([xml](Get-Content -LiteralPath $file -Raw)).SelectNodes('//*[local-name()="ProjectReference"]')) {
            $include = $reference.GetAttribute('Include')
            if ($include) { $pending.Enqueue([IO.Path]::GetFullPath((Join-Path $directory $include))) }
        }
    }
}

function Get-RelativeDiagnostic([string]$Line) {
    ($Line -replace [regex]::Escape($WorkspaceRoot + '\'), '' -replace '\s+\[[^\]]+\.csproj\]\s*$', '').Trim()
}

# Every reason to reject the written draft; empty = the draft passed.
function Invoke-DraftGate([string]$Target, [string]$Original, [hashtable]$KindInfo, [string]$Filter) {
    $problems = [Collections.Generic.List[string]]::new()
    $content = Read-SharedText $Target
    $leaf = Split-Path $Target -Leaf
    if (-not $content.Trim()) { $problems.Add('the file is empty'); return $problems }

    if ($Kind -eq 'xmldoc' -and $null -ne $Original) {
        $strip = { param($t) (($t -split "`r?`n") | Where-Object { $_ -notmatch '^\s*///' } | ForEach-Object { $_.TrimEnd() }) -join "`n" }
        if ((& $strip $Original).Trim() -ne (& $strip $content).Trim()) {
            $problems.Add('lines outside /// comments changed - an xmldoc draft may only add or edit /// lines; return the original code unchanged')
        }
    }
    if ($Target -match '\.md$') {
        $md = Test-MarkdownText $content
        $mdIssues = @($md.Issues -split '; ' | Where-Object { $_ -and ($Kind -ne 'text' -or $_ -notmatch '^expected exactly one H1') })
        foreach ($issue in $mdIssues) { $problems.Add("markdown: $issue") }
    } elseif (([regex]::Matches($content, '(?m)^[ \t]*```')).Count % 2) {
        $problems.Add('unbalanced ``` fence inside the file')
    }
    if ($problems.Count) { return $problems }

    if ($Project) {
        $build = @(& dotnet build $Project -nologo -v q -clp:NoSummary 2>&1 | ForEach-Object { "$_" })
        $buildExit = $LASTEXITCODE
        $diagnostics = @($build | Where-Object { $_ -match ':\s+error\s+[A-Z]+\d+:' -or ($_ -match ':\s+warning\s+[A-Z]+\d+:' -and $_ -like "*$leaf*") } |
                ForEach-Object { Get-RelativeDiagnostic $_ } | Select-Object -Unique)
        foreach ($d in ($diagnostics | Select-Object -First 30)) { $problems.Add("build: $d") }
        if ($buildExit -ne 0 -and -not $diagnostics) { $problems.Add("build failed: $((($build | Select-Object -Last 8) -join ' | ').Trim())") }
        if (-not $problems.Count -and $Filter) {
            $test = @(& dotnet test $Project --no-build --nologo -v q --filter $Filter 2>&1 | ForEach-Object { "$_" })
            $testExit = $LASTEXITCODE
            if ($test -match 'No test matches the given testcase filter') { $problems.Add("tests: no fact matches '$Filter' - the facts did not compile into the run or the class name differs") }
            elseif ($testExit -ne 0) {
                $lines = @($test | Where-Object { $_ -match '^\s*(Failed |Error Message|Assert\.|Expected|Actual|at .+:line \d+)' } |
                        ForEach-Object { Get-RelativeDiagnostic $_ } | Select-Object -First 40)
                if (-not $lines) { $lines = @($test | Select-Object -Last 12) }
                foreach ($l in $lines) { $problems.Add("tests: $l") }
            }
        }
    }

    $repository = Get-RepositoryName $Target
    if ($KindInfo.Rules -and $repository) {
        $relative = [IO.Path]::GetRelativePath((Join-Path $WorkspaceRoot $repository), $Target) -replace '\\', '/'
        $json = & $PwshExe -NoProfile -File (Join-Path $PSScriptRoot 'CheckGuidelineRules.ps1') -Repo $repository -Changed -Json 2>$null | Out-String
        $violations = if ($json.Trim()) { @($json | ConvertFrom-Json) } else { @() }
        foreach ($v in $violations | Where-Object { ($_.Path -replace '\\', '/') -eq $relative }) { $problems.Add("rule $($v.Rule) line $($v.Line): $($v.Detail)") }
    }
    $problems
}

# A new file is UTF-8 without BOM, LF, with a final newline; an existing one keeps its BOM, line endings and final-newline
# state, so the diff holds only the drafted change ('Maintenance - Scripts.md' section 6).
function Write-DraftFile([string]$Target, [string]$Text, [bool]$Bom, [string]$Original) {
    $normalized = ($Text -replace "`r`n", "`n").TrimEnd("`n")
    if ($null -eq $Original -or $Original.EndsWith("`n")) { $normalized += "`n" }
    if ($Original -and $Original.Contains("`r`n")) { $normalized = $normalized -replace "`n", "`r`n" }
    $directory = Split-Path $Target -Parent
    if (-not (Test-Path -LiteralPath $directory)) { $null = New-Item -ItemType Directory -Path $directory }
    [IO.File]::WriteAllText($Target, $normalized, [Text.UTF8Encoding]::new($Bom))
}

function Read-Ledger { if (Test-Path -LiteralPath $LedgerPath) { @(Import-Csv -LiteralPath $LedgerPath -Encoding utf8) } else { @() } }

function Write-Ledger([object[]]$Rows) {
    $directory = Split-Path $LedgerPath -Parent
    if (-not (Test-Path -LiteralPath $directory)) { $null = New-Item -ItemType Directory -Path $directory }
    $Rows | Select-Object $LedgerColumns | Export-Csv -LiteralPath $LedgerPath -NoTypeInformation -Encoding utf8NoBOM
}

function Invoke-Draft {
    $usage = 'draft -Kind test|xmldoc|code|text -Prompt <task> -Out <target file> [-Path context files] [-Style example file] [-Api "<Assembly>:<Match>"] [-Guideline <file.md>] [-Project <csproj>] [-TestFilter <expr>] [-Retries N] [-MaxTokens N]'
    if (-not $Prompt -or -not $Out -or -not $Kind) { Exit-Usage $usage }
    if (-not $DraftKinds.Contains($Kind)) { Exit-Usage "-Kind $($DraftKinds.Keys -join ' | ')" }
    $kindInfo = $DraftKinds[$Kind]
    $target = Resolve-UserPath $Out
    if ($Project) { $script:Project = Resolve-UserPath $Project }
    if ($Style) { $script:Style = Resolve-UserPath $Style }
    $existed = Test-Path -LiteralPath $target -PathType Leaf
    if ($Kind -eq 'xmldoc' -and -not $existed) { Exit-Usage 'xmldoc documents an existing -Out file' }
    if ($Kind -eq 'test' -and -not $Project) { Exit-Usage 'test needs -Project <test csproj>: the gate builds it and runs the new facts' }
    if ($Project -and -not (Test-Path -LiteralPath $Project -PathType Leaf)) { Exit-Usage "no project file $Project" }
    if ($Project -and $Kind -in 'code', 'test') {
        # Facts must sit in the test project itself; a code file may belong to a project it references.
        $directories = @(if ($Kind -eq 'code') { Get-CompiledDirectory $Project } else { Split-Path $Project -Parent })
        $holding = @($directories | Where-Object {
                $fromDirectory = [IO.Path]::GetRelativePath($_, $target)
                -not [IO.Path]::IsPathRooted($fromDirectory) -and ($fromDirectory -split '[\\/]')[0] -ne '..'
            })
        if (-not $holding) {
            $referenced = if ($Kind -eq 'code') { " or a referenced project's" }
            Exit-Usage "-Out $target is not under the -Project folder $($directories[0])$referenced - the build would not compile it, so the gate would pass without reading it"
        }
    }
    if ($Style -and -not (Test-Path -LiteralPath $Style -PathType Leaf)) { Exit-Usage "no style file $Style" }
    if ($Retries -lt 0) { Exit-Usage '-Retries 0 or more' }

    $originalBytes = if ($existed) { [IO.File]::ReadAllBytes($target) }
    $original = if ($existed) { Read-SharedText $target }
    $bom = $existed -and $originalBytes.Length -ge 3 -and $originalBytes[0] -eq 0xEF -and $originalBytes[1] -eq 0xBB -and $originalBytes[2] -eq 0xBF
    $maxOut = if ($script:Bound.ContainsKey('MaxTokens')) { $MaxTokens } else { 12000 }
    $filter = if ($TestFilter) { $TestFilter } elseif ($Kind -eq 'test') { "FullyQualifiedName~$([IO.Path]::GetFileNameWithoutExtension($target))" }
    $leaf = Split-Path $target -Leaf
    $lang = if ($kindInfo.Code) { $target.Substring($target.LastIndexOf('.') + 1) } else { '' }
    $fence = if ($kindInfo.Code) { '```' } else { '~~~~' }

    $sections = [Collections.Generic.List[string]]::new()
    $sections.Add("## Task`n$Prompt")
    $sections.Add("## Output`nReturn the complete content of ``$leaf`` in ONE fenced block opened with $fence$lang and closed with $fence. Nothing after the block. Do not abbreviate or elide any part of the file.")
    if ($kindInfo.Code) {
        $rules = Get-WorkspaceCodingRules
        if ($rules) { $sections.Add("## Workspace rules`n$rules") }
    }
    $names = @($kindInfo.Guidelines) + @($Guideline) | Where-Object { $_ } | Select-Object -Unique
    if ($names) { $sections.Add("## Guideline checklists`n" + ((@($names | ForEach-Object { Get-GuidelineChecklist $_ })) -join "`n`n")) }
    if ($Api) { $sections.Add("## API signatures (generated docs)`n" + ((@(Get-ApiContext $Api)) -join "`n`n")) }
    if ($existed) { $sections.Add("## Current $leaf`n$fence$lang`n$original`n$fence") }
    if ($Style) { $sections.Add("## Style example - copy its usings, namespace layout, attributes and naming`n$fence$lang`n$(Read-SharedText $Style)`n$fence") }
    foreach ($f in @(Resolve-InputFiles $Path | Sort-Object FullName -Unique)) {
        $ext = $f.Extension.TrimStart('.')
        $sections.Add("## Context: $([IO.Path]::GetRelativePath($WorkspaceRoot, $f.FullName))`n$fence$ext`n$(Read-SharedText $f.FullName)`n$fence")
    }
    $system = if ($script:Bound.ContainsKey('System')) { $System }
    elseif ($kindInfo.Code) { 'You are a senior C# engineer in the DiGi workspace. Follow the workspace rules exactly; where they are silent, copy the style example. Output only the requested file.' }
    else { 'You are a precise technical writer. State only what the context supports; never invent commits, numbers or results. Output only the requested text.' }

    $messages = [Collections.Generic.List[object]]::new()
    $messages.Add(@{ role = 'system'; content = $system })
    $messages.Add(@{ role = 'user'; content = ($sections -join "`n`n") })

    $info = Get-ModelInfo
    $ctx = [int]$info.loaded_context_length
    if (-not $ctx) { Write-Info "$Model is not loaded on $Base - run: LocalModelServer.ps1 profile apply $DefaultProfile" Red; $script:ExitCode = 1; return }
    Write-RemoteWarning

    $id = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $attempt = 0; $promptTokens = 0; $completionTokens = 0; $wall = 0.0
    [string[]]$problems = @()
    while ($true) {
        $est = (Get-EstimatedTokens (($messages | ForEach-Object { $_.content }) -join "`n")) + 50
        if ($est + $maxOut -gt $ctx) {
            $problems = @("prompt ~$est + output $maxOut > loaded context $ctx - split the task or pass fewer -Path files")
            break
        }
        $attempt++
        Write-Info "Attempt $attempt`: ~$est prompt tokens (max output $maxOut) to $Model ..."
        $r = Invoke-LmChat -BaseUrl $Base -ModelId $Model -Messages $messages.ToArray() -MaxTokens $maxOut -Temperature $Temperature -Label "draft-$attempt"
        $rec = $r.Record
        $promptTokens += [int]$rec.prompt_tokens; $completionTokens += [int]$rec.completion_tokens; $wall += [double]$rec.wall_s
        if ($rec.http_status -ne 200) { $problems = @("request failed (HTTP $($rec.http_status)): $($rec.error)"); break }
        $body = Get-FencedBlock $r.Content $kindInfo.Code
        if ($null -eq $body) {
            $problems = @("the answer held no fenced block (finish=$($rec.finish_reason), $($rec.completion_tokens) tokens, $("$($r.Content)".Length) chars) - answer with the file in one fenced block")
        } else {
            Write-DraftFile $target $body $bom $original
            $problems = @(Invoke-DraftGate $target $original $kindInfo $filter)
        }
        if (-not $problems) { break }
        Write-Info "  rejected: $($problems.Count) problem(s), first: $($problems[0])" Yellow
        if ($attempt -gt $Retries) { break }
        $messages.Add(@{ role = 'assistant'; content = [string]$r.Content })
        $messages.Add(@{ role = 'user'; content = "The gate rejected the file:`n- $($problems -join "`n- ")`n`nReturn the complete corrected ``$leaf`` in one fenced block." })
    }

    $gate = if ($problems) { 'failed' } elseif ($attempt -eq 1) { 'passed-first' } else { 'passed-retry' }
    $kept = $null
    if ($gate -eq 'failed') {
        if (Test-Path -LiteralPath $target) {
            if (-not (Test-Path -LiteralPath $DraftFailedDir)) { $null = New-Item -ItemType Directory -Path $DraftFailedDir }
            $kept = Join-Path $DraftFailedDir "$id-$leaf"
            Copy-Item -LiteralPath $target -Destination $kept -Force
        }
        if ($existed) { [IO.File]::WriteAllBytes($target, $originalBytes) } elseif (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target }
        $script:ExitCode = 1
    }
    $row = [pscustomobject][ordered]@{
        Id = $id; Time = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Kind = $Kind; Target = [IO.Path]::GetRelativePath($WorkspaceRoot, $target)
        Model = $Model; Attempts = $attempt; Gate = $gate; PromptTokens = $promptTokens; CompletionTokens = $completionTokens
        WallSeconds = [Math]::Round($wall, 1); Verdict = $(if ($gate -eq 'failed') { 'discarded' } else { '' }); Note = $(if ($gate -eq 'failed') { $problems[0] } else { '' })
    }
    Write-Ledger (@(Read-Ledger) + $row)
    $result = [ordered]@{ Row = $row; Problems = $problems; FailedAttempt = $kept }
    Write-Result $result {
        Write-Info ("{0}  id={1}  attempts={2}  prompt={3:N0}  completion={4:N0}  wall={5}s  {6}" -f $gate.ToUpper(), $id, $attempt, $promptTokens, $completionTokens, $row.WallSeconds, $row.Target) $(if ($gate -eq 'failed') { 'Red' } else { 'Green' })
        if ($gate -eq 'failed') {
            foreach ($p in $problems | Select-Object -First 15) { Write-Info "  $p" Yellow }
            Write-Info "Target restored. Last attempt: $(if ($kept) { $kept } else { 'none written' }) - the task goes back to the cloud model." Yellow
        } else {
            Write-Info "Review the diff, then record the verdict: LocalModelServer.ps1 ledger -Id $id -Verdict accepted|edited|discarded [-Note text]"
        }
    }
}

function Invoke-Ledger {
    $rows = @(Read-Ledger)
    if ($Verdict) {
        if ($Verdict -notin $Verdicts) { Exit-Usage "-Verdict $($Verdicts -join ' | ')" }
        if (-not $Id) { Exit-Usage 'ledger -Id <draft id> -Verdict accepted|edited|discarded [-Note text]' }
        $row = $rows | Where-Object Id -eq $Id | Select-Object -First 1
        if (-not $row) { Write-Info "No draft $Id in $LedgerPath" Red; $script:ExitCode = 1; return }
        $row.Verdict = $Verdict
        if ($Note) { $row.Note = $Note }
        Write-Ledger $rows
        Write-Info "Draft $Id ($($row.Kind), $($row.Target)): $Verdict" Green
        return
    }
    if ($Id -or $Note) { Exit-Usage '-Id and -Note need -Verdict' }
    # Routing evidence per kind: the last 10 judged drafts (a failed gate counts as discarded). Under 70% useful
    # (accepted + edited) with 5 or more judged -> stop routing that kind to the local model (guideline section 8).
    $summary = @(foreach ($g in $rows | Group-Object Kind | Sort-Object Name) {
            $judged = @($g.Group | Where-Object Verdict | Select-Object -Last 10)
            $useful = @($judged | Where-Object Verdict -in 'accepted', 'edited').Count
            [pscustomobject][ordered]@{
                Kind = $g.Name; Drafts = $g.Count
                PassedFirst = @($g.Group | Where-Object Gate -eq 'passed-first').Count
                PassedRetry = @($g.Group | Where-Object Gate -eq 'passed-retry').Count
                Failed = @($g.Group | Where-Object Gate -eq 'failed').Count
                Accepted = @($g.Group | Where-Object Verdict -eq 'accepted').Count
                Edited = @($g.Group | Where-Object Verdict -eq 'edited').Count
                Discarded = @($g.Group | Where-Object Verdict -eq 'discarded').Count
                Unjudged = @($g.Group | Where-Object { -not $_.Verdict }).Count
                UsefulLast10 = if ($judged.Count) { '{0}/{1}' -f $useful, $judged.Count } else { '-' }
                Routing = if ($judged.Count -lt 5) { 'collecting' } elseif ($useful / $judged.Count -ge 0.7) { 'keep' } else { 'STOP - route to cloud' }
            }
        })
    $unjudged = @($rows | Where-Object { -not $_.Verdict } | Select-Object -Last $Last)
    if (@($summary | Where-Object Routing -like 'STOP*').Count) { $script:ExitCode = 1 }
    Write-Result ([ordered]@{ Ledger = $LedgerPath; Summary = $summary; Unjudged = $unjudged }) {
        if (-not $rows) { Write-Info "No drafts yet ($LedgerPath)."; return }
        $summary | Format-Table -AutoSize | Out-String -Width 220
        if ($unjudged) {
            Write-Info 'Awaiting a verdict (ledger -Id <id> -Verdict accepted|edited|discarded):' Yellow
            $unjudged | Format-Table Id, Kind, Gate, Attempts, Target -AutoSize | Out-String -Width 220
        }
    }
}

function Show-Help {
    @"
LocalModelServer.ps1 - LM Studio / local model server helper   (base: $Base, model: $Model)

  status                                   Model, context, slots/KV mode, VRAM, budgets, per-model defaults
  preflight [-Need N] [-Fix]               Gate before local agent work; exit 1 on FAIL (-Fix reloads $DefaultProfile)
  profile list | show | apply <Name>       Named load profiles ($($Profiles.Keys -join ', ')); apply supports -WhatIf
  reasoning show | <tokens> | off          Server-side thinking budget per response (default $DefaultReasoningBudget; no reload)
  logs [-Errors] [-Timings] [-Slots] [-Since <datetime>] [-Tail N] [-Files N]
  tokens <file|dir|glob>... [-Recurse] [-Exact] [-Force]
  chat -Prompt <text> [-Path files] [-System text] [-MaxTokens N] [-Reasoning budget|none] [-Out file.md] [-ShowReasoning] [-Force]
  e2e [-ReferencePath files] [-OutDir dir] Agent-sized + 2 concurrent child requests; exit 0 only with 0 errors
  sessions [<idPrefix>] [-Last N] [-Errors] [-AllModels] [-SessionRoot dir]
  mdcheck <file.md>...                     One H1, balanced fences, table columns, internal anchors
  draft -Kind test|xmldoc|code|text -Prompt <task> -Out <file> [-Path files] [-Style file] [-Api "<Assembly>:<Match>"]
        [-Guideline file.md] [-Project csproj] [-TestFilter expr] [-Retries 2] [-MaxTokens 12000]
                                           Draft one file; build/test/rule gate, retries with the errors, restores on failure
                                           (-Out under the -Project folder; code: or a referenced project's)
  ledger [-Last N] | -Id <id> -Verdict accepted|edited|discarded [-Note text]
                                           Draft outcomes per kind and the routing verdict (user files\reports)

Common: -Base url (LMS_BASE)  -Model id (LMS_MODEL)  -ClientPromptBudget $ClientPromptBudget  -OutputReserve $OutputReserve  -Overhead $Overhead  -CpuThreads $CpuThreads  -Json
Settings: parameter > environment variable > user files\LocalModelServer.conf > default.
Exit codes: 0 OK, 1 check/request failed, 2 usage error.
Guide: documentation\AI Guidelines\Maintenance - Local Model Server.md
"@
}

#endregion

switch ($Command) {
    'help' { Show-Help }
    'status' { Invoke-Status }
    'preflight' { Invoke-Preflight }
    'profile' { Invoke-Profile }
    'reasoning' { Invoke-Reasoning }
    'logs' { Invoke-Logs }
    'tokens' { Invoke-Tokens }
    'chat' { Invoke-Chat }
    'e2e' { Invoke-E2E }
    'sessions' { Invoke-Sessions }
    'mdcheck' { Invoke-MdCheck }
    'draft' { Invoke-Draft }
    'ledger' { Invoke-Ledger }
    default { Exit-Usage "unknown command '$Command'. Known: help, status, preflight, profile, reasoning, logs, tokens, chat, e2e, sessions, mdcheck, draft, ledger" }
}
exit $script:ExitCode
