#!/bin/bash
# [INPUT]: 使用 SwiftPM 发布产物、应用清单、矢量图标和 intents.sh 提取的系统动作。
# [OUTPUT]: dist 下生成带快捷指令清单的签名应用、压缩包和 SHA-256 摘要。
# [POS]: 仅精简发布副本。保留构建目录中的符号，合并架构后签名并核验所有架构。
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
bash Packaging/intents.sh "$bin" "$app"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --all-architectures "$app"
cd "$output"
archive="MacBento-$arch.zip"
ditto -c -k --norsrc --keepParent MacBento.app "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
