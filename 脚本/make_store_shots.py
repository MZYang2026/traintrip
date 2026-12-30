#!/usr/bin/env python3
"""哐当哐当 · App Store 营销截屏合成

把模拟器截图（横屏）合成成 App Store 用的竖版营销图。

## 为什么不用原生截图直接上传

App 是**强制横屏**的，而 App Store 的 iPhone 截屏位是竖排的。
直接上传横屏图在搜索结果页会显示得很小、被裁切。
行业通行做法是「竖版画布 + 横屏画面 + 文案」——本脚本做的就是这件事。

## 输出尺寸

| 用途 | 尺寸 |
|---|---|
| 6.7"（iPhone 15/16 Pro Max）| 1290 × 2796 |
| 6.5"（iPhone 11/12/13 Pro Max）| 1242 × 2688 |

两种尺寸都必需——App Store Connect 从 2024 年起两者都要。

## ASO 考虑

- **搜索结果页只显示前 3 张**，所以第 1~3 张必须覆盖最核心的搜索意图
  （列车风景 / 雪山 / 峡谷），第 4~6 张再展开细节
- 每张图 = 一个卖点 + 一组关键词
- 标题用**用户会搜的词**（风景、列车、雪山），不用营销黑话

## 布局

横屏原图放进竖版画布后天然很矮（宽高比约 2.17:1），
单张会留大片空白。故采用**主图 + 副图**双图布局，纵向更饱满。

## 用法

    python3 脚本/make_store_shots.py
"""

import os

from PIL import Image, ImageDraw, ImageFont

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(RV, "素材", "商店截屏", "原始")
OUT = os.path.join(RV, "素材", "商店截屏", "成品")
ICON = os.path.join(RV, "ios", "Runner", "Assets.xcassets",
                      "AppIcon.appiconset", "Icon-App-1024x1024@1x.png")

FONT_PATH = "/System/Library/Fonts/Hiragino Sans GB.ttc"
FONT_LIGHT = 1   # W3
FONT_BOLD = 0    # W6

SIZES = [
    ("6.7", 1290, 2796),
    ("6.5", 1242, 2688),
]

# 每张图：主图 + 副图 + 文案
SHOTS = [
    {
        "main": "01_列表页_横.png",
        "sub_img": "06_cp05_播放_横.png",
        "title": ["在行驶的列车上，", "看变换的风景"],
        "sub": "成都 → 拉萨 · 5 段风景 · 51 分钟",
        "tag": "不用去远方，打开就能看",
    },
    {
        "main": "04_cp03_播放_横.png",
        "sub_img": "05_cp04_播放_横.png",
        "title": ["雪山在窗外", "缓缓铺开"],
        "sub": "康定 · 黄昏的高原草甸，牦牛群走过",
        "tag": "四层视差，远山几乎不动，近景飞快掠过",
    },
    {
        "main": "03_cp02_播放_横.png",
        "sub_img": "07_隧道黑场_横.png",
        "title": ["雨雾笼着", "夹岸的山"],
        "sub": "雅安 · 峡谷、稻田与输电铁塔",
        "tag": "进隧道、停站、与他车会车",
    },
    {
        "main": "05_cp04_播放_横.png",
        "sub_img": "04_cp03_播放_横.png",
        "title": ["云在森林", "上空走动"],
        "sub": "林芝 · 清晨的原始森林与雅鲁藏布江",
        "tag": "省电模式可用，不打扰你",
    },
    {
        "main": "06_cp05_播放_横.png",
        "sub_img": "03_cp02_播放_横.png",
        "title": ["离拉萨", "只剩一站"],
        "sub": "雪山、蓝天，与河谷的尽头",
        "tag": "记住你看到哪里，随时继续",
    },
    {
        "main": "08_设置页_横.png",
        "sub_img": "01_列表页_横.png",
        "title": ["不留一条", "广告"],
        "sub": "不收集任何信息，不做任何追踪",
        "tag": "纯风景，安静地陪着你",
    },
]


def font(size, bold=False):
    return ImageFont.truetype(FONT_PATH, size, index=FONT_BOLD if bold else FONT_LIGHT)


def paste_screen(img, d, path, x0, y0, tw, radius):
    """贴一张带圆角黑边的横屏画面。"""
    s = Image.open(path).convert("RGB")
    th = int(s.size[1] * tw / s.size[0])
    s = s.resize((tw, th), Image.LANCZOS)

    # 外框（模拟屏幕黑边）
    d.rounded_rectangle(
        [x0 - 5, y0 - 5, x0 + tw + 5, y0 + th + 5],
        radius=radius + 5, fill=(24, 24, 26),
    )
    mask = Image.new("L", (tw, th), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, tw - 1, th - 1], radius=radius, fill=255,
    )
    img.paste(s, (x0, y0), mask)
    return th


def build(shot, W, H):
    img = Image.new("RGB", (W, H), (8, 8, 10))
    d = ImageDraw.Draw(img)

    # ── 顶部：品牌 ──
    d.text((W // 2, int(H * 0.038)), "哐当哐当",
           font=font(int(W * 0.030), bold=True),
           fill=(226, 220, 204), anchor="mm")

    # ── 主标题 ──
    t_size = int(W * 0.088)
    y = int(H * 0.098)
    for line in shot["title"]:
        d.text((W // 2, y), line, font=font(t_size, bold=True),
               fill=(255, 252, 245), anchor="mm")
        y += int(t_size * 1.26)

    # ── 副标题 ──
    y += int(W * 0.010)
    d.text((W // 2, y), shot["sub"], font=font(int(W * 0.036)),
           fill=(160, 170, 178), anchor="mm")

    # ── 主图 ──
    margin = int(W * 0.040)
    tw = W - margin * 2
    y += int(H * 0.036)
    main_path = os.path.join(SRC, shot["main"])
    if os.path.exists(main_path):
        th = paste_screen(img, d, main_path, margin, y, tw, int(W * 0.030))
        y += th

    # ── 副图（略窄，错落感）──
    y += int(H * 0.024)
    sub_path = os.path.join(SRC, shot["sub_img"])
    if os.path.exists(sub_path):
        tw2 = int(tw * 0.80)
        x2 = (W - tw2) // 2
        th2 = paste_screen(img, d, sub_path, x2, y, tw2, int(W * 0.026))
        y += th2

    # ── 底部文案（紧跟画面，不固定位置）──
    y += int(H * 0.036)
    d.text((W // 2, y), shot["tag"], font=font(int(W * 0.040)),
           fill=(206, 212, 216), anchor="mm")
    y += int(H * 0.036)
    d.text((W // 2, y), "成都平原 · 雅安 · 康定 · 林芝 · 拉萨",
           font=font(int(W * 0.028)), fill=(104, 110, 116), anchor="mm")

    # ── 收尾：App 图标 + 一句话 ──
    #    让底部留白成为有意的留白，而不是"没排满"
    iy = y + int(H * 0.075)
    if os.path.exists(ICON):
        isz = int(W * 0.135)
        ic = Image.open(ICON).convert("RGBA").resize((isz, isz), Image.LANCZOS)
        img.paste(ic, (W // 2 - isz // 2, iy - isz // 2), ic)
    d.text((W // 2, iy + int(W * 0.105)), "在 App Store 免费下载",
           font=font(int(W * 0.030)), fill=(120, 126, 132), anchor="mm")

    return img


def main():
    os.makedirs(OUT, exist_ok=True)
    print("═" * 60)
    print("  App Store 营销截屏合成")
    print("═" * 60)

    for tag, W, H in SIZES:
        print(f"\n  【{tag}\"】{W}×{H}")
        for i, shot in enumerate(SHOTS, 1):
            main_path = os.path.join(SRC, shot["main"])
            if not os.path.exists(main_path):
                print(f"    ⚠️  缺源图 {shot['main']}，跳过")
                continue
            img = build(shot, W, H)
            label = shot["main"].split("_")[1]
            name = f"{tag}_{i:02d}_{label}.jpg"
            dst = os.path.join(OUT, name)
            img.save(dst, "JPEG", quality=92, optimize=True, progressive=True)
            print(f"    ✓ {name}  {os.path.getsize(dst)/1024:.0f} KB")

    print(f"\n  输出目录：{os.path.relpath(OUT, RV)}")


if __name__ == "__main__":
    main()
