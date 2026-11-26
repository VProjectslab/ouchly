#!/bin/bash
# Builds Ouchly.app from the Swift package, without an Xcode project.
# Run on your Mac:  bash build.sh        — build
#                   bash build.sh run    — build and launch
set -euo pipefail
cd "$(dirname "$0")"

APP=Ouchly
DIST="dist/$APP.app"

# The toolchain must point at full Xcode, not the Command Line Tools:
# CLT has no SwiftUI. Check and say what to do, instead of a cryptic error.
# Exception: an explicit SDKROOT. Newer CLT SDKs (27+) ship SwiftUI but not
# its macro plugin, so @State fails; an older SDK from the same CLT
# (e.g. SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk)
# builds fine without Xcode.
if [ -z "${SDKROOT:-}" ] && ! xcrun --find swiftc 2>/dev/null | grep -q "Xcode.app"; then
    echo "⚠️  Command Line Tools are active instead of Xcode. Run this once:"
    echo "    sudo xcode-select -s /Applications/Xcode.app"
    echo "    (or build against an older CLT SDK: SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk bash build.sh)"
    exit 1
fi

echo "→ swift build -c release"
swift build -c release 2>&1 | tail -5

echo "→ assembling $DIST"
rm -rf "$DIST"
mkdir -p "$DIST/Contents/MacOS" "$DIST/Contents/Resources"
cp ".build/release/$APP" "$DIST/Contents/MacOS/$APP"
cp ".build/release/OuchlySensord" "$DIST/Contents/MacOS/ouchly-sensord"
cp Resources/Info.plist "$DIST/Contents/Info.plist"
cp Resources/AppIcon.icns "$DIST/Contents/Resources/AppIcon.icns"
# Sounds go inside the bundle if they are present
if [ -d Resources/Sprites ] && [ -f Resources/Sprites/cat.png ]; then
    cp -R Resources/Sprites "$DIST/Contents/Resources/Sprites"
else
    echo "  ! Cat sprites not found — the Pet tab will show a placeholder."
    echo "    Download for free (pay-what-you-want, 0 is fine): https://elthen.itch.io/2d-pixel-art-cat-sprites"
    echo "    and save the file as Resources/Sprites/cat.png"
    echo "    It is not in the repository: the author's licence forbids redistribution."
fi
if [ -d Resources/Sounds ] && [ -n "$(ls -A Resources/Sounds 2>/dev/null)" ]; then
    cp -R Resources/Sounds "$DIST/Contents/Resources/Sounds"
fi
# The slap setup scripts ride inside the app, so the "Enable slaps" button
# works for someone who only has Ouchly.app and never saw this repository.
cp install_slaps.sh uninstall_slaps.sh "$DIST/Contents/Resources/"

# Ad-hoc signature: without one, macOS on Apple Silicon refuses to run the
# binary at all. This is a local signature for your own machine, not notarisation.
#
# --options runtime (hardened runtime) is not decoration. Without it any
# process running as the same user can inject a library into Ouchly via
# DYLD_INSERT_LIBRARIES and inherit our microphone access without asking the
# person anything. With it, library validation is on: foreign code will not
# load into our process.
#
# --deep is no longer used: Apple calls it an emergency repair tool, and it
# re-signs nested binaries blindly. We sign them ourselves, inside out —
# helper first, then the main binary, then the bundle.
# The helper is signed WITHOUT the microphone entitlement: it runs as root and
# has no business holding a capability it never uses (it links neither
# AVFoundation nor CoreAudio). Least privilege matters most for the most
# privileged piece.
codesign --force --options runtime --sign - "$DIST/Contents/MacOS/ouchly-sensord"

SIGN=(codesign --force --options runtime --entitlements Resources/Ouchly.entitlements --sign -)
"${SIGN[@]}" "$DIST/Contents/MacOS/$APP"
"${SIGN[@]}" "$DIST"

# The signature must be valid: a broken one means the app will not launch at
# all, and finding that out on someone else's machine is the worst case.
codesign --verify --strict "$DIST" || { echo "✗ signature failed verification"; exit 1; }

echo "✓ done: $DIST"
if [ "${1:-}" = "run" ]; then
    # open will not start a second copy while the old one is running — quit first
    osascript -e 'quit app "Ouchly"' 2>/dev/null || true
    sleep 0.5
    open "$DIST"
fi
