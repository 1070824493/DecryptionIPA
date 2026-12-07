#!/bin/bash
set -euo pipefail

project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"

for tool in ipatool unfairplay; do
	if [[ ! -x ".tools/bin/$tool" ]]; then
		printf 'Missing bundled tool: %s\n' ".tools/bin/$tool" >&2
		exit 1
	fi
done

swift build -c release --arch arm64 --product IPADesk
bin_path=$(swift build -c release --arch arm64 --show-bin-path)

timestamp=$(date '+%Y%m%d-%H%M%S')
app="${OUTPUT_APP:-$project_root/dist/IPA Decryption+$timestamp.app}"
if [[ -e "$app" ]]; then
	printf 'Output already exists: %s\nSet OUTPUT_APP to a new path to avoid replacing it.\n' "$app" >&2
	exit 1
fi
mkdir -p "$app/Contents/MacOS" \
	"$app/Contents/Resources/Tools"

cp "$bin_path/IPADesk" "$app/Contents/MacOS/IPADesk"
cp .tools/bin/ipatool .tools/bin/unfairplay "$app/Contents/Resources/Tools/"
cp Resources/AppInfo.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
chmod 755 "$app/Contents/MacOS/IPADesk" \
	"$app/Contents/Resources/Tools/ipatool" \
	"$app/Contents/Resources/Tools/unfairplay"

if [[ "${SKIP_CODE_SIGNING:-0}" == "1" ]]; then
	printf 'Built without Developer ID code signing.\n'
elif [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
	for binary in \
		"$app/Contents/Resources/Tools/ipatool" \
		"$app/Contents/Resources/Tools/unfairplay" \
		"$app/Contents/MacOS/IPADesk"; do
		codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$binary"
	done
	codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$app"
else
	for binary in \
		"$app/Contents/Resources/Tools/ipatool" \
		"$app/Contents/Resources/Tools/unfairplay" \
		"$app/Contents/MacOS/IPADesk"; do
		codesign --force --sign - "$binary"
	done
	codesign --force --sign - "$app"
fi

printf 'Built %s\n' "$app"
