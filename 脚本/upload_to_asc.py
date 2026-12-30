#!/usr/bin/env python3
"""哐当哐当 · 上传构建到 App Store Connect

用 App Store Connect API Key（altool）上传 .ipa。

## altool 的真实用法（`xcrun altool --help`）

    xcrun altool --upload-app -f <file> -t ios \
        --apiKey <KEY_ID> --apiIssuer <ISSUER_ID>

`--apiKey` 会**自动在以下目录**找 `AuthKey_<KEY_ID>.p8`：
    ./private_keys · ~/private_keys · ~/.private_keys
    ~/.appstoreconnect/private_keys

也可用环境变量 `API_PRIVATE_KEYS_DIR` 指向别的目录。
本脚本把 Downloads 里的 .p8 复制到 `~/.appstoreconnect/private_keys/`，
让 altool 自己找。

## Issuer ID 从哪来

App Store Connect → 用户与访问 → 访问数据 → App Store Connect API，
页面顶部的一串 UUID。**所有 Key 共用同一个 Issuer ID。**

## 角色要求

上传构建需要 **App Manager** 或 **Admin**。**Developer 角色不行**——
这是最常见的失败原因（报错通常是 401 / "authorization"）。

## 用法

    python3 脚本/upload_to_asc.py <ipa路径> <issuer_id> [key_id]
"""

import os
import shutil
import subprocess
import sys

KEY_DIR = os.path.expanduser("~/.appstoreconnect/private_keys")
DL_DIR = os.path.expanduser("~/Downloads")
# 按用户指定顺序尝试
# ⚠️ 角色不同，实测结果：
#   526WXPH5SP  → App Manager/Admin ✅ 能建 profile、能上传
#   6HG8XXV7S8  → Developer ⚠️ 建 profile 会 403，但上传自己的 App 通常可以
#   W4YRNT58N4  → 已失效（401）
KEY_ORDER = ["526WXPH5SP", "6HG8XXV7S8"]


def stage_key(key_id):
    """把 .p8 复制到 altool 会搜索的目录。"""
    os.makedirs(KEY_DIR, exist_ok=True)
    src = os.path.join(DL_DIR, f"AuthKey_{key_id}.p8")
    if not os.path.exists(src):
        return None
    dst = os.path.join(KEY_DIR, f"AuthKey_{key_id}.p8")
    shutil.copy2(src, dst)
    os.chmod(dst, 0o600)   # 私钥权限收紧
    return dst


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 1

    ipa = sys.argv[1]
    issuer = sys.argv[2].strip()
    key_id = sys.argv[3] if len(sys.argv) > 3 else None

    if not os.path.exists(ipa):
        print(f"✗ 找不到 ipa：{ipa}")
        return 1
    if len(issuer) < 20:
        print("✗ Issuer ID 不合法（应为一串 UUID）")
        return 1

    order = [key_id] if key_id else KEY_ORDER
    size = os.path.getsize(ipa) / 1024 / 1024
    print("═" * 62)
    print("  上传到 App Store Connect")
    print("═" * 62)
    print(f"  ipa   : {os.path.basename(ipa)}  ({size:.1f} MB)")
    print(f"  Issuer: {issuer}")
    print()

    last = ""
    for k in order:
        staged = stage_key(k)
        if not staged:
            print(f"  ⚠️  跳过 {k}（找不到 .p8）")
            continue
        print(f"  ▶ 用 Key {k} 上传中（大文件可能几分钟）…")
        cmd = [
            "xcrun", "altool", "--upload-app",
            "-f", ipa, "-t", "ios",
            "--apiKey", k,
            "--apiIssuer", issuer,
        ]
        r = subprocess.run(cmd, capture_output=True, text=True)
        out = (r.stdout or "") + (r.stderr or "")
        last = out
        # 只打印关键行，避免刷屏
        for line in out.splitlines():
            low = line.lower()
            if any(w in low for w in ("error", "fail", "success",
                                      "uploaded", "warning")):
                print(f"     {line.strip()[:160]}")
        if r.returncode == 0:
            print()
            print("  ✅ 上传成功")
            print("     等 Apple 处理（通常几分钟），"
                  "之后在 App Store Connect 的构建版本里能看到")
            return 0
        print(f"     ❌ Key {k} 失败（退出码 {r.returncode}），"
              f"尝试下一个…")

    print()
    print("  ❌ 全部 Key 均上传失败")
    if "authorization" in last.lower() or "401" in last or \
            "credential" in last.lower():
        print("     → 大概率是 **Key 角色权限不足**（需 App Manager/Admin）")
        print("        或 Issuer ID 不对")
    print()
    print("  备选：不用 API Key，改用 Xcode Organizer 上传")
    print("        open build/ios/archive/Runner.xcarchive")
    print("        → Distribute App → App Store Connect → Upload")
    return 1


if __name__ == "__main__":
    sys.exit(main())
