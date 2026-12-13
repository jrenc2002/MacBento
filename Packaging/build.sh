#!/bin/bash
# [INPUT]: 使用 SwiftPM、当前 macOS SDK、应用清单、图标与快捷指令。正式包从 DEVELOPER_ID_APPLICATION 读取钥匙串身份。
# [OUTPUT]: dist 下生成带快捷指令清单的签名应用、压缩包和 SHA-256 摘要。正式签名启用强化运行时并嵌入音频输入权限。
# [POS]: 仅精简发布副本。保留构建目录中的符号，逐架构核对最低系统与 SDK，合并后签名并核验。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" && "${1:-}" != --universal ]]; then
    echo '正式签名请使用 --universal / Distribution signing requires --universal' >&2
    exit 2
fi
# --- 分开传递部署下限和构建版本。只指定 SDK 目录时，部分 SwiftPM 会把两者都写成部署下限。 ---
minimum=$(plutil -extract LSMinimumSystemVersion raw Packaging/Info.plist)
sdk=$(xcrun --sdk macosx --show-sdk-version)
root=$(xcrun --sdk macosx --show-sdk-path)
build=(-c release --sdk "$root" -Xlinker -platform_version -Xlinker macos -Xlinker "$minimum" -Xlinker "$sdk")
swift build "${build[@]}"
bin=$(swift build "${build[@]}" --show-bin-path)
arch=$(uname -m)
output=dist
if [[ "${1:-}" == "--universal" ]]; then
    other=x86_64
    if [[ "$arch" == x86_64 ]]; then other=arm64; fi
    options=(--arch "$other" --scratch-path ".build/cross-$other" "${build[@]}")
    swift build "${options[@]}"
    cross=$(swift build "${options[@]}" --show-bin-path)
    arch=universal
    output=dist/universal
fi
app="$output/MacBento.app"
icons=.build/MacBento.iconset
mkdir -p "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"
swift Packaging/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/MacBento.icns"
plutil -lint Packaging/Info.plist
cp Packaging/Info.plist "$app/Contents/Info.plist"
if [[ "$arch" == universal ]]; then
    lipo -create "$bin/MacBento" "$cross/MacBento" -output "$app/Contents/MacOS/MacBento"
    slices=$(lipo -archs "$app/Contents/MacOS/MacBento")
    [[ " $slices " == *" arm64 "* && " $slices " == *" x86_64 "* ]] || exit 1
else
    install -m 755 "$bin/MacBento" "$app/Contents/MacOS/MacBento"
fi
executable="$app/Contents/MacOS/MacBento"
if codesign -d "$executable" 2>/dev/null; then
    codesign --remove-signature "$executable"
fi
strip -S -x "$executable"
bash Packaging/check-sdk.sh "$app"
bash Packaging/intents.sh "$bin" "$app"
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    codesign --force --options runtime --timestamp --entitlements Packaging/DeveloperID.entitlements \
        --sign "$DEVELOPER_ID_APPLICATION" "$app"
    bash Packaging/check-distribution.sh "$app"
else
    codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
    codesign --verify --strict --all-architectures "$app"
fi
cd "$output"
archive="MacBento-$arch.zip"
ditto -c -k --norsrc --keepParent MacBento.app "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
