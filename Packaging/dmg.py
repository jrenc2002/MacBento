# [INPUT]: 已公证且附有票据的通用 ZIP、原签名证书、AppKit 背景和 dmgbuild。
# [OUTPUT]: 为同一份应用生成签名 DMG。苹果公证后，用 --staple 附票并生成最终摘要。
# [POS]: 接续 build.sh 的直发流程。复用分发检查，只读挂载核对安装内容，不触碰已安装版本。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
import argparse
import hashlib
from pathlib import Path
import plistlib
import subprocess
from tempfile import TemporaryDirectory

from dmgbuild import build_dmg

HERE = Path(__file__).resolve().parent
NAME = "MacBento-universal"


def run(*args):
    subprocess.run(args, check=True)


def check_app(app):
    run("bash", HERE / "check-distribution.sh", app, "--stapled")


def create(app, work, output):
    # --- 按原证书指纹选择钥匙串身份，避免同名证书歧义 ---
    run("codesign", "-d", f"--extract-certificates={work}/cert", app)
    identity = hashlib.sha1((work / "cert0").read_bytes()).hexdigest().upper()
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    run("swift", HERE / "InstallerBackground.swift", work)
    image = work / output.name
    build_dmg(str(image), "MacBento", settings={
        "format": "UDZO",
        "files": [str(app)],
        "symlinks": {"Applications": "/Applications"},
        "background": str(work / "install.png"),
        # 访达把标题栏计入窗口高度，给 320 点的背景留足空间。
        "window_rect": ((180, 160), (640, 320 + 32)),
        "default_view": "icon-view",
        "icon_size": 108,
        "text_size": 14,
        "icon_locations": {app.name: (156, 148), "Applications": (484, 148)},
    })
    run("codesign", "--timestamp", "--sign", identity, "--identifier",
        info["CFBundleIdentifier"] + ".dmg", image)
    run("codesign", "--verify", "--strict", image)
    image.rename(output)


def finish(app, work, image):
    # --- 票据改变文件字节。挂载核对后才生成供下载者使用的校验文件 ---
    run("xcrun", "stapler", "staple", image)
    run("xcrun", "stapler", "validate", image)
    run("codesign", "--verify", "--strict", image)
    run("spctl", "--assess", "--type", "open", "--context", "context:primary-signature", "-v", image)
    mount = work / "mounted"
    run("hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount, image)
    try:
        if (mount / "Applications").readlink() != Path("/Applications"):
            raise ValueError("Applications link does not point to /Applications")
        run("diff", "-rq", app, mount / app.name)
        check_app(mount / app.name)
    finally:
        run("hdiutil", "detach", mount)
    digest = hashlib.sha256(image.read_bytes()).hexdigest()
    image.with_suffix(".dmg.sha256").write_text(f"{digest}  {image.name}\n")


def main():
    parser = argparse.ArgumentParser(description="MacBento DMG")
    parser.add_argument("directory", type=Path, help="Directory containing the notarized universal ZIP")
    parser.add_argument("--staple", action="store_true", help="After notarization, staple and verify")
    args = parser.parse_args()
    folder = args.directory.resolve()
    image = folder / f"{NAME}.dmg"
    if not args.staple and image.exists():
        raise FileExistsError(image)
    with TemporaryDirectory(dir=folder) as temp:
        work = Path(temp)
        app = work / "MacBento.app"
        run("ditto", "-x", "-k", folder / f"{NAME}.zip", work)
        check_app(app)
        if args.staple:
            finish(app, work, image)
        else:
            create(app, work, image)


if __name__ == "__main__":
    main()
