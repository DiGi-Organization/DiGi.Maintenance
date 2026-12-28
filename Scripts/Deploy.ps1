<#
.SYNOPSIS
    Builds every solution, then batch synchronizes output binary directories across web services and the configured software directory.

.DESCRIPTION
    0. Builds every solution with BuildAll.ps1, unless -SkipBuild is set. A failed build stops the script before any
       directory is synchronized.
    1. Synchronizes local WebAPI bin directories into DiGi.WebAPI.WindowsService extensions.
    2. Synchronizes UI and WindowsService bin directories to the target SOFTWARE_DIRECTORY configured in 'user files/Directories.conf'.
    3. Optionally removes 'logs' directories and log files from all directories copied to the software directory.

    The settings of DiGi Node, 'extensions\node\Node.json' and 'NodeAdmin.json', belong to the server (DiGi.Node D98)
    and never reach the software directory. It gets the committed files as 'Node.default.json' and
    'NodeAdmin.default.json', and UpdateWebAPIService.ps1, which installs the service on the server from there.
    'DiGi.WebAPI.WindowsService.sha256' beside the service lists its files, so that script never installs a folder
    that is still being synchronized.

    The Year Built prediction runner is opt-in. Set INCLUDE_YEAR_BUILT_PREDICTION_EXTENSION=true in
    'user files/Directories.conf' on a machine that deploys to an ML-capable host, and DiGi.GIS.YOLO.UI's
    output is assembled into DiGi.GIS.PostgreSQL.UI\bin\extensions\DiGi.GIS.YOLO.UI.ConsoleApp before the
    software sync carries it there - the same way the WebAPI extensions reach DiGi.WebAPI.WindowsService.
    Only the runner, its runtimes and satellite folders, and the detector YOLO\models\model.pt are assembled;
    scratch, logs, reports and training inputs stay behind (training data belongs outside the workspace).
    Left unset, that folder is removed and no host receives the models the runner needs.

    DiGi.GIS.PostgreSQL.UI's own bin is deployed from an allowlist of top-level directories too - 'extensions',
    'runtimes', the satellite resource folders and any folder mirroring a subfolder of its 'files' / 'user files'
    - because the tray's Year Built runs write their 'scratch' folder there. Every other directory is listed on
    the "not deployed" line.

    The Laya models are opt-in too. Set INCLUDE_LAYA_MODELS=true and LAYA_MODELS_DIRECTORY (released checkpoints,
    outside the workspace) and, after the software syncs, DiGi.Laya\Scripts\DeployLaya.ps1 deploys the runtime package and every
    checkpoint to SOFTWARE_DIRECTORY\DiGi.Laya - its own top-level destination, never synchronized as a whole. An
    unchanged checkpoint is skipped, and a deployed one is never removed by this script. The Python environment is
    created on each host with InstallPythonEnvironment.ps1, never here.

.PARAMETER Configuration
    Build configuration passed to BuildAll.ps1.

.PARAMETER VsMsbuildPath
    MSBuild.exe passed to BuildAll.ps1. Detected with vswhere when empty.

.PARAMETER SkipBuild
    Deploys the bin folders as last built.

.PARAMETER SoftwareDirectory
    Used instead of SOFTWARE_DIRECTORY of 'user files/Directories.conf': for a trial in another folder.

.PARAMETER NodeRelease
    Copies only the signed release of DiGi Node, from DiGi.Node.UI\releases\stable to SOFTWARE_DIRECTORY\DiGi.Node.Releases.
    Nothing is built and nothing else is synchronized. On the server DiGi.Node's PublishNodeRelease.ps1 takes it from there.
    Then the whole folder releases\stable is copied to <NODE_RELEASE_BACKUP_DIRECTORY>\<version> ('user files/Directories.conf')
    and every file is compared by hash. Without the key there is a warning and no backup; a failed backup exits 1.
    After a backup that passed, version folders older than the two newest are deleted from the backup directory.

.PARAMETER RemoveLogs
    If true (default), removes 'logs' directories and *.log files from directories copied to the software directory after synchronization.
#>
param (
    [string]$Configuration = "Release",
    [string]$VsMsbuildPath = "",
    [switch]$SkipBuild,                      # Deploy the bin folders as last built
    $RemoveLogs = $true,
    [string]$SoftwareDirectory = "",         # Instead of SOFTWARE_DIRECTORY of Directories.conf
    [switch]$NodeRelease                     # Only the signed release of DiGi Node
)

if ($RemoveLogs -is [string]) {
    $RemoveLogs = [System.Convert]::ToBoolean($RemoveLogs)
} else {
    $RemoveLogs = [bool]$RemoveLogs
}

# Get the dynamic base directory relative to this script
$baseDir = (Resolve-Path "$PSScriptRoot\..\..").Path

# --- Build ---
# CheckDependencies is not passed on purpose: BuildAll.ps1 would audit the host before the WebAPI extensions are
# synchronized into its bin\extensions folders below, i.e. a stale probing set.
if (-not $SkipBuild -and -not $NodeRelease) {
    $buildScript = Join-Path $PSScriptRoot "BuildAll.ps1"
    if (-not (Test-Path $buildScript)) {
        Write-Host "'$buildScript' not found." -ForegroundColor Red
        exit 1
    }

    & $buildScript -Root $baseDir -Configuration $Configuration -VsMsbuildPath $VsMsbuildPath

    if ($LASTEXITCODE -ne 0) {
        Write-Host "Build failed. Synchronization skipped." -ForegroundColor Red
        exit $LASTEXITCODE
    }
}

# Read and parse SOFTWARE_DIRECTORY from config file if available
$confPath = Join-Path $PSScriptRoot "..\user files\Directories.conf"
$softwareDir = ""
$includeYearBuiltPredictionExtension = $false
$includeLayaModels = $false
$layaModelsDir = ""
$nodeReleaseBackupDir = ""

if (Test-Path $confPath) {
    foreach ($line in Get-Content $confPath) {
        $line = $line.Trim()
        if ($line.StartsWith("#") -or $line -eq "") { continue }
        $index = $line.IndexOf("=")
        if ($index -ge 0) {
            $key = $line.Substring(0, $index).Trim()
            $val = $line.Substring($index + 1).Trim()
            if ($val.StartsWith('"') -and $val.EndsWith('"')) {
                $val = $val.Substring(1, $val.Length - 2)
            }
            if ($key -eq "SOFTWARE_DIRECTORY") {
                $softwareDir = $val
            }
            if ($key -eq "INCLUDE_YEAR_BUILT_PREDICTION_EXTENSION") {
                # Anything but an explicit true leaves the runner out. A value nobody can read must not mean
                # "ship the models to a database host that will never score anything".
                $includeYearBuiltPredictionExtension = ($val -match '^(?i:true|1|yes)$')
            }
            if ($key -eq "INCLUDE_LAYA_MODELS") {
                $includeLayaModels = ($val -match '^(?i:true|1|yes)$')
            }
            if ($key -eq "LAYA_MODELS_DIRECTORY") {
                $layaModelsDir = $val
            }
            if ($key -eq "NODE_RELEASE_BACKUP_DIRECTORY") {
                $nodeReleaseBackupDir = $val
            }
        }
    }
} else {
    Write-Warning "Configuration file was not found at: '$confPath'"
    Write-Warning "To enable Software sync, copy 'Directories.conf' to that location and set SOFTWARE_DIRECTORY."
}

if (-not [string]::IsNullOrWhiteSpace($SoftwareDirectory)) {
    $softwareDir = $SoftwareDirectory
}

# The release of DiGi Node, alone: publishing one must not carry a newer service along.
if ($NodeRelease) {
    if ([string]::IsNullOrWhiteSpace($softwareDir)) {
        Write-Host "SOFTWARE_DIRECTORY is not set." -ForegroundColor Red
        exit 2
    }

    $path_PublishNodeRelease = "$baseDir\DiGi.Node\Scripts\PublishNodeRelease.ps1"
    if (-not (Test-Path -LiteralPath $path_PublishNodeRelease)) {
        Write-Host "'$path_PublishNodeRelease' not found. Pull DiGi.Node." -ForegroundColor Red
        exit 1
    }

    $path_Scripts = "$softwareDir\Scripts"
    $releasesDir = "$softwareDir\DiGi.Node.Releases"
    New-Item -ItemType Directory -Path $path_Scripts, $releasesDir -Force | Out-Null
    & $path_PublishNodeRelease -Source "$baseDir\DiGi.Node.UI\releases\stable" -Destination $releasesDir
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }

    Copy-Item -LiteralPath $path_PublishNodeRelease -Destination $path_Scripts -Force
    Write-Host "When the folder is synchronized, run Scripts\PublishNodeRelease.ps1 on the server." -ForegroundColor Cyan

    # The whole folder, not only what is published: the next small update package is made from it.
    if ([string]::IsNullOrWhiteSpace($nodeReleaseBackupDir)) {
        Write-Warning "NODE_RELEASE_BACKUP_DIRECTORY is not set in Directories.conf - the release is not backed up."
        exit 0
    }

    try {
        $stableDir = "$baseDir\DiGi.Node.UI\releases\stable"
        $version = (Get-Content -LiteralPath "$stableDir\release.json" -Raw -ErrorAction Stop | ConvertFrom-Json).Version
        $backupDir = Join-Path $nodeReleaseBackupDir $version -ErrorAction Stop
        New-Item -ItemType Directory -Path $backupDir -Force -ErrorAction Stop | Out-Null
        Copy-Item -Path "$stableDir\*" -Destination $backupDir -Recurse -Force -ErrorAction Stop

        $files = @(Get-ChildItem -LiteralPath $stableDir -File -Recurse -ErrorAction Stop)
        foreach ($file in $files) {
            $path_Backup = Join-Path $backupDir $file.FullName.Substring($stableDir.Length + 1)
            if ((Get-FileHash -LiteralPath $file.FullName -ErrorAction Stop).Hash -ne (Get-FileHash -LiteralPath $path_Backup -ErrorAction Stop).Hash) {
                throw "'$path_Backup' differs from the original."
            }
        }
    } catch {
        Write-Host "The release is copied, but NOT backed up: $_" -ForegroundColor Red
        exit 1
    }

    Write-Host "Release $version is backed up: $($files.Count) files in $backupDir" -ForegroundColor Green

    # The two newest backups stay: each holds all the packages the folder had. Only version folders with a release are removed.
    try {
        Get-ChildItem -LiteralPath $nodeReleaseBackupDir -Directory -ErrorAction Stop |
            Where-Object { $_.Name -match '\A\d+\.\d+\.\d+\z' -and (Test-Path -LiteralPath (Join-Path $_.FullName "release.json")) } |
            Sort-Object { [version]$_.Name } -Descending |
            Select-Object -Skip 2 |
            Where-Object { $_.Name -ne $version } |
            ForEach-Object {
                Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop
                Write-Host "  removed the older backup $($_.Name)"
            }
    } catch {
        Write-Warning "An older backup could not be removed: $_"
    }
    exit 0
}

# Define local synchronizations (always run, independent of Software output directory)
$SyncList = @(
    @{ Source = "$baseDir\DiGi.User.WebAPI\bin";                     Destination = "$baseDir\DiGi.WebAPI.WindowsService\bin\extensions\user";          IsSoftware = $false },
    @{ Source = "$baseDir\DiGi.GIS.WebAPI\bin";                      Destination = "$baseDir\DiGi.WebAPI.WindowsService\bin\extensions\gis";           IsSoftware = $false },
    @{ Source = "$baseDir\DiGi.GLTF.WebAPI\bin";                     Destination = "$baseDir\DiGi.WebAPI.WindowsService\bin\extensions\gltf";          IsSoftware = $false },
    @{ Source = "$baseDir\DiGi.Communication.WebAPI\bin";            Destination = "$baseDir\DiGi.WebAPI.WindowsService\bin\extensions\communication"; IsSoftware = $false },
    @{ Source = "$baseDir\DiGi.Node\bin";                            Destination = "$baseDir\DiGi.WebAPI.WindowsService\bin\extensions\node";          IsSoftware = $false }
)

# The Year Built prediction runner, opt-in per machine.
#
# A LOCAL synchronization on purpose, so the extension is assembled inside DiGi.GIS.PostgreSQL.UI's own
# bin BEFORE the software block below copies that bin to the host - the extension then travels as part of
# the tray application rather than as a destination of its own. Making it a software destination instead
# would put it underneath one: SyncDirectory.ps1 clears each destination's top level, so the tray
# application's own sync would delete the extensions folder, and the ordering of $SyncList would silently
# become load-bearing.
#
# The runner's bin is assembled from an ALLOWLIST, because it is also where run and training artifacts land:
# the exported imagery in 'scratch' reached 14 GB, and once 'scratch' was excluded by name a labelling run's
# 'scratch_train9' (235 042 files, 3.4 GB) went to the host instead. A top-level directory is copied only when
# it is 'runtimes' or a satellite resource folder, so the next scratch folder is left behind whatever it is
# called. Of 'YOLO' only the detector the runner predicts with is copied - earlier detectors, ONNX exports and
# the pretrained base weights are training inputs, kept outside the workspace (D:\YOLO on the training
# machine). Training inputs that CopyUserFiles flattens into the output root are excluded by name.
$yearBuiltPredictionSourceDir = "$baseDir\DiGi.GIS.YOLO.UI\bin"
$yearBuiltPredictionExtensionDir = "$baseDir\DiGi.GIS.PostgreSQL.UI\bin\extensions\DiGi.GIS.YOLO.UI.ConsoleApp"
$yearBuiltPredictionModelPath = "YOLO\models\model.pt"
$yearBuiltPredictionExcludeFile = @("Data_*.tsv", "YOLOTraining*Options*.json", "*.hold", "*.log")

# The extension is about 250 MB in some 200 files. Anything well past that is a run or training artifact the
# allowlist did not anticipate - for instance a runtime package that ships native libraries nobody loads.
$yearBuiltPredictionMaxFileCount = 1000
$yearBuiltPredictionMaxMB = 1024

function Test-DeployableDirectory([System.IO.DirectoryInfo]$Directory) {
    if ($Directory.Name -eq "runtimes") {
        return $true
    }

    # A satellite resource folder (cs, de, pt-BR, zh-Hans, ...): no subfolders, nothing but *.resources.dll.
    # Checked one level deep only, so a scratch folder of 200 000 files costs one listing, not a full walk.
    if (Get-ChildItem -Path $Directory.FullName -Directory -Force | Select-Object -First 1) {
        return $false
    }

    $files = @(Get-ChildItem -Path $Directory.FullName -File -Force)
    return ($files.Count -gt 0) -and -not ($files | Where-Object { $_.Name -notlike "*.resources.dll" })
}

if ($includeYearBuiltPredictionExtension -and (Test-Path $yearBuiltPredictionSourceDir)) {
    $directories_Deployable = @()
    $directories_Skipped = @()
    foreach ($directory in Get-ChildItem -Path $yearBuiltPredictionSourceDir -Directory -Force) {
        if (Test-DeployableDirectory $directory) {
            $directories_Deployable += $directory
        } else {
            $directories_Skipped += $directory.Name
        }
    }

    $files_Deployable = @(Get-ChildItem -Path $yearBuiltPredictionSourceDir -File -Force | Where-Object { $name = $_.Name; -not ($yearBuiltPredictionExcludeFile | Where-Object { $name -like $_ }) })
    foreach ($directory in $directories_Deployable) {
        $files_Deployable += @(Get-ChildItem -Path $directory.FullName -File -Recurse -Force)
    }

    $path_Model = Join-Path $yearBuiltPredictionSourceDir $yearBuiltPredictionModelPath
    if (Test-Path $path_Model) {
        $files_Deployable += Get-Item $path_Model
    } else {
        Write-Warning "'$path_Model' not found - the host would receive a runner with no detector. Put the shipped weights in DiGi.GIS.YOLO.UI\user files\$yearBuiltPredictionModelPath and rebuild."
    }

    $fileCount = $files_Deployable.Count
    $sizeMB = [math]::Round(($files_Deployable | Measure-Object -Property Length -Sum).Sum / 1MB)
    Write-Host "Year Built prediction extension: $fileCount file(s), $sizeMB MB. Not deployed: $(if ($directories_Skipped) { $directories_Skipped -join ', ' } else { '(none)' })" -ForegroundColor Cyan

    if ($fileCount -gt $yearBuiltPredictionMaxFileCount -or $sizeMB -gt $yearBuiltPredictionMaxMB) {
        Write-Warning "The Year Built prediction extension is $fileCount file(s) / $sizeMB MB, above the expected $yearBuiltPredictionMaxFileCount file(s) / $yearBuiltPredictionMaxMB MB. Largest directories:"
        $directories_Deployable | ForEach-Object {
            $files = @(Get-ChildItem -Path $_.FullName -File -Recurse -Force)
            [pscustomobject]@{ Directory = $_.Name; Files = $files.Count; MB = [math]::Round(($files | Measure-Object -Property Length -Sum).Sum / 1MB) }
        } | Sort-Object MB -Descending | Select-Object -First 5 | Format-Table -AutoSize | Out-Host
    }

    $SyncList += @(
        @{ Source = $yearBuiltPredictionSourceDir; Destination = $yearBuiltPredictionExtensionDir; IsSoftware = $false; ExcludeDirectory = @($directories_Skipped); ExcludeFile = $yearBuiltPredictionExcludeFile; IncludePath = @($yearBuiltPredictionModelPath) }
    )
} elseif ($includeYearBuiltPredictionExtension) {
    Write-Warning "INCLUDE_YEAR_BUILT_PREDICTION_EXTENSION is set but '$yearBuiltPredictionSourceDir' does not exist - the extension is not assembled."
} elseif (Test-Path $yearBuiltPredictionExtensionDir) {
    # Left behind by an earlier run with the flag on. Without this it keeps riding along inside the tray
    # application's bin, and turning the flag off would deploy exactly what it was turned off to avoid.
    Write-Host "INCLUDE_YEAR_BUILT_PREDICTION_EXTENSION is not set - removing $yearBuiltPredictionExtensionDir..." -ForegroundColor Cyan
    try {
        Remove-Item -Path $yearBuiltPredictionExtensionDir -Recurse -Force -ErrorAction Stop
    } catch {
        Write-Warning "Could not remove '$yearBuiltPredictionExtensionDir': $_"
    }
}

# The tray application's bin is also where its runs land: the Year Built prediction task resolves its relative
# 'scratch' against the tray's current directory, which is this bin when the tray is started from it, and leaves
# there the options file of every run and the exported imagery of every county that failed (a median county is
# about 370 000 images / 6 GB). Its top-level directories are therefore deployed from an ALLOWLIST as well:
# 'extensions' (assembled above), 'runtimes' and the satellite resource folders. 'logs' is not copied either,
# rather than copied and deleted again afterwards. The CopyFiles / CopyUserFiles targets keep the subfolders of
# 'files' and 'user files' (%(RecursiveDir)), so a top-level folder mirroring one of those is a runtime asset and
# is deployed too.
$trayApplicationSourceDir = "$baseDir\DiGi.GIS.PostgreSQL.UI\bin"
$trayApplicationDirectoryNames_Allowed = @("extensions")
foreach ($assetDir in @("$baseDir\DiGi.GIS.PostgreSQL.UI\files", "$baseDir\DiGi.GIS.PostgreSQL.UI\user files")) {
    if (Test-Path $assetDir) {
        $trayApplicationDirectoryNames_Allowed += @(Get-ChildItem -Path $assetDir -Directory -Force | ForEach-Object { $_.Name })
    }
}

$trayApplicationDirectories_Skipped = @()
if (Test-Path $trayApplicationSourceDir) {
    foreach ($directory in Get-ChildItem -Path $trayApplicationSourceDir -Directory -Force) {
        if (-not ($trayApplicationDirectoryNames_Allowed -contains $directory.Name) -and -not (Test-DeployableDirectory $directory)) {
            $trayApplicationDirectories_Skipped += $directory.Name
        }
    }
}

# Settings that only the owner changes, on the server: 'Enabled' opens the nodes to every account (DiGi.Node D98), and
# NodeAdmin.json holds the operator key. The local service keeps the ones of the build, so a development server works.
$serverSettingNames = @("Node", "NodeAdmin")
$serverSettingPaths = @($serverSettingNames | ForEach-Object { "extensions\node\$_.json" })

# Append Software synchronizations if Software directory was successfully parsed
if (-not [string]::IsNullOrWhiteSpace($softwareDir)) {
    Write-Host "DiGi.GIS.PostgreSQL.UI - not deployed: $(if ($trayApplicationDirectories_Skipped) { $trayApplicationDirectories_Skipped -join ', ' } else { '(none)' })" -ForegroundColor Cyan

    $SyncList += @(
        @{ Source = $trayApplicationSourceDir;                       Destination = "$softwareDir\DiGi.GIS.PostgreSQL.UI";   IsSoftware = $true; ExcludeDirectory = @($trayApplicationDirectories_Skipped) },
        @{ Source = "$baseDir\DiGi.GIS.UI\bin";                      Destination = "$softwareDir\DiGi.GIS.UI";              IsSoftware = $true },
        @{ Source = "$baseDir\DiGi.GIS.WebAPI.UI\bin";               Destination = "$softwareDir\DiGi.GIS.WebAPI.UI";       IsSoftware = $true },
        @{ Source = "$baseDir\DiGi.WebAPI.UI\bin";                   Destination = "$softwareDir\DiGi.WebAPI.UI";           IsSoftware = $true },
        @{ Source = "$baseDir\DiGi.WebAPI.WindowsService\bin";       Destination = "$softwareDir\DiGi.WebAPI.WindowsService"; IsSoftware = $true; ExcludePath = $serverSettingPaths }
    )
} else {
    Write-Warning "SOFTWARE_DIRECTORY is not set. Software synchronization will be skipped."
}

Write-Host "Starting batch synchronization process..." -ForegroundColor Cyan
Write-Host "==========================================="

# Get the absolute path to the helper script in the same directory
$HelperScript = Join-Path -Path $PSScriptRoot -ChildPath "SyncDirectory.ps1"

# Check if the helper script actually exists before starting the loop
if (-not (Test-Path $HelperScript)) {
    Write-Error "Critical Error: '$HelperScript' not found! Make sure both scripts are in the same folder."
    exit
}

# The files of a source that did not reach the destination whole. Logs are no part of a deploy.
function Get-MissingFiles {
    param([string]$Source, [string]$Destination, [string[]]$ExcludePath)

    $directory = (Resolve-Path -LiteralPath $Source).ProviderPath
    foreach ($file in Get-ChildItem -LiteralPath $directory -Recurse -File -Force) {
        $relativePath = $file.FullName.Substring($directory.Length + 1)
        if ($ExcludePath -contains $relativePath -or $relativePath -match '(\A|\\)logs\\' -or $relativePath -like "*.log") {
            continue
        }

        $file_Destination = Get-Item -LiteralPath (Join-Path $Destination $relativePath) -Force -ErrorAction SilentlyContinue
        if ($null -eq $file_Destination -or $file_Destination.Length -ne $file.Length) {
            $relativePath
        }
    }
}

# Extensions of the service that did not arrive whole: then the server gets no list and refuses the update.
$extensions_Incomplete = @()

foreach ($Pair in $SyncList) {
    Write-Host "Processing: $($Pair.Source) -> $($Pair.Destination)" -ForegroundColor White
    
    # Execute the sync script using the call operator (&) and the full path
    $excludeDirectory = if ($Pair.ContainsKey("ExcludeDirectory")) { $Pair.ExcludeDirectory } else { @() }
    $excludeFile = if ($Pair.ContainsKey("ExcludeFile")) { $Pair.ExcludeFile } else { @() }
    $excludePath = if ($Pair.ContainsKey("ExcludePath")) { $Pair.ExcludePath } else { @() }
    & $HelperScript -Source $Pair.Source -Destination $Pair.Destination -ExcludeDirectory $excludeDirectory -ExcludeFile $excludeFile -ExcludePath $excludePath

    # The committed settings as a template for a server that has none yet, never the ones of 'user files'.
    if ($Pair.ContainsKey("ExcludePath")) {
        foreach ($name in $serverSettingNames) {
            $path_Default = "$baseDir\DiGi.Node\files\$name.json"
            if (Test-Path $path_Default) {
                Copy-Item -Path $path_Default -Destination (Join-Path $Pair.Destination "extensions\node\$name.default.json") -Force
            } else {
                Write-Warning "'$path_Default' not found - a new server gets no $name.default.json."
            }
        }

        $path_Scripts = "$softwareDir\Scripts"
        New-Item -ItemType Directory -Path $path_Scripts -Force | Out-Null
        $path_UpdateScript = "$baseDir\DiGi.WebAPI.WindowsService\Scripts\UpdateWebAPIService.ps1"
        if (Test-Path -LiteralPath $path_UpdateScript) {
            Copy-Item -LiteralPath $path_UpdateScript -Destination $path_Scripts -Force
        } else {
            Write-Warning "'$path_UpdateScript' not found - the server keeps the update script it has. Pull DiGi.WebAPI.WindowsService."
        }
    }

    # Single files copied from inside a directory the sync excluded, at the same relative path.
    if ($Pair.ContainsKey("IncludePath")) {
        foreach ($includePath in $Pair.IncludePath) {
            $path_Source = Join-Path $Pair.Source $includePath
            if (-not (Test-Path $path_Source)) {
                Write-Warning "'$path_Source' not found - not copied."
                continue
            }

            $path_Destination = Join-Path $Pair.Destination $includePath
            New-Item -ItemType Directory -Path (Split-Path $path_Destination -Parent) -Force | Out-Null
            Copy-Item -Path $path_Source -Destination $path_Destination -Force
            Write-Host "Copied $includePath." -ForegroundColor Green
        }
    }

    if ($RemoveLogs -and $Pair.IsSoftware) {
        if (Test-Path $Pair.Destination) {
            $logsDir = Join-Path $Pair.Destination "logs"
            if (Test-Path $logsDir) {
                Write-Host "Removing logs directory: $logsDir..." -ForegroundColor Cyan
                try {
                    Remove-Item -Path $logsDir -Recurse -Force -ErrorAction Stop
                    Write-Host "Successfully removed logs directory." -ForegroundColor Green
                } catch {
                    Write-Warning "Could not remove logs directory '$logsDir': $_"
                }
            }

            $logFiles = Get-ChildItem -Path $Pair.Destination -Filter "*.log" -File -ErrorAction SilentlyContinue
            if ($logFiles) {
                foreach ($logFile in $logFiles) {
                    Write-Host "Removing log file: $($logFile.FullName)..." -ForegroundColor Cyan
                    try {
                        Remove-Item -Path $logFile.FullName -Force -ErrorAction Stop
                    } catch {
                        Write-Warning "Could not remove log file '$($logFile.FullName)': $_"
                    }
                }
            }
        }
    }
    
    if ($Pair.Destination.StartsWith("$baseDir\DiGi.WebAPI.WindowsService\bin\extensions\", [System.StringComparison]::OrdinalIgnoreCase)) {
        if (-not (Test-Path $Pair.Source) -or @(Get-MissingFiles -Source $Pair.Source -Destination $Pair.Destination).Count -gt 0) {
            $extensions_Incomplete += Split-Path $Pair.Destination -Leaf
        }
    }

    # The list UpdateWebAPIService.ps1 checks on the server. A copy that is not whole gets none.
    if ($Pair.ContainsKey("ExcludePath")) {
        $path_List = "$($Pair.Destination).sha256"
        Remove-Item -LiteralPath $path_List -Force -ErrorAction SilentlyContinue

        $relativePaths_Missing = @(Get-MissingFiles -Source $Pair.Source -Destination $Pair.Destination -ExcludePath $Pair.ExcludePath)
        if ($extensions_Incomplete.Count -gt 0) {
            Write-Warning "Extension(s) not copied whole: $($extensions_Incomplete -join ', '). The server cannot be updated from '$($Pair.Destination)'."
        } elseif ($relativePaths_Missing.Count -gt 0) {
            Write-Warning "$($relativePaths_Missing.Count) file(s) did not reach '$($Pair.Destination)', the first is '$($relativePaths_Missing[0])'. The server cannot be updated from it."
        } else {
            $destination = (Resolve-Path -LiteralPath $Pair.Destination).ProviderPath
            $lines = @(Get-ChildItem -LiteralPath $destination -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
                "$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash) $($_.FullName.Substring($destination.Length + 1))"
            })
            [System.IO.File]::WriteAllLines($path_List, [string[]]$lines)
            Write-Host "Listed $($lines.Count) files in $path_List." -ForegroundColor Green
        }
    }

    Write-Host "-------------------------------------------"
}

# The Laya models, opt-in per machine. Deployed AFTER the software syncs and by DeployLaya.ps1 alone, never as a
# $SyncList entry: SyncDirectory.ps1 clears a destination before copying, which would recopy 1.3 GB per checkpoint
# on every deploy and delete every model a host still depends on. Left unset, an existing DiGi.Laya folder is not
# touched - unlike the Year Built runner, it is not carried inside another application's bin.
if ($includeLayaModels) {
    $path_DeployLaya = "$baseDir\DiGi.Laya\Scripts\DeployLaya.ps1"
    if ([string]::IsNullOrWhiteSpace($softwareDir)) {
        Write-Warning "INCLUDE_LAYA_MODELS is set but SOFTWARE_DIRECTORY is not - the Laya models are not deployed."
    } elseif ([string]::IsNullOrWhiteSpace($layaModelsDir) -or -not (Test-Path $layaModelsDir)) {
        Write-Warning "INCLUDE_LAYA_MODELS is set but LAYA_MODELS_DIRECTORY ('$layaModelsDir') does not exist - the Laya models are not deployed."
    } elseif (-not (Test-Path -LiteralPath $path_DeployLaya)) {
        Write-Warning "'$path_DeployLaya' not found - the Laya models are not deployed. Pull DiGi.Laya."
    } else {
        Write-Host "Deploying Laya models: $layaModelsDir -> $softwareDir\DiGi.Laya" -ForegroundColor White
        & $path_DeployLaya -SoftwareDirectory $softwareDir -ModelsDirectory $layaModelsDir
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "DeployLaya.ps1 reported a failure (exit code $LASTEXITCODE) - see the Laya lines above."
        }
        Write-Host "-------------------------------------------"
    }
}

Write-Host "All tasks completed." -ForegroundColor Yellow