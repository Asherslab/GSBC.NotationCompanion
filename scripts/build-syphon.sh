#!/bin/zsh
# Builds Syphon.framework (with SyphonMetalServer) from source into ./vendor.
# Syphon's last tagged SDK (5, 2019) predates its Metal classes, so this pins a commit on main.
set -euo pipefail
cd "${0:A:h}/.."
COMMIT=f4761677a45b8034a3c2069ec0f3d2553da81fba   # Syphon-Framework main, 2026-09-21
SRC=.build/syphon-src
if [[ ! -d $SRC/.git ]]; then
  git clone --quiet https://github.com/Syphon/Syphon-Framework.git $SRC
fi
git -C $SRC fetch --quiet origin $COMMIT
git -C $SRC checkout --quiet $COMMIT
xcodebuild -quiet -project $SRC/Syphon.xcodeproj -scheme Syphon -configuration Release \
  -derivedDataPath .build/syphon-dd CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO build
mkdir -p vendor
BUILT=$(find .build/syphon-dd/Build/Products/Release -maxdepth 1 -name Syphon.framework | head -1)
[[ -n "$BUILT" ]] || { echo "Syphon.framework not found after build" >&2; exit 1; }
if [[ -d vendor/Syphon.framework ]]; then mv vendor/Syphon.framework "vendor/.old-Syphon-$(date +%s).framework"; fi
cp -R "$BUILT" vendor/
echo "Built vendor/Syphon.framework ($COMMIT)"
