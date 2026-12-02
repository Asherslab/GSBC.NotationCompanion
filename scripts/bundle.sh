#!/bin/zsh
# Builds NotationCompanion.app in ./dist (release).
#
# Signing: ad-hoc by default (runs on this Mac only). For another Mac, sign with GSBC's Developer ID and
# notarize: scripts/release.sh, or set SIGN_IDENTITY="Developer ID Application: ... (YNT9A4LGVA)".
# ARCHS="arm64 x86_64" builds a universal app (Intel ProPresenter machines); default is this Mac's arch.
#
# The NDI runtime is bundled inside the app, as NDI's licence asks. It's taken from, in order:
#   $LIBNDI, the NDI SDK for Apple, ~/Documents/Git/GSBC.YoloPTZ/GSBC.YoloPTZ.CLI/libndi.dylib.
set -euo pipefail
cd "${0:A:h}/.."

ARCH_FLAGS=()
for a in ${=ARCHS:-}; do ARCH_FLAGS+=(--arch "$a"); done
swift build -c release --product NotationCompanion "${ARCH_FLAGS[@]}"
BIN=$(swift build -c release --show-bin-path "${ARCH_FLAGS[@]}")
APP=dist/NotationCompanion.app
VERSION=${VERSION:-0.1.0}

find_libndi() {
  for p in "${LIBNDI:-}" "/Library/NDI SDK for Apple/lib/macOS/libndi.dylib" \
           "$HOME/Documents/Git/GSBC.YoloPTZ/GSBC.YoloPTZ.CLI/libndi.dylib"; do
    [[ -n "$p" && -f "$p" ]] && { echo "$p"; return; }
  done
  return 1
}

# Rebuild the bundle contents from scratch in a temp folder, then swap it in.
STAGE=$(mktemp -d)/NotationCompanion.app
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources" "$STAGE/Contents/Frameworks"
cp "$BIN/NotationCompanion" "$STAGE/Contents/MacOS/"
cp -R "$BIN/VerovioToolkit_VerovioToolkit.bundle" "$STAGE/Contents/Resources/"
V="$STAGE/Contents/Resources/VerovioToolkit_VerovioToolkit.bundle"
[[ -d "$V/data" || -d "$V/Contents/Resources/data" ]] || { echo "error: Verovio's data folder is missing from $V" >&2; exit 1; }
cp scripts/icon/AppIcon.icns "$STAGE/Contents/Resources/"   # regenerate with scripts/icon/build-icns.sh

if NDI=$(find_libndi); then
  cp "$NDI" "$STAGE/Contents/Frameworks/libndi.dylib"
  echo "Bundled NDI runtime from: $NDI"
else
  echo "warning: no libndi.dylib found; NDI output will be unavailable" >&2
fi

if [[ -d vendor/Syphon.framework ]]; then
  cp -R vendor/Syphon.framework "$STAGE/Contents/Frameworks/"
  echo "Bundled Syphon.framework"
else
  echo "note: vendor/Syphon.framework missing (scripts/build-syphon.sh); Syphon output will be unavailable" >&2
fi

cat > "$STAGE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Notation Companion</string>
  <key>CFBundleDisplayName</key><string>Notation Companion</string>
  <key>CFBundleIdentifier</key><string>au.org.gsbc.notationcompanion</string>
  <key>CFBundleExecutable</key><string>NotationCompanion</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSLocalNetworkUsageDescription</key>
  <string>Notation Companion follows ProPresenter over the network and sends sheet music as an NDI video source.</string>
  <key>NSBonjourServices</key><array><string>_ndi._tcp</string></array>
</dict></plist>
PLIST

# Sign inside-out (no --deep): bundled libraries first, then the app. With a real identity, use the
# hardened runtime and a secure timestamp, as notarization requires. Re-signing libndi and Syphon with our
# team keeps library validation happy without disabling it.
IDENTITY=${SIGN_IDENTITY:--}
SIGN_FLAGS=(--force --sign "$IDENTITY")
[[ "$IDENTITY" != "-" ]] && SIGN_FLAGS+=(--options runtime --timestamp)
for lib in "$STAGE"/Contents/Frameworks/*.dylib(N) "$STAGE"/Contents/Frameworks/*.framework(N); do
  codesign "${SIGN_FLAGS[@]}" "$lib"
done
codesign "${SIGN_FLAGS[@]}" "$STAGE"
codesign --verify --strict --deep "$STAGE"
echo "Signed with: $([[ $IDENTITY == - ]] && echo ad-hoc || echo $IDENTITY)"
mkdir -p dist
if [[ -d "$APP" ]]; then mv "$APP" "dist/.old-$(date +%s).app"; fi
mv "$STAGE" "$APP"
echo "Built $APP"
