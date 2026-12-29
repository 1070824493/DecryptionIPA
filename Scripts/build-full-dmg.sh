#!/bin/bash
set -euo pipefail

project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"

# 固定资源来源，避免依赖构建机的用户缓存或不断变化的 latest。
# 只使用此镜像的静态文件。应用和命令行工具仍由当前提交提供。
source_url="https://github.com/1070824493/DecryptionIPA/releases/download/build-17787e097d1a/IPA-Decryption-full-arm64.dmg"
source_sha256="1b90b00c4895a84bcda480da59e6b129848744f802f1a99ada87e6efafac28b7"
export OUTPUT_DMG="${OUTPUT_DMG:-$project_root/dist/IPA-Decryption-arm64.dmg}"
if [[ -e "$OUTPUT_DMG" ]]; then
    printf 'Output already exists: %s\n' "$OUTPUT_DMG" >&2
    exit 1
fi

work=$(mktemp -d)
cleanup() {
    for volume in "$work/output" "$work/source"; do
        if [[ -d "$volume/IPA Decryption.app" ]]; then
            hdiutil detach "$volume" -quiet || return 1
        fi
    done
    rm -rf "$work"
}
trap cleanup EXIT

curl -q --fail --silent --show-error --location --proto '=https' --retry 3 \
    --connect-timeout 20 --max-time 300 --output "$work/assets.dmg" "$source_url"
printf '%s  %s\n' "$source_sha256" "$work/assets.dmg" | shasum -a 256 -c -
mkdir "$work/source" "$work/output"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work/source" "$work/assets.dmg"
tools="IPA Decryption.app/Contents/Resources/Tools"
export IPADESK_LOGIN_ASSETS="$work/source/$tools/LoginAssets"
IPADESK_INTERNAL=1 Scripts/build-dmg.sh

# 校验最终交付的 DMG，缺失或损坏时阻止发布。
hdiutil verify -quiet "$OUTPUT_DMG"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work/output" "$OUTPUT_DMG"
codesign --verify --deep --strict "$work/output/IPA Decryption.app"
diff -qr "$IPADESK_LOGIN_ASSETS" "$work/output/$tools/LoginAssets"
diff -qr .tools/bin/Unicorn "$work/output/$tools/Unicorn"
printf 'Verified full DMG: %s\n' "$OUTPUT_DMG"
