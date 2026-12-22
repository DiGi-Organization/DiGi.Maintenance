<#
.SYNOPSIS
    Signs the newest packed release of DiGi Node, or a list of server keys, with a release key.

.DESCRIPTION
    For the owner, by hand, with the USB drive of the key connected only for this step (DiGi.Node D7, D150).
    The passphrase is asked for and never shown; nothing of the private key is written or printed.

    A release: reads the newest package and the feed in DiGi.Node.UI\releases\stable, checks that they belong together,
    and writes release-index.json (DiGi.Node D146) and then release.json. It checks the result the way an installed tray
    does, with the code and the keys inside the package. Refused are a key that the package or the release before it does
    not trust, because no installed tray would then accept the update, and a package with fewer than two keys, because a
    lost drive would then end all updates.

    A key list (-KeyList): signs a PackageKeyList written by hand and writes keylist.json. Refused are a serial that is
    not higher than the one before and a validity of more than 90 days.

    Upload order: packages and installer, release-index.json, release.json (Deploy.ps1, DiGi.Maintenance#24).
    Needs PowerShell 7. Exit codes: 0 signed, 1 a step failed, 2 refused.

.PARAMETER KeyFile
    The key file on the USB drive. Its name is the key id.

.PARAMETER KeyList
    A JSON file with a PackageKeyList, to sign it instead of a release.

.PARAMETER Trial
    Signs the trial in releases\trial. Works only with a key whose id starts with "trial-".

.PARAMETER Passphrase
    The passphrase, for a script that calls this one with a trial key. Leave it out and it is asked for.

.EXAMPLE
    pwsh -NoProfile -ExecutionPolicy Bypass -File ".\SignNodeRelease.ps1" -KeyFile "E:\release-2027-a.pem"
.EXAMPLE
    pwsh -NoProfile -ExecutionPolicy Bypass -File ".\SignNodeRelease.ps1" -KeyFile "E:\release-2027-a.pem" -KeyList "C:\Temp\keys.json"
#>
#Requires -Version 7.4
param (
    [Parameter(Mandatory)][string]$KeyFile,
    [string]$KeyList,
    [switch]$Trial,
    [securestring]$Passphrase
)

$ErrorActionPreference = "Stop"

$packageId = if ($Trial) { "DiGi.Node.Trial" } else { "DiGi.Node" }
$directory = Join-Path (Resolve-Path "$PSScriptRoot\..\..").Path $(if ($Trial) { "DiGi.Node.UI\releases\trial" } else { "DiGi.Node.UI\releases\stable" })
$temporary = Join-Path ([System.IO.Path]::GetTempPath()) "digi-node-sign-$([System.Guid]::NewGuid().ToString("N"))"
$key = $null

class RefusedException : System.Exception {
    RefusedException([string]$message) : base($message) { }
}

function Get-Sha256 {
    param([string]$Path)

    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

# Whole or not at all, so nobody copies half a file.
function Write-Whole {
    param([string]$Path, [string]$Text)

    [System.IO.File]::WriteAllText("$Path.new", $Text, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::Move("$Path.new", $Path, $true)
}

# The assemblies of DiGi in a package, in a folder of its own.
function Expand-Assemblies {
    param([string]$Path, [string]$Name)

    $target = Join-Path $temporary $Name
    New-Item -ItemType Directory -Path $target -Force | Out-Null
    $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        foreach ($entry in $archive.Entries) {
            if ($entry.FullName -match '\Alib/app/(DiGi\.[A-Za-z.]+\.dll)\z') {
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $target $Matches[1]), $true)
            }
        }
    }
    finally {
        $archive.Dispose()
    }

    return $target
}

# In a process of its own: two versions of one assembly cannot be loaded side by side here.
function Get-TrustedKeys {
    param([string]$Path)

    $command = "`$ErrorActionPreference = 'Stop'; foreach (`$name in 'DiGi.Core', 'DiGi.Node', 'DiGi.Node.UI') { [void][System.Reflection.Assembly]::LoadFrom((Join-Path '$($Path.Replace("'", "''"))' (`$name + '.dll'))) }; [DiGi.Node.UI.Query]::ReleasePackageKeys() | ForEach-Object { `$_.KeyId + '|' + `$_.PublicKey }"
    $lines = & ([System.Environment]::ProcessPath) -NoProfile -NonInteractive -Command $command
    if ($LASTEXITCODE -ne 0) {
        throw "The keys in $Path could not be read."
    }

    return @($lines)
}

try {
    if (-not (Test-Path -LiteralPath $KeyFile -PathType Leaf)) {
        throw [RefusedException]::new("There is no key file $KeyFile.")
    }

    $keyId = [System.IO.Path]::GetFileNameWithoutExtension($KeyFile)
    if ($keyId.StartsWith("trial-", [System.StringComparison]::Ordinal) -ne [bool]$Trial) {
        throw [RefusedException]::new("A trial is signed with a trial key, and a release never is.")
    }

    if ($Passphrase -and -not $Trial) {
        throw [RefusedException]::new("The passphrase of a release key is typed, never passed on.")
    }

    # The code of another package may be in this session already, and .NET would silently go on with it.
    if ([System.AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -ceq "DiGi.Node" }) {
        throw [RefusedException]::new("This PowerShell has DiGi Node loaded from a run before. Start the script in a new one, as in the example.")
    }

    Get-ChildItem ([System.IO.Path]::GetTempPath()) -Directory -Filter "digi-node-sign-*" | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

    $pattern = "\A$([regex]::Escape($packageId))-(\d+\.\d+\.\d+)-stable-full\.nupkg\z"
    $packages = @(Get-ChildItem $directory -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -cmatch $pattern } | Sort-Object { [version]($_.Name -creplace $pattern, '$1') })
    if ($packages.Count -eq 0) {
        throw [RefusedException]::new("There is no package in $directory. Run PackNode.ps1 first.")
    }

    $package = $packages[-1]
    $version = $package.Name -creplace $pattern, '$1'

    # The code of the package itself, so the check at the end is the one of the tray that comes with it.
    $directory_Assemblies = Expand-Assemblies $package.FullName "new"
    foreach ($name in @("DiGi.Core", "DiGi.Node")) {
        [void][System.Reflection.Assembly]::LoadFrom((Join-Path $directory_Assemblies "$name.dll"))
    }

    $trusted = Get-TrustedKeys $directory_Assemblies
    $trusted_Trial = @($trusted | Where-Object { $_.StartsWith("trial-", [System.StringComparison]::Ordinal) })
    if ($Trial) {
        if ($trusted_Trial.Count -ne $trusted.Count) {
            throw [RefusedException]::new("The trial trusts a release key.")
        }
    }
    else {
        if ($trusted_Trial.Count -ne 0) {
            throw [RefusedException]::new("The package trusts a trial key. It is no release.")
        }

        if (@($trusted | ForEach-Object { $_.Split("|")[0] } | Select-Object -Unique).Count -lt 2 -or @($trusted | ForEach-Object { $_.Split("|")[1] } | Select-Object -Unique).Count -lt 2) {
            throw [RefusedException]::new("The package trusts fewer than two release keys. A lost drive would end all updates.")
        }
    }

    $trusted_Previous = $null
    if ($packages.Count -gt 1) {
        $trusted_Previous = Get-TrustedKeys (Expand-Assemblies $packages[-2].FullName "previous")
    }

    if ($KeyList) {
        $packageKeyList = [DiGi.Node.Classes.PackageKeyList]::new([System.Text.Json.Nodes.JsonNode]::Parse([System.IO.File]::ReadAllText($KeyList)))
        $now = [System.DateTimeOffset]::UtcNow
        if ($null -eq $packageKeyList.IssuedAt -or $null -eq $packageKeyList.ValidUntil -or $packageKeyList.ValidUntil -gt $packageKeyList.IssuedAt.AddDays(90) -or $packageKeyList.IssuedAt -gt $now.AddDays(1)) {
            throw [RefusedException]::new("The key list needs IssuedAt, not in the future, and ValidUntil, at most 90 days later.")
        }

        foreach ($packageKey in $packageKeyList.ServerKeys) {
            if ($null -eq [DiGi.Node.Convert]::ToSystem_ECParameters($packageKey) -or ($trusted | Where-Object { $_.Split("|")[1] -ceq $packageKey.PublicKey })) {
                throw [RefusedException]::new("Server key '$($packageKey.KeyId)' is no P-256 public key, or it is a release key.")
            }
        }

        $path_Output = Join-Path $directory "keylist.json"
        $purpose = [DiGi.Node.Constants.SignaturePurpose]::KeyList
        $document = $packageKeyList
        $summary = "key list $($packageKeyList.Serial) with $(@($packageKeyList.ServerKeys).Count) server keys, valid until $($packageKeyList.ValidUntil.ToString('u'))"
    }
    else {
        $path_Feed = Join-Path $directory "releases.stable.json"
        $feed = [System.IO.File]::ReadAllText($path_Feed)
        $assets = @((ConvertFrom-Json $feed).Assets)
        if (@($assets | Where-Object { $_.PackageId -cne $packageId }).Count -ne 0) {
            throw [RefusedException]::new("The feed names another package than $packageId.")
        }

        $assets_New = @($assets | Where-Object { $_.Version -ceq $version })
        if (@($assets_New | Where-Object { $_.Type -ceq "Full" -and $_.FileName -ceq $package.Name }).Count -ne 1 -or @($assets | Where-Object { [version]$_.Version -gt [version]$version }).Count -ne 0) {
            throw [RefusedException]::new("The feed and the newest package do not belong together.")
        }

        foreach ($asset in $assets_New) {
            $path_Asset = Join-Path $directory $asset.FileName
            if ((Get-Item -LiteralPath $path_Asset).Length -ne $asset.Size -or (Get-Sha256 $path_Asset) -ne $asset.SHA256.ToLowerInvariant()) {
                throw [RefusedException]::new("$($asset.FileName) is not the file of the feed.")
            }
        }

        $files = [System.Collections.Generic.List[DiGi.Node.Classes.PackageFile]]::new()
        $runtime = $null
        $archive = [System.IO.Compression.ZipFile]::OpenRead($package.FullName)
        try {
            foreach ($entry in $archive.Entries) {
                if ($entry.FullName.EndsWith("/")) {
                    continue
                }

                $stream = $entry.Open()
                try {
                    $files.Add([DiGi.Node.Classes.PackageFile]::new($entry.FullName, [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($stream)).ToLowerInvariant(), $entry.Length))
                }
                finally {
                    $stream.Dispose()
                }

                if ($entry.FullName -ceq "lib/app/DiGi.Node.UI.runtimeconfig.json") {
                    $reader = [System.IO.StreamReader]::new($entry.Open())
                    try {
                        $runtime = (ConvertFrom-Json $reader.ReadToEnd()).runtimeOptions.includedFrameworks[0].version
                    }
                    finally {
                        $reader.Dispose()
                    }
                }
            }
        }
        finally {
            $archive.Dispose()
        }

        $path_Output = Join-Path $directory "release-index.json"
        $purpose = [DiGi.Node.Constants.SignaturePurpose]::Release
        $now = [System.DateTimeOffset]::UtcNow
        $document = [DiGi.Node.Classes.NodeReleaseIndex]::new($version, $now, $runtime, $feed, $files)
        $summary = "$packageId $version with .NET $runtime, $($files.Count) files"

        $path_Setup = Join-Path $directory "$packageId-win-Setup.exe"
        $nodeRelease = [DiGi.Node.Classes.NodeRelease]::new($version, $now, (Get-Item -LiteralPath $path_Setup).Length, (Get-Sha256 $path_Setup), "$packageId-win-Setup.exe")
    }

    Write-Host "Signing $summary, with key $keyId."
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

    $line = "$keyId|$([System.Convert]::ToBase64String($key.ExportSubjectPublicKeyInfo()))"
    if ($trusted -cnotcontains $line) {
        throw [RefusedException]::new("The package does not trust this key.")
    }

    if ($null -ne $trusted_Previous -and $trusted_Previous -cnotcontains $line) {
        throw [RefusedException]::new("The release before this one does not trust this key, so no installed tray would accept the update. Sign with the other key.")
    }

    $bytes = [System.Text.Encoding]::UTF8.GetBytes([DiGi.Core.Convert]::ToSystem_String($document))
    $signature = [System.Convert]::ToBase64String($key.SignData([DiGi.Node.Query]::PurposeSignatureBytes($purpose, $bytes), [System.Security.Cryptography.HashAlgorithmName]::SHA256))
    $key.Dispose()
    $key = $null

    $signedContent = [DiGi.Node.Classes.NodeSignedContent]::new([System.Convert]::ToBase64String($bytes), [DiGi.Node.Classes.PackageSignature]::new([DiGi.Node.Enums.NodeSignatureAlgorithm]::EcdsaP256Sha256, $keyId, $signature))

    # From here on what an installed tray does: only the text of the file and the keys of the package.
    $text = [DiGi.Core.Convert]::ToSystem_String($signedContent)
    $signedContent_Read = [DiGi.Node.Classes.NodeSignedContent]::new([System.Text.Json.Nodes.JsonNode]::Parse($text))
    $packageKeys = [DiGi.Node.Classes.PackageKey[]]@($trusted | ForEach-Object { [DiGi.Node.Classes.PackageKey]::new($_.Split("|")[0], $_.Split("|")[1]) })
    $serial = 0
    if ($KeyList) {
        if (Test-Path -LiteralPath $path_Output) {
            $signedContent_Old = [DiGi.Node.Classes.NodeSignedContent]::new([System.Text.Json.Nodes.JsonNode]::Parse([System.IO.File]::ReadAllText($path_Output)))
            $serial = [DiGi.Node.Classes.PackageKeyList]::new([System.Text.Json.Nodes.JsonNode]::Parse([System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($signedContent_Old.Content)))).Serial
        }

        [DiGi.Node.Classes.PackageKeyList]$document_Read = $null
        $isRead = [DiGi.Node.Query]::TryGetSignedContent[DiGi.Node.Classes.PackageKeyList]($signedContent_Read, $purpose, $packageKeys, [ref]$document_Read)
        $message = [DiGi.Node.Query]::RejectionMessage($document_Read, $serial + 1, $now)
    }
    else {
        [DiGi.Node.Classes.NodeReleaseIndex]$document_Read = $null
        $isRead = [DiGi.Node.Query]::TryGetSignedContent[DiGi.Node.Classes.NodeReleaseIndex]($signedContent_Read, $purpose, $packageKeys, [ref]$document_Read)
        $version_Previous = if ($packages.Count -gt 1) { $packages[-2].Name -creplace $pattern, '$1' } else { "0.0.0" }
        $message = [DiGi.Node.Query]::RejectionMessage($document_Read, $version_Previous)
    }

    if (-not $isRead -or $message) {
        throw [RefusedException]::new("A tray would refuse it: $(if ($message) { $message } else { 'the signature is not valid' }).")
    }

    Write-Whole $path_Output $text
    if (-not $KeyList) {
        # Last: with this file the server starts to tell every tray about the version.
        Write-Whole (Join-Path $directory "release.json") ([DiGi.Core.Convert]::ToSystem_String($nodeRelease))
    }

    Write-Host "Signed $summary." -ForegroundColor Green
    if (-not $Trial) {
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

    # This process keeps the loaded assemblies open; the next run removes what is left.
    Remove-Item $temporary -Recurse -Force -ErrorAction SilentlyContinue
}
