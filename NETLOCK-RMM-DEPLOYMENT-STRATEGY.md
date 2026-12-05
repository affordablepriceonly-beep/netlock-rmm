# NetLock RMM Agent — Windows Deployment Strategy & Security Analysis

> **Document Classification:** Technical Reference
> **Audience:** Infrastructure Engineers, Security Teams, MSP Operations
> **Version:** 2.0
> **Date:** 2026-12-05
> **Supersedes:** v1.0 (corrects the code-signing-entitlement claim and the installer CLI surface)

---

## Executive Summary

The current deployment conflates three independent mechanisms: **TLS termination** (server-side transport security), **Authenticode code signing** (client-side binary reputation), and **filename obfuscation** (cosmetic). Only the first is implemented. The second is absent. The third provides no security value whatsoever.

**Bottom line:**

- SmartScreen reputation is keyed to **file hash + publisher identity + prevalence + age** — never the filename.
- UAC displays the **certificate subject**, not the filename.
- The agent is a **single self-contained executable per platform/architecture with the server config embedded**. There is no external DLL to sideload, so DLL sideloading is definitively the wrong mechanism.
- The console already generates a working bootstrap (**Copy command**). Prefer it unless you need hash pinning.
- `--skip-connection-check` — not a certificate — is the answer to VPS reachability at install time.

---

## 1. Technical Misconceptions: Clarified

### 1.1 TLS Certificates ≠ Code-Signing Certificates

| Property | TLS Certificate (VPS) | Code-Signing Certificate (Build Machine) |
|----------|----------------------|------------------------------------------|
| **Purpose** | Encrypt HTTP traffic, verify server identity | Verify binary authorship & integrity |
| **Trust Store** | Browser/OS Root CA store (Web PKI) | Windows Trusted Root + Trusted Publishers (Authenticode) |
| **Key Usage OID** | Server Authentication `1.3.6.1.5.5.7.3.1` | Code Signing `1.3.6.1.5.5.7.3.3` |
| **Validation** | Domain control (DV/OV/EV) | Organizational identity (OV/EV) + timestamping |
| **Lifecycle** | 90 days (Let's Encrypt) → 1 year | 1–3 years; EV requires FIPS 140-2 HSM |
| **Revocation** | OCSP/CRL for HTTPS | Timestamped signatures survive cert expiry/revocation |
| **Solves** | Browser "Not Secure", MITM on download | SmartScreen "Unknown Publisher", UAC shield colour |

> **Current state:** VPS terminates TLS via Let's Encrypt. The build pipeline has **no** code-signing certificate. These are orthogonal; fixing one does nothing for the other.

### 1.2 SmartScreen Reputation Factors

SmartScreen (Explorer / Edge / `Microsoft.Windows.Shell.ServiceHost`) computes a reputation score from the following inputs. **Filename appears nowhere in this list.**

| Factor | Weight | Notes |
|--------|--------|-------|
| **File hash (SHA256)** | Primary | Renaming does not change the hash. New build = new hash = reputation reset. |
| **Publisher certificate** | High | Unsigned or self-signed = **Unknown Publisher**. OV/EV = named publisher. |
| **Prevalence** | High | Worldwide execution count. A niche RMM binary scores near zero. |
| **Age / first-seen** | Medium | Freshly built binaries are treated as unknown. |
| **Download URL / referrer** | Medium | Direct links from unknown hosts score worse than known-good CDN paths. |
| **MOTW presence** | Gate | `Zone.Identifier` ADS present ⇒ SmartScreen evaluates. Absent ⇒ Explorer skips the check entirely. |

**Consequence:** renaming `NetLock_RMM_Agent_Installer.exe` → `Adobe_Installer.exe` changes the filename only. Hash, publisher, prevalence, and age are unchanged. The SmartScreen page still appears.

### 1.3 UAC Displays the Certificate Subject, Not the Filename

| Binary state | UAC prompt text | Shield |
|--------------|-----------------|--------|
| Unsigned | **"Unknown Publisher"** | Yellow |
| Self-signed, not in Trusted Publishers | **"Unknown Publisher"** | Yellow |
| Self-signed, in Trusted Publishers (managed fleet) | **"Your Company Ltd"** | Blue |
| OV code-signed | **"Your Company Ltd"** | Blue |
| EV code-signed | **"Your Company Ltd"** | Green (instant reputation) |

> Renaming to "Adobe Installer" changes **nothing** in the UAC prompt.

### 1.4 DLL Sideloading Is Inapplicable Here

The NetLock agent ships as a **single self-contained executable per platform/architecture**, with the **server configuration embedded**. There is no sidecar DLL, no `appsettings.json` next to the binary, and no load-order surface.

| Sideloading requirement | Present in NetLock agent? |
|-------------------------|---------------------------|
| Signed host binary that loads a DLL by name | ❌ No DLL load step |
| Writable directory beside the host | ❌ Single-file bundle |
| Unsigned DLL placed by attacker | ❌ Nothing to place |
| MOTW on the DLL | ❌ N/A — MOTW is on the downloaded exe |
| Elevation bypass | ❌ Installer still requires admin for service + firewall registration |

> **Conclusion:** sideloading is the wrong threat model and the wrong tool for this artifact. It solves neither MOTW nor elevation.

---

## 2. Deployment Strategy Decision Matrix

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                     DEPLOYMENT STRATEGY DECISION FLOW                       │
└─────────────────────────────────────────────────────────────────────────────┘

                        ┌───────────────────────┐
                        │  Target environment?  │
                        └───────────┬───────────┘
                                    │
              ┌─────────────────────┼─────────────────────┐
              ▼                     ▼                     ▼
      ┌───────────────┐     ┌───────────────┐     ┌───────────────┐
      │  MANAGED      │     │  BYOD /       │     │  PUBLIC       │
      │  FLEET        │     │  UNMANAGED    │     │  DOWNLOAD     │
      │  (GPO/Intune) │     │  (user-run)   │     │  (anonymous)  │
      └───────┬───────┘     └───────┬───────┘     └───────┬───────┘
              │                     │                     │
              ▼                     ▼                     ▼
      ┌───────────────────────────────────────────────────────────────┐
      │  Console "Copy command"  ──►  works everywhere, zero setup    │
      └───────────────────────────────────────────────────────────────┘
              │                     │                     │
              ▼                     ▼                     ▼
      ┌───────────────────────────────────────────────────────────────┐
      │  Need pinning / silence?                                      │
      ├───────────────────────────────────────────────────────────────┤
      │  Managed  → Option D  (self-signed + GPO/Intune trust)        │
      │  BYOD     → Option A  (bootstrap; UAC prompt remains)         │
      │  Public   → Option C  (OV for reputation, EV for instant)     │
      │  Any      → Option B  (ask NetLock for a signed build)        │
      └───────────────────────────────────────────────────────────────┘
```

---

## 3. Deployment Options — Ranked by Effort / Cost

### Option 0 (Baseline): Console "Copy command"

**Best for:** everything, until you need pinning
**Effort:** none — the console emits it

The NetLock console's **Copy command** button produces a one-liner that downloads the package, runs the installer, and deletes the working files. It carries the **package ID** and the **location proxy**, which a hand-written script cannot reproduce.

```powershell
# Shape of the console-generated command (exact string comes from the console)
iwr "https://<vps>/api/packages/<packageId>/download?location=<proxy>" -OutFile "$env:TEMP\nl.zip";
Expand-Archive "$env:TEMP\nl.zip" -DestinationPath "$env:TEMP\nl" -Force;
& "$env:TEMP\nl\NetLock_RMM_Agent_Installer.exe" --hidden --no-log;
Remove-Item "$env:TEMP\nl.zip","$env:TEMP\nl" -Recurse -Force
```

> Use this unless you must pin a hash or validate a signer. See Gap 1 for the hardened variant.

---

### Option A: Bootstrap Script (zero certificate cost)

**Best for:** BYOD, evaluation, unmanaged endpoints
**UX:** SmartScreen bypassed ✅ · UAC "Unknown Publisher" ⚠️
**Effort:** low

**Mechanism:**

1. `Invoke-WebRequest` downloads directly — no browser, so **no MOTW is written**.
2. `Unblock-File` strips any `Zone.Identifier` that *is* present (e.g. after `Expand-Archive`, which propagates MOTW to children).
3. `Start-Process -Verb RunAs` routes elevation through **`consent.exe`**, a signed Microsoft binary.

```
User clicks "Yes"
      │
      ▼
consent.exe  (Microsoft-signed, trusted)
      │  spawns
      ▼
NetLock_RMM_Agent_Installer.exe  (runs with admin token)
```

The UAC attribution is `consent.exe`, not the unsigned installer. The user sees a trusted Microsoft host, not "Unknown Publisher" on your binary.

**Handled vs. eliminated.** `-Verb RunAs` does not remove the prompt — `consent.exe` *is* the prompt. It makes the prompt correct and non-blocking:

| Path | UAC prompt |
|------|------------|
| Interactive, `-Verb RunAs` | **Shown**, attributed to **Microsoft Windows** |
| Intune / GPO as **SYSTEM** | **None** — `consent.exe` never runs |
| Signed + trusted publisher, already elevated | **None** |

So UAC is *handled correctly* for interactive installs and *eliminated* only under SYSTEM deployment.

**One-liner (paste into PowerShell):**

```powershell
$u='https://adobe.karmaprop-us.com/software/NetLock-RMM-Agent-win-x64.zip';$z="$env:TEMP\nl.zip";$d="$env:TEMP\nl"
try{
  iwr $u -OutFile $z -UseBasicParsing -ErrorAction Stop
  Expand-Archive $z -DestinationPath $d -Force
  Get-ChildItem $d -Recurse -File | Unblock-File
  $e=Get-ChildItem $d -Recurse -Filter 'NetLock_RMM_Agent_Installer.exe'|Select-Object -First 1
  if(-not $e){throw 'Installer not found in package'}
  $p=Start-Process $e.FullName -ArgumentList @('--hidden','--no-log') -Verb RunAs -Wait -PassThru
  exit $p.ExitCode
}catch{Write-Error "Deploy failed: $_";exit 1}
finally{Remove-Item $z,$d -Recurse -Force -ErrorAction SilentlyContinue}
```

See **Gap 1** for the hash-pinned, Authenticode-validating version.

---

### Option B: Ask NetLock for a signed build

**Best for:** MSPs on a paid tier
**UX:** Blue-shield UAC with the real publisher ✅
**Effort:** one support ticket

**Action items:**

1. Open a ticket: *"Can Windows agent builds be Authenticode-signed on our tier?"*
2. If yes → request signed `win-x64` and `win-arm64` artifacts, replace the download payload.
3. If no → fall through to Option C or D.

> **Correction to v1.0:** the NetLock documentation confirms the **macOS** agent is signed (bundle identifier + code requirement read from the installed program). It does **not** document a Windows code-signing entitlement. **Verify with NetLock directly — do not plan around it.**

---

### Option C: OV / EV code-signing certificate

**Best for:** public downloads, compliance, professional reputation
**UX:** OV = blue shield · EV = green shield + instant SmartScreen reputation ✅
**Cost:** OV ≈ $300–600/yr · EV ≈ $600–1200/yr + HSM token
**Lead time:** OV 1–3 days · EV 5–10 days (physical token)

| Feature | OV | EV |
|---------|----|----|
| SmartScreen reputation | Builds over time via prevalence | **Instant** (pre-trusted root chain) |
| UAC shield | Blue | Green |
| Hardware token | Not required (PFX acceptable) | **Required** (FIPS 140-2 HSM) |
| Identity proofing | Business registry + phone | Legal opinion letter + physical address |
| Timestamping | Required (RFC 3161) | Required (RFC 3161) |
| Chain distribution | Manual / WSUS | Automatic via Windows Update |

**Checklist:**

- [ ] Purchase from DigiCert, Sectigo, GlobalSign, or SSL.com
- [ ] Generate CSR on an **air-gapped** build host or inside the HSM
- [ ] Wire `signtool.exe` / Azure Trusted Signing into CI
- [ ] Sign **both** `win-x64` and `win-arm64`
- [ ] Timestamp: `http://timestamp.digicert.com` or `http://timestamp.sectigo.com`
- [ ] Submit signed binaries to `https://www.microsoft.com/en-us/wdsi/filesubmission`

**CI integration (GitHub Actions / Azure Trusted Signing):**

```yaml
- name: Sign Windows binaries
  uses: azure/artifact-signing-action@v0
  with:
    endpoint: ${{ vars.SIGNING_ENDPOINT }}
    signing-account-name: ${{ vars.SIGNING_ACCOUNT }}
    certificate-profile-name: netlock-codesign
    files-folder: artifacts
    files-folder-filter: exe
    file-digest: SHA256
    timestamp-rfc3161: http://timestamp.digicert.com
```

---

### Option D: Self-signed certificate + GPO/Intune trust (recommended for managed fleets)

**Best for:** internal IT, MSP-managed endpoints, zero cert budget
**UX:** blue-shield UAC, no warnings ✅ (managed endpoints only)
**Cost:** $0
**Effort:** moderate

```
┌────────────────┐      ┌──────────────────┐      ┌──────────────────┐
│  Build host    │      │  DC / Intune     │      │  Managed endpoint│
│  1. New-       │      │  3. Push .cer to │      │  5. Installer    │
│     SelfSigned │─────▶│     LocalMachine │─────▶│     already      │
│     CodeSign   │      │     Root +       │      │     trusted;     │
│  2. Set-       │      │     TrustedPub   │      │     silent run   │
│     Authenticode│     │                  │      │                  │
└────────────────┘      └──────────────────┘      └──────────────────┘
```

**Step 1 — generate the certificate** (secure admin workstation, not the build agent):

```powershell
#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Subject = 'CN=Your Company Ltd, O=Your Company Ltd, C=GB',
    [int]$Years = 3
)
$ErrorActionPreference = 'Stop'

$cert = New-SelfSignedCertificate `
    -Type CodeSigningCert `
    -Subject $Subject `
    -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
    -KeyUsage DigitalSignature `
    -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3') `
    -NotAfter (Get-Date).AddYears($Years) `
    -CertStoreLocation 'Cert:\CurrentUser\My'

$cer = Join-Path $PWD 'codesign.cer'
$pfx = Join-Path $PWD 'codesign.pfx'
$cert | Export-Certificate -FilePath $cer

$pw = Read-Host -AsSecureString 'PFX password (min 20 chars)'
Export-PfxCertificate -Cert $cert -FilePath $pfx -Password $pw

Write-Host "Thumbprint : $($cert.Thumbprint)"
Write-Host "Public     : $cer   (distribute)"
Write-Host "Private    : $pfx   (vault only — never commit)"
```

> The Code Signing EKU (`1.3.6.1.5.5.7.3.3`) is what makes this usable for Authenticode. A cert without it will sign but `signtool verify /pa` fails.

**Step 2 — sign and timestamp** (build host / CI):

```powershell
Set-AuthenticodeSignature `
    -FilePath .\NetLock_RMM_Agent_Installer.exe `
    -Certificate (Get-ChildItem Cert:\CurrentUser\My\<THUMBPRINT>) `
    -TimestampServer 'http://timestamp.digicert.com' `
    -HashAlgorithm SHA256

# Verify the chain and the EKU
signtool verify /pa /all ".\NetLock_RMM_Agent_Installer.exe"
```

**Step 3 — trust via GPO:**

```
Computer Configuration
 └ Policies
    └ Windows Settings
       └ Security Settings
          └ Public Key Policies
             ├ Enterprise Trust / Trusted Root Certification Authorities → import codesign.cer
             └ Trusted Publishers → import codesign.cer
```

**Step 4 — trust via Intune:**

1. **Endpoint Manager → Devices → Configuration Profiles → Create Profile**
2. Platform **Windows 10 and later**, profile type **Trusted Certificate**
3. Certificate type **Root CA** → upload `codesign.cer` → store **Computer**
4. Repeat with profile type **Trusted Certificate**, certificate type **Intermediate / Publisher** → store **Trusted People**
5. Assign to **All Devices** or a dynamic group

**Step 5 — hardened bootstrap for managed endpoints** — see **Gap 1**.

> **Hard limit:** a private CA **never** builds SmartScreen reputation. Option D fixes UAC publisher display for endpoints you control. Strangers on a public link still need OV/EV.

---

## 4. Critical Security Caveats

### 4.1 EDR / AV heuristics

| Pattern | Risk | Mitigation |
|---------|------|------------|
| Signed host loads unsigned DLL from `%TEMP%`/`AppData` | **HIGH** (Cobalt Strike, Meterpreter) | N/A — single-file bundle, no load step |
| Unsigned binary writes to `Program Files` + creates a service | **HIGH** (LotL) | Sign the installer (Option C/D) |
| PowerShell → `iwr` → `Unblock-File` → `RunAs` | **MEDIUM** (script deployment) | Sign the bootstrap; deliver via Intune Win32 |
| Self-signed cert in Trusted Publishers + unsigned binary | **LOW** (chain is valid) | Restrict EKU to Code Signing |
| `Expand-Archive` then execute from `%TEMP%` | **MEDIUM** | Execute from a per-run GUID dir; delete in `finally` |

### 4.2 The installer is a secret

**Threat model:** anyone holding the installer **and** the tenant/location identifiers can register a device into *your* NetLock tenant.

| Control | Implementation |
|---------|----------------|
| Authenticated download | Pre-signed S3 / Azure Blob SAS with short TTL |
| Auto-authorization | If enabled, **set an end date** — never leave it open-ended |
| Key rotation | Rotate tenant registration material quarterly |
| Audit | Review **Unauthorized Devices** queue daily |
| Per-client isolation | Wrap in MSI with a transform (MST) embedding the tenant ID |

### 4.3 Defender false positives on the installed service

The installed agent — three Windows services (`NetLock_RMM_Agent_Comm`, `NetLock_RMM_Agent_Remote`, `NetLock_RMM_Agent_Health`) under `C:\Program Files\0x101 Cyber Security\NetLock RMM\`, with data under `C:\ProgramData\0x101 Cyber Security\NetLock RMM\` — can trip Defender cloud heuristics independently of the installer.

1. Install on a clean VM.
2. Capture the exact service binary path(s) from `Get-CimInstance Win32_Service -Filter "Name LIKE 'NetLock%'"`
3. Submit at `https://www.microsoft.com/en-us/wdsi/filesubmission` → **Enterprise false positive**.
4. Record the submission ID; typical turnaround 24–72 h.
5. **Repeat per build** — every new hash needs its own submission.

### 4.4 Certificate private-key protection

| Storage | Risk | Recommendation |
|---------|------|----------------|
| `.pfx` on the build server | **CRITICAL** — theft = total trust compromise | Never on disk; vault only |
| Azure Key Vault / AWS KMS / HashiCorp Vault | Low — HSM-backed, audited | **Required for production** |
| YubiKey / Nitrokey (PIV) | Low — non-exportable | **Required for EV** |
| CI secret (base64 PFX) | Medium — any workflow author can read | Acceptable for OV in a locked-down repo |
| Signed `.cer` in a public repo | None — public key only | Fine; publish the thumbprint alongside |

**Rotation & compromise response:**

- OV/EV: revoke via the CA, re-sign, re-submit to Defender, force agent reinstall.
- Self-signed: issue a new cert, **remove the old thumbprint from Trusted Publishers** on every endpoint, redeploy trust, re-sign.
- Keep the old cert trusted for the rollback window only; then purge.

### 4.5 Operational facts that affect deployment and support

Verified against NetLock RMM documentation. These are the behaviours most likely to generate false "deployment failed" conclusions.

| Fact | Consequence |
|------|-------------|
| **Logging is off by default.** An empty or missing `Logs` folder is normal, not a fault. | Do not treat absent logs as a failed install. |
| **Debug requires `debug.txt` + restart.** Create an empty `debug.txt` in `C:\ProgramData\0x101 Cyber Security\NetLock RMM\<Agent>\`, then `Restart-Service`. Debug logs grow **without rotation**. | Never leave `debug.txt` on production. |
| **Health agent restarts stopped Comm/Remote every 60 s.** | Use `Restart-Service`, never stop-then-start. A stop-and-wait test will appear to fail. |
| **Scripts are manifest-protected.** Editing `C:\Program Files\0x101 Cyber Security\NetLock RMM\Comm Agent\Scripts` raises `script_manifest_mismatch` (Endpoint protection, type 14). | Do not edit shipped scripts; run `fix` to restore. |
| **Agent writes Windows Update policy keys** (`NoAutoUpdate`, `SetDisableUXWUAccess`, `TrayIconVisibility`) when the update policy is on. | Expect WSUS/EDR-visible change; a support-ticket generator. Uninstall releases only values it recorded as its own. |
| **Uninstall needs a matching OS/arch installer**, and server **≥ 3.3.0.11** to release the Windows Update settings. A graphical installer from an older build cannot uninstall. | Keep the package for the device's lifetime. |
| **The installer kills other instances of itself** (same-named PIDs). | Overlapping retries self-resolve; do not run concurrent deployments deliberately. |
| **Console rebuilds installers in the background** per location/architecture (*Generating…* → *Ready*). | A pinned SHA-256 goes stale on rebuild — re-pin, or pin the signer instead. |

---

## 5. Gap Fillers — Production Artifacts

Canonical scripts are committed under `deployment/`:

| File | Purpose |
|------|---------|
| `deployment/NetLock-Agent-Bootstrap.ps1` | Hardened bootstrap: SHA-256 and/or signer pin, Authenticode validation, MOTW strip, elevation-gated launch (Gap 1) |
| `deployment/NetLock-CodeSigning-Cert.ps1` | Generate code-signing cert with Code Signing EKU; export `.cer` + `.pfx` (Gap 2a) |
| `deployment/NetLock-Trust-CodeSigning.ps1` | Idempotent fleet trust: Root + Trusted Publishers, EKU-verified, `-WhatIf` (Gap 2b) |
| `deployment/Install-NetLockAgent.ps1` | Idempotent SYSTEM-context installer for Intune Win32 / GPO (Gap 3) |
| `deployment/Detect-NetLockAgent.ps1` | Intune detection rule (services → WOW6432Node registry → ProgramData) (Gap 3a) |

### Gap 1 — Bootstrap with hash pinning + Authenticode validation

Use the console's **Copy command** unless you need pinning. When you do:

```powershell
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Url,
    [string]$Sha256,                                  # optional: console rebuilds invalidate pins
    [string]$ExpectedSigner = 'CN=Your Company Ltd',
    [switch]$SkipConnectionCheck,
    [switch]$RequireSignature
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $Sha256 -and -not $RequireSignature) {
    throw 'Supply -Sha256 and/or -RequireSignature.'
}

$work = Join-Path $env:TEMP ("nl_" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work -Force | Out-Null

try {
    $zip = Join-Path $work 'agent.zip'
    Invoke-WebRequest -Uri $Url -OutFile $zip -UseBasicParsing -MaximumRedirection 5

    if ($Sha256) {
        $actual = (Get-FileHash -Path $zip -Algorithm SHA256).Hash
        if ($actual -ne $Sha256.ToUpper()) { throw "Hash mismatch. Expected $Sha256, got $actual" }
    }

    $dest = Join-Path $work 'agent'
    Expand-Archive -Path $zip -DestinationPath $dest -Force

    # Expand-Archive propagates MOTW to children — strip AFTER extraction
    Get-ChildItem $dest -Recurse -File | Unblock-File

    $exe = Get-ChildItem $dest -Recurse -Filter 'NetLock_RMM_Agent_Installer.exe' |
           Select-Object -First 1
    if (-not $exe) { throw 'Installer not found in package' }

    $sig = Get-AuthenticodeSignature -FilePath $exe.FullName
    if ($RequireSignature) {
        if ($sig.Status -ne 'Valid') { throw "Signature status: $($sig.Status)" }
        if ($sig.SignerCertificate.Subject -notlike "*$ExpectedSigner*") {
            throw "Unexpected signer: $($sig.SignerCertificate.Subject)"
        }
    }
    elseif ($sig.Status -ne 'Valid') {
        Write-Warning "Installer is not validly signed ($($sig.Status)). Continuing."
    }

    $installArgs = @('--hidden', '--no-log')      # NB: not $args — that is automatic
    if ($SkipConnectionCheck) { $installArgs += '--skip-connection-check' }

    # The installer self-elevates. -Verb RunAs is only valid from an
    # interactive non-elevated session; under SYSTEM it can throw.
    $isElevated = ([Security.Principal.WindowsPrincipal] `
        [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)

    if ($isElevated) {
        $p = Start-Process -FilePath $exe.FullName -ArgumentList $installArgs `
                           -Wait -PassThru -NoNewWindow
    }
    else {
        $p = Start-Process -FilePath $exe.FullName -ArgumentList $installArgs `
                           -Verb RunAs -Wait -PassThru
    }

    if ($p.ExitCode -ne 0) { throw "Installer exited with $($p.ExitCode)" }

    Write-Host 'Agent installed.' -ForegroundColor Green
}
finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
```

Design notes:

- **`Unblock-File` runs after extraction** — `Expand-Archive` stamps MOTW on every child.
- **Elevation is gated.** The installer self-elevates (`Program.cs` exits `1` if it cannot), so `-Verb RunAs` is used only from a non-elevated interactive session. Under SYSTEM (Intune/GPO) there is no UAC and `RunAs` can throw *"operation was canceled by the user"*.
- **Pinning is optional and either/or.** The console **rebuilds installers in the background** per location/architecture (*Generating…* → *Ready*), so a pinned SHA-256 goes stale on every rebuild. Pin the signer (`-RequireSignature`) for rebuild-safety, or re-pin the hash after each rebuild — do not treat both as hard requirements.
- **`$installArgs`, not `$args`** — `$args` is an automatic variable and will misbehave under `Set-StrictMode`.
- **GUID working dir + `finally` cleanup** limits EDR exposure and residue.

### Gap 2 — Code-signing certificate generation + fleet trust deployment

Canonical copies live in `deployment/`. Two scripts: one generates the certificate, one deploys trust to endpoints.

#### 2a. Generate the certificate — `deployment/NetLock-CodeSigning-Cert.ps1`

```powershell
#Requires -Version 5.1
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

Write-Host "Thumbprint  : $($cert.Thumbprint)"
Write-Host "Subject     : $($cert.Subject)"
Write-Host "Valid until : $($cert.NotAfter)"
Write-Host "Public      : $cerPath   (distribute)"
Write-Host "Private     : $pfxPath   (vault only - never commit)"
```

#### 2b. Deploy trust to endpoints — `deployment/NetLock-Trust-CodeSigning.ps1`

Idempotent, verifies the Code Signing EKU before importing, supports `-WhatIf`.

```powershell
#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$CertificatePath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$isAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) { throw 'Run this script from an elevated PowerShell session.' }
if (-not (Test-Path -LiteralPath $CertificatePath)) { throw "Certificate not found: $CertificatePath" }

$resolved = (Resolve-Path -LiteralPath $CertificatePath).Path
$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($resolved)

# Verify Code Signing EKU (1.3.6.1.5.5.7.3.3) before trusting it
$ekuExt = $cert.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.37' }
if (-not $ekuExt) { throw 'Certificate has no Extended Key Usage extension.' }
$ekuText = $ekuExt.Format($false)
if ($ekuText -notmatch '1\.3\.6\.1\.5\.5\.7\.3\.3') {
    throw "Certificate is not a code-signing certificate. EKU: $ekuText"
}

$thumb = $cert.Thumbprint
Write-Host "Certificate : $($cert.Subject)"
Write-Host "Thumbprint  : $thumb"

$targets = @(
    [pscustomobject]@{ Name = 'Root';             Path = 'Cert:\LocalMachine\Root' },
    [pscustomobject]@{ Name = 'TrustedPublisher'; Path = 'Cert:\LocalMachine\TrustedPublisher' }
)

foreach ($t in $targets) {
    $existing = Get-ChildItem -Path $t.Path -ErrorAction SilentlyContinue |
                Where-Object { $_.Thumbprint -eq $thumb }
    if ($existing) { Write-Host "[skip] $($t.Name): already trusted"; continue }

    if ($PSCmdlet.ShouldProcess($t.Path, "Import certificate $thumb")) {
        Import-Certificate -FilePath $resolved -CertStoreLocation $t.Path | Out-Null
        Write-Host "[ok]   $($t.Name): imported" -ForegroundColor Green
    }
}
```

#### 2c. Sign the binary (build host / CI)

```powershell
$cert = Get-ChildItem Cert:\CurrentUser\My\<THUMBPRINT>
Set-AuthenticodeSignature `
    -FilePath .\NetLock_RMM_Agent_Installer.exe `
    -Certificate $cert `
    -TimestampServer 'http://timestamp.digicert.com' `
    -HashAlgorithm SHA256

signtool verify /pa /all ".\NetLock_RMM_Agent_Installer.exe"
```

> **Caveat:** a private CA never builds SmartScreen reputation. This fixes UAC publisher display on managed endpoints only. Public users still need OV/EV.

### Gap 3 — GPO / Microsoft Intune deployment

Use `deployment/Install-NetLockAgent.ps1` (idempotent — exits 0 when the agent is already present) and `deployment/Detect-NetLockAgent.ps1` (detection rule).

#### 3a. Microsoft Intune — Win32 app

| Field | Value |
|-------|-------|
| **Install command** | `powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\Install-NetLockAgent.ps1 -PackageUrl "https://vps.example.com/software/NetLockAgent-win-x64.zip" -Sha256 "<HASH>"` |
| **Uninstall command** | `.\NetLock_RMM_Agent_Installer.exe uninstall --hidden --no-log` — installer shipped **inside** the `.intunewin`; runs from the Intune content cache via a relative path (no network, no hardcoded path) |
| **Install behaviour** | **System** |
| **Context** | **64-bit** |
| **Detection rule** | *Use a custom detection script* → `Detect-NetLockAgent.ps1` |
| **Detection logic** | Service `NetLock_RMM_Agent_Comm` (or `_Remote` / `_Health`) exists → exit 0; else registry `HKLM\SOFTWARE\WOW6432Node\NetLock RMM` → exit 0; else `C:\ProgramData\0x101 Cyber Security\NetLock RMM\Health Agent` exists → exit 0; else exit 1 |
| **Requirements** | 64-bit Windows 10/11 |
| **Restart behaviour** | No specific restart required |
| **Return codes** | `0` = success, `1` = failure (installer exit code is propagated) |

**Detection script** (`deployment/Detect-NetLockAgent.ps1`) — Intune contract is *exit 0 + stdout = detected*. Services first (context-independent), then the **WOW6432Node** registry view (a 64-bit process reading `HKLM:\SOFTWARE\NetLock RMM` will not see it), then ProgramData:

```powershell
$serviceNames = @('NetLock_RMM_Agent_Comm','NetLock_RMM_Agent_Remote','NetLock_RMM_Agent_Health')
foreach ($name in $serviceNames) {
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if ($svc) { Write-Output "DETECTED: service $name"; exit 0 }
}

# WOW6432Node must be explicit - the 64-bit view will not contain it
$regKey = 'HKLM:\SOFTWARE\WOW6432Node\NetLock RMM'
if (Test-Path -LiteralPath $regKey) { Write-Output "DETECTED: registry $regKey"; exit 0 }

$dataDir = 'C:\ProgramData\0x101 Cyber Security\NetLock RMM\Health Agent'
if (Test-Path -LiteralPath $dataDir) { Write-Output "DETECTED: data directory $dataDir"; exit 0 }

Write-Output 'NOT DETECTED'
exit 1
```

**Packaging:** wrap `Install-NetLockAgent.ps1` + `Detect-NetLockAgent.ps1` + `NetLock_RMM_Agent_Installer.exe` in an `.intunewin` (`IntuneWinAppUtil.exe -c <src> -s Install-NetLockAgent.ps1 -o <out>`).

**Uninstall strategy — prefer the local content cache.** A download-based uninstall (`iwr … | Expand-Archive | … uninstall`) reintroduces every failure mode the package was meant to remove:

| Risk | Download-based | Local content cache (relative path) |
|------|----------------|--------------------------------------|
| Network dependency at decommissioning | **Required** — a WAN/proxy outage blocks removal | None |
| URL lifetime / SAS expiry | **Breaks** when the link rotates or the package is rebuilt | N/A |
| Hardcoded install path | Needed if not downloading | **None** — `.\` resolves to the cache dir |
| Intune timeout (default 60 min) | Download + extract + install can exceed it on slow links | Single local exec |
| Exit-code fidelity | Extra failure surface before the installer runs | Installer's own exit code |

Ship the architecture-matched installer in the package (separate `win-x64` / `win-arm64` `.intunewin` artefacts) so `uninstall` always has a matching binary — the installer refuses a mismatched OS/arch.

#### 3b. Group Policy

**Option 1 — Startup Script (simplest):**

```
Computer Configuration
 └ Policies
    └ Windows Settings
       └ Scripts (Startup/Shutdown)
          └ Startup  →  PowerShell
             Script name : powershell.exe
             Parameters  : -ExecutionPolicy Bypass -NoProfile -File
                           "\\fileserver\netlock$\Install-NetLockAgent.ps1"
                           -PackageUrl "https://vps.example.com/software/NetLockAgent-win-x64.zip"
                           -Sha256 "<HASH>"
```

Runs as **SYSTEM** at boot, before user logon. Host the script on a **read-only share** the `SYSTEM` account can read.

**Option 2 — Group Policy Preferences Scheduled Task (recommended):**

```
Computer Configuration
 └ Preferences
    └ Control Panel Settings
       └ Scheduled Tasks
          └ New → Scheduled Task (At least Windows 7)
             Name        : NetLock Agent Install
             Run as      : NT AUTHORITY\SYSTEM
             Trigger     : At startup
             Action      : powershell.exe
             Arguments   : -ExecutionPolicy Bypass -NoProfile -File
                           "\\fileserver\netlock$\Install-NetLockAgent.ps1"
                           -PackageUrl "..." -Sha256 "..."
             Conditions  : Uncheck "Start only if on AC power"
             Settings    : Allow task to run on demand; run only if user logged on = No
```

The task is idempotent, so a daily repeat trigger is safe if you want self-healing.

#### 3c. Ansible

```yaml
- name: Deploy NetLock agent (idempotent)
  ansible.windows.win_shell:
    script: |
      $ErrorActionPreference = 'Stop'
      & '\\fileserver\netlock$\Install-NetLockAgent.ps1' `
          -PackageUrl 'https://vps.example.com/software/NetLockAgent-win-x64.zip' `
          -Sha256 '<HASH>'
  register: netlock_install
  changed_when: false
```

Add `-SkipConnectionCheck` when the VPS is unreachable at install time.

### Gap 4 — Roadmap

| Phase | Work | Exit criterion |
|-------|------|----------------|
| **0 — Decide** | Confirm with NetLock whether Windows builds can be signed on your tier | One path chosen (B, C, or D) |
| **1 — Ship today** | Console **Copy command**, or Gap 1 script with hash pinning | Agent installs with no SmartScreen page |
| **2 — Harden** | TLS on the VPS (Let's Encrypt); publish SHA256 next to the download; set an auto-authorize end date | No browser warnings; installer no longer a standing secret |
| **3 — Trust** | OV/EV cert if public, or GPO/Intune root trust if managed | Real publisher name in UAC |
| **4 — Operate** | Defender submission for FPs; monitor **Unauthorized Devices** | Zero unexplained pending devices |

### Gap 5 — Quick reference

Flags marked ✅ are confirmed in NetLock RMM documentation. Flags marked ⚠️ are **unverified** — the names appear as `Server_Config` JSON fields, not confirmed CLI switches. Confirm with NetLock before relying on them.

```powershell
# --- Install modes -----------------------------------------------------------
# Silent install using the embedded configuration (default)              ✅
.\NetLock_RMM_Agent_Installer.exe --hidden --no-log

# Fresh install with an external config                                  ✅
.\NetLock_RMM_Agent_Installer.exe clean C:\configs\server_config.json --hidden --no-log

# Repair, preserving the existing server config and device identity      ✅
.\NetLock_RMM_Agent_Installer.exe fix ""

# Uninstall (requires elevation; build must match OS + architecture)     ✅
.\NetLock_RMM_Agent_Installer.exe uninstall --hidden --no-log

# --- Standard Installer: full config on the command line ---------------------
# --server is confirmed. The three GUID switches are NOT confirmed as CLI
# flags - they exist as Server_Config JSON fields. Verify before use.   ⚠️
.\NetLock_RMM_Agent_Installer.exe `
    --server nl-backend.example.com:443 `
    --tenant-guid 6f0f2a4c-1f3e-4a2b-9a1c-0e3f5d7b8c90 `
    --location-guid 2b8d5e17-9c44-4f0a-b6d3-77a1e2c4f501 `
    --package-guid 91c7a0de-3b26-4d58-8f14-5ac9e6b20d73 `
    --hidden --no-log

# --- Switches ----------------------------------------------------------------
--hidden / -h               # hide the console window (Windows only)        ✅
--no-log / --nolog          # delete installer logs after completion        ✅
--temp <dir> / -t <dir>     # custom temporary directory                    ✅
--skip-connection-check     # skip the update/trust reachability gate       ✅

# --- MOTW / signature / service ---------------------------------------------
# Strip MOTW from an extracted tree (run AFTER Expand-Archive)
Get-ChildItem .\NetLockAgent -Recurse -File | Unblock-File

# Inspect a signature
Get-AuthenticodeSignature .\NetLock_RMM_Agent_Installer.exe |
    Format-List Status, SignerCertificate

# Confirm the agent (three services)
Get-Service NetLock_RMM_Agent_Comm, NetLock_RMM_Agent_Remote, NetLock_RMM_Agent_Health |
    Format-Table Name, Status, StartType

# Confirm the registry key (WOW6432Node - must be explicit from 64-bit PS)
Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\NetLock RMM'
```

> **Exit codes:** `0` = success, `1` = failure. Confirmed for elevation failure (`Program.cs` calls `Environment.Exit(1)` when it cannot elevate); the full mapping is **unverified**. Deployment tools should treat non-zero as failure.

---

## 6. Corrections Carried Forward

1. **Do not rename the executable to `adobe_installer.exe`.** `Install-NetLockAgent.ps1` locates the agent and the installer **by name**; a rename can make its "install only if missing" check misfire on every run. Filename obfuscation buys nothing against SmartScreen anyway (see §1.2).
2. **`--skip-connection-check` is the VPS answer, not a certificate.** If the agent cannot reach the update/trust server at install time, that flag installs anyway. TLS on the VPS is still worth doing so the *download* is clean — but it was never the SmartScreen problem.
3. **The "code-signing entitlement" claim from v1.0 is unverified.** The docs confirm macOS signing only. Confirm with NetLock before budgeting around it.

---

## 7. Document Control

| Version | Date | Author | Changes |
|---------|------|--------|---------|
| 1.0 | 2026-12-05 | Infrastructure Security | Initial release |
| 2.0 | 2026-12-05 | Infrastructure Security | Added SmartScreen factor table; corrected signing-entitlement claim; corrected installer CLI surface; added Gaps 1–5 (hardened bootstrap, cert script, GPO/Intune packaging, roadmap, quick reference); expanded key-storage and rotation guidance; documented `$args` pitfall |
| 2.1 | 2026-12-05 | Infrastructure Security | Added Appendix A — DLL sideloading risk assessment (operational fragility, legal/compliance, detection & verification) |
| 2.2 | 2026-12-05 | Infrastructure Security | **Corrected to NetLock docs:** service names are `NetLock_RMM_Agent_Comm/_Remote/_Health` (not `NetLockRMMAgent`); registry key is `HKLM\SOFTWARE\WOW6432Node\NetLock RMM`; documented `--server`/`--tenant-guid`/`--location-guid`/`--package-guid` Standard Installer mode and exit codes. Expanded Gap 2 into full cert-generation + fleet-trust scripts; expanded Gap 3 with Intune Win32 detection/return codes/context and GPO startup-script + GPP scheduled-task specifics. Added `deployment/` production artifacts. |
| 2.3 | 2026-12-05 | Infrastructure Security | **Post-audit corrections:** reverted repair mode to `fix ""` (docs show empty quotes, not a space); marked `--tenant-guid`/`--location-guid`/`--package-guid` **unverified** (JSON fields, not confirmed CLI switches); corrected install/data paths to `C:\Program Files\0x101 Cyber Security\NetLock RMM` and `C:\ProgramData\0x101 Cyber Security\NetLock RMM`; fixed `Detect-NetLockAgent.ps1` to read `WOW6432Node` explicitly and added a ProgramData fallback; gated `-Verb RunAs` on elevation in the bootstrap (installer self-elevates; RunAs throws under SYSTEM); made hash pinning optional alongside signer pinning (console rebuilds invalidate pinned hashes); added §4.5 operational facts. |
| 2.4 | 2026-12-05 | Infrastructure Security | **Audit closure:** replaced download-based Intune uninstall with the local content cache (relative `.\` path, installer shipped in the `.intunewin`); added uninstall trade-off table (network dependency, URL expiry, hardcoded paths, Intune timeout, exit-code fidelity); documented that exit-code and GUID-switch verification can be closed on a stock Windows host via `cmd.exe` / `%ERRORLEVEL%` without `pwsh`. |
| 2.5 | 2026-12-05 | Infrastructure Security | **Precision:** added *handled vs. eliminated* UAC table to Option A (`-Verb RunAs` invokes `consent.exe`; prompt-free only under SYSTEM); reaffirmed Option C/D trust is **managed-endpoints-only** — a private CA shows a publisher name only where the root is trusted, public links still see "Unknown Publisher". |

---

## 8. Appendix A — DLL Sideloading: Technical Risk Assessment

> **Scope.** This appendix assesses the technique in which a **signed, trusted host binary loads an unsigned DLL from its own directory**, inheriting the host's trust. It is included because sideloading is frequently proposed as a way to make an unsigned agent "look signed." For the NetLock agent it is **inapplicable** (§1.4 — single self-contained executable, no load step). The assessment below is the general case, and it is the reason the technique should not be pursued even where it *is* mechanically possible.
>
> **Classification:** MITRE ATT&CK **T1574.001** (Hijack Execution Flow: DLL Search Order Hijacking) · CWE-427 (Uncontrolled Search Path Element) · CWE-426 (Untrusted Search Path).

### A.1 Mechanism

With Safe DLL Search Mode enabled (default since Windows XP SP2), a bare module name resolves in this order:

| # | Location | Notes |
|---|----------|-------|
| 1 | Already-loaded module | — |
| 2 | **KnownDLLs** | `kernel32`, `ntdll`, `user32`, `gdi32`, `advapi32`, `ole32`, `oleaut32`, `ws2_32`, … always from `System32`. **Cannot be sideloaded.** |
| 3 | **Application directory** | ← the sideloading slot |
| 4 | `System32` | |
| 5 | 16-bit system dir | |
| 6 | Windows dir | |
| 7 | Current directory | removed by `SetDllDirectory("")` |
| 8 | `PATH` entries | |

The unsigned DLL placed at step 3 executes inside a process whose image is signed and trusted. Downstream trust decisions (SmartScreen, AppLocker publisher rules, some EDR reputation scoring) key on the **process image**, not on every module — so the unsigned code inherits credibility it did not earn.

### A.2 Operational Fragility

#### A.2.1 Host updates

| Failure mode | Mechanism | Field impact |
|--------------|-----------|--------------|
| **Import removed** | Vendor drops the import in a new build | DLL never loads; feature silently absent |
| **Import renamed / ordinal changed** | New version binds by ordinal or a new name | `ERROR_PROC_NOT_FOUND`; host may fail to start |
| **Search path hardened** | Host adds `SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32)` or `SetDllDirectory` | Application directory removed from the search — sideload stops working with **no error** |
| **Manifest / SxS added** | Vendor ships an embedded manifest pinning versions | Loader resolves from the SxS cache, not your directory |
| **Delay-load → absolute path** | Vendor switches to `LoadLibrary` with a full path | Search order bypassed entirely (see A.4.2) |
| **Cert rotation / revocation** | Host re-signed with a new cert, or old cert revoked | Trust chain breaks; host may refuse to run |
| **Silent auto-update** | Host self-updates in the field | Breakage correlates with **Patch Tuesday**, not with your change |

The decisive property is that **you do not control the host's version in the field**. A technique whose correctness depends on an artefact you cannot pin is not a deployment strategy; it is a scheduled outage.

#### A.2.2 DLL name collisions

| Collision | Consequence |
|-----------|-------------|
| Host directory shared with other software | Your DLL shadows a legitimate one, or is shadowed — either direction breaks something |
| Name matches a real system DLL **not** in KnownDLLs | Subtle, version-dependent breakage |
| Two agents / two tenants on one host | Last writer wins; non-deterministic behaviour |
| Vendor later ships a DLL of the same name | Update overwrites yours, or yours overwrites theirs |
| Same name present in `System32` | Which copy loads depends on patch level → **non-deterministic across the fleet** |
| Bitness / architecture mismatch (x86 host, x64 DLL; x64 host on ARM64 emulation) | `ERROR_BAD_EXE_FORMAT`; load fails |
| Orphaned DLL after uninstall | No clean removal path; residue persists |

Non-determinism is the expensive failure class: a technique that works on 90% of endpoints and fails on 10% generates support load proportional to fleet size, with no reproducible defect to fix.

#### A.2.3 Reliability consequences

- Failures are **unattributable** — they arrive with an OS patch, not with a change you shipped.
- No idempotency: re-running the installer does not converge state.
- No clean uninstall: the DLL is not tracked by any package manager.
- Version matrix: *n* host versions × *m* architectures × *k* patch levels must all be validated.

### A.3 Legal and Compliance Risks

| Domain | Exposure |
|--------|----------|
| **EULA — redistribution** | Most commercial EULAs forbid distributing the binary or its components. Shipping a third-party signed host is **redistribution without a licence**, independent of intent. |
| **EULA — modification / derivative works** | "No modification" and "no derivative works" clauses are commonly breached by wrapping or re-hosting. Internal use is frequently covered too. |
| **Anti-circumvention (DMCA §1201 / equivalent)** | Code-signing enforcement is a technical protection measure. Using a signed host to execute unsigned code is plausibly characterised as **circumvention**, not merely as a deployment choice. |
| **Trademark / false designation of origin** | Borrowing a vendor's signature to display *their* name in a trust prompt implies endorsement. Lanham Act §43(a) and EU/UK passing-off exposure. |
| **Contractual / audit** | MSP agreements, SOC 2, ISO 27001: deliberately abusing a trust boundary is an **audit finding**, not a control. |
| **Cyber insurance** | Misrepresenting the security posture of the deployment can void coverage. |
| **Vendor relationship** | If discovered, it is a breach-of-contract event with the very vendor whose agent you are deploying. |

**The structural point:** the *only* capability sideloading provides is **borrowed reputation**. Every legal exposure above flows from that single fact. The legitimate alternative — your own code-signing certificate (Option C) or managed trust (Option D) — delivers the same user-visible outcome with **none** of this exposure.

### A.4 Detection and Verification

#### A.4.1 Process Monitor protocol

```
Filter → Process Name  is  <host>.exe
Filter → Operation     is  CreateFile
Filter → Path          contains  <suspect>.dll
```

| What to read | Meaning |
|--------------|---------|
| **Path column** | The exact resolved path. `C:\Program Files\Vendor\<dll>` ⇒ app-dir hit. `\Windows\System32\<dll>` ⇒ search fell through. |
| **Result column** | `SUCCESS` vs `NAME NOT FOUND` per candidate — shows the search order walking. |
| **Stack tab** (double-click event → *Stack*) | `LdrpLoadDll` / `LdrLoadDll` ⇒ loader-driven (sideloadable). A caller frame invoking `LoadLibrary` with a literal ⇒ explicit load. |
| **Operation = `Load Image`** | Confirms the module actually mapped, not just probed. |

Corroborating tooling:

```powershell
# Modules actually loaded in the running process
Get-Process <host> | Select-Object -ExpandProperty Modules |
    Where-Object { $_.FileName -like '*<suspect>*' } |
    Format-Table ModuleName, FileName, FileVersion

# Static import table (Dependencies.exe is the maintained Dependency Walker successor)
Dependencies.exe -imports <host>.exe

# Full loader trace
gflags /i <host>.exe +s          # enable loader snaps
#   then reproduce under WinDbg; look for LdrpLoadDll / LdrpResolveDllName
```

#### A.4.2 Why an absolute-path `LoadLibrary` invalidates the attempt

The search order in A.1 is **only consulted when the caller supplies a name without a path**. The loader's contract is:

| Call form | Resolution |
|-----------|------------|
| `LoadLibrary(L"foo.dll")` | Full search order — app dir is step 3 → **sideloadable** |
| `LoadLibrary(L"C:\\Program Files\\Vendor\\foo.dll")` | **Direct open of that path.** No search. App dir never consulted → **not sideloadable** |
| `LoadLibraryEx(L"foo.dll", NULL, LOAD_WITH_ALTERED_SEARCH_PATH)` | Resolves relative to the *DLL's* directory, not the app dir → **not sideloadable** from the host directory |
| `SetDllDirectory(L"")` | Removes the current directory (step 7) — app dir (step 3) unaffected, but PATH-based variants die |
| `SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32)` | Restricts to `System32` only → **app dir removed** |
| `AddDllDirectory(h)` | Adds a directory, but does **not** restore the default search unless combined with `SetDefaultDllDirectories` |
| Module in **KnownDLLs** | Always `System32` → **never sideloadable** |

Therefore, if ProcMon shows a **full absolute path** in the `CreateFile`, or the stack shows the caller passing a literal path, the application has already decided where the DLL comes from. Placing a DLL beside the host changes nothing. The technique is **structurally void** for that import — no amount of file placement, naming, or directory permissions will alter the outcome.

The same conclusion follows from a host that calls `SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32)`: the application directory has been deliberately excluded, and the sideload slot no longer exists.

#### A.4.3 Verification checklist

- [ ] ProcMon: `CreateFile` path is the **application directory**, not `System32`
- [ ] Stack: load originates in `LdrpLoadDll`, **not** a caller-supplied absolute path
- [ ] `Dependencies.exe`: the DLL is a **static or delay-load import** (not `LoadLibrary`-only)
- [ ] Host imports contain **no** `SetDefaultDllDirectories` / `SetDllDirectory` hardening
- [ ] Target DLL is **not** in KnownDLLs
- [ ] `mt.exe -inputresource:<host>.exe;#1` shows no pinning SxS manifest
- [ ] Negative test: rename the DLL away on a clean VM — the host must **fail to start** or lose the feature. If it runs normally, the DLL was never loaded and the "sideload" is illusory.

### A.5 Assessment

| Dimension | Verdict |
|-----------|---------|
| Works on NetLock agent | ❌ No — single-file bundle, no load step (§1.4) |
| Survives host updates | ❌ No — correctness depends on a version you cannot pin |
| Deterministic across a fleet | ❌ No — collision- and patch-level-dependent |
| Clean install / uninstall | ❌ No — untracked residue |
| EULA / redistribution | ❌ High exposure |
| Anti-circumvention | ❌ Plausible exposure |
| Trademark / false attribution | ❌ High exposure |
| Audit / insurance posture | ❌ Adverse finding |
| Detectable | ✅ Trivially — ProcMon, `Dependencies.exe`, loader snaps |
| Legitimate alternative | ✅ Options C / D — same UX, no exposure |

**Conclusion.** Sideloading is operationally fragile, legally exposed, and trivially detectable. Its sole benefit is borrowed trust, which is precisely the thing that creates the liability. For a signed, self-contained agent it is not merely inadvisable — it is mechanically impossible. Use Option C (OV/EV) or Option D (self-signed + managed trust).

---

**End of Document**

> Review by Security Architecture required before production rollout. Certificate private keys must live in an HSM-backed vault. Bootstrap scripts must be signed or delivered via a trusted channel (Intune Win32 app / read-only share).