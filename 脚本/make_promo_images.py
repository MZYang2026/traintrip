#!/usr/bin/env python3
"""哐当哐当 · App Store 创意素材（产品页面宣传图）

生成 App Store Connect「产品页面信息 → 标题和搜索结果」需要的
**创意素材**（creative assets）。

## ⚠️ Apple 官方规格（Creative assets specifications）

| 展示位置 | 比例 | 分辨率 | 支持格式 |
|---|---|---|---|
| 产品页面标题 | 21:9 | 3840 × 1646 | jpg / png |
| | 16:9 | 5244 × 2950 | **仅 png** |
| 搜索结果 | 3:2 | 1920×1280 ~ 3840×2560 | jpg / png |
| | 16:9 | 5244 × 2950 | **仅 png** |

**两个坑**：
1. **5244×2950 只接受 PNG**——给 JPEG 会报"尺寸/格式错误"（踩过）
2. 「搜索结果」tab 还有 **3:2** 的独立规格，比例与 16:9 不同，
   Apple 会**裁切**——所以要单独做，不能只靠一张 16:9 应付

另外：这些图**不能含 alpha 通道或透明度**。

## 内容原则

Apple 提示：关键内容要留在**可见裁剪范围**内。
所以 3:2 那张把文字放在**中央安全区**（上下留够余量），
16:9 和 21:9 则可以往下压。

## 宣传图文案规矩

✅ 允许：App 名、场景描述、内容说明
❌ 禁止：价格、"免费"、"限时"、"促销"、折扣、获奖声明
（Apple 审核会因此退回）

## 用法

    python3 脚本/make_promo_images.py
"""

import os

from PIL import Image, ImageDraw, ImageFont

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINES = os.path.join(RV, "assets", "lines")
OUT = os.path.join(RV, "素材", "商店截屏", "成品")
FONT_PATH = "/System/Library/Fonts/Hiragino Sans GB.ttc"

# (文件名, 宽, 高, 文案纵向位置模式)
TARGETS = [
    ("6.7-宣传图-16x9", 5244, 2950, "bottom"),
    ("标题-21x9", 3840, 1646, "bottom"),
    ("搜索结果-3x2", 3840, 2560, "center"),
]

SEG = "cp03"   # 康定·黄昏雪山——最有辨识度
FRAME = 1      # 图带内第几张（各层同序号 = 视差同一时刻）

# 各层在画布上的占位（对齐 lib/core/engine/kinematics.dart 的 kDefaultBands）
LAYERS = [
    ("a", 0.00, 0.56, True),
    ("b", 0.30, 0.38, True),
    ("c", 0.55, 0.36, True),
    ("d", 0.78, 0.26, False),
]

TITLE = ["在行驶的列车上，", "看变换的风景"]
SUBTITLE = "成都 → 拉萨 · 5 段风景 · 51 分钟"


def font(size, bold=False):
    return ImageFont.truetype(FONT_PATH, size, index=0 if bold else 1)


def band(letter, w, h):
    """取某层的图带，缩放到 w×h。"""
    path = os.path.join(LINES, f"cd-{SEG}-{letter}_{FRAME+1:03d}.jpg")
    if not os.path.exists(path):
        for i in range(1, 6):
            p = os.path.join(LINES, f"cd-{SEG}-{letter}_{i:03d}.jpg")
            if os.path.exists(p):
                path = p
                break
    return Image.open(path).convert("RGB").resize((w, h), Image.LANCZOS)


def compose(W, H, mode):
    """合成纯风景宣传图。mode: 'bottom' | 'center'"""
    canvas = Image.new("RGB", (W, H), (10, 12, 18))

    for letter, top, height, fade in LAYERS:
        lh = int(H * height)
        lt = int(H * top)
        layer = band(letter, W, lh)

        mask = Image.new("L", (W, lh), 255)
        md = ImageDraw.Draw(mask)
        ramp = int(lh * 0.22)
        for y in range(ramp):
            md.line([(0, y), (W, y)], fill=int(255 * (y / ramp) ** 1.6))
        if fade:
            for y in range(ramp):
                yy = lh - 1 - y
                v = int(255 * (y / ramp) ** 1.6)
                md.line([(0, yy), (W, yy)], fill=min(mask.getpixel((0, yy)), v))

        canvas.paste(layer, (0, lt), mask)

    d = ImageDraw.Draw(canvas)

    # ── 渐变压暗，保证文字可读 ──
    g0 = int(H * 0.58) if mode == "bottom" else int(H * 0.28)
    grad = Image.new("L", (W, H), 0)
    gd = ImageDraw.Draw(grad)
    for y in range(g0, H):
        t = (y - g0) / max(1, H - g0)
        gd.line([(0, y), (W, y)], fill=int(170 * t * t))
    canvas.paste(Image.new("RGB", (W, H), (0, 0, 0)), (0, 0), grad)

    # ── 文案 ──
    t_size = int(H * (0.088 if mode == "bottom" else 0.072))
    s_size = int(H * (0.036 if mode == "bottom" else 0.030))

    if mode == "bottom":
        y = int(H * 0.695)
        for line in TITLE:
            d.text((W // 2, y), line, font=font(t_size, bold=True),
                   fill=(255, 252, 245), anchor="mm")
            y += int(t_size * 1.18)
        d.text((W // 2, int(H * 0.945)), SUBTITLE, font=font(s_size),
               fill=(196, 202, 206), anchor="mm")
    else:
        # 3:2 会被 Apple 裁切 → 文字放中央安全区
        y = int(H * 0.44)
        for line in TITLE:
            d.text((W // 2, y), line, font=font(t_size, bold=True),
                   fill=(255, 252, 245), anchor="mm")
            y += int(t_size * 1.20)
        d.text((W // 2, int(H * 0.62)), SUBTITLE, font=font(s_size),
               fill=(200, 206, 210), anchor="mm")

    return canvas


def verify(path, W, H):
    """校验：尺寸精确 / 无 alpha。"""
    im = Image.open(path)
    return im.size == (W, H) and im.mode == "RGB"


def main():
    os.makedirs(OUT, exist_ok=True)
    print("═" * 60)
    print("  App Store 创意素材（产品页面宣传图）")
    print("═" * 60)

    for name, W, H, mode in TARGETS:
        img = compose(W, H, mode)

        # ⚠️ 格式策略（Apple 规格）：
        #   5244×2950 **只接受 .png** → 必须 PNG
        #   3840×1646 / 3840×2560 接受 .jpg → 额外给一份 JPEG（体积小得多）
        png = os.path.join(OUT, f"{name}.png")
        img.save(png, "PNG", optimize=True, compress_level=9)
        ok = verify(png, W, H)
        print(f"  {'✅' if ok else '❌'} {os.path.relpath(png, RV):<52} "
              f"{W}×{H}  {os.path.getsize(png)//1024} KB  PNG/RGB")

        if not name.endswith("16x9"):
            jpg = os.path.join(OUT, f"{name}.jpg")
            img.save(jpg, "JPEG", quality=92, optimize=True, progressive=True)
            print(f"  {'✅' if img.size == (W, H) else '❌'} "
                  f"{os.path.relpath(jpg, RV):<52} "
                  f"{W}×{H}  {os.path.getsize(jpg)//1024} KB  JPEG")

    print()
    print("  上传位置：App Store Connect → App 信息 → 产品页面信息")
    print("            → 标题和搜索结果")
    print()
    print("  ┌ 标题 tab      → 6.7-宣传图-16x9.png（通用）")
    print("  │                或 标题-21x9.png（21:9 原生比例）")
    print("  └ 搜索结果 tab  → 6.7-宣传图-16x9.png（通用）")
    print("                   或 搜索结果-3x2.png（3:2 原生比例）")
    print()
    print("  ⚠️ 全部为 PNG（5244×2950 只接受 PNG），无 alpha 通道")
    print("  ⚠️ 宣传图禁止出现价格/免费/促销/折扣 —— 会退回")


if __name__ == "__main__":
    main()
