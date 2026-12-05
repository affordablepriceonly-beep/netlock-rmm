# NetLock RMM Agent - Microsoft Store (MSIX) Deployment

## Overview

Package the NetLock RMM Agent as an **MSIX** and publish to the **Microsoft Store**.
- **Free** (no certificate purchase needed)
- **Microsoft re-signs** the package → users see "Microsoft Corporation" or your verified publisher name
- **No SmartScreen warnings** ever
- **UAC shows "Verified Publisher"** automatically

---

## Prerequisites

1. **Microsoft Partner Center account** (free)
   - Register at: https://partner.microsoft.com/dashboard
   - One-time $19 dev account fee (waived for some regions/programs)

2. **Windows 10 SDK** (for `makeappx.exe`)
   - Download: https://developer.microsoft.com/windows/downloads/windows-sdk/

3. **Reserved app name** in Partner Center
   - Reserve "NetLock RMM Agent" (or similar)

---

## Local Build (Windows)

```powershell
# Clone repo, navigate to root
cd msix-package

# Build x64
.\build-msix.ps1 -Version "1.0.0" -Platform "x64"

# Build arm64
.\build-msix.ps1 -Version "1.0.0" -Platform "arm64"
```

Output: `msix-package/artifacts/NetLockAgent_1.0.0_x64.msix`

---

## Test Install Locally

```powershell
# Install (requires admin for system-wide, or user for per-user)
Add-AppxPackage -Path "msix-package\artifacts\NetLockAgent_1.0.0_x64.msix"

# Verify
Get-AppxPackage -Name "NetLockRMM.Agent"

# Uninstall
Remove-AppxPackage -Package "NetLockRMM.Agent_1.0.0.0_x64__<publisher>"
```

---

## Microsoft Store Submission

### 1. Create Submission in Partner Center

1. Go to: https://partner.microsoft.com/dashboard
2. **New product** → **Windows app** → **MSIX**
3. Reserve name: `NetLock RMM Agent`
4. Fill in:
   - **Category**: Developer tools / Utilities
   - **Description**: Remote Monitoring and Management Agent for NetLock RMM
   - **Screenshots**: Add agent UI screenshots
   - **Privacy policy**: Required (host on your domain)

### 2. Upload MSIX

1. **Packages** → **Upload** → Select `NetLockAgent_1.0.0_x64.msix` (and arm64)
2. Microsoft **automatically re-signs** with Store certificate
3. **No code signing certificate needed** from you

### 3. Certification

- Microsoft tests: malware scan, policy compliance, functionality
- Typically 24-48 hours
- If rejected: fix issues, re-upload

### 4. Publish

- **Submit for release** → goes live in Store
- Users install via: `ms-windows-store://pdp/?ProductId=<your-product-id>`
- Or direct link: `https://apps.microsoft.com/store/detail/<product-id>`

---

## GitHub Actions Automation

### Required Secrets (Settings → Secrets → Actions)

| Secret | Description |
|--------|-------------|
| `MS_STORE_CLIENT_ID` | Entra App Registration Client ID |
| `MS_STORE_CLIENT_SECRET` | Entra App Registration Client Secret |
| `MS_STORE_TENANT_ID` | Azure AD Tenant ID |
| `MS_STORE_PRODUCT_ID` | Product ID from Partner Center |

### Entra App Registration Setup

1. Azure Portal → **App registrations** → **New registration**
2. Name: `NetLock MSIX Publisher`
3. **Certificates & secrets** → **New client secret** → copy value
4. **API permissions** → **Add permission** → **Microsoft Store** → **Application** → `SubmitPackage`
5. **Grant admin consent**
6. Partner Center → **Account settings** → **User management** → **Add user** → Enter App ID → Role: **Developer**

### Trigger Build & Submit

```bash
# Manual dispatch
gh workflow run msix-store.yml -f version=1.0.0 -f submit=true

# Or auto on release
gh release create v1.0.0 --generate-notes
```

---

## MSIX Package Details

| Property | Value |
|----------|-------|
| **Package Name** | `NetLockRMM.Agent` |
| **Publisher** | `CN=NetLock RMM` (overwritten by Store) |
| **Executable** | `NetLockAgent.exe` (full trust) |
| **Capabilities** | `runFullTrust`, `internetClient`, `systemManagement`, `localSystemServices` |
| **Auto-start** | Registered via `windows.startupTask` |
| **Architectures** | x64, arm64 (separate MSIX files) |

---

## Advantages Over EXE/MSI

| Aspect | EXE/MSI (Self-signed) | MSIX (Store) |
|--------|----------------------|--------------|
| **SmartScreen** | ❌ "Windows protected your PC" | ✅ Never shows |
| **UAC** | ❌ "Unknown Publisher" | ✅ "Verified Publisher" |
| **Certificate Cost** | $200-600/yr + HSM | **Free** |
| **Auto-updates** | Manual/Complex | ✅ Store handles |
| **Uninstall** | Registry/Files cleanup | ✅ Clean removal |
| **Tamper Protection** | ❌ Can be modified | ✅ Signed by Microsoft |
| **Enterprise Deployment** | GPO/Intune/Script | ✅ Intune/Store for Business |

---

## Troubleshooting

### "Package validation failed"
- Check `AppxManifest.xml` syntax
- Ensure all referenced assets exist
- Verify capabilities match actual needs

### "Signature invalid" on local test
- Local MSIX is **unsigned** (Store signs it)
- For local testing: `Add-AppxPackage -Path ...` works without cert
- For sideloading to other machines: need to sign with self-signed cert + install cert in Trusted Roots

### "runFullTrust requires approval"
- Microsoft Store **approves** `runFullTrust` for legitimate utilities
- If rejected: explain RMM use case in submission notes
- Alternative: Split into UI (store app) + Service (separate installer)

### Arm64 build fails
- Ensure `NetLockAgent-arm64.exe` exists in `PackageFiles/`
- Build agent for arm64: `dotnet publish -r win-arm64`

---

## Timeline

| Step | Duration |
|------|----------|
| Partner Center registration | 1 day |
| App name reservation | Instant |
| MSIX build | 5 min |
| Store certification | 1-2 days |
| **Total** | **~3 days** |

---

## Next Steps

1. ✅ MSIX package structure created
2. 🔲 Register Partner Center account
3. 🔲 Reserve "NetLock RMM Agent" name
4. 🔲 Build and test MSIX locally
5. 🔲 Submit to Store
6. 🔲 Update download page with Store link
7. 🔲 Configure GitHub Actions secrets for automation