#!/usr/bin/env bash
# NetLock Agent Quick Deploy: Download -> Strip MOTW -> Run
# Works on Windows (PowerShell) and Linux/macOS (for generating deploy scripts)

set -euo pipefail

AGENT_URL="${1:-https://your-rmm.example.com/agent/NetLockAgent.exe}"
OUTPUT_DIR="${2:-$HOME/Downloads}"
INSTALL_ARGS="${3:-/quiet /norestart}"

mkdir -p "$OUTPUT_DIR"

cat > "$OUTPUT_DIR/install-netlock-agent.ps1" << 'PS1_EOF'
<# 
.SYNOPSIS
    NetLock RMM Agent Quick Install - Downloads, strips Mark-of-the-Web, and runs installer
    
.DESCRIPTION
    This script bypasses SmartScreen "Windows protected your PC" warning by removing
    the Zone.Identifier alternate data stream (Mark-of-the-Web) that browsers attach
    to downloaded files. Note: UAC "Unknown Publisher" warning will still appear
    unless the binary is properly code-signed with an EV/OV certificate.

.NOTES
    Run in PowerShell (Admin not required for download/strip, but installer may need elevation)
#>

param(
    [string]$AgentUrl = "AGENT_URL_PLACEHOLDER",
    [string]$OutputPath = "$env:TEMP\NetLockAgent.exe",
    [string]$InstallArgs = "/quiet /norestart"
)

Write-Host "===========================================" -ForegroundColor Cyan
Write-Host "NetLock RMM Agent Quick Deploy" -ForegroundColor Cyan
Write-Host "===========================================" -ForegroundColor Cyan
Write-Host ""

# Download
Write-Host "Downloading agent from: $AgentUrl" -ForegroundColor Cyan
try {
    Invoke-WebRequest -Uri $AgentUrl -OutFile $OutputPath -UseBasicParsing
    Write-Host "✓ Download complete: $OutputPath" -ForegroundColor Green
}
catch {
    Write-Error "Download failed: $_"
    exit 1
}

# Verify download
$fileSize = (Get-Item $OutputPath).Length
Write-Host "File size: $([math]::Round($fileSize/1MB, 2)) MB" -ForegroundColor Gray

# Strip Mark-of-the-Web (Zone.Identifier ADS)
Write-Host "Stripping Mark-of-the-Web (Zone.Identifier)..." -ForegroundColor Cyan

# Method 1: Unblock-File (PowerShell 3.0+)
try {
    Unblock-File -Path $OutputPath
    Write-Host "✓ Unblock-File succeeded" -ForegroundColor Green
}
catch {
    Write-Warning "Unblock-File failed: $_"
    
    # Method 2: Clear-Content on the stream (fallback)
    try {
        Clear-Content -Path "$OutputPath:Zone.Identifier" -ErrorAction Stop
        Write-Host "✓ Clear-Content fallback succeeded" -ForegroundColor Green
    }
    catch {
        Write-Warning "Clear-Content fallback failed: $_"
        
        # Method 3: Remove-Item on the stream (last resort)
        try {
            Remove-Item -Path "$OutputPath:Zone.Identifier" -Force -ErrorAction Stop
            Write-Host "✓ Remove-Item fallback succeeded" -ForegroundColor Green
        }
        catch {
            Write-Error "All MOTW removal methods failed. SmartScreen may still block."
        }
    }
}

# Verify MOTW removal
$streams = Get-Item -Path $OutputPath -Stream * -ErrorAction SilentlyContinue
if ($streams.Stream -contains "Zone.Identifier") {
    Write-Warning "⚠ MOTW (Zone.Identifier) still present after removal attempts"
}
else {
    Write-Host "✓ MOTW successfully removed - SmartScreen should not block" -ForegroundColor Green
}

# Show file info
Write-Host ""
Write-Host "File Information:" -ForegroundColor Cyan
Write-Host "  Path: $OutputPath" -ForegroundColor Gray
Write-Host "  Size: $([math]::Round($fileSize/1MB, 2)) MB" -ForegroundColor Gray
$hash = Get-FileHash -Path $OutputPath -Algorithm SHA256
Write-Host "  SHA256: $($hash.Hash)" -ForegroundColor Gray

# Check for signature
$sig = Get-AuthenticodeSignature -FilePath $OutputPath
Write-Host "  Signature Status: $($sig.Status)" -ForegroundColor Gray
if ($sig.Status -eq "Valid") {
    Write-Host "  Signer: $($sig.SignerCertificate.Subject)" -ForegroundColor Green
}
else {
    Write-Host "  ⚠ Not signed - UAC will show 'Unknown Publisher'" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Launching installer..." -ForegroundColor Cyan
Write-Host "Args: $InstallArgs" -ForegroundColor Gray
Write-Host ""

# Run installer (Start-Process -Wait captures exit code; -Verb RunAs triggers UAC if needed)
$proc = Start-Process -FilePath $OutputPath -ArgumentList $InstallArgs -Wait -PassThru -Verb RunAs

Write-Host ""
Write-Host "Installer exited with code: $($proc.ExitCode)" -ForegroundColor Cyan
exit $proc.ExitCode
PS1_EOF

# Replace placeholder
sed -i "s|AGENT_URL_PLACEHOLDER|$AGENT_URL|g" "$OUTPUT_DIR/install-netlock-agent.ps1"

# Also create a batch file for CMD users
cat > "$OUTPUT_DIR/install-netlock-agent.bat" << 'BAT_EOF'
@echo off
REM NetLock RMM Agent Quick Install (CMD/Batch version)
REM Downloads, strips Mark-of-the-Web via PowerShell, runs installer

set "AGENT_URL=AGENT_URL_PLACEHOLDER"
set "DEST=%TEMP%\NetLockAgent.exe"
set "ARGS=/quiet /norestart"

echo ===========================================
echo NetLock RMM Agent Quick Deploy
echo ===========================================
echo.

echo Downloading agent...
curl -L -o "%DEST%" "%AGENT_URL%" || (
    echo Download failed
    exit /b 1
)

echo Stripping Mark-of-the-Web (Zone.Identifier)...
powershell -NoProfile -Command "Unblock-File -Path '%DEST%'"

echo Verifying...
powershell -NoProfile -Command ^
    "$streams = Get-Item -Path '%DEST%' -Stream *; ^
    if ($streams.Stream -contains 'Zone.Identifier') { ^
        Write-Warning 'MOTW still present' ^
    } else { ^
        Write-Host 'MOTW removed successfully' -ForegroundColor Green ^
    }"

echo Launching installer...
start /wait "" "%DEST%" %ARGS%
exit /b %ERRORLEVEL%
BAT_EOF

sed -i "s|AGENT_URL_PLACEHOLDER|$AGENT_URL|g" "$OUTPUT_DIR/install-netlock-agent.bat"

# Create a simple download page HTML with one-click PowerShell command
cat > "$OUTPUT_DIR/quick-install.html" << 'HTML_EOF'
<!DOCTYPE html>
<html>
<head>
    <title>NetLock RMM Agent - Quick Install</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; max-width: 800px; margin: 2rem auto; padding: 0 1rem; }
        .card { border: 1px solid #e1e4e8; border-radius: 8px; padding: 1.5rem; margin: 1rem 0; background: #fafbfc; }
        .cmd-box { background: #0d1117; color: #c9d1d9; padding: 1rem; border-radius: 6px; font-family: 'Consolas', monospace; overflow-x: auto; position: relative; }
        .copy-btn { position: absolute; top: 0.5rem; right: 0.5rem; background: #238636; color: white; border: none; padding: 0.25rem 0.5rem; border-radius: 4px; cursor: pointer; }
        .copy-btn:hover { background: #2ea043; }
        .warning { background: #fff8c5; border: 1px solid #f0c800; border-radius: 6px; padding: 1rem; margin: 1rem 0; }
        .success { background: #dafbe1; border: 1px solid #28a745; border-radius: 6px; padding: 1rem; margin: 1rem 0; }
        h1 { color: #24292f; }
        h2 { color: #1f2328; }
        a.button { display: inline-block; background: #0969da; color: white; padding: 0.75rem 1.5rem; border-radius: 6px; text-decoration: none; margin: 0.5rem 0; }
        a.button:hover { background: #0860ca; }
    </style>
</head>
<body>
    <h1>NetLock RMM Agent - Quick Install</h1>
    
    <div class="warning">
        <strong>⚠️ Note:</b> This method bypasses SmartScreen by removing the Mark-of-the-Web.
        The UAC "Unknown Publisher" warning will still appear unless the agent is signed with a valid code signing certificate.
    </div>

    <div class="card">
        <h2>Option 1: One-Line PowerShell (Recommended)</h2>
        <p>Copy and run in PowerShell (right-click Start → Terminal/PowerShell):</p>
        <div class="cmd-box">
            <button class="copy-btn" onclick="copy(this)">Copy</button>
iwr "$AGENT_URL" -OutFile "$env:TEMP\NetLockAgent.exe"; Unblock-File "$env:TEMP\NetLockAgent.exe"; Start-Process "$env:TEMP\NetLockAgent.exe" -ArgumentList "/quiet /norestart" -Wait -Verb RunAs
        </div>
    </div>

    <div class="card">
        <h2>Option 2: Download Scripts</h2>
        <p><a class="button" href="install-netlock-agent.ps1" download>Download PowerShell Script</a></p>
        <p><a class="button" href="install-netlock-agent.bat" download>Download Batch Script</a></p>
        <p>Run the downloaded script as Administrator.</p>
    </div>

    <div class="card">
        <h2>Option 3: Manual Steps</h2>
        <ol>
            <li>Download: <a href="$AGENT_URL">NetLockAgent.exe</a></li>
            <li>Right-click the downloaded file → <strong>Properties</strong> → Check <strong>Unblock</strong> → <strong>Apply</strong></li>
            <li>Double-click to install</li>
        </ol>
    </div>

    <div class="success">
        <strong>✅ What this does:</strong>
        <ul>
            <li>Downloads the agent directly (bypassing browser MOTW)</li>
            <li>Removes Zone.Identifier ADS (the "Mark-of-the-Web")</li>
            <li>Runs installer with <code>/quiet /norestart</code></li>
        </ul>
        <strong>✅ Result:</strong> No "Windows protected your PC" SmartScreen block.
        <br><strong>⚠️ Still shows:</strong> UAC "Unknown Publisher" (yellow shield) until code-signed.
    </div>

    <script>
        function copy(btn) {
            const code = btn.nextElementSibling.textContent;
            navigator.clipboard.writeText(code).then(() => {
                btn.textContent = 'Copied!';
                setTimeout(() => btn.textContent = 'Copy', 2000);
            });
        }
    </script>
</body>
</html>
HTML_EOF

echo "Created in $OUTPUT_DIR:"
ls -la "$OUTPUT_DIR"/install-netlock-agent.* "$OUTPUT_DIR"/quick-install.html