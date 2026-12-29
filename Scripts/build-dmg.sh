#!/bin/bash
set -euo pipefail

project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"

mkdir -p dist
suffix=""
if [[ "${IPADESK_INTERNAL:-0}" == "1" ]]; then
    suffix="-internal"
fi
dmg="${OUTPUT_DMG:-$project_root/dist/IPA-Decryption$suffix-arm64.dmg}"
if [[ -e "$dmg" ]]; then
	printf 'Output already exists: %s\nSet OUTPUT_DMG to a new path to avoid replacing it.\n' "$dmg" >&2
	exit 1
fi

staging=$(mktemp -d "$project_root/dist/.dmg-staging.XXXXXX")
trap 'rm -rf "$staging"' EXIT

app="$staging/IPA Decryption.app"
OUTPUT_APP="$app" Scripts/package-app.sh
codesign --verify --deep --strict --verbose=2 "$app"
cp README.md "$staging/README.md"
ln -s /Applications "$staging/Applications"
hdiutil create -volname "IPA Decryption" -srcfolder "$staging" -ov -format UDZO "$dmg"
printf 'Built %s\n' "$dmg"
