#!/bin/bash
# [INPUT]: 接收完整版应用目录与仓库内的分发权限清单。codesign 按架构读取实际签名和 XML 权限清单。
# [OUTPUT]: 校验 Developer ID、强化运行时、时间戳、录音权限与最低系统版本。--stapled 另验离线票据和系统分发策略。
# [POS]: GitHub 直发包在公证前和解压后共用此检查。只读待测应用，不访问本机屏幕和偏好。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
set -euo pipefail
app=${1:?MacBento.app}
here=$(cd "$(dirname "$0")" && pwd)
[[ $# == 1 || ( $# == 2 && $2 == --stapled ) ]] || exit 2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
bash "$here/check-sdk.sh" "$app"
codesign --verify --strict --all-architectures "$app"
test -s "$app/Contents/Resources/Metadata.appintents/extract.actionsdata"
plutil -convert xml1 -o "$work/expected" "$here/DeveloperID.entitlements"
for arch in arm64 x86_64; do
    lipo "$app/Contents/MacOS/MacBento" -verify_arch "$arch"
    codesign -dvv --arch "$arch" "$app" 2>"$work/identity"
    if ! grep -q '^Authority=Developer ID Application:' "$work/identity" ||
       ! grep -q '^Timestamp=' "$work/identity" ||
       ! grep -q '^CodeDirectory .*flags=.*runtime' "$work/identity"; then
        echo "$arch · 缺少正式签名、时间戳或强化运行时 / Invalid distribution signature" >&2
        exit 1
    fi
    codesign -d --arch "$arch" --entitlements - --xml "$app" >"$work/actual" 2>/dev/null
    plutil -convert xml1 "$work/actual"
    cmp "$work/expected" "$work/actual"
done
if [[ "${2:-}" == --stapled ]]; then
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose "$app"
fi
echo '分发检查通过 / Distribution checks passed'
