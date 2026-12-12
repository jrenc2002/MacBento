#!/bin/bash
# [INPUT]: 使用 SwiftPM 发布产物、应用清单与矢量图标。
# [OUTPUT]: dist 下生成当前架构或通用架构的应用、压缩包和 SHA-256 摘要。
# [POS]: 本地和持续集成共享同一套打包步骤。默认使用本机临时签名。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin=$(swift build -c release --show-bin-path)
arch=$(uname -m)
output=dist
if [[ "${1:-}" == "--universal" ]]; then
    other=x86_64
    if [[ "$arch" == x86_64 ]]; then other=arm64; fi
    options=(--arch "$other" --scratch-path ".build/cross-$other" -c release)
    swift build "${options[@]}"
    cross=$(swift build "${options[@]}" --show-bin-path)
    arch=universal
    output=dist/universal
fi
app="$output/OpenBetterDisplay.app"
icons=.build/Display.iconset
mkdir -p "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"
swift Packaging/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/Display.icns"
plutil -lint Packaging/Info.plist
cp Packaging/Info.plist "$app/Contents/Info.plist"
if [[ "$arch" == universal ]]; then
    lipo -create "$bin/OpenBetterDisplay" "$cross/OpenBetterDisplay" -output "$app/Contents/MacOS/OpenBetterDisplay"
    slices=$(lipo -archs "$app/Contents/MacOS/OpenBetterDisplay")
    [[ " $slices " == *" arm64 "* && " $slices " == *" x86_64 "* ]] || exit 1
else
    install -m 755 "$bin/OpenBetterDisplay" "$app/Contents/MacOS/OpenBetterDisplay"
fi
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
cd "$output"
archive="OpenBetterDisplay-$arch.zip"
ditto -c -k --norsrc --keepParent OpenBetterDisplay.app "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
