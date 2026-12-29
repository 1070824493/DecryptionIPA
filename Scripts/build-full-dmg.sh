#!/bin/bash
set -euo pipefail

project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"

# 完整版使用当前提交内的静态资源，由 BundleLoginAssets 逐项校验。
export OUTPUT_DMG="${OUTPUT_DMG:-$project_root/dist/IPA-Decryption-arm64.dmg}"
IPADESK_INTERNAL=1 Scripts/build-dmg.sh

# 校验最终交付的 DMG，缺失或损坏时阻止发布。
hdiutil verify -quiet "$OUTPUT_DMG"
volume=$(mktemp -d)
cleanup() {
    if [[ -d "$volume/IPA Decryption.app" ]]; then
        hdiutil detach -quiet "$volume"
    fi
    if [[ -d "$volume" ]]; then rmdir "$volume"; fi
}
trap cleanup EXIT
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$volume" "$OUTPUT_DMG"
app="$volume/IPA Decryption.app"
codesign --verify --deep --strict "$app"
for group in LoginAssets Unicorn; do
    diff -qr .tools/bin/"$group" "$app/Contents/Resources/Tools/$group"
done
printf 'Verified full DMG: %s\n' "$OUTPUT_DMG"
