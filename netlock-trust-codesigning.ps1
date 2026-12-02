$ErrorActionPreference = 'Stop'

$certificateUrl = 'https://remote.careersupportdesks.com/software/NetLock-RMM-CodeSigning.cer'
$certificatePath = Join-Path $env:TEMP 'NetLock-RMM-CodeSigning.cer'

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script from an elevated PowerShell session.'
}

Invoke-WebRequest -Uri $certificateUrl -OutFile $certificatePath
$certificate = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($certificatePath)

Import-Certificate -FilePath $certificatePath -CertStoreLocation 'Cert:\LocalMachine\Root' | Out-Null
Import-Certificate -FilePath $certificatePath -CertStoreLocation 'Cert:\LocalMachine\TrustedPublisher' | Out-Null

Write-Host "Trusted code-signing certificate: $($certificate.Subject)"
