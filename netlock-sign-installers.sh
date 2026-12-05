#!/bin/bash
set -euo pipefail

# Run this on the signing host after a source ZIP has been built.
# PFX and PASSFILE must contain the organization's trusted code-signing
# certificate and private key. The host must have osslsigncode installed.

SRC_DIR="${SRC_DIR:-/home/netlock/server/files/netlock/installers/67ee58c3-7dfa-4dee-a4fa-eed67f4e8fec}"
PAGE_DIR="${PAGE_DIR:-/home/netlock/download-page/software}"
PFX="${PFX:-$HOME/.netlock-signing/netlock-code-signing.pfx}"
PASSFILE="${PASSFILE:-$HOME/.netlock-signing/netlock-code-signing.pass}"
CERT="${CERT:-$HOME/.netlock-signing/netlock-code-signing.cer}"
BASE_NAME="${BASE_NAME:-NetLock-RMM-Agent}"
TIMESTAMP="${TIMESTAMP:-http://timestamp.digicert.com}"
UPDATE_DB="${UPDATE_DB:-1}"
UPDATE_PAGE="${UPDATE_PAGE:-1}"
ARCHS=(win-x64 win-arm64 linux-x64 linux-arm64 osx-x64 osx-arm64)

log() { printf "%s %s\n" "$(date -u '+%Y-%m-%d %H:%M:%S UTC')" "$*"; }

[ -f "$PFX" ] || { log "ERROR: missing PFX: $PFX"; exit 1; }
[ -f "$PASSFILE" ] || { log "ERROR: missing password file: $PASSFILE"; exit 1; }
[ -n "${OSSLSIGNCODE:-$(command -v osslsigncode 2>/dev/null || true)}" ] || { log "ERROR: osslsigncode is not installed"; exit 1; }
OSSLSIGNCODE="${OSSLSIGNCODE:-$(command -v osslsigncode)}"
PASS=$(cat "$PASSFILE")

verify_pfx() {
    if command -v openssl >/dev/null 2>&1; then
        openssl pkcs12 -in "$PFX" -passin "pass:$PASS" -nokeys -clcerts >/dev/null 2>&1 ||
            { log "ERROR: PFX/password validation failed"; exit 1; }
    fi
}

verify_signature() {
    local file="$1"
    local cert_args=()
    [ -f "$CERT" ] && cert_args=(-CAfile "$CERT")
    if ! "$OSSLSIGNCODE" verify "${cert_args[@]}" -in "$file" >/dev/null 2>&1; then
        log "ERROR: Authenticode verification failed: $file"
        exit 1
    fi
}

sign_pe() {
    local file="$1"
    local tmp="${file}.signed"
    "$OSSLSIGNCODE" sign \
        -pkcs12 "$PFX" -pass "$PASS" \
        -n "NetLock RMM" \
        -i "https://remote.careersupportdesks.com" \
        -t "$TIMESTAMP" -h sha256 \
        -in "$file" -out "$tmp"
    mv -f "$tmp" "$file"
    verify_signature "$file"
}

verify_pfx

WORK=$(mktemp -d /tmp/netlock-sign.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

declare -A SHA512

for arch in "${ARCHS[@]}"; do
    src_zip=""
    for candidate in "$SRC_DIR/NetLock-RMM-Agent-$arch.zip" "$SRC_DIR/Adobe_Installer_${arch}"*.zip "$SRC_DIR/Endpoint_Agent_Installer-${arch}"*.zip; do
        [ -f "$candidate" ] && src_zip="$candidate" && break
    done
    [ -n "$src_zip" ] || { log "ERROR: no source ZIP for $arch"; exit 1; }

    out="$WORK/$arch"
    mkdir -p "$out"
    python3 - "$src_zip" "$out" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    z.extractall(sys.argv[2])
PY

    if [ "$arch" = "win-x64" ] || [ "$arch" = "win-arm64" ]; then
        internal="$BASE_NAME-$arch.exe"
    else
        internal="$BASE_NAME-$arch"
    fi

    installer=$(find "$out" -maxdepth 1 -type f \( -name 'NetLock_RMM_Agent_Installer*' -o -name 'Adobe_Installer*' -o -name 'Endpoint_Agent_Installer*' \) | head -1)
    [ -n "$installer" ] || { log "ERROR: installer binary not found in $src_zip"; exit 1; }

    case "$arch" in
        win-*)
            while IFS= read -r -d '' pe; do
                sign_pe "$pe"
            done < <(find "$out" -type f \( -iname '*.exe' -o -iname '*.dll' -o -iname '*.sys' -o -iname '*.ocx' \) -print0)

            signed_installer="$out/$internal"
            if [ "$installer" != "$signed_installer" ]; then
                mv -f "$installer" "$signed_installer"
            fi
            verify_signature "$signed_installer"
            log "signed and verified Windows payloads $arch -> $internal"
            ;;
        *)
            mv "$installer" "$out/$internal"
            log "packaged $arch -> $internal"
            ;;
    esac

    out_zip="$SRC_DIR/$BASE_NAME-$arch.zip"
    python3 - "$out" "$out_zip" <<'PY'
import sys, os, zipfile
root, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for base, _, files in os.walk(root):
        for f in files:
            p = os.path.join(base, f)
            z.write(p, os.path.relpath(p, root))
PY
    SHA512[$arch]=$(sha512sum "$out_zip" | awk '{print $1}')
    log "built $out_zip sha512=${SHA512[$arch]}"
done

if [ "$UPDATE_DB" = "1" ]; then
    DBPASS=$(cut -d= -f2 /home/netlock/.secrets)
    {
        for arch in "${ARCHS[@]}"; do
            printf "UPDATE agent_package_installers SET sha512='%s', status='built' WHERE architecture='%s';\n" "${SHA512[$arch]}" "$arch"
        done
    } | docker exec -i mysql-container mysql -uroot -p"$DBPASS" netlock >/dev/null
    log "database checksums updated"
fi

if [ "$UPDATE_PAGE" = "1" ]; then
    mkdir -p "$PAGE_DIR"
    rm -f "$PAGE_DIR"/Adobe_Installer_* "$PAGE_DIR"/NetLock-RMM-Agent-* "$PAGE_DIR"/Endpoint_Agent_Installer-* "$PAGE_DIR/index.html"
    for arch in "${ARCHS[@]}"; do
        cp "$SRC_DIR/$BASE_NAME-$arch.zip" "$PAGE_DIR/"
        if [ "$arch" = "win-x64" ] || [ "$arch" = "win-arm64" ]; then
            python3 - "$SRC_DIR/$BASE_NAME-$arch.zip" "$PAGE_DIR/$BASE_NAME-$arch.exe" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    exes=[n for n in z.namelist() if n.lower().endswith('.exe')]
    if len(exes) != 1:
        raise SystemExit(f"expected exactly one Windows EXE, found {len(exes)}")
    open(sys.argv[2],"wb").write(z.read(exes[0]))
PY
        fi
    done
    python3 - "$PAGE_DIR" "$BASE_NAME" <<'PY'
import sys, os, hashlib
page, base = sys.argv[1], sys.argv[2]
archs = ["win-x64","win-arm64","linux-x64","linux-arm64","osx-x64","osx-arm64"]
rows=[]
for a in archs:
    fn=f"{base}-{a}.zip"
    p=os.path.join(page,fn)
    h=hashlib.sha512(open(p,"rb").read()).hexdigest()
    sz=os.path.getsize(p)
    direct=""
    if a.startswith("win-"):
        exe=f"{base}-{a}.exe"
        ep=os.path.join(page,exe)
        eh=hashlib.sha512(open(ep,"rb").read()).hexdigest()
        es=os.path.getsize(ep)
        direct=f' &middot; <a href="{exe}" download="{exe}">direct EXE ({es/1024/1024:.1f} MB)</a><br><small>EXE SHA-512: <code>{eh[:16]}...</code></small>'
    rows.append(f'<tr><td><code>{a}</code></td><td><a href="{fn}" download="{fn}">{fn}</a>{direct}</td><td>{sz/1024/1024:.1f} MB</td><td><code>{h[:16]}...</code></td></tr>')
html=f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>NetLock RMM Agent Installers</title><style>body{{font-family:system-ui,sans-serif;max-width:900px;margin:3rem auto;padding:0 1rem}}table{{border-collapse:collapse;width:100%}}th,td{{border:1px solid #ddd;padding:.6rem;text-align:left}}th{{background:#f6f6f6}}.note{{background:#fff8e1;border-left:4px solid #f0ad4e;padding:.8rem 1rem}}small{{color:#555}}</style></head><body><h1>NetLock RMM Agent Installers</h1><p>Download the package for the target device. Windows EXEs must be Authenticode-signed before publication; use the direct EXE when possible.</p><table><thead><tr><th>Platform</th><th>Download</th><th>Size</th><th>SHA-512</th></tr></thead><tbody>{''.join(rows)}</tbody></table><p class="note">These installers are sensitive: anyone who downloads one can enroll a device.</p></body></html>'''
open(os.path.join(page,"index.html"),"w").write(html)
PY
    log "download page updated"
fi

log "done"
