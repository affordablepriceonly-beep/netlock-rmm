#Requires -Version 5.1
<#
.SYNOPSIS
    Hardened NetLock RMM agent bootstrap: download, pin, verify, strip MOTW,
    elevate only when needed.

.DESCRIPTION
    Use the console's "Copy command" unless you need pinning. This script is
    the pinned variant for BYOD / unmanaged endpoints.

    Flow:
      1. Download the package .zip to a per-run GUID working directory.
      2. Pin the package with SHA-256 and/or pin the Authenticode signer.
      3. Expand and strip Mark-of-the-Web from every child (Expand-Archive
         propagates MOTW; Unblock-File must run AFTER extraction).
      4. Locate NetLock_RMM_Agent_Installer.exe.
      5. Validate Authenticode.
      6. Run. The installer self-elevates (it exits 1 if it cannot), so
         -Verb RunAs is used ONLY from a non-elevated interactive session.
         Under SYSTEM (Intune/GPO) there is no UAC and RunAs can throw
         "operation was canceled by the user".

.PARAMETER Sha256
    SHA-256 of the .zip. The console REBUILDS installers in the background
    per location and architecture (rows show "Generating..." until "Ready"),
    so a pinned hash goes stale on every rebuild. Re-pin after each rebuild.

.PARAMETER RequireSignature
    Pin the Authenticode signer instead of (or as well as) the hash. Survives
    rebuilds as long as the signing certificate is unchanged.

.EXAMPLE
    .\NetLock-Agent-Bootstrap.ps1 `
        -Url 'https://vps.example.com/software/NetLockAgent-win-x64.zip' `
        -Sha256 '9F2C...' `
        -ExpectedSigner 'CN=Acme MSP Ltd'

.EXAMPLE
    # Rebuild-safe: pin the signer, not the hash
    .\NetLock-Agent-Bootstrap.ps1 -Url $u -RequireSignature `
        -ExpectedSigner 'CN=Acme MSP Ltd'

.EXAMPLE
    # Managed endpoint that cannot reach the VPS at install time
    .\NetLock-Agent-Bootstrap.ps1 -Url $u -Sha256 $h -SkipConnectionCheck

.NOTES
    Exit codes: 0 success, 1 failure (installer exit code is propagated).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Url,
    [string]$Sha256,
    [string]$ExpectedSigner = 'CN=NetLock RMM Code Signing',
    [switch]$SkipConnectionCheck,
    [switch]$RequireSignature
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# At least one pin must be supplied - otherwise this is just a downloader.
if (-not $Sha256 -and -not $RequireSignature) {
    throw 'Supply -Sha256 (hash pin) and/or -RequireSignature (signer pin).'
}

$work = Join-Path $env:TEMP ("nl_" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work -Force | Out-Null

try {
    # --- 1. Download ---------------------------------------------------------
    $zip = Join-Path $work 'agent.zip'
    Write-Host "Downloading $Url" -ForegroundColor Cyan
    Invoke-WebRequest -Uri $Url -OutFile $zip -UseBasicParsing -MaximumRedirection 5

    # --- 2. Pin --------------------------------------------------------------
    if ($Sha256) {
        $actual = (Get-FileHash -Path $zip -Algorithm SHA256).Hash
        if ($actual -ne $Sha256.ToUpper()) {
            throw "SHA-256 mismatch. Expected $Sha256, got $actual"
        }
        Write-Host "Hash verified: $actual" -ForegroundColor Green
    }

    # --- 3. Expand + strip MOTW ---------------------------------------------
    $dest = Join-Path $work 'agent'
    Expand-Archive -Path $zip -DestinationPath $dest -Force

    # Expand-Archive stamps Zone.Identifier on children - strip AFTER extraction
    Get-ChildItem $dest -Recurse -File | Unblock-File

    # --- 4. Locate installer -------------------------------------------------
    $exe = Get-ChildItem $dest -Recurse -Filter 'NetLock_RMM_Agent_Installer.exe' |
           Select-Object -First 1
    if (-not $exe) { throw 'NetLock_RMM_Agent_Installer.exe not found in package.' }

    # --- 5. Authenticode -----------------------------------------------------
    $sig = Get-AuthenticodeSignature -FilePath $exe.FullName
    Write-Host "Signature status: $($sig.Status)"

    if ($RequireSignature) {
        if ($sig.Status -ne 'Valid') { throw "Signature status is $($sig.Status), expected Valid." }
        if ($sig.SignerCertificate.Subject -notlike "*$ExpectedSigner*") {
            throw "Unexpected signer: $($sig.SignerCertificate.Subject)"
        }
        Write-Host "Signer verified: $($sig.SignerCertificate.Subject)" -ForegroundColor Green
    }
    elseif ($sig.Status -ne 'Valid') {
        Write-Warning "Installer is not validly signed ($($sig.Status)). Continuing."
    }

    # --- 6. Run (elevate only when not already elevated) ---------------------
    # NB: $installArgs, not $args - $args is an automatic variable.
    $installArgs = @('--hidden', '--no-log')
    if ($SkipConnectionCheck) { $installArgs += '--skip-connection-check' }

    $isElevated = ([Security.Principal.WindowsPrincipal] `
        [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)

    if ($isElevated) {
        Write-Host 'Already elevated - running installer directly.'
        $p = Start-Process -FilePath $exe.FullName -ArgumentList $installArgs `
                           -Wait -PassThru -NoNewWindow
    }
    else {
        Write-Host 'Launching installer (UAC elevation required)...' -ForegroundColor Cyan
        $p = Start-Process -FilePath $exe.FullName -ArgumentList $installArgs `
                           -Verb RunAs -Wait -PassThru
    }

    if ($p.ExitCode -ne 0) { throw "Installer exited with code $($p.ExitCode)." }

    Write-Host 'Agent installed successfully.' -ForegroundColor Green
}
catch {
    Write-Error "Bootstrap failed: $_"
    exit 1
}
finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}