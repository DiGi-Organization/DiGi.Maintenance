<#
.SYNOPSIS
    Publishes a signed package of DiGi Node on a server (POST node/admin/packages).

.DESCRIPTION
    Checks the package and its signature with the code of the server and of every DiGi Node first; what fails there is
    never sent. Uploading the same package again changes nothing and succeeds.

    The operator key comes from 'user files\Node_WebAPI.conf' and is never printed. The file belongs to one server:

        HostUri=https://api.example.com
        Key=<Key of extensions\node\NodeAdmin.json on that server>

    -HostUri has to name the same server, so nobody publishes to production by accident and the key goes nowhere else.
    The server needs "Enabled": true and the public release keys in its NodeAdmin.json.

    Needs PowerShell 7.4. Exit codes: 0 published, 1 the server refused it or did not answer, 2 refused before sending.

.PARAMETER Package
    The package, <name>-<version>.zip, with <name>-<version>.zip.signature.json beside it.

.PARAMETER HostUri
    The server.

.PARAMETER ConfigurationPath
    Another configuration file, for example the one of a test server.

.PARAMETER TrialKey
    The public half of a trial key, as SignNodePackage.ps1 prints it: trial-<name>|<public key>. Only for a server on
    this computer.

.EXAMPLE
    pwsh -NoProfile -ExecutionPolicy Bypass -File ".\UploadNodePackage.ps1" -Package "..\..\DiGi.Node.UI\packages\digi.canary-0.1.0.zip" -HostUri "https://api.example.com"
#>
#Requires -Version 7.4
param (
    [Parameter(Mandatory)][string]$Package,
    [Parameter(Mandatory)][string]$HostUri,
    [string]$ConfigurationPath = "$PSScriptRoot\..\user files\Node_WebAPI.conf",
    [string]$TrialKey = ""
)

$ErrorActionPreference = "Stop"

# The highest runtime API of the worker, as NodePackageCache.RuntimeApi of DiGi.Node.UI and Default.RuntimeApiMaximum of
# DiGi.Node.WebAPI. A package for a newer one is refused here until this number is raised too.
$runtimeApi = 1

$directory_Assemblies = Join-Path (Resolve-Path "$PSScriptRoot\..\..").Path "DiGi.Node.UI\bin"
$httpClient = $null
$operatorKey = ""

class RefusedException : System.Exception {
    RefusedException([string]$message) : base($message) { }
}

# Whatever a server or .NET puts into a message, the operator key is not shown.
function Hide-Key {
    param([string]$Text)

    return $(if ($operatorKey) { $Text.Replace($operatorKey, "***") } else { $Text })
}

try {
    # --- The server and its key ---
    $uri = $null
    if (-not [System.Uri]::TryCreate($HostUri, [System.UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -notin @("https", "http") -or $uri.AbsolutePath -ne "/" -or $uri.Query -or $uri.UserInfo) {
        throw [RefusedException]::new("-HostUri is an address such as https://api.example.com.")
    }

    if ($uri.Scheme -ne "https" -and -not $uri.IsLoopback) {
        throw [RefusedException]::new("The operator key is sent over https only.")
    }

    if (-not (Test-Path -LiteralPath $ConfigurationPath -PathType Leaf)) {
        throw [RefusedException]::new("There is no $ConfigurationPath with HostUri and Key.")
    }

    $settings = @{}
    foreach ($line in [System.IO.File]::ReadAllLines((Resolve-Path -LiteralPath $ConfigurationPath).ProviderPath)) {
        if ($line -match '\A\s*([A-Za-z]+)\s*=\s*"?(.*?)"?\s*\z') {
            $settings[$Matches[1]] = $Matches[2]
        }
    }

    $operatorKey = $settings["Key"]
    if (-not $operatorKey) {
        throw [RefusedException]::new("Key is missing in $ConfigurationPath.")
    }

    $uri_Configuration = $null
    if (-not [System.Uri]::TryCreate($settings["HostUri"], [System.UriKind]::Absolute, [ref]$uri_Configuration) -or $uri_Configuration.GetLeftPart([System.UriPartial]::Authority) -ne $uri.GetLeftPart([System.UriPartial]::Authority)) {
        throw [RefusedException]::new("The key in $ConfigurationPath is not for $HostUri.")
    }

    # --- The package ---
    $path_Signature = "$Package.signature.json"
    foreach ($path in @($Package, $path_Signature)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw [RefusedException]::new("There is no file $path.$(if ($path -eq $path_Signature) { ' Sign the package first.' })")
        }
    }

    if ([System.AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -ceq "DiGi.Node" }) {
        throw [RefusedException]::new("This PowerShell has DiGi Node loaded from a run before. Start the script in a new one, as in the example.")
    }

    foreach ($name in @("DiGi.Core", "DiGi.Node", "DiGi.Node.UI")) {
        [void][System.Reflection.Assembly]::LoadFrom((Join-Path $directory_Assemblies "$name.dll"))
    }

    $packageKeys = [DiGi.Node.UI.Query]::ReleasePackageKeys()
    if ($TrialKey) {
        if (-not $uri.IsLoopback) {
            throw [RefusedException]::new("A trial goes to a server on this computer only.")
        }

        if ($TrialKey -cnotmatch '\A(trial-[a-z0-9-]+)\|([A-Za-z0-9+/=]+)\z') {
            throw [RefusedException]::new("-TrialKey is trial-<name>|<public key>.")
        }

        $packageKeys = [DiGi.Node.Classes.PackageKey[]]@([DiGi.Node.Classes.PackageKey]::new($Matches[1], $Matches[2]))
    }

    # Read once: what is checked is what is sent.
    $bytes_Package = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Package).ProviderPath)
    try {
        $packageSignature = [DiGi.Node.Classes.PackageSignature]::new([System.Text.Json.Nodes.JsonNode]::Parse([System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $path_Signature).ProviderPath)))
        $memoryStream = [System.IO.MemoryStream]::new($bytes_Package, $false)
        $archive = [System.IO.Compression.ZipArchive]::new($memoryStream, [System.IO.Compression.ZipArchiveMode]::Read, $true)
        $memoryStream_Manifest = [System.IO.MemoryStream]::new()
        $stream_Entry = $archive.GetEntry([DiGi.Node.Constants.FileName]::Manifest).Open()
        $stream_Entry.CopyTo($memoryStream_Manifest)
        $stream_Entry.Dispose()
        $archive.Dispose()
    }
    catch {
        throw [RefusedException]::new("The package or its signature cannot be read.")
    }

    $result = [DiGi.Node.Query]::PackageVerificationResult($memoryStream_Manifest.ToArray(), $packageSignature, $memoryStream, $packageKeys, $null, $runtimeApi, [System.DateTimeOffset]::UtcNow)
    if (-not $result.Verified) {
        throw [RefusedException]::new("DiGi Node would refuse the package: $($result.Message). If it was packed again, sign it again.")
    }

    if ($bytes_Package.Length -gt [DiGi.Node.Constants.Limit]::SystemPackageBytes) {
        throw [RefusedException]::new("The package is larger than the server allows.")
    }

    # --- The upload ---
    $sha256 = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($bytes_Package)).ToLowerInvariant()
    $title = "$($result.PackageManifest.Name) $($result.PackageManifest.Version)"
    Write-Host ("Uploading {0}, {1:N2} MiB, to {2}" -f $title, ($bytes_Package.Length / 1MB), $uri.GetLeftPart([System.UriPartial]::Authority))

    $handler = [System.Net.Http.HttpClientHandler]::new()
    # A redirect would carry the operator key to another address.
    $handler.AllowAutoRedirect = $false
    $httpClient = [System.Net.Http.HttpClient]::new($handler)
    $httpClient.Timeout = [System.TimeSpan]::FromMinutes(30)

    $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Post, [System.Uri]::new($uri, "node/admin/packages"))
    if (-not $request.Headers.TryAddWithoutValidation("key", $operatorKey)) {
        throw [RefusedException]::new("The key in $ConfigurationPath cannot be sent.")
    }

    $request.Content = [System.Net.Http.StringContent]::new("{`"Signature`":$([DiGi.Core.Convert]::ToSystem_String($packageSignature)),`"Content`":`"$([System.Convert]::ToBase64String($bytes_Package))`"}", [System.Text.Encoding]::UTF8, "application/json")
    $response = $httpClient.SendAsync($request).GetAwaiter().GetResult()
    $status = [int]$response.StatusCode
    $text = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    $answer = $null
    try {
        $answer = ConvertFrom-Json $text
    }
    catch {
        # A proxy answers with a page of its own. The status says enough.
        $answer = $null
    }

    if ($status -eq 200) {
        if ($answer.Sha256 -cne $sha256) {
            throw "The server answered with another SHA-256 than the one of the package."
        }

        Write-Host "Published $title as $($answer.Id), SHA-256 $sha256." -ForegroundColor Green
        exit 0
    }

    $reason = switch ($status) {
        401 { "The server refused the operator key, or NodeAdmin.json there has Enabled false." }
        404 { "The server has no such address. Is DiGi.Node.WebAPI installed there?" }
        409 { "This version is published with other content. Raise the version of the package." }
        413 { "The package is too large for the server or the proxy before it." }
        503 { "The server cannot store packages now. Try again later." }
        default { "" }
    }

    throw "The server answered $status. $reason $($answer.Message)".Trim()
}
catch [RefusedException] {
    Write-Host "Not published, nothing was sent. $(Hide-Key $_.Exception.Message)" -ForegroundColor Red
    exit 2
}
catch {
    Write-Host "Not published. $(Hide-Key $_.Exception.GetBaseException().Message)" -ForegroundColor Red
    exit 1
}
finally {
    if ($httpClient) {
        $httpClient.Dispose()
    }
}
