#!/usr/bin/env python3
"""哐当哐当 · 四层叠加预览（离线模拟）

用纯 Python 模拟 App 里四层的垂直带遮罩与叠加，快速判断
"素材堆起来好不好看"——不用每次构建 + 部署 + 截图。

## 它模拟了什么

对应 lib/features/player/crossfade_strip.dart 的 _FeatheredImage：

1. **垂直带遮罩**（defaultVerticalBand）
   A(0.00, 0.75) B(0.28, 0.95) C(0.48, 1.00) D(0.62, 1.00)
   带外线性渐隐为透明

2. **叠加顺序**：A 最底 → B → C → D 最上（A 先画）

## 它**没有**模拟

- 水平羽化（接缝处 ShaderMask 渐变）——不影响层次判断
- 各层不同的水平偏移——静态图看不出来
- 隧道黑场 / 天气——与本问题无关

## 用法

    python3 脚本/preview_layers.py            # 全部路段
    python3 脚本/preview_layers.py cp03       # 指定路段
    python3 脚本/preview_layers.py cp03 0.0   # 指定路段 + 滚动进度(0~1)
"""

import io
import os
import sys

try:
    from PIL import Image
    import numpy as np
except ImportError:
    print("✗ 需要 Pillow/numpy：pip install pillow numpy")
    sys.exit(2)

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINES = os.path.join(RV, "assets", "lines")
OUT = os.path.join(RV, "素材", "叠加预览")

# 默认带（对应 kinematics.dart 的 kDefaultBands）
DEFAULT_BANDS = {
    "a": (0.00, 0.75),
    "b": (0.28, 0.95),
    "c": (0.48, 1.00),
    "d": (0.62, 1.00),
}
ROLE_KEY = {"skyline": "a", "midground": "b", "subject": "c", "foreground": "d"}


def load_bands(seg):
    """从清单读取该段的 band 覆盖，缺省用默认值。"""
    import json
    bands = dict(DEFAULT_BANDS)
    mf = os.path.join(RV, "assets", "journeys", "chengdu-lhasa.json")
    try:
        data = json.load(io.open(mf, encoding="utf-8"))
        for s in data["segments"]:
            if s["id"] != seg:
                continue
            for role, spec in s.get("layers", {}).items():
                b = spec.get("band")
                if isinstance(b, list) and len(b) == 2:
                    bands[ROLE_KEY[role]] = (float(b[0]), float(b[1]))
    except Exception as e:
        # ⚠️ 不能静默吞掉：清单 band 读取失败会让覆盖失效，
        #    而预览看起来"正常"，极易误判素材没问题。
        print(f"  ⚠️ 读取 {seg} 的 band 配置失败（用默认值）：{e}")
    return bands


def band_mask(h, w, top, bottom):
    """生成垂直带遮罩（1=实心，0=透明）。

    与 crossfade_strip.dart 的 _FeatheredImage 保持一致：
      · 通常：带外线性渐隐
      · top > 0.75（只取底部窄带）：先全透明再快速渐隐，
        避免高剪影（如经幡杆）贯穿画面
    """
    m = np.zeros((h, 1), dtype=np.float32)
    steep = top > 0.75
    fade_start = max(0.0, min(0.99, top - 0.15))
    for y in range(h):
        t = y / h
        if top <= t <= bottom:
            m[y, 0] = 1.0
        elif t < top:
            if steep:
                # 陡峭：fade_start 以下全透明，fade_start→top 快速渐变
                if t <= fade_start:
                    m[y, 0] = 0.0
                else:
                    m[y, 0] = (t - fade_start) / (top - fade_start)
            else:
                m[y, 0] = (t / top) if top > 0 else 1.0
        else:
            m[y, 0] = (1 - t) / (1 - bottom) if bottom < 1 else 1.0
    return np.clip(m, 0, 1)


def compose(seg, progress=0.0):
    """合成某段的四层。progress 决定用第几张（0~1 映射到 5 张序列）。"""
    bands = load_bands(seg)
    layers = {}
    base = None
    for key in "abcd":
        idx = 1 + int(progress * 4)
        idx = max(1, min(5, idx))
        p = os.path.join(LINES, f"cd-{seg}-{key}_{idx:03d}.jpg")
        if not os.path.exists(p):
            return None
        im = Image.open(p).convert("RGB")
        a = np.asarray(im, dtype=np.float32)
        if base is None:
            base = (a.shape[1], a.shape[0])
            canvas = np.zeros((base[1], base[0], 3), dtype=np.float32)
        # 尺寸统一
        if (a.shape[1], a.shape[0]) != base:
            im = im.resize(base, Image.LANCZOS)
            a = np.asarray(im, dtype=np.float32)

        h, w, _ = a.shape
        top, bottom = bands[key]
        m = band_mask(h, w, top, bottom)[:, :, None]
        # 预乘 alpha 合成（D 在最上层，会覆盖下层）
        canvas = a * m + canvas * (1 - m)
        layers[key] = m.mean()

    return np.clip(canvas, 0, 255).astype(np.uint8)


def main():
    segs = sys.argv[1].split(",") if len(sys.argv) > 1 else [
        f"cp0{i}" for i in range(1, 6)]
    progress = float(sys.argv[2]) if len(sys.argv) > 2 else 0.0

    os.makedirs(OUT, exist_ok=True)
    print("═" * 62)
    print("  四层叠加预览")
    print("═" * 62)

    for seg in segs:
        arr = compose(seg, progress)
        if arr is None:
            print(f"  ✗ {seg} 素材不全")
            continue
        im = Image.fromarray(arr)
        dst = os.path.join(OUT, f"{seg}_stack.jpg")
        im.save(dst, quality=88)

        lum = arr.mean()
        print(f"  {seg}: 合成亮度 {lum:5.1f}  已存 {os.path.relpath(dst, RV)}")

    print(f"\n  输出目录：{os.path.relpath(OUT, RV)}")


if __name__ == "__main__":
    main()