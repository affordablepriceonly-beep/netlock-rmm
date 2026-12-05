#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Build NetLock RMM Agent MSIX package for Microsoft Store

.DESCRIPTION
    Creates an MSIX package using the Windows SDK makeappx.exe tool.
    The Microsoft Store will re-sign the package, so no certificate needed.

.PARAMETER Version
    Version number (e.g., "1.0.0")

.PARAMETER Platform
    Target platform: "x64" or "arm64"

.PARAMETER OutputDir
    Output directory for MSIX package

.EXAMPLE
    .\build-msix.ps1 -Version "1.0.0" -Platform "x64"
#>

param(
    [string]$Version = "1.0.0",
    [string]$Platform = "x64",
    [string]$OutputDir = "msix-package/artifacts"
)

$ErrorActionPreference = "Stop"

Write-Host "===========================================" -ForegroundColor Cyan
Write-Host "NetLock RMM Agent MSIX Builder" -ForegroundColor Cyan
Write-Host "===========================================" -ForegroundColor Cyan
Write-Host "Version: $Version" -ForegroundColor Gray
Write-Host "Platform: $Platform" -ForegroundColor Gray
Write-Host ""

# Find makeappx.exe
$makeappx = Get-ChildItem "C:\Program Files (x86)\Windows Kits\10\bin" -Recurse -Filter "makeappx.exe" |
    Where-Object { $_.FullName -match "\\x64\\" } |
    Select-Object -First 1

if (-not $makeappx) {
    $makeappx = Get-ChildItem "C:\Program Files\Windows Kits\10\bin" -Recurse -Filter "makeappx.exe" |
        Where-Object { $_.FullName -match "\\x64\\" } |
        Select-Object -First 1
}

if (-not $makeappx) {
    Write-Error "makeappx.exe not found. Install Windows 10 SDK (https://developer.microsoft.com/windows/downloads/windows-sdk/)"
    exit 1
}

Write-Host "Using makeappx: $($makeappx.FullName)" -ForegroundColor Green

# Paths
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$msixDir = Join-Path $scriptDir "msix-package"
$layoutDir = Join-Path $msixDir "layout"
$manifestPath = Join-Path $msixDir "PackageFiles\AppxManifest.xml"
$exeSource = Join-Path $msixDir "PackageFiles\NetLockAgent.exe"
$exeSourceArm64 = Join-Path $msixDir "PackageFiles\NetLockAgent-arm64.exe"
$assetsDir = Join-Path $msixDir "Assets"

# Clean and create layout
if (Test-Path $layoutDir) {
    Remove-Item $layoutDir -Recurse -Force
}
New-Item -ItemType Directory -Path $layoutDir -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $layoutDir "Assets") -Force | Out-Null

# Copy manifest and update version
$manifestContent = Get-Content $manifestPath -Raw
$manifestContent = $manifestContent -replace 'Version="1\.0\.0\.0"', "Version=`"$Version.0`""
Set-Content -Path (Join-Path $layoutDir "AppxManifest.xml") -Value $manifestContent -Encoding UTF8

# Copy executable based on platform
if ($Platform -eq "x64") {
    Copy-Item $exeSource -Destination (Join-Path $layoutDir "NetLockAgent.exe") -Force
} elseif ($Platform -eq "arm64") {
    Copy-Item $exeSourceArm64 -Destination (Join-Path $layoutDir "NetLockAgent.exe") -Force
} else {
    Write-Error "Invalid platform: $Platform (use x64 or arm64)"
    exit 1
}

# Copy assets
Get-ChildItem $assetsDir -Filter "*.png" | ForEach-Object {
    Copy-Item $_.FullName -Destination (Join-Path $layoutDir "Assets" $_.Name) -Force
}

# Build MSIX
$msixName = "NetLockAgent_${Version}_${Platform}.msix"
$outputPath = Join-Path $OutputDir $msixName

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

Write-Host "Building MSIX..." -ForegroundColor Cyan
& $makeappx.FullName pack /d $layoutDir /p $outputPath /l

if (Test-Path $outputPath) {
    $size = [math]::Round((Get-Item $outputPath).Length / 1MB, 2)
    Write-Host ""
    Write-Host "===========================================" -ForegroundColor Green
    Write-Host "MSIX Created Successfully!" -ForegroundColor Green
    Write-Host "===========================================" -ForegroundColor Green
    Write-Host "Path: $outputPath" -ForegroundColor Gray
    Write-Host "Size: $size MB" -ForegroundColor Gray
    Write-Host ""
    Write-Host "Next Steps:" -ForegroundColor Cyan
    Write-Host "  1. Test install: Add-AppxPackage -Path '$outputPath'" -ForegroundColor Gray
    Write-Host "  2. Create app in Partner Center: https://partner.microsoft.com" -ForegroundColor Gray
    Write-Host "  3. Reserve name 'NetLock RMM Agent'" -ForegroundColor Gray
    Write-Host "  4. Upload $msixName" -ForegroundColor Gray
    Write-Host "  5. Store re-signs automatically - no certificate needed!" -ForegroundColor Green
} else {
    Write-Error "MSIX build failed"
    exit 1
}