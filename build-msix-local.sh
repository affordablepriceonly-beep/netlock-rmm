#!/usr/bin/env bash
# Local MSIX build script for NetLock RMM Agent
# Requires: Windows 10/11 SDK, MSIX Packaging Tool, or Visual Studio with MSIX Packaging workload

set -euo pipefail

VERSION="${1:-1.0.0}"
PLATFORM="${2:-x64}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MSIX_DIR="$SCRIPT_DIR/msix-package"
ARTIFACTS_DIR="$MSIX_DIR/artifacts"

mkdir -p "$ARTIFACTS_DIR"

echo "Building MSIX for NetLock RMM Agent v$VERSION ($PLATFORM)"

# Check if makeappx is available (Windows SDK)
MAKEAPPX="$(find /mnt/c/Program\ Files/Windows\ Kits/10/bin -name makeappx.exe 2>/dev/null | head -1 | sed 's|/mnt/c|C:|')"

if [[ -z "$MAKEAPPX" ]]; then
    echo "Error: makeappx.exe not found. Install Windows 10 SDK."
    exit 1
fi

echo "Using makeappx: $MAKEAPPX"

# Prepare package layout
LAYOUT_DIR="$MSIX_DIR/layout"
rm -rf "$LAYOUT_DIR"
mkdir -p "$LAYOUT_DIR/Assets"

# Copy files
cp "$MSIX_DIR/PackageFiles/AppxManifest.xml" "$LAYOUT_DIR/"
cp "$MSIX_DIR/PackageFiles/NetLockAgent.exe" "$LAYOUT_DIR/"

# Copy assets
cp "$MSIX_DIR/Assets/"*.png "$LAYOUT_DIR/Assets/"

# Update version in manifest
sed -i "s|Version=\"1.0.0.0\"|Version=\"$VERSION.0\"|" "$LAYOUT_DIR/AppxManifest.xml"

# Build MSIX
MSIX_NAME="NetLockAgent_${VERSION}_${PLATFORM}.msix"
"$MAKEAPPX" pack /d "$LAYOUT_DIR" /p "$ARTIFACTS_DIR/$MSIX_NAME" /l

echo "MSIX created: $ARTIFACTS_DIR/$MSIX_NAME"

# Verify
if [[ -f "$ARTIFACTS_DIR/$MSIX_NAME" ]]; then
    echo "Success! Package size: $(du -h "$ARTIFACTS_DIR/$MSIX_NAME" | cut -f1)"
    echo ""
    echo "To install locally:"
    echo "  Add-AppxPackage -Path \"$ARTIFACTS_DIR/$MSIX_NAME\""
    echo ""
    echo "To submit to Microsoft Store:"
    echo "  1. Create app in Partner Center: https://partner.microsoft.com"
    echo "  2. Reserve name 'NetLock RMM Agent'"
    echo "  3. Upload $MSIX_NAME"
else
    echo "Error: MSIX not created"
    exit 1
fi