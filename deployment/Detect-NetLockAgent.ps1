#Requires -Version 5.1
<#
.SYNOPSIS
    Microsoft Intune detection rule for the NetLock RMM agent.

.DESCRIPTION
    Intune Win32 detection contract:
      exit 0 + any stdout  ->  detected (app is installed)
      exit 1 + no stdout   ->  not detected

    Signals, in order of reliability:
      1. The three agent services (context-independent, always correct).
      2. HKLM\SOFTWARE\WOW6432Node\NetLock RMM
         The agent writes its registry key under WOW6432Node. A 64-bit
         process reading HKLM:\SOFTWARE\NetLock RMM gets the 64-bit view
         and will NOT see it - always name WOW6432Node explicitly.
      3. C:\ProgramData\0x101 Cyber Security\NetLock RMM\Health Agent
         Survives registry redirection oddities.

.EXAMPLE
    powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\Detect-NetLockAgent.ps1

.NOTES
    Service names and paths verified against NetLock RMM documentation.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# --- 1. Services (primary) ---------------------------------------------------
$serviceNames = @(
    'NetLock_RMM_Agent_Comm',
    'NetLock_RMM_Agent_Remote',
    'NetLock_RMM_Agent_Health'
)

foreach ($name in $serviceNames) {
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if ($svc) {
        Write-Output "DETECTED: service $name ($($svc.Status))"
        exit 0
    }
}

# --- 2. Registry (WOW6432Node - must be explicit) ----------------------------
$regKey = 'HKLM:\SOFTWARE\WOW6432Node\NetLock RMM'
if (Test-Path -LiteralPath $regKey) {
    Write-Output "DETECTED: registry $regKey"
    exit 0
}

# --- 3. Data directory (fallback) -------------------------------------------
$dataDir = 'C:\ProgramData\0x101 Cyber Security\NetLock RMM\Health Agent'
if (Test-Path -LiteralPath $dataDir) {
    Write-Output "DETECTED: data directory $dataDir"
    exit 0
}

Write-Output 'NOT DETECTED'
exit 1