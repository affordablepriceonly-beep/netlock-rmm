# NetLock RMM Agent: Resolving Windows UAC & SmartScreen Warnings
## A Comprehensive Technical Guide for Self-Hosted Deployments

---

## 1. Root Cause Analysis

> **Current repository status:** The Windows EXE downloads do not contain an embedded
> Authenticode signature. Importing the public certificate can establish trust for a
> managed internal deployment, but it does not remove SmartScreen reputation warnings
> for public or unmanaged downloads. An organization should use an OV or EV
> certificate issued by a public CA and sign every Windows EXE before publication.

### 1.1 The Chain of Trust Failure

When a user downloads `NetLockAgent.exe` via a browser (Edge, Chrome, Firefox), Windows applies a **Mark-of-the-Web (MOTW)** Alternate Data Stream (ADS) named `Zone.Identifier` to the file. This stream contains metadata indicating the file originated from the **Internet Zone (Zone 3)**.

```
File: NetLockAgent.exe
ADS:  NetLockAgent.exe:Zone.Identifier
Content:
[ZoneTransfer]
ZoneId=3
ReferrerUrl=https://rmm.example.com/agent/NetLockAgent.exe
```

### 1.2 How MOTW Triggers the Two Warnings

| Warning | Trigger Mechanism | Root Cause |
|---------|-------------------|------------|
| **UAC: "Unknown Publisher"** | `Consent.exe` (UAC) checks the **Authenticode signature** embedded in the PE binary. | **No Authenticode signature present.** The binary has no `WIN_CERTIFICATE` structure in its Attribute Certificate Table. |
| **SmartScreen: "Windows protected your PC"** | `SmartScreen` (via `AppRep` / `Smartscreen.exe`) checks: (a) MOTW ZoneId=3, (b) Valid Authenticode signature, (c) Reputation of the signing certificate/hash. | **(a) MOTW present + (b) No valid signature = Untrusted reputation.** SmartScreen blocks execution by default for unknown, unsigned internet-sourced executables. |

### 1.3 Critical Distinction

- **UAC** validates **identity** (Who signed this?).
- **SmartScreen** validates **reputation** (Is this signer/file known and trusted?).
- **MOTW** is the *trigger* that forces both checks to occur for downloaded files. A file copied via LAN share (Zone 1) or USB (Zone 2) bypasses SmartScreen but still triggers UAC if unsigned.

---

## 2. Verification Steps

Run these commands in an **Administrator PowerShell** session on the target Windows client.

### 2.1 Verify Download Integrity (SHA-256)

```powershell
# Define expected hash (obtain from your CI/CD build artifacts or server manifest)
$expectedHash = "A1B2C3D4E5F6... (64 hex chars)"

# Compute actual hash of downloaded file
$actualHash = (Get-FileHash -Path ".\NetLockAgent.exe" -Algorithm SHA256).Hash.ToUpper()

# Compare
if ($actualHash -eq $expectedHash.ToUpper()) {
    Write-Host "✅ Integrity OK: Hash matches." -ForegroundColor Green
} else {
    Write-Host "❌ INTEGRITY FAILURE: Hash mismatch!" -ForegroundColor Red
    Write-Host "Expected: $expectedHash"
    Write-Host "Actual:   $actualHash"
}
```

### 2.2 Check for Zone.Identifier (MOTW)

```powershell
# List all Alternate Data Streams for the file
Get-Item -Path ".\NetLockAgent.exe" -Stream * | Format-Table Stream, Length

# Read the Zone.Identifier content explicitly
$zoneContent = Get-Content -Path ".\NetLockAgent.exe" -Stream "Zone.Identifier" -ErrorAction SilentlyContinue
if ($zoneContent) {
    Write-Host "⚠️ MOTW Detected:" -ForegroundColor Yellow
    Write-Host $zoneContent
    # Parse ZoneId: 3=Internet, 2=Trusted Sites, 1=Intranet, 0=Local Machine
    if ($zoneContent -match 'ZoneId=(\d)') {
        $zone = $matches[1]
        Write-Host "Zone ID: $zone $([string]::Format('({0})', @('Local Machine','Intranet','Trusted Sites','Internet')[$zone]))"
    }
} else {
    Write-Host "✅ No MOTW (Zone.Identifier) found." -ForegroundColor Green
}
```

### 2.3 Verify Authenticode Signature Status

```powershell
# Check signature using Get-AuthenticodeSignature (built-in)
$sig = Get-AuthenticodeSignature -FilePath ".\NetLockAgent.exe"

Write-Host "Signer Certificate: $($signerCertificate.Subject)"
Write-Host "Status:           $($sig.Status)"
Write-Host "StatusMessage:    $($sig.StatusMessage)"
Write-Host "Path:             $($sig.Path)"

# Status meanings:
# Valid           = Signed, chain valid, timestamp valid, trusted root
# UnknownError    = No signature present
# NotSigned       = Explicitly not signed
# HashMismatch    = File modified after signing
# NotTrusted      = Certificate chain not trusted (e.g., self-signed not in Trusted Roots)
```

---

## 3. Solution 1: Professional Code Signing (The "Real" Fix)

> **Recommendation:** This is the only solution that satisfies **both** UAC and SmartScreen for **public, unattended deployments**.

### 3.1 Certificate Types

| Type | Validation | SmartScreen Reputation | Cost | Use Case |
|------|------------|------------------------|------|----------|
| **OV (Organization Validated)** | Business identity verified | **Immediate** reputation (after ~10-50 downloads) | $200-$400/yr | Standard for ISVs |
| **EV (Extended Validation)** | Strict legal/physical verification | **Instant** reputation (zero downloads needed) | $300-$600/yr | Required for Kernel drivers; best for RMM agents |
| **Standard (IV)** | Email/phone only | **No** reputation benefit | ~$50/yr | **Do not use** for distributed agents |

### 3.2 Procurement & Hardware Security Module (HSM)

1.  Purchase OV/EV certificate from a trusted CA (DigiCert, Sectigo, GlobalSign, SSL.com).
2.  **Mandatory:** As of June 1, 2023, CA/Browser Forum requires **FIPS 140-2 Level 2 HSM** for code signing keys.
3.  Options:
    - **Cloud HSM:** Azure Key Vault (Managed HSM), AWS CloudHSM, Google Cloud KMS, DigiCert KeyLocker, SignPath.io.
    - **On-prem HSM:** nCipher, Thales, YubiHSM 2 (FIPS certified).

### 3.3 Signing Workflow (signtool.exe)

`signtool.exe` is part of the **Windows 10/11 SDK** (`C:\Program Files (x86)\Windows Kits\10\bin\<version>\x64\signtool.exe`).

#### 3.3.1 Signing with Azure Key Vault / Cloud HSM (Recommended for CI/CD)

```cmd
REM ---------------------------------------------------------
REM signtool command for Cloud HSM (Azure Key Vault example)
REM Requires: Azure CLI logged in, Key Vault configured for code signing
REM ---------------------------------------------------------
signtool sign ^
    /fd sha256 ^
    /tr http://timestamp.acs.microsoft.com ^
    /td sha256 ^
    /a ^
    /d "NetLock RMM Agent" ^
    /du "https://rmm.example.com" ^
    /kvc "https://<your-vault>.vault.azure.net/keys/<key-name>/<version>" ^
    ".\NetLockAgent.exe"

REM Verify signature
signtool verify /pa /v ".\NetLockAgent.exe"
```

#### 3.3.2 Signing with Local PFX (Legacy / Air-gapped Build Servers)

> **Warning:** Storing PFX files on build agents is a security risk. Use only if HSM is unavailable.

```cmd
REM ---------------------------------------------------------
REM signtool command for local PFX file
REM ---------------------------------------------------------
set PFX_PATH=C:\Certs\NetLockCodeSign.pfx
set PFX_PASSWORD=YourStrongPasswordHere

signtool sign ^
    /f "%PFX_PATH%" ^
    /p "%PFX_PASSWORD%" ^
    /fd sha256 ^
    /tr http://timestamp.sectigo.com ^
    /td sha256 ^
    /a ^
    /d "NetLock RMM Agent" ^
    /du "https://rmm.example.com" ^
    ".\NetLockAgent.exe"

REM Verify
signtool verify /pa /v ".\NetLockAgent.exe"
```

#### 3.3.3 Critical Flags Explained

| Flag | Purpose |
|------|---------|
| `/fd sha256` | Use SHA-256 for file digest (required for Win10+). |
| `/tr <url>` | **RFC 3161 Timestamp Server URL.** Critical: Signature remains valid after cert expires. Use CA-provided URL (Sectigo: `http://timestamp.sectigo.com`, DigiCert: `http://timestamp.digicert.com`, Microsoft: `http://timestamp.acs.microsoft.com`). |
| `/td sha256` | Timestamp digest algorithm. |
| `/a` | Auto-select best certificate from store/HSM. |
| `/d "Desc"` | Program description shown in UAC prompt. |
| `/du "URL"` | Publisher URL shown in UAC prompt details. |
| `/kvc` | Key Vault Certificate URL (Azure HSM). |
| `/ph` | Generate page hashes (recommended for large binaries). |

### 3.4 Pipeline Integration (GitHub Actions / GitLab CI / Azure DevOps)

**The agent auto-updater downloads a new `NetLockAgent.exe`. If the pipeline does not sign the new binary, the update will trigger SmartScreen/UAC warnings again.**

#### GitHub Actions Example (using Azure Key Vault)

```yaml
# .github/workflows/sign-agent.yml
name: Sign NetLock Agent

on:
  workflow_dispatch:
  release:
    types: [published]

jobs:
  sign:
    runs-on: windows-latest
    permissions:
      id-token: write  # Required for OIDC auth to Azure
      contents: read

    steps:
      - uses: actions/checkout@v4

      - name: Download Agent Artifact
        uses: actions/download-artifact@v4
        with:
          name: netlock-agent-win-x64
          path: ./bin

      - name: Authenticate to Azure (OIDC)
        uses: azure/login@v2
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}

      - name: Sign with Azure Key Vault (signtool)
        run: |
          $kvUrl = "https://${{ secrets.KEY_VAULT_NAME }}.vault.azure.net/keys/${{ secrets.SIGNING_KEY_NAME }}/${{ secrets.SIGNING_KEY_VERSION }}"
          signtool sign `
            /fd sha256 `
            /tr http://timestamp.acs.microsoft.com `
            /td sha256 `
            /a `
            /d "NetLock RMM Agent" `
            /du "https://rmm.example.com" `
            /kvc "$kvUrl" `
            ".\bin\NetLockAgent.exe"
          
          signtool verify /pa /v ".\bin\NetLockAgent.exe"

      - name: Upload Signed Artifact
        uses: actions/upload-artifact@v4
        with:
          name: netlock-agent-signed
          path: ./bin/NetLockAgent.exe
```

---

## 4. Solution 2: Internal Trust (The "Enterprise" Fix)

> **Use Case:** Domain-joined / Intune-managed devices only. **Does not work** for BYOD, unmanaged, or public internet clients.

### 4.1 Create a Self-Signed Code Signing Certificate

Run on a secure admin workstation (Windows 10/11 / Server 2019+).

```powershell
# 1. Create Root CA (One time per organization)
$rootParams = @{
    Subject           = "CN=NetLock Internal Root CA, O=NetLock RMM, C=US"
    KeyAlgorithm      = "RSA"
    KeyLength         = 4096
    CertStoreLocation = "Cert:\LocalMachine\My"
    NotAfter          = (Get-Date).AddYears(10)
    KeyUsage          = "CertSign, CRLSign"
    KeyUsageProperty  = "Sign"
    TextExtension     = @("2.5.29.19={critical}{text}ca=true")
}
$rootCert = New-SelfSignedCertificate @rootParams

# 2. Create Code Signing Cert issued by Root CA
$signingParams = @{
    Subject           = "CN=NetLock RMM Agent Signing, O=NetLock RMM, C=US"
    KeyAlgorithm      = "RSA"
    KeyLength         = 3072
    CertStoreLocation = "Cert:\LocalMachine\My"
    NotAfter          = (Get-Date).AddYears(3)
    Signer            = $rootCert
    KeyUsage          = "DigitalSignature"
    KeyUsageProperty  = "Sign"
    TextExtension     = @(
        "2.5.29.37={text}1.3.6.1.5.5.7.3.3",  # Code Signing OID
        "2.5.29.15={critical}{text}DigitalSignature"
    )
}
$signingCert = New-SelfSignedCertificate @signingParams

# 3. Export Public Keys for Distribution
$rootCert | Export-Certificate -FilePath "C:\Dist\NetLock-RootCA.cer" -Type CERT
$signingCert | Export-Certificate -FilePath "C:\Dist\NetLock-Signer.cer" -Type CERT

# 4. (Optional) Export PFX for signing on build server (PROTECT WITH STRONG PASSWORD)
$pwd = ConvertTo-SecureString -String "YourVeryStrongPfxPassword!" -Force -AsPlainText
$signingCert | Export-PfxCertificate -FilePath "C:\Dist\NetLock-Signer.pfx" -Password $pwd -ChainOption BuildChain
```

### 4.2 Distribute Certificates via Group Policy (GPO)

**Target:** `Computer Configuration` → `Policies` → `Windows Settings` → `Security Settings` → `Public Key Policies`

| Store | Certificate | Purpose |
|-------|-------------|---------|
| **Trusted Root Certification Authorities** | `NetLock-RootCA.cer` | Trust the signing chain. |
| **Trusted Publishers** | `NetLock-Signer.cer` | **Required.** Allows execution without UAC "Unknown Publisher" prompt (UAC shows "Verified Publisher: NetLock RMM Agent Signing"). |

**GPO Steps:**
1.  Open `gpmc.msc` → Create/Edit GPO → `Computer Config` → `Policies` → `Windows Settings` → `Security Settings` → `Public Key Policies`.
2.  Right-click **Trusted Root Certification Authorities** → `Import` → `NetLock-RootCA.cer`.
3.  Right-click **Trusted Publishers** → `Import` → `NetLock-Signer.cer`.
4.  Link GPO to OU containing target workstations.
5.  Run `gpupdate /force` on clients.

### 4.3 Distribute Certificates via Microsoft Intune

1.  **Intune Admin Center** → `Devices` → `Configuration profiles` → `Create profile`.
2.  Platform: `Windows 10 and later`, Profile type: `Trusted certificate`.
3.  **Profile 1 (Root CA):**
    - Name: `NetLock Root CA`
    - Certificate file: Upload `NetLock-RootCA.cer`
    - **Destination store:** `Trusted Root Certification Authorities`
4.  **Profile 2 (Signer):**
    - Name: `NetLock Code Signer`
    - Certificate file: Upload `NetLock-Signer.cer`
    - **Destination store:** `Trusted Publishers`  *(Critical!)*
5.  Assign to `All devices` or dynamic group.

### 4.4 Sign the Agent with the Internal Certificate

```cmd
REM Use the exported PFX on your build server
signtool sign ^
    /f "C:\Certs\NetLock-Signer.pfx" ^
    /p "YourVeryStrongPfxPassword!" ^
    /fd sha256 ^
    /tr http://timestamp.acs.microsoft.com ^
    /td sha256 ^
    /a ^
    /d "NetLock RMM Agent (Internal)" ^
    /du "https://rmm.internal" ^
    ".\NetLockAgent.exe"
```

### 4.5 Limitations of This Approach

| Limitation | Impact |
|------------|--------|
| **SmartScreen Reputation** | **NOT SOLVED.** SmartScreen relies on *global* reputation (telemetry from millions of users). An internal cert has zero reputation. Users will still see **"Windows protected your PC"** → "Run anyway". |
| **UAC Prompt** | **SOLVED.** UAC will show "Verified Publisher: NetLock RMM Agent Signing" (Green/Blue shield), not "Unknown Publisher" (Yellow shield). |
| **Certificate Expiry** | Signing cert expires (e.g., 3 years). Requires re-signing and re-deployment of new cert via GPO/Intune before expiry. Timestamping (`/tr`) mitigates *signature validity* but not *certificate trust* for new downloads. |
| **Revocation** | No standard revocation checking for code signing certs in Windows by default. Compromised key = trust everywhere until cert expires or manual CRL deployment. |

---

## 5. Solution 3: Deployment Workarounds (The "Quick" Fix)

> **Use Case:** Ad-hoc installs, testing, break-glass scenarios. **Not a permanent solution.** Does not fix UAC "Unknown Publisher" (only bypasses SmartScreen via MOTW removal).

### 5.1 PowerShell One-Liner: Download, Strip MOTW, Install

Run in **User** PowerShell (Admin not required for download/strip, but installer may need elevation).

```powershell
# ---------------------------------------------------------
# NetLock Agent Quick Deploy: Download -> Strip MOTW -> Run
# ---------------------------------------------------------
$url        = "https://rmm.example.com/agent/NetLockAgent.exe"
$outputPath = "$env:TEMP\NetLockAgent.exe"
$installArgs = "/quiet /norestart"  # Adjust for your installer flags

Write-Host "Downloading agent..." -ForegroundColor Cyan
try {
    # -UseBasicParsing avoids IE COM dependency
    Invoke-WebRequest -Uri $url -OutFile $outputPath -UseBasicParsing
    Write-Host "Download complete: $outputPath" -ForegroundColor Green
}
catch {
    Write-Error "Download failed: $_"; exit 1
}

Write-Host "Stripping Mark-of-the-Web (Zone.Identifier)..." -ForegroundColor Cyan
# Unblock-File removes the Zone.Identifier ADS (requires PS 3.0+)
Unblock-File -Path $outputPath

# Verify removal
$streams = Get-Item -Path $outputPath -Stream *
if ($streams.Stream -contains "Zone.Identifier") {
    Write-Warning "MOTW removal failed. Trying alternative..."
    # Fallback: Clear-Content on the stream (requires Admin for some zones)
    Clear-Content -Path "$outputPath:Zone.Identifier" -ErrorAction SilentlyContinue
}

Write-Host "Launching installer..." -ForegroundColor Cyan
# Start-Process -Wait captures exit code; -Verb RunAs triggers UAC if needed
$proc = Start-Process -FilePath $outputPath -ArgumentList $installArgs -Wait -PassThru -Verb RunAs
exit $proc.ExitCode
```

### 5.2 Batch/CMD Equivalent (No PowerShell Dependency)

```bat
@echo off
set URL=https://rmm.example.com/agent/NetLockAgent.exe
set DEST=%TEMP%\NetLockAgent.exe

echo Downloading...
curl -L -o "%DEST%" "%URL%" || (echo Download failed & exit /b 1)

echo Stripping Zone.Identifier (MOTW)...
REM Requires Windows 10 1803+ for 'unblock-file' via PowerShell one-liner
powershell -NoProfile -Command "Unblock-File -Path '%DEST%'"

echo Installing...
start /wait "" "%DEST%" /quiet /norestart
exit /b %ERRORLEVEL%
```

### 5.3 RMM-Specific: Deploy via Existing Agent (Chicken-and-Egg)

If you already have *some* agents deployed (e.g., via manual install on a "golden image" or initial batch):

```powershell
# Run this as a SCRIPT TASK from your RMM Console against existing agents
# to push the new signed/updated agent to other machines.

$targetComputers = @("PC001", "PC002", "PC003") # Or pull from RMM API
$sourcePath      = "C:\NetLock\Agent\NetLockAgent.exe" # Local path on management server
$destPath        = "C:\Windows\Temp\NetLockAgent.exe"

foreach ($comp in $targetComputers) {
    Write-Host "Deploying to $comp..."
    # Copy via Admin$ share (requires admin rights on target)
    Copy-Item -Path $sourcePath -Destination "\\$comp\C$\Windows\Temp\" -Force
    
    # Invoke remotely (PSRemoting / WinRM required)
    Invoke-Command -ComputerName $comp -ScriptBlock {
        param($file, $args)
        Unblock-File -Path $file
        Start-Process -FilePath $file -ArgumentList $args -Wait -Verb RunAs
    } -ArgumentList "C:\Windows\Temp\NetLockAgent.exe", "/quiet /norestart"
}
```

---

## 6. Troubleshooting Windows Defender / SmartScreen

### 6.1 Distinguish Warning Types

| Symptom | Source | Action |
|---------|--------|--------|
| **Blue/Green UAC** "Verified Publisher: [Your Org]" | **UAC (Consent.exe)** | **Success.** Cert trusted. |
| **Yellow UAC** "Unknown Publisher" | **UAC (Consent.exe)** | **Fix:** Sign binary + Trust Cert (Solutions 1 or 2). |
| **Blue SmartScreen** "Windows protected your PC" → "Run anyway" | **SmartScreen (AppRep)** | **Reputation Issue.** File unknown. Fix: Sign (Solution 1) + Time/Downloads. |
| **Red Defender** "Threat found: Trojan:Win32/..." | **Windows Defender (MsMpEng)** | **Malware Detection.** **STOP.** Do not run. Submit for analysis. |
| **Yellow Defender** "Potentially Unwanted App (PUA)" | **Defender PUA Protection** | **Behavior/Heuristic.** May be aggressive installer actions. Review behavior. |

### 6.2 Check Defender Detection Details

```powershell
# Get recent Defender detections
Get-MpThreatDetection | Sort-Object InitialDetectionTime -Descending | Select-Object -First 10 `
    ThreatName, ThreatID, Severity, Category, InitialDetectionTime, ActionSuccess, Resources

# Get specific file scan result (requires Admin)
Start-MpScan -ScanType CustomScan -ScanPath "C:\Path\To\NetLockAgent.exe"
# Wait, then check:
Get-MpThreat | Where-Object { $_.Resources -like "*NetLockAgent.exe*" }
```

### 6.3 Submit for Microsoft Analysis (Whitelisting)

**Do this ONLY if you are certain the file is clean (verified hash, signed by you).**

#### Option A: Microsoft Defender Portal (Security Admin)
1.  Go to <https://security.microsoft.com> → `Incidents & alerts` → `Submissions`.
2.  `New submission` → `File` → Upload `NetLockAgent.exe`.
3.  Select `Should not have been detected (False positive)`.
4.  Provide context: "Legitimate RMM Agent, signed by [Org], internal deployment."
5.  Track submission ID. Response typically 24-72 hours.

#### Option B: Command Line (MpCmdRun.exe) - For Automated Submission

```cmd
REM Requires Admin. Submits file to MAPS (Microsoft Active Protection Service).
"C:\Program Files\Windows Defender\MpCmdRun.exe" -Submit "C:\Path\NetLockAgent.exe" -RemoveFile
```

#### Option C: Developer Portal (For EV/OV Cert Reputation)
If you have an **EV Certificate**, register your organization:
1.  <https://developers.microsoft.com/microsoft-edge/legacy/get-started/smartscreen>
2.  Sign in with Microsoft Account / Azure AD.
3.  Submit publisher info and certificate thumbprint.
4.  Accelerates reputation building for new certificates.

### 6.4 Defender Exclusions (Temporary Mitigation ONLY)

> **Warning:** Exclusions reduce security posture. Use only as last resort while awaiting whitelisting.

**Via Intune/GPO (Preferred):**
- `Computer Config` → `Admin Templates` → `Windows Components` → `Microsoft Defender Antivirus` → `Exclusions` → `Path Exclusions`.
- Add: `C:\Program Files\NetLock\Agent\*` (or specific exe hash).

**Via PowerShell (Local/Admin):**
```powershell
# Add Path Exclusion
Add-MpPreference -ExclusionPath "C:\Program Files\NetLock\Agent"

# Add Specific File Hash Exclusion (More Secure)
$hash = (Get-FileHash "C:\Program Files\NetLock\Agent\NetLockAgent.exe" -Algorithm SHA256).Hash
Add-MpPreference -ExclusionHash $hash
```

---

## 7. Summary Decision Matrix

| Scenario | Recommended Solution | SmartScreen Fixed? | UAC Fixed? | Effort |
|----------|----------------------|--------------------|------------|--------|
| **Public SaaS / MSP / Unmanaged Clients** | **Solution 1: EV Code Signing + Pipeline** | ✅ Yes (Instant) | ✅ Yes | High (Cost + Setup) |
| **Enterprise Domain / Intune Only** | **Solution 2: Internal CA + GPO/Intune** | ❌ No (Run Anyway) | ✅ Yes | Medium |
| **Quick Test / Ad-hoc / Break Glass** | **Solution 3: `Unblock-File` / `Invoke-WebRequest`** | ✅ Yes (Bypass) | ❌ No | Low |
| **Defender Blocking (False Positive)** | **Submit to Microsoft + Temporary Exclusion** | N/A | N/A | Medium |

---

## Appendix: SVG Architecture Diagram

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 800" font-family="Segoe UI, sans-serif">
  <!-- Styles -->
  <defs>
    <style>
      .box { fill: #f8f9fa; stroke: #6c757d; stroke-width: 1.5; rx: 6; }
      .box-warn { fill: #fff3cd; stroke: #ffc107; stroke-width: 2; rx: 6; }
      .box-fail { fill: #f8d7da; stroke: #dc3545; stroke-width: 2; rx: 6; }
      .box-ok { fill: #d4edda; stroke: #28a745; stroke-width: 2; rx: 6; }
      .arrow { fill: none; stroke: #343a40; stroke-width: 2; marker-end: url(#arrowhead); }
      .arrow-fix { stroke: #28a745; stroke-dasharray: 5,5; }
      .label { font-size: 13px; fill: #212529; text-anchor: middle; dominant-baseline: middle; }
      .title { font-size: 16px; font-weight: 600; fill: #212529; text-anchor: middle; }
      .subtitle { font-size: 11px; fill: #6c757d; text-anchor: middle; }
      .code { font-family: 'Consolas', monospace; font-size: 10px; fill: #495057; }
    </style>
    <marker id="arrowhead" markerWidth="10" markerHeight="7" refX="9" refY="3.5" orient="auto">
      <polygon points="0 0, 10 3.5, 0 7" fill="#343a40" />
    </marker>
    <marker id="arrowhead-green" markerWidth="10" markerHeight="7" refX="9" refY="3.5" orient="auto">
      <polygon points="0 0, 10 3.5, 0 7" fill="#28a745" />
    </marker>
  </defs>

  <!-- Title -->
  <text x="600" y="30" class="title">NetLock RMM Agent: Windows Trust Flow & Remediation</text>

  <!-- 1. SOURCE & DOWNLOAD -->
  <rect x="50" y="60" width="250" height="120" class="box" />
  <text x="175" y="85" class="title">Build Server</text>
  <text x="175" y="115" class="subtitle">CI/CD Pipeline</text>
  <text x="175" y="145" class="code">NetLockAgent.exe (Unsigned)</text>
  <text x="175" y="165" class="code">SHA256: A1B2C3D4...</text>

  <!-- 2. DOWNLOAD ACTION -->
  <path d="M 300 120 L 400 120" class="arrow" />
  <text x="350" y="110" class="subtitle">Browser Download (HTTPS)</text>

  <!-- 3. MOTW APPLICATION -->
  <rect x="400" y="60" width="280" height="120" class="box-warn" />
  <text x="540" y="85" class="title">Windows Client</text>
  <text x="540" y="115" class="subtitle">Browser writes MOTW</text>
  <text x="540" y="145" class="code">Zone.Identifier ADS</text>
  <text x="540" y="165" class="code">ZoneId=3 (Internet)</text>

  <!-- SPLIT: UAC PATH & SMARTSCREEN PATH -->
  <path d="M 540 180 L 540 220" class="arrow" />
  <path d="M 540 220 L 200 220" class="arrow" />
  <path d="M 540 220 L 880 220" class="arrow" />

  <!-- 4. UAC CHECK (LEFT) -->
  <rect x="50" y="220" width="300" height="160" class="box-fail" />
  <text x="200" y="245" class="title">⚠ UAC Prompt (Consent.exe)</text>
  <text x="200" y="275" class="label">Checks: Embedded Authenticode Signature</text>
  <text x="200" y="305" class="code" style="fill:#dc3545;">Result: NO SIGNATURE FOUND</text>
  <text x="200" y="335" class="subtitle" style="fill:#dc3545;">"Unknown Publisher" (Yellow Shield)</text>
  <text x="200" y="360" class="code">Fix: Sign with signtool (Sol 1/2)</text>

  <!-- 5. SMARTSCREEN CHECK (RIGHT) -->
  <rect x="680" y="220" width="300" height="160" class="box-fail" />
  <text x="830" y="245" class="title">🛡 SmartScreen (AppRep)</text>
  <text x="830" y="275" class="label">Checks: MOTW + Signature + Reputation</text>
  <text x="830" y="305" class="code" style="fill:#dc3545;">Result: ZoneId=3 + Unsigned = BLOCK</text>
  <text x="830" y="335" class="subtitle" style="fill:#dc3545;">"Windows protected your PC"</text>
  <text x="830" y="360" class="code">Fix: EV Sign (Sol 1) or Unblock (Sol 3)</text>

  <!-- SOLUTIONS COLUMN -->
  <rect x="50" y="420" width="350" height="330" class="box-ok" />
  <text x="225" y="445" class="title">✅ Solution 1: Professional Signing</text>
  <text x="225" y="475" class="label" style="text-anchor:start; dominant-baseline:hanging;">• OV / EV Cert (HSM Required)</text>
  <text x="225" y="495" class="label" style="text-anchor:start; dominant-baseline:hanging;">• signtool /fd sha256 /tr [TSA] /td sha256</text>
  <text x="225" y="515" class="label" style="text-anchor:start; dominant-baseline:hanging;">• Timestamp = Valid after cert expiry</text>
  <text x="225" y="545" class="label" style="text-anchor:start; dominant-baseline:hanging;">• Pipeline Integration (GitHub Actions)</text>
  <text x="225" y="575" class="label" style="text-anchor:start; dominant-baseline:hanging;">• SmartScreen: Instant (EV) / Days (OV)</text>
  <text x="225" y="605" class="label" style="text-anchor:start; dominant-baseline:hanging;">• UAC: Green "Verified Publisher"</text>
  <text x="225" y="635" class="label" style="text-anchor:start; dominant-baseline:hanging;">• Works: Everywhere (Public/Private)</text>

  <rect x="425" y="420" width="350" height="330" class="box" />
  <text x="600" y="445" class="title">🏢 Solution 2: Enterprise Trust</text>
  <text x="600" y="475" class="label" style="text-anchor:start; dominant-baseline:hanging;">• Self-Signed Root CA + Code Sign Cert</text>
  <text x="600" y="495" class="label" style="text-anchor:start; dominant-baseline:hanging;">• Deploy via GPO / Intune:</text>
  <text x="600" y="515" class="code" style="text-anchor:start; dominant-baseline:hanging;">  Trusted Roots ← Root CA</text>
  <text x="600" y="535" class="code" style="text-anchor:start; dominant-baseline:hanging;">  Trusted Publishers ← Signer</text>
  <text x="600" y="565" class="label" style="text-anchor:start; dominant-baseline:hanging;">• UAC: FIXED (Green Shield)</text>
  <text x="600" y="585" class="label" style="text-anchor:start; dominant-baseline:hanging;">• SmartScreen: NOT FIXED</text>
  <text x="600" y="605" class="label" style="text-anchor:start; dominant-baseline:hanging;">  → "Run Anyway" Required</text>
  <text x="600" y="635" class="label" style="text-anchor:start; dominant-baseline:hanging;">• Scope: Managed Devices Only</text>

  <rect x="800" y="420" width="350" height="330" class="box-warn" />
  <text x="975" y="445" class="title">⚡ Solution 3: Quick Workaround</text>
  <text x="975" y="475" class="label" style="text-anchor:start; dominant-baseline:hanging;">• PowerShell One-Liner:</text>
  <text x="975" y="495" class="code" style="text-anchor:start; dominant-baseline:hanging;">  iwr $url -OutFile $tmp; Unblock-File $tmp</text>
  <text x="975" y="525" class="label" style="text-anchor:start; dominant-baseline:hanging;">• Strips Zone.Identifier (MOTW)</text>
  <text x="975" y="545" class="label" style="text-anchor:start; dominant-baseline:hanging;">• SmartScreen: BYPASSED</text>
  <text x="975" y="565" class="label" style="text-anchor:start; dominant-baseline:hanging;">• UAC: STILL "Unknown Publisher"</text>
  <text x="975" y="585" class="label" style="text-anchor:start; dominant-baseline:hanging;">• Use: Ad-hoc, Testing, RMM Push</text>
  <text x="975" y="615" class="label" style="text-anchor:start; dominant-baseline:hanging;">• NOT a production solution</text>

  <!-- FIX ARROWS -->
  <path d="M 200 380 L 200 410" class="arrow-fix" marker-end="url(#arrowhead-green)" />
  <text x="200" y="395" class="subtitle" style="fill:#28a745;">Sign Binary</text>

  <path d="M 830 380 L 975 410" class="arrow-fix" marker-end="url(#arrowhead-green)" />
  <text x="900" y="395" class="subtitle" style="fill:#28a745;">Unblock-File</text>

  <!-- DEPLOYMENT PIPELINE NOTE -->
  <rect x="50" y="770" width="1100" height="40" class="box" style="stroke:#17a2b8;" />
  <text x="600" y="790" class="label" style="fill:#17a2b8;">🔄 CRITICAL: Agent Auto-Updates download NEW binaries. The CI/CD Pipeline MUST sign EVERY release artifact, or updates will retrigger warnings.</text>
</svg>
```

---

## Appendix: Quick Reference Card

```text
┌─────────────────────────────────────────────────────────────────────────────┐
│ NETLOCK AGENT WINDOWS TRUST - QUICK REFERENCE                               │
├─────────────────────────────────────────────────────────────────────────────┤
│ VERIFY                                                                      │
│   Get-FileHash .\NetLockAgent.exe -Algo SHA256                              │
│   Get-Item .\NetLockAgent.exe -Stream *                                     │
│   Get-AuthenticodeSignature .\NetLockAgent.exe                              │
├─────────────────────────────────────────────────────────────────────────────┤
│ SIGN (EV/OV HSM)                                                            │
│   signtool sign /fd sha256 /tr http://ts.acs.microsoft.com /td sha256       │
│       /a /d "NetLock Agent" /du "https://rmm.example.com"                   │
│       /kvc "https://kv.vault.azure.net/keys/key/ver" .\NetLockAgent.exe     │
├─────────────────────────────────────────────────────────────────────────────┤
│ INTERNAL TRUST (GPO/Intune)                                                 │
│   1. New-SelfSignedCertificate (Root + CodeSign)                            │
│   2. GPO: Trusted Roots ← RootCA.cer | Trusted Publishers ← Signer.cer      │
│   3. Sign with Signer.pfx                                                   │
├─────────────────────────────────────────────────────────────────────────────┤
│ QUICK BYPASS (MOTW Strip)                                                   │
│   iwr https://rmm.example.com/agent.exe -OutFile $env:TEMP\agent.exe        │
│   Unblock-File $env:TEMP\agent.exe                                          │
│   Start-Process $env:TEMP\agent.exe -Verb RunAs -Wait                       │
├─────────────────────────────────────────────────────────────────────────────┤
│ DEFENDER FALSE POSITIVE                                                     │
│   1. Submit: security.microsoft.com → Submissions → False Positive          │
│   2. Temp Exclusion: Add-MpPreference -ExclusionHash <SHA256>               │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

*Document Version: 1.0 | Generated for NetLock RMM Self-Hosted Deployment | Last Updated: 2026*