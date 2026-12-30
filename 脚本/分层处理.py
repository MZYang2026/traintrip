#!/usr/bin/env python3
"""RailView 四层素材分层处理器

问题：即梦生成的素材每层都是「完整场景」（含天空+地面），
     直接叠加时后画的层完全不透明，把先画的层全部遮住。

解决：按地平线把每层裁成「自己那一条带」：
     A 层 → 地平线以上（天空 + 远山）
     B 层 → 地平线上下过渡带（丘陵/河谷）
     C 层 → 地平线以下主体带（田野）
     D 层 → 最下方近景剪影带

用法：
    python3 素材/分层处理.py --input assets/lines/chengdu-lhasa/cp01 \\
            --output assets/lines/chengdu-lhasa/cp01_bands
"""

import argparse
import os
from pathlib import Path

import numpy as np
from PIL import Image

# 各层保留的垂直区间（占画面高度比例）
# 设计：相邻层有重叠，避免出现空隙；重叠处靠不透明度过渡
LAYER_BANDS = {
    "a": (0.00, 0.62),   # 天际线：天空 + 远山，占上部六成
    "b": (0.30, 0.78),   # 中景：过渡带
    "c": (0.44, 1.00),   # 主体：地面为主
    "d": (0.55, 1.00),   # 近景：最下方剪影带
}

W, H = 1280, 720


def estimate_horizon(arr: np.ndarray) -> float:
    """估计地平线（天空/地面分界）位置，返回 0~1 比例。"""
    gray = arr.mean(axis=2)
    rows = gray.mean(axis=1)
    diff = np.diff(rows)
    lo, hi = int(H * 0.10), int(H * 0.80)
    seg = diff[lo:hi]
    if seg.size == 0 or seg.max() <= 0:
        return 0.40
    return (lo + int(np.argmax(seg))) / H


def split_layer(layer: str, img_path: Path, out_path: Path,
                feather_px: int = 40) -> dict:
    """把单张素材裁成该层的垂直带，带边缘羽化。"""
    im = Image.open(img_path).convert("RGB")
    if im.size != (W, H):
        im = im.resize((W, H), Image.LANCZOS)
    arr = np.asarray(im, dtype=np.float32)

    top_r, bot_r = LAYER_BANDS[layer]
    y0 = int(H * top_r)
    y1 = int(H * bot_r)
    band = arr[y0:y1]

    # 垂直羽化：上下边缘渐隐，避免与相邻层产生硬边
    bh = band.shape[0]
    if feather_px > 0 and bh > feather_px * 2:
        alpha = np.ones(bh, dtype=np.float32)
        ramp = np.linspace(0, 1, feather_px)
        # 仅上边缘羽化（D 层是最后一层，下边缘无需渐隐）
        if layer != "d":
            alpha[:feather_px] = ramp
        alpha[-feather_px:] = alpha[-feather_px:][::-1]
        band = band * alpha[:, None, None]

    out = np.zeros_like(arr)
    out[y0:y1] = band
    # 上边缘之外填天空色（用该图顶部平均色），避免纯黑
    if y0 > 0:
        sky = arr[:max(1, y0 // 3)].reshape(-1, 3).mean(axis=0)
        out[:y0] = sky

    out_path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(out.clip(0, 255).astype(np.uint8)).save(
        out_path, "JPEG", quality=90, optimize=True)

    a = np.asarray(Image.open(out_path).convert("L"), dtype=np.float32)
    return {
        "file": out_path.name,
        "band": f"{top_r:.0%}-{bot_r:.0%}",
        "opacity": float((a > 8).mean()),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    args = ap.parse_args()

    inp = args.input.resolve()
    outp = args.output.resolve()
    if not inp.exists():
        print(f"✗ 输入不存在：{inp}")
        return

    print("═" * 60)
    print(" 四层素材分层处理")
    print("═" * 60)
    print(f" 输入：{inp}")
    print(f" 输出：{outp}")
    print()

    for layer in "abcd":
        files = sorted(inp.glob(f"cd-cp01-{layer}_*.jpg"))
        if not files:
            print(f"  ⚠ {layer.upper()} 层无素材")
            continue

        print(f"【{layer.upper()} 层】{len(files)} 张  带 {LAYER_BANDS[layer]}")
        for f in files:
            info = split_layer(layer, f, outp / f.name)
            print(f"  ✓ {info['file']}  带 {info['band']}  "
                  f"有效区域 {info['opacity']*100:.0f}%")
        print()

    print("═" * 60)
    print("完成。接下来运行 verify_stack.py 验证叠加效果")
    print("═" * 60)


if __name__ == "__main__":
    main()