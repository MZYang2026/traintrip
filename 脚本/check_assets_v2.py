#!/usr/bin/env python3
"""哐当哐当 · 素材校验器（按路段分组）

扫描 assets/lines/ 下平铺的 cd-cpXX-{a,b,c,d}_NNN.jpg，
按「路段 × 层」分组逐组检测。

为什么需要这个脚本
------------------
素材是手工在即梦生成的，最容易出的问题**全部逃过 flutter analyze 和单测**：
  · 尺寸不是 16:9        → BoxFit.cover 会裁掉构图
  · 某层缺图 / 编号不连续 → 运行时找不到文件
  · 主体放错垂直带        → 该层看起来"没内容"
  · 5 张太像             → 循环时看出重复
  · 四层色温不一致        → 叠加后像拼贴

用法
----
    python3 脚本/check_assets.py                 # 检测全部路段
    python3 脚本/check_assets.py cp03            # 只检测 cp03
    python3 脚本/check_assets.py cp03 -v         # 含逐张明细

退出码：0=全部通过  1=有警告  2=有错误
"""

import argparse
import os
import re
import sys
from collections import defaultdict

try:
    from PIL import Image
    import numpy as np
    HAS_DEPS = True
except ImportError:
    HAS_DEPS = False

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINES = os.path.join(RV, "assets", "lines")

# 命名：cd-cp02-a_001.jpg
NAME_RE = re.compile(r"^cd-(cp\d+)-([abcd])_(\d+)\.(jpg|jpeg|png)$", re.I)

EXPECT_W, EXPECT_H = 2048, 1152
EXPECT_RATIO = EXPECT_H / EXPECT_W      # 0.5625
RATIO_TOL = 0.03

# 层规范：垂直带取自 lib/features/player/crossfade_strip.dart
#                defaultVerticalBand()
LAYERS = {
    "a": {"name": "天空远山", "band": (0.00, 0.75), "count": 5},
    "b": {"name": "中景山峦", "band": (0.28, 0.95), "count": 5},
    "c": {"name": "主景层",   "band": (0.48, 1.00), "count": 5},
    "d": {"name": "近景剪影", "band": (0.62, 1.00), "count": 5},
}

# 同段内 5 张的相似度上限（高于此值说明太像，循环会看出重复）
SIMILARITY_MAX = 0.965


class Report:
    def __init__(self):
        self.errors = []
        self.warnings = []
        self.infos = []

    def error(self, m): self.errors.append(m)
    def warn(self, m):  self.warnings.append(m)
    def info(self, m):  self.infos.append(m)


def scan():
    """返回 {(seg, layer): [(seq, path), ...]}"""
    groups = defaultdict(list)
    if not os.path.isdir(LINES):
        return groups
    for f in sorted(os.listdir(LINES)):
        m = NAME_RE.match(f)
        if not m:
            continue
        seg, layer, seq = m.group(1), m.group(2).lower(), int(m.group(3))
        groups[(seg, layer)].append((seq, os.path.join(LINES, f)))
    return groups


def horizon_ratio(arr):
    """估计地平线高度（0~1）。逐行亮度梯度的峰值行。"""
    gray = arr.mean(axis=1)
    grad = np.abs(np.diff(gray))
    h = len(grad)
    lo, hi = int(h * 0.05), int(h * 0.95)
    win = grad[lo:hi]
    if win.size == 0:
        return None
    return (lo + int(np.argmax(win))) / h


def check_layer(seg, layer, entries, rep, verbose):
    spec = LAYERS[layer]
    tag = f"[{seg}/{layer.upper()}]"
    entries = sorted(entries)
    n = len(entries)

    # 1. 数量与编号连续性
    if n != spec["count"]:
        rep.warn(f"{tag} 数量 {n} 张，建议 {spec['count']} 张")
    seqs = [s for s, _ in entries]
    expected = list(range(1, max(seqs) + 1)) if seqs else []
    missing = [s for s in expected if s not in seqs]
    if missing:
        rep.warn(f"{tag} 编号不连续，缺 {missing}（清单按文件名引用，缺号会找不到）")

    arrs, ratios = [], []
    for seq, path in entries:
        fname = os.path.basename(path)
        if not HAS_DEPS:
            continue
        try:
            im = Image.open(path).convert("RGB")
        except Exception as e:
            rep.error(f"{tag} {fname} 无法读取：{e}")
            continue

        w, h = im.size
        ratio = h / w

        # 2. 宽高比
        if abs(ratio - EXPECT_RATIO) > RATIO_TOL:
            rep.error(f"{tag} {fname} 宽高比 {1/ratio:.2f}:1，应为 16:9（1.78:1）")

        # 3. 尺寸（不足则告警，不阻断——代码会按 decodeScale 缩放）
        if (w, h) != (EXPECT_W, EXPECT_H):
            if w < 1600:
                rep.warn(f"{tag} {fname} {w}×{h}，低于建议 2048×1152")
            elif verbose:
                rep.info(f"{tag} {fname} {w}×{h}（比例正确，非标准尺寸）")

        a = np.asarray(im, dtype=np.float32)
        arrs.append(a)
        hr = horizon_ratio(a.mean(axis=2))
        if hr is not None:
            ratios.append(hr)

        if verbose:
            rep.info(f"{tag} {fname} {w}×{h} 地平线 {hr*100:.0f}%"
                     if hr is not None else f"{tag} {fname} {w}×{h}")

    # 4. 地平线是否落在本层垂直带内
    if ratios:
        lo, hi = spec["band"]
        avg = sum(ratios) / len(ratios)
        if avg < lo - 0.05 or avg > hi + 0.05:
            rep.info(
                f"{tag} 地平线均值 {avg*100:.0f}%，本层垂直带 "
                f"{lo*100:.0f}–{hi*100:.0f}%。"
                f"若带外部分另有丰富内容则无妨，否则主体会被裁掉。"
            )

    # 5. 同层 5 张相似度（太像 → 循环时看出重复）
    if HAS_DEPS and len(arrs) >= 2:
        small = [
            np.asarray(
                Image.fromarray(a.astype(np.uint8)).convert("L").resize((160, 90)),
                dtype=np.float32,
            ) for a in arrs
        ]
        pairs = []
        for i in range(len(small)):
            for j in range(i + 1, len(small)):
                d = np.abs(small[i] - small[j]).mean() / 255.0
                pairs.append(1.0 - d)
        if pairs:
            mx = max(pairs)
            avg_sim = sum(pairs) / len(pairs)
            if mx > SIMILARITY_MAX:
                rep.warn(
                    f"{tag} 有两张过于相似（{mx*100:.1f}%），"
                    f"循环时会看出重复 → 重新生成其中一张"
                )
            elif verbose:
                rep.info(f"{tag} 同层相似度：平均 {avg_sim*100:.1f}%，最高 {mx*100:.1f}%")


def check_segment_color(seg, groups, rep):
    """跨层色温一致性——四层若色温差异过大，叠加后像拼贴。"""
    if not HAS_DEPS:
        return
    warmth = {}
    for layer in "abcd":
        entries = sorted(groups.get((seg, layer), []))
        if not entries:
            continue
        # 取首张，估平均 R-B（暖度）
        a = np.asarray(Image.open(entries[0][1]).convert("RGB"), dtype=np.float32)
        warmth[layer] = float(a[:, :, 0].mean() - a[:, :, 2].mean())

    if len(warmth) < 2:
        return
    vals = list(warmth.values())
    spread = max(vals) - min(vals)
    detail = " ".join(f"{k.upper()}={v:+.0f}" for k, v in sorted(warmth.items()))
    if spread > 30:
        rep.warn(
            f"[{seg}] 跨层色温差异大（极差 {spread:.0f}）：{detail}。"
            f"叠加后可能像拼贴，建议统一光照描述重生成偏差最大的那层。"
        )
    else:
        rep.info(f"[{seg}] 跨层色温一致（极差 {spread:.0f}）：{detail}")


def main():
    ap = argparse.ArgumentParser(description="RailView 素材校验")
    ap.add_argument("segment", nargs="?", help="只检测指定路段，如 cp03")
    ap.add_argument("-v", "--verbose", action="store_true")
    args = ap.parse_args()

    if not HAS_DEPS:
        print("⚠️ 缺少 Pillow/numpy，尺寸与像素检测将跳过")
        print("   安装：pip install pillow numpy\n")

    groups = scan()
    if not groups:
        print(f"✗ 未在 {LINES} 找到符合命名的素材")
        print("  命名格式应为 cd-cp02-a_001.jpg")
        return 2

    segs = sorted({s for s, _ in groups})
    if args.segment:
        segs = [s for s in segs if s == args.segment]
        if not segs:
            print(f"✗ 未找到路段 {args.segment}")
            return 2

    rep = Report()
    print("═" * 64)
    print("  哐当哐当 · 素材校验")
    print("═" * 64)
    print(f"  期望 {EXPECT_W}×{EXPECT_H}（16:9），每层 {LAYERS['a']['count']} 张")
    print(f"  共 {len(segs)} 个路段\n")

    total = 0
    for seg in segs:
        cnt = sum(len(groups.get((seg, L), [])) for L in "abcd")
        total += cnt
        print(f"── {seg} · {cnt} 张 " + "─" * (50 - len(seg)))
        for layer in "abcd":
            entries = groups.get((seg, layer), [])
            if not entries:
                rep.error(f"[{seg}/{layer.upper()}] 完全缺失（{LAYERS[layer]['name']}）")
                continue
            check_layer(seg, layer, entries, rep, args.verbose)
        check_segment_color(seg, groups, rep)
        print()

    for m in rep.infos:
        print(f"  · {m}")
    if rep.warnings:
        print("\n--- 警告 ---")
        for m in rep.warnings:
            print(f"  ! {m}")
    if rep.errors:
        print("\n--- 错误 ---")
        for m in rep.errors:
            print(f"  ✗ {m}")

    print("\n" + "═" * 64)
    print(f"  合计 {total} 张 · {len(rep.errors)} 错误 · {len(rep.warnings)} 警告")
    if rep.errors:
        print("  ✗ 存在错误")
        return 2
    if rep.warnings:
        print("  ⚠ 存在警告（可运行，但建议处理）")
        return 1
    print("  ✅ 全部通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())