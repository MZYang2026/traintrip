#!/usr/bin/env python3
"""哐当哐当 · App Store 图标合规检查与导出

从母版导出 App Store Connect 需要的 1024×1024 图标，并逐项校验
Apple 的硬性要求——这些都会被 App Store Connect 的自动校验拦下，
等审核退回就浪费一整轮。

## Apple 的硬性要求（2026）

| 要求 | 违反后果 |
|---|---|
| 精确 1024×1024 | "Invalid Large App Icon" |
| **无 alpha 通道** | "Invalid Large App Icon"（ITMS-90717）|
| 无预切圆角 | 系统遮罩会"啃"掉已抗锯齿的角 |
| 无文字 | 审核退回 |
| sRGB 色彩空间 | 老校验器会拒 |

⚠️ **无 alpha 这条最隐蔽**：即使所有像素的 alpha 都是 255，
带着 alpha 通道的 PNG 一样会被拒。必须真的转成 RGB。

## 用法

    python3 脚本/export_appstore_icon.py
"""

import os
import sys

from PIL import Image
import numpy as np

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MASTER = os.path.join(RV, "素材", "商店截屏", "原始", "app_icon_master.jpg")
OUT = os.path.join(RV, "素材", "商店截屏", "成品", "AppStore-1024.png")
SRGB = "/System/Library/ColorSync/Profiles/sRGB Profile.icc"


def check(path):
    """逐项校验，返回 (是否通过, 检查项列表)。"""
    im = Image.open(path)
    items = []
    ok = True

    def add(name, good, detail):
        nonlocal ok
        items.append((name, good, detail))
        if not good:
            ok = False

    add("尺寸精确 1024×1024", im.size == (1024, 1024), f"{im.size[0]}×{im.size[1]}")
    add("无 alpha 通道（RGB）", im.mode == "RGB", f"mode={im.mode}")
    add("PNG 格式", im.format == "PNG", f"{im.format}")
    add("含 sRGB 配置文件", bool(im.info.get("icc_profile")),
        f"{len(im.info.get('icc_profile') or b'')} 字节")

    a = np.asarray(im.convert("RGB")).astype(int)
    corners = [a[2, 2], a[2, -3], a[-3, 2], a[-3, -3]]
    add("无预切圆角（四角为实心）", all(sum(c) < 700 for c in corners),
        f"角点 {tuple(corners[0])}")

    return ok, items


def main():
    if not os.path.exists(MASTER):
        print(f"✗ 找不到母版：{os.path.relpath(MASTER, RV)}")
        print("  先跑 脚本/prepare_icon.py 生成母版")
        return 1

    im = Image.open(MASTER).convert("RGB").resize((1024, 1024), Image.LANCZOS)

    # 嵌入 sRGB 配置文件（Apple 校验色彩空间）
    icc = None
    if os.path.exists(SRGB):
        icc = open(SRGB, "rb").read()

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    save_kw = dict(optimize=True, compress_level=9)
    if icc:
        save_kw["icc_profile"] = icc
    im.save(OUT, "PNG", **save_kw)

    size = os.path.getsize(OUT) // 1024
    print("═" * 58)
    print("  App Store 图标合规检查")
    print("═" * 58)
    print(f"  {os.path.relpath(OUT, RV)}  {size} KB\n")

    ok, items = check(OUT)
    for name, good, detail in items:
        print(f"  {'✅' if good else '❌'} {name:<24} {detail}")

    print()
    if ok:
        print("  全部通过 ✅ 可直接上传 App Store Connect")
    else:
        print("  存在问题 ❌")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
