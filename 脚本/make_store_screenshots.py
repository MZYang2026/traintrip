#!/usr/bin/env python3
"""哐当哐当 · App Store 截屏（真实 App 界面）

生成 App Store Connect「App 预览和截屏」需要的**设备截屏**。

## ⚠️ 这不是宣传图

| 槽位 | 内容 | 允许文字？ |
|---|---|---|
| 产品页面宣传图（标题和搜索结果）| 纯设计图 | ✅ 允许 |
| **App 预览和截屏** | **必须展示真实 App 界面** | ❌ 不加文案更安全 |

Apple 明确要求截屏展示 actual app UI，
所以这里用**模拟器实拍**的界面，不做任何排版。

## Apple 官方规格（screenshot specifications, 2026）

| 尺寸类 | 竖屏 | 横屏 | 状态 |
|---|---|---|---|
| **6.9"**（16/17/18 Pro Max）| 1320×2868 | **2868×1320** | **主力类，必传** |
| **6.3"**（15/16/17/18 Pro, 14 Pro）| 1206×2622 | **2622×1206** | 零缩放 |
| iPad Pro 13" | 2064×2752 | 2752×2064 | 本 App 支持 iPad，必传 |

**只传 6.9" 一套也是合规的**（Apple 自动缩放给其他机型），
但我们同时出 6.3"——模拟器原生分辨率，零缩放最清晰。

## 硬性要求

| 要求 | 说明 |
|---|---|
| **不能有 alpha 通道** | 哪怕所有像素全不透明，**带 alpha 的 PNG 一样被拒** |
| **sRGB 或 Display P3** | ⚠️ **绝不能 CMYK**，会被拒 |
| 每张 ≤ 10 MB | 超了要压 |
| 不加人为圆角 | 系统自己加 |
| PNG / JPEG | 两种都行 |

⚠️ 模拟器截出来的是 **RGBA**（alpha 全 255 但通道在），
**必须转成 RGB**，否则 App Store Connect 会拒。

## 用法

    python3 脚本/make_store_screenshots.py
"""

import io
import os

from PIL import Image
import numpy as np

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(RV, "素材", "商店截屏", "原始")
OUT = os.path.join(RV, "素材", "商店截屏", "成品")
SRGB = "/System/Library/ColorSync/Profiles/sRGB Profile.icc"

# 原始截图（模拟器实拍，2622×1206，转正后横屏）
SOURCES = [
    ("01_列表页", "01_列表页_横.png"),
    ("02_cp03", "04_cp03_播放_横.png"),
    ("03_cp02", "03_cp02_播放_横.png"),
    ("04_cp04", "05_cp04_播放_横.png"),
    ("05_cp05", "06_cp05_播放_横.png"),
    ("06_设置页", "08_设置页_横.png"),
]

# iPad 用 iPad 模拟器实拍（TARGETED_DEVICE_FAMILY 含 2，iPad 截屏必需）
IPAD_SOURCES = [
    ("01_列表页", "iPad_列表页_横.png"),
    ("02_cp03", "iPad_cp03_播放_横.png"),
    ("03_cp02", "iPad_cp02_播放_横.png"),
    ("04_cp04", "iPad_cp04_播放_横.png"),
    ("05_cp05", "iPad_cp05_播放_横.png"),
]

# (后缀, 宽, 高)  —— 横屏
TARGETS = [
    ("6.9", 2868, 1320),   # 主力类
    ("6.3", 2622, 1206),   # 模拟器原生，零缩放
]

# iPad Pro 13"：模拟器原生分辨率，零缩放
IPAD_TARGET = ("iPad13", 2752, 2064)

MAX_MB = 10


def flatten_rgb(path):
    """去掉 alpha 通道，转成完全不透明的 RGB。

    ⚠️ 模拟器截图是 RGBA（alpha 全 255），但 Apple 明确禁止带 alpha。
    """
    im = Image.open(path).convert("RGBA")
    a = np.asarray(im)
    alpha = a[:, :, 3]
    if alpha.min() < 255:
        # 真有透明像素 → 合成到白底（App 界面不该有透明，这里是兜底）
        bg = Image.new("RGB", im.size, (255, 255, 255))
        bg.paste(im, (0, 0), im.split()[3])
        return bg
    # alpha 全 255 → 直接丢通道
    return Image.fromarray(a[:, :, :3])


def main():
    os.makedirs(OUT, exist_ok=True)
    icc = open(SRGB, "rb").read() if os.path.exists(SRGB) else None
    if icc is None:
        print("⚠️ 找不到系统 sRGB profile，色彩空间标注会缺失")

    print("═" * 62)
    print("  App Store 截屏（真实 App 界面）")
    print("═" * 62)

    made = 0
    for suffix, W, H in TARGETS:
        print(f"\n  【{suffix}\"】{W}×{H}")
        for name, src_name in SOURCES:
            src = os.path.join(SRC, src_name)
            if not os.path.exists(src):
                print(f"    ⚠️  缺源图 {src_name}")
                continue

            im = flatten_rgb(src)
            if im.size != (W, H):
                im = im.resize((W, H), Image.LANCZOS)

            dst = os.path.join(OUT, f"截屏-{suffix}-{name}.png")
            kw = dict(optimize=True, compress_level=9)
            if icc:
                kw["icc_profile"] = icc
            im.save(dst, "PNG", **kw)

            # 体积检查（Apple 上限 10MB/张）
            mb = os.path.getsize(dst) / 1024 / 1024
            too_big = mb > MAX_MB
            print(f"    {'❌ 超限' if too_big else '✅'} {os.path.basename(dst):<34} "
                  f"{mb:.1f} MB")
            if too_big:
                jpg = dst.replace(".png", ".jpg")
                im.save(jpg, "JPEG", quality=92, optimize=True, progressive=True)
                print(f"       → 改存 JPEG {os.path.getsize(jpg)/1024/1024:.1f} MB")
            made += 1

    # ── iPad ──
    suffix, W, H = IPAD_TARGET
    print(f"\n  【iPad Pro 13\"】{W}×{H}")
    for name, src_name in IPAD_SOURCES:
        src = os.path.join(SRC, src_name)
        if not os.path.exists(src):
            print(f"    ⚠️  缺源图 {src_name}")
            continue
        im = flatten_rgb(src)
        if im.size != (W, H):
            im = im.resize((W, H), Image.LANCZOS)
        dst = os.path.join(OUT, f"截屏-{suffix}-{name}.png")
        kw = dict(optimize=True, compress_level=9)
        if icc:
            kw["icc_profile"] = icc
        im.save(dst, "PNG", **kw)
        mb = os.path.getsize(dst) / 1024 / 1024
        print(f"    {'❌ 超限' if mb > MAX_MB else '✅'} {os.path.basename(dst):<34} {mb:.1f} MB")
        made += 1

    # ── 校验 ──
    print("\n  校验（sips 读文件真实元数据）")
    sample = os.path.join(OUT, f"截屏-6.9-{SOURCES[0][0]}.png")
    if os.path.exists(sample):
        os.system(f'  sips -g pixelWidth -g pixelHeight -g hasAlpha -g space '
                  f'"{sample}" 2>/dev/null | tail -4 | sed "s/^/    /"')

    print(f"\n  共 {made} 张")
    print()
    print("  上传位置：App Store Connect → App 信息 → 产品页面信息")
    print("            → App 预览和截屏 → 选设备 tab → 拖入对应尺寸")
    print()
    print("  ⚠️ 截屏必须展示真实 App 界面（Apple 审核要求），故不加文案")
    print("  ⚠️ 已去掉 alpha 通道、色彩空间标注为 sRGB")


if __name__ == "__main__":
    main()
