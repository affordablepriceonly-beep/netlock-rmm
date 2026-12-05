#Requires -Version 5.1
<#
.SYNOPSIS
    Generates a code-signing certificate for the NetLock RMM Windows agent.

.DESCRIPTION
    Creates a self-signed certificate carrying the Code Signing EKU
    (1.3.6.1.5.5.7.3.3) and exports two artefacts:

      NetLock-CodeSigning.cer  Public key. Distribute to endpoints and import
                               into LocalMachine\Root + LocalMachine\TrustedPublisher.
      NetLock-CodeSigning.pfx  Private key. Build host / CI only. Vault it.

    A private CA does NOT build SmartScreen reputation. It removes the
    "Unknown Publisher" UAC prompt on endpoints that trust the .cer.
    Public downloads still require an OV/EV certificate from a public CA.

.EXAMPLE
    .\NetLock-CodeSigning-Cert.ps1 -Subject 'CN=Acme MSP Ltd, O=Acme MSP Ltd, C=GB'

.EXAMPLE
    $pw = Read-Host -AsSecureString 'PFX password'
    .\NetLock-CodeSigning-Cert.ps1 -PfxPassword $pw -OutputDirectory C:\Keys -Force

.NOTES
    Run on a secure admin workstation, never on the build agent.
    The .pfx is the trust root of the deployment: theft = total compromise.
#>
[CmdletBinding()]
param(
    [string]       $Subject         = 'CN=NetLock RMM Code Signing, O=NetLock Technologies, C=US',
    [ValidateRange(1, 10)]
    [int]          $Years           = 3,
    [string]       $OutputDirectory  = (Get-Location).Path,
    [securestring] $PfxPassword,
    [switch]       $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$cerPath = Join-Path $OutputDirectory 'NetLock-CodeSigning.cer'
$pfxPath = Join-Path $OutputDirectory 'NetLock-CodeSigning.pfx'

if (-not $Force -and (Test-Path -LiteralPath $cerPath) -and (Test-Path -LiteralPath $pfxPath)) {
    Write-Warning "Certificate already exported to $OutputDirectory. Re-run with -Force to overwrite."
    return
}

if (-not $PfxPassword) {
    $PfxPassword = Read-Host -AsSecureString 'PFX password (min 20 characters)'
}

# Code Signing EKU. Without this the cert signs but signtool verify /pa fails.
$ekuCodeSigning = '2.5.29.37={text}1.3.6.1.5.5.7.3.3'

Write-Host 'Generating code-signing certificate...' -ForegroundColor Cyan

$cert = New-SelfSignedCertificate `
    -Type              CodeSigningCert `
    -Subject           $Subject `
    -KeyAlgorithm      RSA `
    -KeyLength         3072 `
    -HashAlgorithm     SHA256 `
    -KeyUsage          DigitalSignature `
    -TextExtension     @($ekuCodeSigning) `
    -NotAfter          (Get-Date).AddYears($Years) `
    -CertStoreLocation 'Cert:\CurrentUser\My'

$cert | Export-Certificate -FilePath $cerPath | Out-Null
$cert | Export-PfxCertificate -FilePath $pfxPath -Password $PfxPassword | Out-Null

Write-Host ''
Write-Host "Thumbprint  : $($cert.Thumbprint)"
Write-Host "Subject     : $($cert.Subject)"
Write-Host "Valid until : $($cert.NotAfter)"
Write-Host "Public      : $cerPath   (distribute)"
Write-Host "Private     : $pfxPath   (vault only - never commit)"
Write-Host ''
Write-Host 'Next steps:' -ForegroundColor Cyan
Write-Host '  1. Sign:  Set-AuthenticodeSignature -FilePath <installer>.exe \'
Write-Host '              -Certificate (Get-ChildItem Cert:\CurrentUser\My\<thumbprint>) \'
Write-Host '              -TimestampServer http://timestamp.digicert.com'
Write-Host '  2. Trust: .\NetLock-Trust-CodeSigning.ps1 -CertificatePath .\NetLock-CodeSigning.cer'