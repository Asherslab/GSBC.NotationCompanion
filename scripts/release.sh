#!/bin/zsh
# Builds a universal, Developer ID–signed, notarized and stapled NotationCompanion.app, zipped for copying
# to another Mac (the ProPresenter machine).
#
# One-time setup on this Mac:
#   1. A "Developer ID Application" certificate for GSBC (team YNT9A4LGVA) in the login keychain
#      (Xcode › Settings › Accounts › GSBC › Manage Certificates › + › Developer ID Application).
#   2. Notary credentials, either:
#      - an App Store Connect API key: ASC_KEY_PATH (the .p8), ASC_KEY_ID, ASC_ISSUER_ID (CI uses this), or
#      - xcrun notarytool store-credentials gsbc-notary --apple-id <id> --team-id YNT9A4LGVA
#        (password: an app-specific password from account.apple.com).
set -euo pipefail
cd "${0:A:h}/.."
TEAM=YNT9A4LGVA
PROFILE=${NOTARY_PROFILE:-gsbc-notary}
IDENTITY=$(security find-identity -v -p codesigning | grep -o "\"Developer ID Application: [^\"]*($TEAM)\"" | head -1 | tr -d '"') || true
[[ -n "$IDENTITY" ]] || { echo "No 'Developer ID Application' certificate for team $TEAM in the keychain (see setup above)." >&2; exit 1; }

export VERSION=${VERSION:-0.1.0}
ARCHS=${ARCHS:-"arm64 x86_64"} SIGN_IDENTITY="$IDENTITY" ./scripts/bundle.sh

ZIP=dist/NotationCompanion-$VERSION.zip
rm -f "$ZIP"
ditto -c -k --keepParent dist/NotationCompanion.app "$ZIP"
if [[ -n "${ASC_KEY_PATH:-}" ]]; then
  NOTARY_AUTH=(--key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
else
  NOTARY_AUTH=(--keychain-profile "$PROFILE")
fi
xcrun notarytool submit "$ZIP" "${NOTARY_AUTH[@]}" --wait --timeout "${NOTARY_TIMEOUT:-3h}"   # a team's first submissions can take hours
xcrun stapler staple dist/NotationCompanion.app
rm -f "$ZIP"
ditto -c -k --keepParent dist/NotationCompanion.app "$ZIP"   # re-zip with the ticket stapled
spctl --assess --type execute --verbose dist/NotationCompanion.app
echo "Ready: $ZIP"
