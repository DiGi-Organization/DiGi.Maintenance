<#
.SYNOPSIS
    Signs a package of DiGi Node that PublishNodePackage.ps1 packed. Nothing is uploaded.

.DESCRIPTION
    For the owner, by hand (DiGi.Node D7, D150). Connect the drive with the release key only for this step.

    Signed are the exact bytes of manifest.json in the package, which hold the SHA-256 of every file. The package is not
    changed; the signature is written beside it as <package>.signature.json, only after the package and the signature
    passed the check of the server and of every DiGi Node. UploadNodePackage.ps1 comes next.

    Refused are a key that DiGi.Node.UI does not trust, and a package from a folder "trial" signed with a release key.
    Needs PowerShell 7.4. Exit codes: 0 signed, 1 failed, 2 refused.

.PARAMETER Package
    The package, <name>-<version>.zip.

.PARAMETER KeyFile
    The key on the drive, for example E:\key-1.pem. A key whose name starts with "trial-" is for a test server only.

.PARAMETER Passphrase
    Only for a trial key. The passphrase of a release key is always asked for.

.EXAMPLE
    pwsh -NoProfile -ExecutionPolicy Bypass -File ".\SignNodePackage.ps1" -Package "..\..\DiGi.Node.UI\packages\digi.canary-0.1.0.zip" -KeyFile "E:\key-1.pem"
#>
#Requires -Version 7.4
param (
    [Parameter(Mandatory)][string]$Package,
    [Parameter(Mandatory)][string]$KeyFile,
    [securestring]$Passphrase
)

$ErrorActionPreference = "Stop"

# The highest runtime API of the worker, as NodePackageCache.RuntimeApi of DiGi.Node.UI and Default.RuntimeApiMaximum of
# DiGi.Node.WebAPI. A package for a newer one is refused here until this number is raised too.
$runtimeApi = 1

$directory_Assemblies = Join-Path (Resolve-Path "$PSScriptRoot\..\..").Path "DiGi.Node.UI\bin"
$key = $null
$stream = $null

class RefusedException : System.Exception {
    RefusedException([string]$message) : base($message) { }
}

try {
    foreach ($path in @($Package, $KeyFile)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw [RefusedException]::new("There is no file $path.")
        }
    }

    $Package = (Resolve-Path -LiteralPath $Package).ProviderPath
    $keyId = [System.IO.Path]::GetFileNameWithoutExtension($KeyFile)
    $isTrial = $keyId.StartsWith("trial-", [System.StringComparison]::Ordinal)
    if ($Passphrase -and -not $isTrial) {
        throw [RefusedException]::new("The passphrase of a release key is typed, never passed on.")
    }

    if (-not $isTrial -and (Split-Path (Split-Path $Package -Parent) -Leaf) -ieq "trial") {
        throw [RefusedException]::new("This is a trial package. Pack it without -Trial first.")
    }

    if ([System.AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -ceq "DiGi.Node" }) {
        throw [RefusedException]::new("This PowerShell has DiGi Node loaded from a run before. Start the script in a new one, as in the example.")
    }

    foreach ($name in @("DiGi.Core", "DiGi.Node", "DiGi.Node.UI")) {
        [void][System.Reflection.Assembly]::LoadFrom((Join-Path $directory_Assemblies "$name.dll"))
    }

    # One open file from here on, so what is checked is what is signed.
    $stream = [System.IO.File]::Open($Package, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    try {
        $archive = [System.IO.Compression.ZipArchive]::new($stream, [System.IO.Compression.ZipArchiveMode]::Read, $true)
        $entry = $archive.GetEntry([DiGi.Node.Constants.FileName]::Manifest)
        $memoryStream = [System.IO.MemoryStream]::new()
        $stream_Entry = $entry.Open()
        $stream_Entry.CopyTo($memoryStream)
        $stream_Entry.Dispose()
        $archive.Dispose()
        $bytes = $memoryStream.ToArray()
        $manifest = ConvertFrom-Json ([System.Text.Encoding]::UTF8.GetString($bytes))
    }
    catch {
        throw [RefusedException]::new("$Package is no package.")
    }

    $sha256 = (Get-FileHash -LiteralPath $Package -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Host "Signing $($manifest.Name) $($manifest.Version), $(@($manifest.Files).Count) files, SHA-256 $sha256, with key $keyId."
    if (-not $Passphrase) {
        $Passphrase = Read-Host "Passphrase of $keyId" -AsSecureString
    }

    $key = [System.Security.Cryptography.ECDsa]::Create()
    try {
        $key.ImportFromEncryptedPem([System.IO.File]::ReadAllText($KeyFile).ToCharArray(), [System.Net.NetworkCredential]::new("", $Passphrase).Password.ToCharArray())
    }
    catch {
        throw [RefusedException]::new("The key could not be opened. Is the passphrase right?")
    }

    $packageKey = [DiGi.Node.Classes.PackageKey]::new($keyId, [System.Convert]::ToBase64String($key.ExportSubjectPublicKeyInfo()))
    if (-not $isTrial -and -not ([DiGi.Node.UI.Query]::ReleasePackageKeys() | Where-Object { $_.KeyId -ceq $packageKey.KeyId -and $_.PublicKey -ceq $packageKey.PublicKey })) {
        throw [RefusedException]::new("DiGi Node does not trust this key.")
    }

    $value = [System.Convert]::ToBase64String($key.SignData($bytes, [System.Security.Cryptography.HashAlgorithmName]::SHA256))
    $key.Dispose()
    $key = $null

    $packageSignature = [DiGi.Node.Classes.PackageSignature]::new([DiGi.Node.Enums.NodeSignatureAlgorithm]::EcdsaP256Sha256, $keyId, $value)
    $result = [DiGi.Node.Query]::PackageVerificationResult($bytes, $packageSignature, $stream, [DiGi.Node.Classes.PackageKey[]]@($packageKey), $null, $runtimeApi, [System.DateTimeOffset]::UtcNow)
    if (-not $result.Verified) {
        throw [RefusedException]::new("DiGi Node would refuse it: $($result.Message).")
    }

    $path_Signature = "$Package.signature.json"
    [System.IO.File]::WriteAllText("$path_Signature.new", [DiGi.Core.Convert]::ToSystem_String($packageSignature), [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::Move("$path_Signature.new", $path_Signature, $true)

    Write-Host "Signed: $path_Signature" -ForegroundColor Green
    if ($isTrial) {
        Write-Host "Public half: $keyId|$($packageKey.PublicKey)"
    }
    else {
        Write-Host "Remove the drive now." -ForegroundColor Yellow
    }

    exit 0
}
catch [RefusedException] {
    Write-Host "Not signed. $($_.Exception.Message)" -ForegroundColor Red
    exit 2
}
catch {
    Write-Host "Not signed. $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    if ($key) {
        $key.Dispose()
    }

    if ($stream) {
        $stream.Dispose()
    }
}
