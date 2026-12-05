#Requires -Version 5.1
<#
.SYNOPSIS
    Idempotent NetLock RMM agent installer for Microsoft Intune (Win32) and
    GPO startup deployment. Runs as SYSTEM / 64-bit.

.DESCRIPTION
    Designed to be assigned repeatedly:
      - If the agent service already exists, exits 0 without reinstalling.
      - Otherwise downloads the package, optionally pins SHA-256, strips MOTW,
        and runs the installer with --hidden --no-log.

    Exit codes are the installer's own (0 = success, 1 = failure), so Intune
    and GPO both report the true result.

.PARAMETER PackageUrl
    HTTPS URL of the NetLockAgent-<arch>.zip package.

.PARAMETER Sha256
    Optional SHA-256 of the .zip. Strongly recommended.

.PARAMETER SkipConnectionCheck
    Pass --skip-connection-check when the endpoint cannot reach the VPS at
    install time (e.g. build image, offline OU).

.EXAMPLE
    powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\Install-NetLockAgent.ps1 `
        -PackageUrl 'https://vps.example.com/software/NetLockAgent-win-x64.zip' `
        -Sha256 '9F2C...'

.NOTES
    Verified against NetLock RMM documentation:
      Services : NetLock_RMM_Agent_Comm / _Remote / _Health
      Registry : HKLM\SOFTWARE\WOW6432Node\NetLock RMM
      Install  : C:\Program Files\0x101 Cyber Security\NetLock RMM
      Data     : C:\ProgramData\0x101 Cyber Security\NetLock RMM

    Operational notes:
      - The installer KILLS other instances of itself (same-named PIDs) before
        running, so overlapping Intune retries are self-resolving. Do not run
        two deployments concurrently on purpose.
      - --no-log deletes installer logs after completion. For a first pilot,
        drop it so there is something to read if the install fails.
      - The Health agent restarts a stopped Comm/Remote service every 60 s.
        Use Restart-Service, never stop-then-start, when troubleshooting.
      - Uninstall requires an installer matching the OS and architecture, and
        a server build >= 3.3.0.11 to release the Windows Update settings.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PackageUrl,
    [string]$Sha256,
    [switch]$SkipConnectionCheck,
    [string]$LogPath = "$env:ProgramData\NetLock\Logs\install-netlock-agent.log"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$logDir = Split-Path -Parent $LogPath
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
Start-Transcript -Path $LogPath -Append | Out-Null

$work = $null
try {
    # --- Idempotency gate ----------------------------------------------------
    $svc = Get-Service -Name 'NetLock_RMM_Agent_Comm' -ErrorAction SilentlyContinue
    if ($svc) {
        Write-Host "Agent already installed (service status: $($svc.Status)). Nothing to do."
        exit 0
    }

    # --- Download ------------------------------------------------------------
    $work = Join-Path $env:TEMP ("nl_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work -Force | Out-Null

    $zip = Join-Path $work 'agent.zip'
    Write-Host "Downloading $PackageUrl"
    Invoke-WebRequest -Uri $PackageUrl -OutFile $zip -UseBasicParsing -MaximumRedirection 5

    if ($Sha256) {
        $actual = (Get-FileHash -Path $zip -Algorithm SHA256).Hash
        if ($actual -ne $Sha256.ToUpper()) {
            throw "SHA-256 mismatch. Expected $Sha256, got $actual"
        }
        Write-Host "Hash verified: $actual"
    }

    # --- Expand + strip MOTW -------------------------------------------------
    $dest = Join-Path $work 'agent'
    Expand-Archive -Path $zip -DestinationPath $dest -Force
    Get-ChildItem $dest -Recurse -File | Unblock-File

    $exe = Get-ChildItem $dest -Recurse -Filter 'NetLock_RMM_Agent_Installer.exe' |
           Select-Object -First 1
    if (-not $exe) { throw 'NetLock_RMM_Agent_Installer.exe not found in package.' }

    # --- Install -------------------------------------------------------------
    $installArgs = @('--hidden', '--no-log')
    if ($SkipConnectionCheck) { $installArgs += '--skip-connection-check' }

    Write-Host "Running: $($exe.FullName) $($installArgs -join ' ')"
    $p = Start-Process -FilePath $exe.FullName -ArgumentList $installArgs `
                       -Wait -PassThru -NoNewWindow

    if ($p.ExitCode -ne 0) { throw "Installer exited with code $($p.ExitCode)." }

    Write-Host 'Agent installed successfully.'
    exit 0
}
catch {
    Write-Error "Install-NetLockAgent failed: $_"
    exit 1
}
finally {
    Stop-Transcript | Out-Null
    if ($work) { Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
}