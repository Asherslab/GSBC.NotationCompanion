#!/bin/zsh
# Creates GSBC's "Developer ID Application" certificate, puts it (with its private key) in the login keychain,
# and stores it as the GitHub secrets the release workflow uses.
#
#   ASC_KEY_PATH=~/.appstoreconnect/private_keys/AuthKey_XXXX.p8 ASC_KEY_ID=XXXX ASC_ISSUER_ID=... \
#     scripts/signing/create-developer-id.sh
#
# The certificate comes from the App Store Connect API. If Apple refuses it there (Developer ID certificates
# can be limited to the Account Holder), the script leaves a CSR to upload at developer.apple.com and finishes with:
#     scripts/signing/create-developer-id.sh --import ~/Downloads/developerID_application.cer
set -euo pipefail
cd "${0:A:h}/../.."
REPO=${REPO:-Asherslab/GSBC.NotationCompanion}
WORK=${WORK:-$HOME/.gsbc-signing}          # private key and CSR live here, outside the repo
mkdir -p "$WORK"; chmod 700 "$WORK"
KEY=$WORK/developer-id.key; CSR=$WORK/developer-id.csr; CER=$WORK/developer-id.cer

finish() {   # $1 = DER certificate
  local p12=$WORK/developer-id.p12 pass
  pass=$(openssl rand -base64 24)
  openssl x509 -inform DER -in "$1" -out "$WORK/developer-id.pem"
  openssl pkcs12 -export -legacy -inkey "$KEY" -in "$WORK/developer-id.pem" -out "$p12" -passout "pass:$pass" 2>/dev/null \
    || openssl pkcs12 -export -inkey "$KEY" -in "$WORK/developer-id.pem" -out "$p12" -passout "pass:$pass"
  security import "$p12" -k ~/Library/Keychains/login.keychain-db -P "$pass" -T /usr/bin/codesign -T /usr/bin/security
  security find-identity -v -p codesigning | grep "Developer ID Application" || { echo "Imported, but no Developer ID identity found." >&2; exit 1; }
  if gh repo view "$REPO" >/dev/null 2>&1; then
    base64 < "$p12" | gh secret set MAC_DEVID_CERT_P12 --repo "$REPO"
    printf '%s' "$pass" | gh secret set MAC_DEVID_CERT_PASSWORD --repo "$REPO"
    echo "Stored MAC_DEVID_CERT_P12 / MAC_DEVID_CERT_PASSWORD in $REPO"
  else
    echo "note: $REPO not found; secrets not stored" >&2
  fi
  rm -f "$p12"
}

if [[ "${1:-}" == "--import" ]]; then
  [[ -f "$KEY" ]] || { echo "No private key at $KEY: the CSR must come from this script." >&2; exit 1; }
  finish "$2"; exit 0
fi

: "${ASC_KEY_PATH:?set ASC_KEY_PATH}" "${ASC_KEY_ID:?set ASC_KEY_ID}" "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
if [[ ! -f "$KEY" ]]; then
  openssl genrsa -out "$KEY" 2048 2>/dev/null; chmod 600 "$KEY"
fi
openssl req -new -key "$KEY" -out "$CSR" -subj "/CN=Good Shepherd Baptist Church Ltd. Developer ID/O=Good Shepherd Baptist Church Ltd./C=AU"

python3 -c '
import json,sys
print(json.dumps({"data":{"type":"certificates","attributes":{"certificateType":"DEVELOPER_ID_APPLICATION_G2","csrContent":open(sys.argv[1]).read()}}}))' "$CSR" > "$WORK/request.json"
if swift scripts/signing/asc-request.swift "$ASC_KEY_PATH" "$ASC_KEY_ID" "$ASC_ISSUER_ID" POST /v1/certificates "$WORK/request.json" > "$WORK/response.json"; then
  python3 -c 'import json,sys,base64; open(sys.argv[2],"wb").write(base64.b64decode(json.load(open(sys.argv[1]))["data"]["attributes"]["certificateContent"]))' "$WORK/response.json" "$CER"
  finish "$CER"
else
  echo "Apple refused the API request:" >&2
  python3 -c 'import json,sys; [print(" -", e.get("title"), "—", e.get("detail")) for e in json.load(open(sys.argv[1])).get("errors",[])]' "$WORK/response.json" >&2 || cat "$WORK/response.json" >&2
  echo "Upload $CSR at developer.apple.com › Certificates › + › Developer ID Application (G2 Sub-CA), then:" >&2
  echo "  scripts/signing/create-developer-id.sh --import <downloaded .cer>" >&2
  exit 1
fi
