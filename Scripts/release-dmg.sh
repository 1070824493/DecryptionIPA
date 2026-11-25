#!/bin/bash
set -euo pipefail

: "${DEVELOPER_ID_APPLICATION:?Set DEVELOPER_ID_APPLICATION to the Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool Keychain profile}"

project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"
app_bundle="${OUTPUT_APP:-$project_root/dist/IPA Decryption.app}"
OUTPUT_APP="$app_bundle" Scripts/package-app.sh

mkdir -p dist
dmg="dist/IPA-Decryption-arm64.dmg"
if [[ -e "$dmg" ]]; then
	printf 'Output already exists: %s\n' "$dmg" >&2
	exit 1
fi
hdiutil create -volname "IPA Decryption" -srcfolder "$app_bundle" -ov -format UDZO "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$dmg"
printf 'Notarized %s\n' "$dmg"
