$baseDir = (Resolve-Path "$PSScriptRoot\..\..").Path
$targetDirectories = @(Get-ChildItem -Path $baseDir -Directory -Filter "DiGi.*")

# The repository template is swept by UpdateAgents.ps1 too, so it collects commits that need pushing
$templateDir = Join-Path $baseDir "templates\DiGi.Template"
if (Test-Path $templateDir) {
    $targetDirectories += Get-Item $templateDir
}

foreach ($dir in $targetDirectories) {
    $dirPath = $dir.FullName
    $dirName = $dir.Name
    
    if (Test-Path (Join-Path $dirPath ".git")) {
        Push-Location $dirPath
        
        # Attempt to push to the remote branch
        Write-Host "Pushing changes in: $dirName" -ForegroundColor Cyan
        git push
        
        Pop-Location
    }
}

Write-Host "All pushes completed!" -ForegroundColor Green
