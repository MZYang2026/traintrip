#!/usr/bin/env python3
"""哐当哐当 · 一键构建并上传到 App Store Connect

一条命令完成：检查 SDK → 归档 → 导出 ipa → 上传。

## ⚠️ 前置条件：必须用 iOS 26 SDK

Apple 的服务端校验（IrisAPI）会拒绝用旧 SDK 构建的包：

    Validation failed (409) SDK version issue.
    This app was built with the iOS 18.5 SDK.
    All iOS and iPadOS apps must be built with the iOS 26 SDK or later

**这是硬性门槛，无法绕过**（不能靠改 Info.plist 里的 DTSDKName 伪造，
二进制里的 LC_BUILD_VERSION 也会被校验）。

### 怎么升 Xcode

1. **App Store 更新**（最省事）：App Store → 开发者工具 → Xcode → 更新
2. **官网下载**：https://developer.apple.com/download/all/ → Xcode 26.4（约 15 GB）
   解压后 `sudo xcode-select -s /Applications/Xcode.app`
3. `brew install --build-from-source xcodes && xcodes install 26.4`

## 已就绪、无需重做的部分

- **App Store profile**（RailView App Store，2027-02-02 到期）已建好并装到
  `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`
- 工程的签名配置已改好（Apple Distribution + Pods 不签名）
- Bundle ID 已对齐为 `com.TrainView`

所以升级 Xcode 后**只需跑这一个脚本**。

## 用法

    python3 脚本/build_and_upload.py <issuer_id> [key_id]
"""

import io
import os
import subprocess
import sys

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IOS = os.path.join(RV, "ios")
ARCHIVE = os.path.join(RV, "build/ios/archive/Runner.xcarchive")
IPA_DIR = os.path.join(RV, "build/ios/ipa")
DD = os.path.join(RV, "build/xcode_dd")
EXPORT_OPTS = os.path.join(RV, "脚本/ExportOptions.plist")

PROFILE_NAME = "RailView App Store"
TEAM_ID = "M33U5CZPHL"
BUNDLE_ID = "com.TrainView"
MIN_SDK_MAJOR = 26


def find_xcode_with_new_sdk(min_major=26):
    """找一个带 iOS 26+ SDK 的 Xcode，返回其 Contents/Developer 路径。

    ⚠️ 不依赖全局 xcode-select——那需要 root，
    而且多版本共存时容易指错。逐个探测 SDK 目录更稳。
    """
    import glob
    candidates = [
        "/Applications/Xcode.app",
        os.path.expanduser("~/Downloads/Xcode.app"),
        os.path.expanduser("~/Applications/Xcode.app"),
    ]
    candidates += glob.glob("/Applications/Xcode*.app")
    candidates += glob.glob(os.path.expanduser("~/Downloads/Xcode*.app"))
    candidates += glob.glob("/Volumes/*/Xcode*.app")

    best = None
    best_ver = 0
    for app in dict.fromkeys(candidates):
        dd = os.path.join(app, "Contents", "Developer")
        sdk_root = os.path.join(dd, "Platforms", "iPhoneOS.platform",
                                "Developer", "SDKs")
        if not os.path.isdir(sdk_root):
            continue
        for s in os.listdir(sdk_root):
            if not s.startswith("iPhoneOS"):
                continue
            try:
                ver = int(s.replace("iPhoneOS", "").split(".")[0])
            except ValueError:
                continue
            if ver > best_ver:
                best_ver, best = ver, dd
    if best and best_ver >= min_major:
        return best, best_ver
    return None, best_ver


def run(cmd, cwd=None, quiet=False, env=None):
    r = subprocess.run(cmd, shell=isinstance(cmd, str), cwd=cwd,
                       capture_output=True, text=True, env=env)
    out = (r.stdout or "") + (r.stderr or "")
    if not quiet:
        print(out)
    return r.returncode, out


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    issuer = sys.argv[1].strip()
    key_id = sys.argv[2] if len(sys.argv) > 2 else "526WXPH5SP"

    print("═" * 62)
    print("  哐当哐当 · 构建并上传")
    print("═" * 62)

    # ── 0. 环境检查 ──
    # 优先用带 iOS 26+ SDK 的 Xcode（不依赖全局 xcode-select，那需要 root）
    env = dict(os.environ)
    dd, ver = find_xcode_with_new_sdk(MIN_SDK_MAJOR)
    if dd:
        env["DEVELOPER_DIR"] = dd
        print(f"  使用 Xcode: {dd}")
    else:
        print(f"  ⚠️ 未找到带 iOS {MIN_SDK_MAJOR}+ SDK 的 Xcode（最高只到 {ver}）")

    _, xcode_v = run(["xcodebuild", "-version"], quiet=True, env=env)
    xcode_line = next((l for l in xcode_v.splitlines() if l.startswith("Xcode")), "?")
    print(f"  {xcode_line.strip()}")

    _, sdk_v = run(["xcrun", "--sdk", "iphoneos", "--show-sdk-version"], quiet=True, env=env)
    sdk = sdk_v.strip().splitlines()[0] if sdk_v.strip() else "?"
    print(f"  iPhoneOS SDK: {sdk}")

    try:
        major = int(sdk.split(".")[0])
    except Exception:
        major = 0
    if major < MIN_SDK_MAJOR:
        print()
        print(f"  ❌ SDK 版本不足：需要 iOS {MIN_SDK_MAJOR}.x+，当前 {sdk}")
        print()
        print("     Apple 服务端会拒绝（IrisAPI 409 SDK version issue），无法绕过。")
        print("     升级 Xcode 后重跑本脚本即可：")
        print("       · App Store → 开发者工具 → Xcode → 更新（最省事）")
        print("       · 或 https://developer.apple.com/download/all/ 下载 Xcode 26.4")
        print("         解压后：sudo xcode-select -s /Applications/Xcode.app")
        print()
        print("     （profile 与签名配置都已就绪，升级后无需其它操作）")
        return 2
    print(f"  ✅ SDK 版本达标")

    # ── 0.5 刷新 Flutter 配置 ──
    # ⚠️ 必须做：CFBundleVersion 取自 Generated.xcconfig 的 FLUTTER_BUILD_NUMBER，
    #    那是上次 flutter build 时生成的。直接跑 xcodebuild 不会刷新它，
    #    于是 pubspec.yaml 里改了 build 号也不生效（上传报
    #    "The bundle version must be higher than the previously uploaded version"）。
    print("  ▶ 刷新 Flutter 配置…")
    fl = os.path.expanduser("~/flutter/bin/flutter")
    if not os.path.exists(fl):
        fl = "flutter"
    subprocess.run([fl, "build", "ios", "--release", "--config-only"],
                   cwd=RV, capture_output=True, text=True, env=env)
    gen = os.path.join(RV, "ios/Flutter/Generated.xcconfig")
    bn = "?"
    if os.path.exists(gen):
        for line in io.open(gen, encoding="utf-8"):
            if line.startswith("FLUTTER_BUILD_NUMBER"):
                bn = line.split("=")[1].strip()
    print(f"     build 号: {bn}")


    # ── 1. 归档 ──
    print("\n  ▶ 1/3 归档…")
    cmd = [
        "xcodebuild", "-workspace", os.path.join(IOS, "Runner.xcworkspace"),
        "-scheme", "Runner", "-configuration", "Release",
        "-archivePath", ARCHIVE,
        "-destination", "generic/platform=iOS",
        "-derivedDataPath", DD,
        f"PROVISIONING_PROFILE_SPECIFIER={PROFILE_NAME}",
        "CODE_SIGN_STYLE=Manual",
        "CODE_SIGN_IDENTITY=Apple Distribution",
        f"DEVELOPMENT_TEAM={TEAM_ID}",
        "archive",
    ]
    code, out = run(cmd, cwd=IOS, quiet=True, env=env)
    if code != 0:
        print("     ❌ 归档失败")
        for l in out.splitlines():
            if "error:" in l.lower():
                print("     " + l.strip()[:180])
        return 1
    print("     ✅ ARCHIVE SUCCEEDED")

    # ── 2. 导出 ipa ──
    print("  ▶ 2/3 导出 ipa…")
    run(["rm", "-rf", IPA_DIR])
    os.makedirs(IPA_DIR, exist_ok=True)
    cmd = [
        "xcodebuild", "-exportArchive",
        "-archivePath", ARCHIVE,
        "-exportPath", IPA_DIR,
        "-exportOptionsPlist", EXPORT_OPTS,
    ]
    code, out = run(cmd, cwd=IOS, quiet=True, env=env)
    if code != 0:
        print("     ❌ 导出失败")
        for l in out.splitlines():
            if l.strip():
                print("     " + l.strip()[:180])
        return 1
    ipas = [f for f in os.listdir(IPA_DIR) if f.endswith(".ipa")]
    if not ipas:
        print("     ❌ 没找到 ipa")
        return 1
    ipa = os.path.join(IPA_DIR, ipas[0])
    size = os.path.getsize(ipa) / 1024 / 1024
    print(f"     ✅ {ipas[0]}  ({size:.1f} MB)")

    # ── 3. 上传 ──
    print("  ▶ 3/3 上传到 App Store Connect…")
    code = subprocess.call([
        sys.executable, os.path.join(RV, "脚本/upload_to_asc.py"), ipa, issuer, key_id
    ], env=env)
    return code


if __name__ == "__main__":
    sys.exit(main())
