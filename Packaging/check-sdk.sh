#!/bin/bash
# [INPUT]: 发布程序包声明最低部署版本，xcrun 提供本次选用的 macOS SDK。
# [OUTPUT]: check-sdk.sh 对每种架构核对链接器写入的系统下限及 SDK 版本。
# [POS]: 打包与独立复核共用同一检查。区分兼容下限和构建版本，避免系统误判原生界面版本。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
set -euo pipefail
app=$1
executable="$app/Contents/MacOS/MacBento"
minimum=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
sdk=$(xcrun --sdk macosx --show-sdk-version)
architectures=$(lipo -archs "$executable")
result=0
for arch in $architectures; do
    metadata=$(xcrun vtool -arch "$arch" -show-build "$executable")
    actual_minimum=$(awk '$1 == "minos" {print $2}' <<<"$metadata")
    actual_sdk=$(awk '$1 == "sdk" {print $2}' <<<"$metadata")
    echo "$arch · 最低系统 / Minimum $actual_minimum · SDK $actual_sdk"
    if [[ "$actual_minimum" != "$minimum" || "$actual_sdk" != "$sdk" ]]; then
        echo "链接版本不符 / Expected macOS $minimum and SDK $sdk" >&2
        result=1
    fi
done
exit "$result"
