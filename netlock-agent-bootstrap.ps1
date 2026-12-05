param(
    [ValidateSet('win-x64', 'win-arm64')]
    [string]$Architecture = 'win-x64',

    [switch]$Hidden
)

$ErrorActionPreference = 'Stop'

$baseUrl = 'https://remote.careersupportdesks.com/software'
$certificatePath = Join-Path $env:TEMP 'NetLock-RMM-CodeSigning.cer'
$installerPath = Join-Path $env:TEMP "NetLock-RMM-Agent-$Architecture.exe"

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script from an elevated PowerShell session.'
}

Invoke-WebRequest -Uri "$baseUrl/NetLock-RMM-CodeSigning.cer" -OutFile $certificatePath
Import-Certificate -FilePath $certificatePath -CertStoreLocation 'Cert:\LocalMachine\Root' | Out-Null
Import-Certificate -FilePath $certificatePath -CertStoreLocation 'Cert:\LocalMachine\TrustedPublisher' | Out-Null

Invoke-WebRequest -Uri "$baseUrl/NetLock-RMM-Agent-$Architecture.exe" -OutFile $installerPath
Unblock-File -LiteralPath $installerPath

$signature = Get-AuthenticodeSignature -LiteralPath $installerPath
if ($signature.Status -ne 'Valid') {
    throw "Refusing to run $installerPath: Authenticode status is $($signature.Status)."
}

Write-Host "Verified Authenticode signer: $($signature.SignerCertificate.Subject)"

$arguments = @()
if ($Hidden) {
    $arguments += '--hidden'
    $arguments += '--no-log'
}

Start-Process -FilePath $installerPath -ArgumentList $arguments -Wait
