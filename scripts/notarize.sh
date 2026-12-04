#!/bin/bash
# Notarizes and staples build/SimDrop.app, then writes build/SimDrop.zip.
# Run ./scripts/make-app.sh with SIGN_IDENTITY first.
#
# Auth, either:
#   NOTARY_PROFILE=SimDrop ./scripts/notarize.sh
#     (one-time setup: xcrun notarytool store-credentials SimDrop ...)
# or (CI):
#   NOTARY_KEY_PATH=AuthKey.p8 NOTARY_KEY_ID=... NOTARY_ISSUER_ID=... ./scripts/notarize.sh
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/SimDrop.app"
SUBMIT_ZIP="build/SimDrop-notarize.zip"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    AUTH=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${NOTARY_KEY_PATH:-}" ]]; then
    AUTH=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
else
    echo "Set NOTARY_PROFILE, or NOTARY_KEY_PATH + NOTARY_KEY_ID + NOTARY_ISSUER_ID" >&2
    exit 1
fi

ditto -c -k --keepParent "$APP" "$SUBMIT_ZIP"

echo "Submitting to Apple notary service (this can take a few minutes)…"
RESULT=$(xcrun notarytool submit "$SUBMIT_ZIP" "${AUTH[@]}" --wait --output-format json)
rm -f "$SUBMIT_ZIP"

STATUS=$(echo "$RESULT" | plutil -extract status raw -o - -)
ID=$(echo "$RESULT" | plutil -extract id raw -o - -)
echo "Notarization $ID: $STATUS"

if [[ "$STATUS" != "Accepted" ]]; then
    xcrun notarytool log "$ID" "${AUTH[@]}" || true
    exit 1
fi

xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose "$APP"

rm -f build/SimDrop.zip
ditto -c -k --keepParent "$APP" build/SimDrop.zip
echo "Done: build/SimDrop.zip (notarized & stapled)"
