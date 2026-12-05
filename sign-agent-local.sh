#!/usr/bin/env bash
# Local signing script for NetLock RMM Agent using DigiCert KeyLocker
# Requires: DigiCert KeyLocker KSP installed, cert synced via `smctl windows certsync`
# Usage: ./sign-agent-local.sh <path-to-NetLockAgent.exe> [version]

set -euo pipefail

FINGERPRINT="${DIGICERT_KEYLOCKER_CERTIFICATE_FINGERPRINT:-}"
DESCRIPTION="NetLock RMM Agent"
URL="https://netlock.example.com"
TIMESTAMP_URL="http://timestamp.digicert.com"

if [[ -z "$FINGERPRINT" ]]; then
    echo "Error: DIGICERT_KEYLOCKER_CERTIFICATE_FINGERPRINT not set"
    exit 1
fi

if [[ $# -lt 1 ]]; then
    echo "Usage: $0 <path-to-exe> [version]"
    exit 1
fi

EXE_PATH="$1"
VERSION="${2:-}"

if [[ ! -f "$EXE_PATH" ]]; then
    echo "Error: File not found: $EXE_PATH"
    exit 1
fi

echo "Signing $EXE_PATH..."
signtool.exe sign /v /sha1 "$FINGERPRINT" \
    /tr "$TIMESTAMP_URL" /td SHA256 /fd SHA256 \
    /d "$DESCRIPTION" /du "$URL" \
    "$EXE_PATH"

echo "Verifying signature..."
signtool.exe verify /v /pa "$EXE_PATH"

echo "Done."