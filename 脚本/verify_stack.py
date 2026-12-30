#!/usr/bin/env python3
"""RailView 四层叠加验证

模拟 Flutter 渲染管线，确认四层视差的空间纵深成立：
  1. 每层图带 = N 张横排，宽度 = 屏宽 × kLoopMultiplier
  2. 按各层速度偏移，裁出屏宽窗口
  3. 自远及近叠加（A→B→C→D）
  4. 两端各 4% 水平羽化（对应 SeamMask）

用法（在 assets/lines 目录下执行）：
    python3 脚本/verify_stack.py chengdu-lhasa/cp01_bands
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image

# 与 kinematics.dart 保持一致
K_LOOP_MULTIPLIER = 2.5
LAYER_SPEEDS = {"a": 8.0, "b": 66.0, "c": 220.0, "d": 660.0}
VW, VH = 1280, 720
LOOP = VW * K_LOOP_MULTIPLIER


def build_strip(src: Path, layer: str):
    """构建循环图带。

    ⚠️ 关键：图带须拼足 LOOP + VW，否则取景窗口会越界，
    超出部分被填充为灰色，在画面两侧表现为灰带。
    素材不够时循环复用（配合羽化，重复感难以察觉）。
    """
    files = sorted(src.glob(f"cd-cp01-{layer}_*.jpg"))
    if not files:
        raise FileNotFoundError(f"{layer} 层无素材")
    imgs = [Image.open(f).convert("RGB").resize((VW, VH), Image.LANCZOS)
            for f in files]
    n = len(imgs)
    per = LOOP / n                      # 每张在图带中占的宽度
    need = int((LOOP + VW) / per) + 2   # 须拼多少张才够覆盖最远窗口
    total_w = int(per * need)

    big = Image.new("RGB", (total_w, VH))
    for i in range(need):
        big.paste(imgs[i % n], (int(i * per), 0))
    return big


def feather_h(img: Image.Image, ratio: float = 0.04) -> Image.Image:
    """左右两端羽化，对应 SeamMask。"""
    a = np.asarray(img, dtype=np.float32)
    n = int(a.shape[1] * ratio)
    alpha = np.ones(a.shape[1], dtype=np.float32)
    r = np.linspace(0, 1, n)
    alpha[:n] = r
    alpha[-n:] = r[::-1]
    return Image.fromarray((a * alpha[None, :, None]).clip(0, 255).astype(np.uint8))


def render_frame(strips: dict, elapsed: float) -> Image.Image:
    canvas = Image.new("RGB", (VW, VH))
    for layer in "abcd":
        big = strips[layer]
        off = int((elapsed * LAYER_SPEEDS[layer]) % LOOP)
        window = big.crop((off, 0, off + VW, VH))
        canvas.paste(feather_h(window), (0, 0))
    return canvas


def main():
    src = Path(sys.argv[1] if len(sys.argv) > 1 else "chengdu-lhasa/cp01_bands")
    if not src.exists():
        print(f"✗ 目录不存在：{src}")
        print("  请先运行 分层处理.py")
        return

    strips = {}
    for layer in "abcd":
        try:
            strips[layer] = build_strip(src, layer)
            print(f"  ✓ {layer.upper()} 层图带就绪")
        except FileNotFoundError as e:
            print(f"  ✗ {e}")
            return

    print(f"\n渲染参数：VW={VW} VH={VH} LOOP={LOOP:.0f}")
    print(f"层速：" + "  ".join(f"{k.upper()}={v:.0f}" for k, v in LAYER_SPEEDS.items()))
    print()

    out_dir = Path("/tmp/rv_stack")
    out_dir.mkdir(parents=True, exist_ok=True)

    for idx, t in enumerate([0.0, 3.0, 8.0, 20.0]):
        img = render_frame(strips, t)
        p = out_dir / f"stack_t{int(t):02d}.jpg"
        img.save(p, quality=88)
        print(f"  ✓ t={t:>4.0f}s → {p}")

    print(f"\n完成。查看 {out_dir}")


if __name__ == "__main__":
    main()