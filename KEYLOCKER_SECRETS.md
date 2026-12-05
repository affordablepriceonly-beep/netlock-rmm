# GitHub Secrets Required for DigiCert KeyLocker Code Signing

Add these to **Settings → Secrets and variables → Actions → Repository secrets**:

| Secret Name | Description | Example |
|-------------|-------------|---------|
| `DIGICERT_KEYLOCKER_CERTIFICATE` | Base64-encoded PKCS#12 (.p12) certificate from DigiCert KeyLocker | `base64 -w0 certificate.p12` |
| `DIGICERT_KEYLOCKER_PASSWORD` | Password for the PKCS#12 certificate | `your-strong-password` |
| `DIGICERT_KEYLOCKER_HOST_URL` | KeyLocker Signing Manager host URL | `https://your-org.one.digicert.com/signingmanager` |
| `DIGICERT_API_KEY` | DigiCert API key for downloading KSP tools | `api-key-from-digicert-portal` |
| `DIGICERT_KEYLOCKER_CERTIFICATE_FINGERPRINT` | SHA-1 thumbprint of the code signing cert (no spaces) | `A1B2C3D4E5F6789012345678901234567890ABCD` |

## How to Get These Values

### 1. Purchase EV Code Signing + KeyLocker
- Buy from DigiCert (or reseller): "EV Code Signing Certificate with KeyLocker"
- Complete organization validation (EV requires legal/physical verification)

### 2. Configure KeyLocker in DigiCert Portal
- Log into DigiCert CertCentral
- Navigate to **KeyLocker** → **Create Key**
- Select **Code Signing** key type
- Generate CSR or let DigiCert generate key pair
- Complete EV validation

### 3. Download Certificate (.p12)
- In KeyLocker: **Certificates** → Download PKCS#12
- Note the password you set

### 4. Get Certificate Fingerprint
```bash
openssl pkcs12 -in certificate.p12 -nodes -passin pass:YOUR_PASSWORD | openssl x509 -noout -fingerprint -sha1
# Output: SHA1 Fingerprint=A1:B2:C3:D4:E5:F6:78:90:12:34:56:78:90:12:34:56:78:90:12:34
# Remove colons: A1B2C3D4E5F67890123456789012345678901234
```

### 5. Get API Key & Host URL
- **Host URL**: `https://<your-org>.one.digicert.com/signingmanager`
- **API Key**: CertCentral → **Automation** → **API Keys** → Create Key

### 6. Encode Certificate
```bash
base64 -w0 certificate.p12 | tr -d '\n'
# Paste output as DIGICERT_KEYLOCKER_CERTIFICATE secret
```

## Local Testing

```bash
# Install KeyLocker KSP on Windows
# Download from: https://one.digicert.com/signingmanager/api-ui/v1/releases/Keylockertools-windows-x64.msi/download

# Sync certificates
smctl windows certsync

# Sign manually
export DIGICERT_KEYLOCKER_CERTIFICATE_FINGERPRINT="A1B2C3D4E5F67890123456789012345678901234"
./sign-agent-local.sh ./NetLockAgent.exe 1.0.0
```

## Workflow Usage

### Automatic on Release
```yaml
# Triggers on: GitHub Release published
# Builds → Signs → Uploads to release assets
```

### Manual Dispatch
```yaml
# GitHub Actions → "Build & Sign NetLock RMM Agent" → Run workflow
# Input: version (e.g., "1.2.3"), sign: true
```

## Verification

After signing, verify on Windows:
```powershell
Get-AuthenticodeSignature .\NetLockAgent.exe | Format-List
# Should show: Status = Valid, SignerCertificate.Subject = "CN=Your Org, O=Your Org, L=City, S=State, C=US"
```