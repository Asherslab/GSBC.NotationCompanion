#!/bin/zsh
# Regenerates scripts/icon/AppIcon.icns from make-icon.swift.
set -euo pipefail
cd "${0:A:h}"
T=$(mktemp -d); SET=$T/AppIcon.iconset; mkdir -p $SET
swift make-icon.swift $T/icon.png
for s in 16 32 128 256 512; do
  sips -z $s $s $T/icon.png --out $SET/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) $T/icon.png --out $SET/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $SET -o AppIcon.icns
echo "Wrote scripts/icon/AppIcon.icns"
