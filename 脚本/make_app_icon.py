#!/usr/bin/env python3
"""哐当哐当 · App 图标生成

用 App **自己的素材**合成图标，而不是 AI 生成——
好处：
  1. 零成本（不消耗图像生成的额度）
  2. 风格与 App 内实际视觉完全统一（图标即产品的一部分）
  3. 可复现、可微调

## 设计

把四层视差"压"进一枚方形图标：
  · 天空（暖金渐变）—— 取 A 层素材
  · 远山剪影 —— 取 B 层素材压暗
  · 草甸前景 —— 取 C 层素材压暗
  · 车窗圆角矩形 —— 暗示"从车窗看出去"

iOS 图标会被系统自动加圆角，所以**不要**自己画圆角。

## 用法

    python3 脚本/make_app_icon.py
"""

import io
import os

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINES = os.path.join(RV, "assets", "lines")
ICON_DIR = os.path.join(
    RV, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")

# ⚠️ 源图必须是 2048：App Store 要求 1024@2x = 2048×2048。
#    用 1024 源会导致 asset catalog 编译出损坏资源
#    （包内读取报 "broken data stream"）。
SIZE = 2048


def band(path, top, bottom, w, h):
    """从素材里取一段垂直带，缩放到 w×h。"""
    im = Image.open(path).convert("RGB")
    sw, sh = im.size
    crop = im.crop((0, int(sh * top), sw, int(sh * bottom)))
    return crop.resize((w, h), Image.LANCZOS)


def darken(im, factor=0.42):
    """压暗成剪影。"""
    return ImageEnhance.Brightness(im).enhance(factor)


def build():
    """iOS 图标设计原则：极简、大形、高对比。

    ⚠️ 缩到 60×60 仍能认出来——所以：
      · 不用细线条（车窗框在小尺寸会糊成灰边）
      · 只保留三个大形：天空 / 山脊 / 草甸
      · 一轮落日作唯一焦点
      · 三段**重叠**衔接（不留缝、不露底）
      · 明度从亮到暗递减，缩小时仍能分出层次
    """
    W = H = SIZE
    canvas = Image.new("RGB", (W, H), (12, 14, 22))

    def vfade(img, power):
        """垂直渐隐遮罩：上边缘透明→实心。"""
        w, h = img.size
        m = Image.new("L", (w, h), 0)
        d = ImageDraw.Draw(m)
        for y in range(h):
            t = min(1.0, (y / h) ** power)
            d.line([(0, y), (w, y)], fill=int(255 * t))
        return m

    def dfade(img, power):
        """垂直渐隐遮罩：下边缘实心→透明。"""
        w, h = img.size
        m = Image.new("L", (w, h), 0)
        d = ImageDraw.Draw(m)
        for y in range(h):
            t = min(1.0, (y / h) ** power)
            d.line([(0, y), (w, y)], fill=int(255 * (1 - t)))
        return m

    # ── 天空：暖金黄昏，0~62%（提亮，保证小尺寸也亮）──
    sky = band(os.path.join(LINES, "cd-cp03-a_001.jpg"), 0.0, 0.44, W, int(H * 0.62))
    sky = ImageEnhance.Brightness(sky).enhance(1.22)
    canvas.paste(sky, (0, 0), dfade(sky, 1.5))

    # ── 远山：30%~78%，压到中间调（保留雪的亮部细节）──
    mtn = band(os.path.join(LINES, "cd-cp03-b_001.jpg"), 0.30, 0.78, W, int(H * 0.48))
    mtn = darken(mtn, 0.72).filter(ImageFilter.GaussianBlur(0.8))
    canvas.paste(mtn, (0, int(H * 0.30)), vfade(mtn, 2.2))

    # ── 草甸：78%~100%，纯剪影（最暗，占比小）──
    grass = band(os.path.join(LINES, "cd-cp03-c_001.jpg"), 0.76, 1.0, W, int(H * 0.22))
    grass = darken(grass, 0.26)
    canvas.paste(grass, (0, int(H * 0.78)), vfade(grass, 2.6))

    # ── 落日：唯一焦点，落在山脊线上方 ──
    cx, cy = int(W * 0.70), int(H * 0.285)
    r = int(W * 0.040)
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([cx - r * 2.8, cy - r * 2.8, cx + r * 2.8, cy + r * 2.8],
               fill=(255, 186, 104, 70))
    glow = glow.filter(ImageFilter.GaussianBlur(W * 0.022))
    canvas = Image.alpha_composite(canvas.convert("RGBA"), glow).convert("RGB")

    d = ImageDraw.Draw(canvas)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 216, 148))

    return canvas


def main():
    """从 Contents.json 读取每个尺寸的期望值，生成对应文件。

    ⚠️ **必须从 Contents.json 读，不能硬编码尺寸表**——
       硬编码会生成清单里没有的多余文件（如 1024@2x），
       也可能与清单期望不符，导致 asset catalog 编译出损坏资源
       （包内读取报 "broken data stream"）。
    """
    import json

    os.makedirs(ICON_DIR, exist_ok=True)
    master = build()

    cj_path = os.path.join(ICON_DIR, "Contents.json")
    with io.open(cj_path, encoding="utf-8") as f:
        cj = json.load(f)

    # 清理不在清单里的多余图标
    expected = {im["filename"] for im in cj["images"] if im.get("filename")}
    removed = 0
    for f in os.listdir(ICON_DIR):
        if f.endswith(".png") and f not in expected:
            os.remove(os.path.join(ICON_DIR, f))
            removed += 1
    if removed:
        print(f"  ✓ 清理多余文件 {removed} 个")

    print(f"  源图 {master.size[0]}×{master.size[1]}")
    for im in cj["images"]:
        fn = im.get("filename")
        if not fn:
            continue
        size = im["size"]            # 形如 "20x20" / "83.5x83.5"
        scale = im.get("scale", "1x") # 形如 "3x"
        # ⚠️ 尺寸可能是小数（83.5x83.5），必须用 float 解析
        base = float(size.split("x")[0])
        mult = float(scale[:-1])
        px = int(round(base * mult))

        master.resize((px, px), Image.LANCZOS).save(os.path.join(ICON_DIR, fn))
        print(f"  ✓ {fn:<38} {px}×{px}")

    # 预览（给用户看）
    prev = os.path.join(RV, "素材", "商店截屏", "成品", "icon_preview.jpg")
    os.makedirs(os.path.dirname(prev), exist_ok=True)
    bg = Image.new("RGB", (560, 560), (245, 245, 247))
    bg.paste(master.resize((480, 480), Image.LANCZOS), (40, 40))
    bg.save(prev, quality=92)
    print(f"  ✓ 预览: {os.path.relpath(prev, RV)}")


if __name__ == "__main__":
    main()
