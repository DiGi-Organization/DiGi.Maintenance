<#
.SYNOPSIS
    Makes one release key of DiGi Node on an encrypted USB drive and prints its public half.

.DESCRIPTION
    For the owner, by hand (DiGi.Node D7, D150). Run it twice, for the current and the next key, each on a drive of its
    own, and keep the two drives in different places.

    The private key is ECDSA P-256 and is written once, as <KeyId>.pem, encrypted with a passphrase that is asked for
    twice and never shown. It is never written anywhere else. Without the passphrase the file is useless, and nobody can
    restore a lost one: keep the passphrase apart from the drive.

    Printed is only the public half, as the line for DiGi.Node.UI\Query\ReleasePackageKeys.cs.

    Refused are the drives of Windows and of this repository, a drive BitLocker does not protect, and a file that exists.
    Needs PowerShell 7. Exit codes: 0 made, 1 failed, 2 refused.

.PARAMETER KeyId
    The id of the key, for example release-2027-a: small letters, digits and hyphens. An id starting with "trial-" is
    only for a trial build and may lie in any folder.

.PARAMETER Directory
    The folder on the USB drive.

.PARAMETER DriveIsEncrypted
    The drive is encrypted by a program other than BitLocker, which this script cannot see.

.PARAMETER Passphrase
    The passphrase, for a script that calls this one with a trial key. Leave it out and it is asked for.

.EXAMPLE
    pwsh -NoProfile -ExecutionPolicy Bypass -File ".\NewNodeReleaseKey.ps1" -KeyId "release-2027-a" -Directory E:\
#>
#Requires -Version 7.4
param (
    [Parameter(Mandatory)][string]$KeyId,
    [Parameter(Mandatory)][string]$Directory,
    [switch]$DriveIsEncrypted,
    [securestring]$Passphrase
)

$ErrorActionPreference = "Stop"

function Stop-Refused {
    param([string]$Message)

    Write-Host $Message -ForegroundColor Red
    exit 2
}

if ($KeyId -cnotmatch '\A[a-z0-9][a-z0-9-]{0,48}[a-z0-9]\z') {
    Stop-Refused "The key id may only have small letters, digits and hyphens."
}

# The Command Prompt reads the end of "E:\" as an escaped quotation mark and passes E:" on. No path holds one.
if ($Directory.EndsWith('"')) {
    $Directory = $Directory.TrimEnd('"') + "\"
}

if ($Directory.Contains('"')) {
    Stop-Refused "The folder could not be read. Write it without quotation marks: -Directory E:\"
}

# E: alone means the current folder of that drive, not its root.
if ($Directory -match '\A[A-Za-z]:\z') {
    $Directory += "\"
}

if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
    Stop-Refused "There is no folder $Directory."
}

$isTrial = $KeyId.StartsWith("trial-", [System.StringComparison]::Ordinal)
$directory_Full = (Resolve-Path -LiteralPath $Directory).ProviderPath
$root = [System.IO.Path]::GetPathRoot($directory_Full)

if (-not $isTrial) {
    if ($Passphrase) {
        Stop-Refused "The passphrase of a release key is typed, never passed on."
    }

    foreach ($path in @($env:SystemRoot, $PSScriptRoot)) {
        if ([string]::Equals($root, [System.IO.Path]::GetPathRoot($path), [System.StringComparison]::OrdinalIgnoreCase)) {
            Stop-Refused "$root is a drive of this computer. A release key belongs on a USB drive of its own."
        }
    }

    # The one state of BitLocker that can be read without administrator rights: 1 is protected.
    $protection = (New-Object -ComObject Shell.Application).NameSpace($root).Self.ExtendedProperty("System.Volume.BitLockerProtection")
    if ($protection -ne 1 -and -not $DriveIsEncrypted) {
        Stop-Refused "BitLocker does not protect $root. Encrypt the drive first, or pass -DriveIsEncrypted when another program does."
    }
}

$path_Key = Join-Path $directory_Full "$KeyId.pem"
if (Test-Path -LiteralPath $path_Key) {
    Stop-Refused "$path_Key exists already. A key is never overwritten."
}

if (-not $Passphrase) {
    $Passphrase = Read-Host "Passphrase for $KeyId (at least 16 characters)" -AsSecureString
    $passphrase_Again = Read-Host "The same passphrase again" -AsSecureString
    if ([System.Net.NetworkCredential]::new("", $Passphrase).Password -cne [System.Net.NetworkCredential]::new("", $passphrase_Again).Password) {
        Stop-Refused "The two passphrases differ. Nothing was made."
    }
}

if ($Passphrase.Length -lt 16) {
    Stop-Refused "The passphrase is shorter than 16 characters. Nothing was made."
}

$key = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
$key_Read = [System.Security.Cryptography.ECDsa]::Create()
$isWritten = $false
try {
    $text = [System.Net.NetworkCredential]::new("", $Passphrase).Password
    $parameters = [System.Security.Cryptography.PbeParameters]::new([System.Security.Cryptography.PbeEncryptionAlgorithm]::Aes256Cbc, [System.Security.Cryptography.HashAlgorithmName]::SHA256, 600000)
    $bytes = [System.Text.Encoding]::ASCII.GetBytes($key.ExportEncryptedPkcs8PrivateKeyPem([char[]]$text.ToCharArray(), $parameters))

    # CreateNew: a file that appeared meanwhile is not overwritten.
    $stream = [System.IO.FileStream]::new($path_Key, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
    $isWritten = $true
    try {
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    }
    finally {
        $stream.Dispose()
    }

    # The file on the drive is what has to work in a year, so it is what is tried.
    $key_Read.ImportFromEncryptedPem([System.IO.File]::ReadAllText($path_Key).ToCharArray(), $text.ToCharArray())
    $probe = [System.Text.Encoding]::UTF8.GetBytes("probe")
    if (-not $key.VerifyData($probe, $key_Read.SignData($probe, [System.Security.Cryptography.HashAlgorithmName]::SHA256), [System.Security.Cryptography.HashAlgorithmName]::SHA256)) {
        throw "The key read back from the drive does not work."
    }

    $public = [System.Convert]::ToBase64String($key.ExportSubjectPublicKeyInfo())
    Write-Host "Made $path_Key. Its public half, which is no secret:" -ForegroundColor Green
    if ($isTrial) {
        Write-Output "$KeyId|$public"
    }
    else {
        Write-Output "new PackageKey(`"$KeyId`", `"$public`"),"
        Write-Host "Remove the drive now. Keep the passphrase in another place than the drive." -ForegroundColor Yellow
    }

    exit 0
}
catch {
    if ($isWritten) {
        Remove-Item -LiteralPath $path_Key -Force -ErrorAction SilentlyContinue
    }

    Write-Host "No key was made: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    $key.Dispose()
    $key_Read.Dispose()
}
