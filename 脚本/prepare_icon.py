#!/usr/bin/env python3
"""哐当哐当 · App 图标处理与多尺寸输出

把 1024×1024 设计图处理成符合 App Store / Google Play 要求的图标。

## 处理三件事

### 1. 裁掉外部浅色底
原图把铭牌放在浅灰底上。App 图标必须**铺满画布**，
否则系统圆角后会出现"底色框套铭牌"。

### 2. 方角化
铭牌本身是圆角方形，系统图标遮罩**还会再套一层圆角**，
结果是"大圆角套小圆角"。把铭牌外的浅色填成金属色，得到方形金属牌。

### 3. 输出全部尺寸
- iOS：从 `AppIcon.appiconset/Contents.json` 读取每个尺寸的期望值
- Android：mipmap-mdpi…xxxhdpi 的 48/72/96/144/192
- App Store Connect：1024×1024 PNG（无 alpha）

## 关键技巧：flood fill 定位边界

⚠️ 不能用"逐行找最外侧非白像素"——那会把铭牌**内部**的浅色区
（景泰蓝釉面高光）也当成外部底色给填掉，图中间多出一条白带。

正确做法：**flood fill**，只染"与画布边缘连通"的浅色。
且需**多轮渐进**（阈值 30→200），因为单轮会被铭牌外的阴影阻断。

## 用法

    python3 脚本/prepare_icon.py [源图路径]
"""

import io
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFilter
import numpy as np

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_DIR = os.path.join(RV, "素材", "商店截屏", "原始")
OUT_DIR = os.path.join(RV, "素材", "商店截屏", "成品")
IOS_ICON = os.path.join(
    RV, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
ANDROID_RES = os.path.join(RV, "android", "app", "src", "main", "res")

MASTER = 1024
MARKER = (255, 0, 255)

# Android 各密度目录 → 边长
ANDROID = [
    ("mipmap-mdpi", 48),
    ("mipmap-hdpi", 72),
    ("mipmap-xhdpi", 96),
    ("mipmap-xxhdpi", 144),
    ("mipmap-xxxhdpi", 192),
]


def find_outside(img):
    """找出与画布边缘连通的"外部底色区"。

    ⚠️ 判据不能只用亮度，也不能只用色相：
       · 亮度阈值太宽松 → 穿透金属高光，把整个铭牌都填掉
       · 只用暖色(R>B) → 金属边框的**白亮高光**漏判，
         flood fill 会从四角穿透进去，整个图标变成浅色
       · 只用暖色 → 景泰蓝(R<B)也被当底色

    故用三合一判定"属于铭牌"：
       1. 暖色金属    R - B > 8
       2. 景泰蓝釉面  B - R > 15
       3. 金属暗部    亮度 < 130
    白色云朵不满足任何一条，但它被金属边框包围、
    不与画布边缘连通，因此安全。
    """
    a = np.asarray(img.convert("RGB")).astype(int)
    h, w = a.shape[:2]

    r, g, b = a[:, :, 0], a[:, :, 1], a[:, :, 2]
    lum = (r + g + b) / 3.0
    is_plate = ((r - b) > 8) | ((b - r) > 15) | (lum < 130)

    # 在铭牌掩码上做 flood fill：铭牌处阻挡，其余可染
    block = Image.fromarray((is_plate * 255).astype(np.uint8))
    work = Image.new("L", (w, h), 0)
    work.paste(255, (0, 0), block)

    # L 模式图上 floodfill 的颜色必须是 int
    FILLED = 128
    for seed in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]:
        if work.getpixel(seed) == 0:
            ImageDraw.floodfill(work, seed, FILLED, thresh=0)
    filled = np.asarray(work)
    return filled == FILLED


def plate_bbox(img):
    """铭牌本体包围盒（按"非近白"判定）。

    用亮度而非 flood fill 来定位：
    铭牌是暗色实体，外部底色是浅灰，亮度区分最直接。
    """
    a = np.asarray(img.convert("RGB")).astype(int)
    nonwhite = a.sum(axis=2) < 700
    rows = np.where(nonwhite.any(axis=1))[0]
    cols = np.where(nonwhite.any(axis=0))[0]
    if len(rows) == 0 or len(cols) == 0:
        h, w = a.shape[:2]
        return 0, 0, w, h
    return int(cols.min()), int(rows.min()), \
        int(cols.max()) + 1, int(rows.max()) + 1


def sample_metal(img, outside):
    """采样铭牌的金属本色（暖金）。

    ⚠️ 不能用"铭牌像素亮度中位"——那会把阴影暗部与
       冷调过渡带混进来，填出来的角是**灰紫色** (126,114,114)，
       与铭牌的暖金对不上，看着像脏边。

    改为：按**暖度**（R-B）排序，取最暖的那 25% 像素的中位——
    那是金属受光面的本色，接近 (160,125,72)。
    """
    a = np.asarray(img.convert("RGB")).astype(float)
    lum = a.sum(axis=2) / 3.0
    warmth = a[:, :, 0] - a[:, :, 2]

    plate = (lum < 235) & (~outside)
    if plate.sum() < 100:
        return np.array([150, 120, 70])

    pw = warmth[plate]
    thr = np.percentile(pw, 75)
    band = plate & (warmth >= thr)
    if band.sum() < 50:
        band = plate
    return np.median(a[band], axis=0)


def square_off(img, outside, metal):
    """把外部浅色区填成金属色 → 方形金属牌。

    ⚠️ **不要用 paste + mask 混合**：
       `paste(src, box, mask)` 的语义是"mask=255 处用 src，
       mask=0 处**保持目标图原样**"。
       若目标是纯金属色、mask 取 outside，则
       **非 outside 区域（真正的铭牌）会保持金属色**——
       整个图标被刷成一块金属板。
       正确做法：用 numpy 直接赋值 + 羽化 alpha 混合。
    """
    a = np.asarray(img.convert("RGB")).astype(np.float32)
    h, w = a.shape[:2]
    m = np.array(metal, dtype=np.float32)

    # 羽化外部掩码：1=完全外部，0=完全铭牌
    mask_img = Image.fromarray((outside * 255).astype(np.uint8))
    alpha = np.asarray(mask_img.filter(ImageFilter.GaussianBlur(2.0)),
                      dtype=np.float32) / 255.0
    alpha = alpha[:, :, None]

    blended = a * (1 - alpha) + m.reshape(1, 1, 3) * alpha
    return Image.fromarray(np.clip(blended, 0, 255).astype(np.uint8))


def build_master(src):
    """裁切 + 方角化 → 1024×1024 母版。

    ⚠️ 裁剪用**紧贴 bbox**（不做中心正方形）：
       铭牌本身的正方形轮廓在 bbox 里已包含阴影带来的偏差，
       强制正方形会改变构图比例。紧贴裁剪后外部底色只剩四角，
       flood fill 只需填那四块，稳妥得多。
    """
    img = Image.open(src).convert("RGB")

    x0, y0, x1, y1 = plate_bbox(img)
    print(f"  铭牌 bbox ({x0},{y0})-({x1},{y1})  {x1-x0}×{y1-y0}")
    img = img.crop((x0, y0, x1, y1)).resize((MASTER, MASTER), Image.LANCZOS)

    # 方角化
    outside = find_outside(img)
    metal = sample_metal(img, outside)
    print(f"  外部底色占比 {outside.mean()*100:.1f}%")
    return square_off(img, outside, metal)


def write_ios(master):
    """按 Contents.json 生成 iOS 全部尺寸。

    ⚠️ **必须从 Contents.json 读期望值**，不能硬编码：
       硬编码会生成清单外的多余文件，或与清单期望不符，
       导致 asset catalog 编译出损坏资源。
    """
    cj_path = os.path.join(IOS_ICON, "Contents.json")
    with io.open(cj_path, encoding="utf-8") as f:
        cj = json.load(f)

    expected = {im["filename"] for im in cj["images"] if im.get("filename")}

    removed = 0
    for f in os.listdir(IOS_ICON):
        if f.endswith(".png") and f not in expected:
            os.remove(os.path.join(IOS_ICON, f))
            removed += 1
    if removed:
        print(f"  清理多余文件 {removed} 个")

    n = 0
    for im in cj["images"]:
        fn = im.get("filename")
        if not fn:
            continue
        base = float(im["size"].split("x")[0])
        mult = float(im.get("scale", "1x")[:-1])
        px = int(round(base * mult))
        master.resize((px, px), Image.LANCZOS).save(
            os.path.join(IOS_ICON, fn))
        n += 1
    print(f"  iOS: {n} 个尺寸 → {os.path.relpath(IOS_ICON, RV)}")
    return n


def write_android(master):
    """生成 Android 启动图标。"""
    n = 0
    for folder, px in ANDROID:
        d = os.path.join(ANDROID_RES, folder)
        if not os.path.isdir(d):
            continue
        master.resize((px, px), Image.LANCZOS).save(
            os.path.join(d, "ic_launcher.png"))
        n += 1
    print(f"  Android: {n} 个密度 → android/app/src/main/res/")
    return n


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        RAW_DIR, "app_icon_source.jpg")
    if not os.path.exists(src):
        print(f"✗ 找不到源图：{src}")
        return 1

    print("═" * 58)
    print("  App 图标处理")
    print("═" * 58)
    master = build_master(src)

    # 母版
    os.makedirs(RAW_DIR, exist_ok=True)
    raw = os.path.join(RAW_DIR, "app_icon_master.jpg")
    master.save(raw, "JPEG", quality=96)
    print(f"  ✓ 母版 {os.path.relpath(raw, RV)}")

    # App Store Connect 用：1024 PNG（无 alpha、无圆角）
    os.makedirs(OUT_DIR, exist_ok=True)
    asc = os.path.join(OUT_DIR, "AppStore-1024.png")
    master.save(asc, "PNG")
    print(f"  ✓ App Store 1024 {os.path.relpath(asc, RV)}")

    write_ios(master)
    write_android(master)

    # 预览
    prev = os.path.join(OUT_DIR, "icon_preview.jpg")
    bg = Image.new("RGB", (560, 560), (240, 240, 242))
    bg.paste(master.resize((480, 480), Image.LANCZOS), (40, 40))
    bg.save(prev, quality=93)
    print(f"  ✓ 预览 {os.path.relpath(prev, RV)}")

    # 校验
    a = np.asarray(master.convert("RGB")).astype(int)
    corners = [a[3, 3], a[3, -4], a[-4, 3], a[-4, -4]]
    ok = all(sum(c) < 660 for c in corners)
    print(f"  {'✅' if ok else '❌'} 四角已填成金属色（无白边）")
    print(f"  {'✅' if master.mode == 'RGB' else '❌'} 无 alpha 通道")
    return 0


if __name__ == "__main__":
    sys.exit(main())
