#Requires -Version 5.1
<#
.SYNOPSIS
    Imports the NetLock code-signing certificate into the LocalMachine Root
    and Trusted Publishers stores. Idempotent and safe to re-run.

.DESCRIPTION
    Verifies the certificate actually carries the Code Signing EKU
    (1.3.6.1.5.5.7.3.3) before importing, then writes it to:

      Cert:\LocalMachine\Root               (chain trust)
      Cert:\LocalMachine\TrustedPublisher   (suppresses "Unknown Publisher")

    Re-running is a no-op when the thumbprint is already present.

.EXAMPLE
    .\NetLock-Trust-CodeSigning.ps1 -CertificatePath .\NetLock-CodeSigning.cer

.EXAMPLE
    # What-if dry run
    .\NetLock-Trust-CodeSigning.ps1 -CertificatePath .\NetLock-CodeSigning.cer -WhatIf

.NOTES
    Requires elevation. Intended for GPO / Intune / Ansible distribution.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [string]$CertificatePath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$isAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) { throw 'Run this script from an elevated PowerShell session.' }

if (-not (Test-Path -LiteralPath $CertificatePath)) {
    throw "Certificate not found: $CertificatePath"
}

$resolved = (Resolve-Path -LiteralPath $CertificatePath).Path
$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($resolved)

# --- Verify Code Signing EKU -------------------------------------------------
$ekuExt = $cert.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.37' }
if (-not $ekuExt) { throw 'Certificate has no Extended Key Usage extension.' }

$ekuText = $ekuExt.Format($false)
if ($ekuText -notmatch '1\.3\.6\.1\.5\.5\.7\.3\.3') {
    throw "Certificate is not a code-signing certificate. EKU: $ekuText"
}

$thumb = $cert.Thumbprint
Write-Host "Certificate : $($cert.Subject)"
Write-Host "Thumbprint  : $thumb"
Write-Host "EKU         : Code Signing (1.3.6.1.5.5.7.3.3)"
Write-Host ''

# --- Import to both stores ---------------------------------------------------
$targets = @(
    [pscustomobject]@{ Name = 'Root';             Path = 'Cert:\LocalMachine\Root' },
    [pscustomobject]@{ Name = 'TrustedPublisher'; Path = 'Cert:\LocalMachine\TrustedPublisher' }
)

foreach ($t in $targets) {
    $existing = Get-ChildItem -Path $t.Path -ErrorAction SilentlyContinue |
                Where-Object { $_.Thumbprint -eq $thumb }

    if ($existing) {
        Write-Host "[skip] $($t.Name): already trusted"
        continue
    }

    if ($PSCmdlet.ShouldProcess($t.Path, "Import certificate $thumb")) {
        Import-Certificate -FilePath $resolved -CertStoreLocation $t.Path | Out-Null
        Write-Host "[ok]   $($t.Name): imported" -ForegroundColor Green
    }
}

Write-Host ''
Write-Host 'Fleet trust established. UAC will now show the certificate subject.' -ForegroundColor Green
Write-Host 'Note: a private CA never builds SmartScreen reputation (managed endpoints only).'