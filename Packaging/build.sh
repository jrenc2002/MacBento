#!/bin/bash
# [INPUT]: 使用 SwiftPM 发布产物、应用清单与矢量图标。
# [OUTPUT]: dist 下生成当前架构的应用、压缩包和 SHA-256 摘要。
# [POS]: 本地和持续集成共享同一套打包步骤。默认使用本机临时签名。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin=$(swift build -c release --show-bin-path)
app=dist/OpenBetterDisplay.app
icons=.build/Display.iconset
mkdir -p "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"
swift Packaging/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/Display.icns"
plutil -lint Packaging/Info.plist
cp Packaging/Info.plist "$app/Contents/Info.plist"
install -m 755 "$bin/OpenBetterDisplay" "$app/Contents/MacOS/OpenBetterDisplay"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
cd dist
archive="OpenBetterDisplay-$(uname -m).zip"
ditto -c -k --keepParent OpenBetterDisplay.app "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
