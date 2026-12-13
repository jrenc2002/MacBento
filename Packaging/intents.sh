#!/bin/bash
# [INPUT]: SwiftPM 发布目录提供源文件和编译期常量清单。应用副本提供最低系统版本与架构。
# [OUTPUT]: 用 Xcode 提取苹果快捷指令，逐项核实屏幕、外屏硬件、虚拟屏连接、色彩和设备动作可见后再放入 Resources。
# [POS]: 在合并架构后、签名前运行。普通命令行工具缺少提取器时保留其他功能并提示限制。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
set -euo pipefail
bin=$1
app=$2
resources="$app/Contents/Resources"
host=$(uname -m)
objects="${bin%/Products/Release}/Intermediates.noindex/MacBento.build/Release/MacBento-p.build/Objects-normal/$host"
sources="$objects/MacBento.SwiftFileList"
constants="$objects/MacBento-primary.swiftconstvalues"

# --- 旧工具链仍可打包。不能让上次构建的命令清单留在新包内。 ---
if [[ ! -s "$sources" || ! -s "$constants" ]] || ! xcrun --find appintentsmetadataprocessor >/dev/null 2>&1; then
    echo "未生成苹果快捷指令。请使用支持常量提取的 Xcode。Shortcuts metadata unavailable. Use Xcode with SwiftPM constant extraction." >&2
    if [[ -d "$resources/Metadata.appintents" ]]; then
        mv "$resources/Metadata.appintents" "$(mktemp -d)/"
    fi
    exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
minimum=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
swiftc=$(xcrun --find swiftc)
build=$(xcodebuild -version | awk '/^Build version / { print $3 }')
targets=()
for arch in $(lipo -archs "$app/Contents/MacOS/MacBento"); do
    targets+=(--target-triple "$arch-apple-macos$minimum")
done
printf '%s\n' "$constants" > "$work/const.list"
xcrun appintentsmetadataprocessor --toolchain-dir "${swiftc%/usr/bin/swiftc}" \
    --module-name MacBento --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" \
    --xcode-version "$build" --platform-family macOS --deployment-target "$minimum" \
    "${targets[@]}" --source-file-list "$sources" --swift-const-vals-list "$work/const.list" \
    --output "$work"

# --- 即使没有读到任何动作，部分版本的提取器仍会返回成功。 ---
data="$work/Metadata.appintents/extract.actionsdata"
for action in ReadBrightness SetBrightness ReadDisplayMode SetDisplayMode SetNightShift SetTrueTone \
              ReadMonitorVolume SetMonitorVolume ReadMonitorMute SetMonitorMute \
              ReadMonitorContrast SetMonitorContrast \
              ReadHDR SetHDR ReadRotation SetRotation \
              ReadSoftwareBrightness SetSoftwareBrightness ReadToneEnabled SetToneEnabled \
              ReadVirtualConnection SetVirtualConnection \
              ApplyColorPreset UndoColorPreset ReadHingeAngle ReadLidClosed ReadBatteryPercent; do
    if [[ $(plutil -extract "actions.${action}Intent.isDiscoverable" raw "$data") != true ]]; then
        echo "缺少快捷指令动作 / Missing Shortcuts action: ${action}Intent" >&2
        exit 1
    fi
done
ditto "$work/Metadata.appintents" "$resources/Metadata.appintents"
