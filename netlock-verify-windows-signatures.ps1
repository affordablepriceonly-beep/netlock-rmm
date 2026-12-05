$ErrorActionPreference = 'Stop'

param(
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
    [string]$Directory
)

$failed = $false

Get-ChildItem -LiteralPath $Directory -Filter '*.exe' -Recurse |
    ForEach-Object {
        $signature = Get-AuthenticodeSignature -LiteralPath $_.FullName
        if ($signature.Status -ne 'Valid') {
            Write-Error "Invalid signature: $($_.FullName) ($($signature.Status))"
            $failed = $true
        } else {
            Write-Host "Valid signature: $($_.FullName)"
            Write-Host "  Subject: $($signature.SignerCertificate.Subject)"
            Write-Host "  Thumbprint: $($signature.SignerCertificate.Thumbprint)"
        }
    }

if ($failed) {
    exit 1
}
