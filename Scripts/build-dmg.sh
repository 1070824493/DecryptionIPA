#!/bin/bash
set -euo pipefail

project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"

mkdir -p dist
dmg="${OUTPUT_DMG:-$project_root/dist/IPA-Decryption-arm64.dmg}"
if [[ -e "$dmg" ]]; then
	printf 'Output already exists: %s\nSet OUTPUT_DMG to a new path to avoid replacing it.\n' "$dmg" >&2
	exit 1
fi

staging=$(mktemp -d "$project_root/dist/.dmg-staging.XXXXXX")
trap 'rm -rf "$staging"' EXIT

app="$staging/IPA Decryption.app"
OUTPUT_APP="$app" SKIP_CODE_SIGNING=1 Scripts/package-app.sh
cp README.md "$staging/README.md"
hdiutil create -volname "IPA Decryption" -srcfolder "$staging" -ov -format UDZO "$dmg"
printf 'Built %s\n' "$dmg"
