<#
.SYNOPSIS
Builds EchoChat for Windows (release), bundles VC++ runtime DLLs, creates a portable zip,
and compiles the Inno Setup 6 installer into dist/.
#>
[CmdletBinding()]
param(
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$pubspecPath = Join-Path $repoRoot 'pubspec.yaml'
$issPath = Join-Path $PSScriptRoot 'installer.iss'
$releaseDir = Join-Path $repoRoot 'build\windows\x64\runner\Release'
$stageDir = Join-Path $repoRoot 'build\windows\installer_stage'
$distDir = Join-Path $repoRoot 'dist'

# 1. Read version from pubspec.yaml (strip +buildNumber for artifact naming).
$versionMatch = Select-String -Path $pubspecPath -Pattern '^\s*version:\s*([0-9]+\.[0-9]+\.[0-9]+)' | Select-Object -First 1
if (-not $versionMatch) {
    throw "Could not parse version from $pubspecPath"
}
$version = $versionMatch.Matches[0].Groups[1].Value
Write-Host "Building EchoChat v$version..." -ForegroundColor Cyan

# 2. Run Flutter Windows release build.
if (-not $SkipBuild) {
    Push-Location $repoRoot
    try {
        & flutter build windows --release
        if ($LASTEXITCODE -ne 0) {
            throw "flutter build windows --release failed with exit code $LASTEXITCODE"
        }
    }
    finally {
        Pop-Location
    }
}

if (-not (Test-Path (Join-Path $releaseDir 'echochat.exe'))) {
    throw "Release binary not found at $releaseDir\echochat.exe"
}

# 3. Stage release files and bundle VC++ 2015-2022 runtime DLLs.
# Flutter Windows binaries link dynamically against msvcp140.dll, vcruntime140.dll,
# and vcruntime140_1.dll. Placing them next to echochat.exe ensures EchoChat starts
# on fresh Windows installations without requiring a separate VC++ Redistributable install.
if (Test-Path $stageDir) {
    Remove-Item -Path $stageDir -Recurse -Force
}
New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
Copy-Item -Path (Join-Path $releaseDir '*') -Destination $stageDir -Recurse -Force

$vcRuntimeDlls = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
$vcSearchDirs = @()

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (Test-Path $vswhere) {
    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
    if ($vsPath) {
        $redistMatches = Get-ChildItem -Path (Join-Path $vsPath 'VC\Redist\MSVC') -Filter 'Microsoft.VC*.CRT' -Recurse -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\x64\\' } |
            Sort-Object FullName -Descending
        foreach ($dir in $redistMatches) {
            $vcSearchDirs += $dir.FullName
        }
    }
}
$vcSearchDirs += (Join-Path $env:SystemRoot 'System32')

foreach ($dll in $vcRuntimeDlls) {
    $destPath = Join-Path $stageDir $dll
    if (Test-Path $destPath) {
        continue
    }
    $found = $null
    foreach ($dir in $vcSearchDirs) {
        $candidate = Join-Path $dir $dll
        if (Test-Path $candidate) {
            $found = $candidate
            break
        }
    }
    if (-not $found) {
        throw "Required VC++ runtime DLL '$dll' not found in VS Redist or System32."
    }
    Copy-Item -Path $found -Destination $destPath -Force
    Write-Host "Bundled $dll from $found"
}

# 4. Produce portable zip archive.
New-Item -ItemType Directory -Path $distDir -Force | Out-Null
$portableZip = Join-Path $distDir "EchoChat-$version-windows-portable.zip"
if (Test-Path $portableZip) {
    Remove-Item -Path $portableZip -Force
}
Compress-Archive -Path (Join-Path $stageDir '*') -DestinationPath $portableZip -CompressionLevel Optimal
Write-Host "Created portable zip: $portableZip" -ForegroundColor Green

# 5. Locate Inno Setup 6 compiler (ISCC.exe) and compile installer.
$iscc = $null
$isccCmd = Get-Command iscc -ErrorAction SilentlyContinue
if ($isccCmd) {
    $iscc = $isccCmd.Source
}
else {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path $c)) {
            $iscc = $c
            break
        }
    }
}

if (-not $iscc) {
    throw "Inno Setup 6 compiler (ISCC.exe) was not found. Install Inno Setup 6 and re-run this script."
}

Write-Host "Compiling installer with $iscc..." -ForegroundColor Cyan
& $iscc "/DMyAppVersion=$version" "/DBuildDir=$stageDir" $issPath
if ($LASTEXITCODE -ne 0) {
    throw "ISCC failed with exit code $LASTEXITCODE"
}

$setupExe = Join-Path $distDir "EchoChat-Setup-$version.exe"
Write-Host "Build complete:" -ForegroundColor Green
Get-Item $setupExe, $portableZip | Select-Object Name, @{Name='SizeMB';Expression={[math]::Round($_.Length / 1MB, 2)}} | Format-Table -AutoSize
