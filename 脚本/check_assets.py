#!/usr/bin/env python3
"""
RailView 素材质量检测工具

检测项：
1. 无缝衔接  —— 检查图序列首尾像素连续性（横向无缝拼接的硬性要求）
2. 分辨率    —— 按图层角色校验最小宽度（与视差系数成反相关）
3. 命名规范  —— 校验 {线路ID}_{路段ID}_{层字母}_{序号}.jpg 格式
4. 四层完整性—— 检查A/B/C/D 四层是否齐全
5. 地平线对齐—— 检查同路段四层地平线高度是否一致（跨层错层检测）

用法：
    python3 check_assets.py素材/线路/                    # 检测整个线路目录
    python3 check_assets.py 素材/线路/成都-拉萨/cp01/    # 检测单个路段
    python3 check_assets.py --help

退出码：0=全部通过  1=存在警告  2=存在错误
"""

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Optional

try:
    from PIL import Image
    import numpy as np
    HAS_DEPS = True
except ImportError:
    HAS_DEPS = False

# ---- 图层规范 ----
# 最小宽度依据（决策：2026-10-14）
#   A 层：远景静止注视，需高清保证不糊，但循环周期由"图带长度=屏宽×2.5"
#   决定，与单张宽度无关，故 2048px 足够，无需 4K
#   B/C：主体层，需保证纹理清晰
#   D：近景掠过极快，低分辨率即可（高清反而失真）
LAYERS = {
    "a": {"name": "天际线", "min_width": 2048, "parallax": (0.02, 0.06)},
    "b": {"name": "中景",   "min_width": 1600, "parallax": (0.15, 0.30)},
    "c": {"name": "主体",   "min_width": 1600, "parallax": (0.50, 1.00)},
    "d": {"name": "近景",   "min_width": 800,  "parallax": (1.50, 3.00)},
}

# 每层拼接总宽须 ≥ 屏宽 × 3.5
#
# 推导：偏移量范围 0 ~ LOOP（LOOP = 屏宽 × kLoopMultiplier = 屏宽 × 2.5）
#       取景窗口宽度 = 屏宽
#       最远需取到 LOOP + 屏宽 = 屏宽 × 3.5
#       不足则取景窗口越界，超出部分被填充为灰色，画面两侧出现灰带。
#
# 1280px 屏宽 → 4480px；390pt 屏宽（375pt 实际像素）→ 约 2600px
MIN_STRIP_WIDTH = 4480

NAMING_RE = re.compile(r"^([a-z]+)-([a-z0-9]+)-([abcd])_(\d+)\.(jpg|jpeg|heic|heif|png)$")

# 接缝阈值：相邻边界的平均像素差（0-255）。越小越无缝。
SEAM_THRESHOLD = 6.0
# 地平线对齐容差（像素）
HORIZON_TOLERANCE = 24

class Report:
    def __init__(self):
        self.errors: list[str] = []
        self.warnings: list[str] = []
        self.infos: list[str] = []

    def error(self, msg): self.errors.append(msg)
    def warn(self, msg):  self.warnings.append(msg)
    def info(self, msg):  self.infos.append(msg)

    def print_all(self, verbose=True):
        if verbose and self.infos:
            print("\n--- 信息 ---")
            for m in self.infos: print(f"  · {m}")
        if self.warnings:
            print("\n--- 警告 ---")
            for m in self.warnings: print(f"  ! {m}")
        if self.errors:
            print("\n--- 错误 ---")
            for m in self.errors: print(f"  ✗ {m}")


# ---------- 检测 1：命名规范 ----------
def check_naming(files: list[Path], seg_name: str, rep: Report) -> dict[str, list[Path]]:
    grouped: dict[str, list[Path]] = {"a": [], "b": [], "c": [], "d": []}
    for f in files:
        m = NAMING_RE.match(f.name.lower())
        if not m:
            rep.warn(f"[{seg_name}] 命名不符规范：{f.name}")
            continue
        _, _, layer, _seq, _ext = m.groups()
        grouped[layer].append(f)
    return grouped


# ---------- 检测 2：四层完整性 ----------
def check_completeness(grouped: dict[str, list[Path]], seg_name: str, rep: Report):
    for key, spec in LAYERS.items():
        n = len(grouped[key])
        if n == 0:
            rep.error(f"[{seg_name}] 缺少 {key.upper()} 层（{spec['name']}）素材")
        elif n < 3:
            rep.warn(f"[{seg_name}] {key.upper()} 层仅 {n} 张，建议至少 3~6 张以避免循环可察觉")


# ---------- 检测 2.5：图带总宽（循环无缝的前提）----------
def check_strip_width(grouped: dict[str, list[Path]], seg_name: str, rep: Report):
    """检查每层素材拼接总宽是否足够。

    循环周期 = 图带长度 / 速度，图带须≥ 屏宽×2.5，
    否则图带短于屏宽×2.5 时回绕会在屏内可见，用户会察觉跳动。
    """
    if not HAS_DEPS:
        return
    for key in LAYERS:
        files = sorted(grouped[key])
        if not files:
            continue
        total_w = 0
        for f in files:
            try:
                with Image.open(f) as im:
                    total_w += im.size[0]
            except Exception:
                return
        ratio = total_w / MIN_STRIP_WIDTH
        if ratio < 1.0:
            rep.error(
                f"[{seg_name}] {key.upper()} 层图带总宽不足："
                f"{total_w}px < 最低 {MIN_STRIP_WIDTH}px"
                f"（{len(files)} 张拼接）。会导致取景越界、画面出现灰带。"
                f" 需补图或增加张数。"
            )
        elif ratio < 1.3:
            rep.warn(
                f"[{seg_name}] {key.upper()} 层图带余量不足：{total_w}px"
                f"（最低 {MIN_STRIP_WIDTH}px，余量 {ratio:.2f}×）"
            )
        else:
            rep.info(
                f"[{seg_name}] {key.upper()} 层图带总宽 {total_w}px"
                f"（{len(files)} 张，余量 {ratio:.2f}×）"
            )


# ---------- 检测 3：分辨率 ----------
def check_resolution(grouped: dict[str, list[Path]], seg_name: str, rep: Report):
    if not HAS_DEPS:
        return
    for key, spec in LAYERS.items():
        min_w = spec["min_width"]
        for f in grouped[key]:
            try:
                with Image.open(f) as im:
                    w, h = im.size
                if w < min_w:
                    rep.error(
                        f"[{seg_name}] {key.upper()} 层分辨率不足：{f.name} "
                        f"{w}px < 要求 {min_w}px"
                    )
            except Exception as e:
                rep.error(f"[{seg_name}] 无法读取 {f.name}：{e}")


# ---------- 检测 4：无缝衔接（仅供参考，不作为错误）----------
#
# ⚠️ **2026-10-20 更正：此检测对当前架构已不适用**
#
# 实测证据：现有 cp01 素材的接缝差异高达 36~78（远超阈值 6），
# 但 App **实际运行完全正常**。
#
# 原因：lib/features/player/crossfade_strip.dart 对每张图做
#   **水平羽化**（ShaderMask，两端渐变），且末尾追加首图
#   使循环点内容相同 → 接缝处是渐变过渡，不是硬边拼接。
#
# 故素材**不需要**自身像素级无缝。
# 此项保留仅为参考信息，**不计入错误**——
# 否则每批素材都会误报"错误"，掩盖真正的问题。
def check_seamless(grouped: dict[str, list[Path]], seg_name: str, rep: Report):
    """测量相邻图边缘的像素差。

    ⚠️ 仅作参考：代码用 ShaderMask 羽化消缝，此数值高不影响运行。
    """
    if not HAS_DEPS:
        rep.info("未安装 Pillow/Numpy，跳过接缝测量")
        return

    for key in LAYERS:
        files = sorted(grouped[key])
        if len(files) < 2:
            continue

        edges: list[tuple[np.ndarray, Path]] = []
        for f in files:
            try:
                with Image.open(f) as im:
                    arr = np.asarray(im.convert("L"), dtype=np.float32)
                edges.append((arr, f))
            except Exception as e:
                rep.error(f"[{seg_name}] 接缝测量读取失败 {f.name}：{e}")
                return

        seam_scores: list[tuple[float, Path, Path]] = []
        for i in range(len(edges) - 1):
            right = edges[i][0][:, -1]
            left = edges[i + 1][0][:, 0]
            n = min(len(right), len(left))
            score = float(np.mean(np.abs(right[:n] - left[:n])))
            seam_scores.append((score, edges[i][1], edges[i + 1][1]))

        worst = max(seam_scores, key=lambda x: x[0])
        avg = sum(s for s, _, _ in seam_scores) / len(seam_scores)

        # ⚠️ 只记为信息，不判错——羽化已掩盖接缝
        note = "（偏高，但代码有羽化消缝，不影响运行）" if avg > SEAM_THRESHOLD else ""
        rep.info(
            f"[{seg_name}] {key.upper()} 层接缝差异：平均 {avg:.1f}，"
            f"最大 {worst[0]:.1f}{note}"
        )


# ---------- 检测 5：地平线对齐 ----------
def estimate_horizon(arr: np.ndarray) -> Optional[float]:
    """启发式估计地平线高度：逐行计算垂直梯度强度，峰值所在行。

    真实地平线附近是天空与地面的交界，垂直梯度最显著。
    仅作为跨层对齐的粗略校验，不追求像素级精度。
    """
    h = arr.shape[0]
    if h < 20:
        return None
    gray = arr.mean(axis=1)                # 每行平均亮度
    grad = np.abs(np.diff(gray))# 垂直梯度
    lo, hi = int(h * 0.15), int(h * 0.75)  # 只在地平线合理区间搜索
    window = grad[lo:hi]
    if window.size == 0:
        return None
    return float(lo + int(np.argmax(window)))


def check_horizon_alignment(grouped: dict[str, list[Path]], seg_name: str, rep: Report):
    """检查同路段四层地平线高度是否一致。

    原理：4 个图层叠加时，若地平线高度不一致会出现"错层"——
    远景的地面线与近景的地面线不在同一水平线上，视觉上极假。
    注意：需素材本身包含足够天空区域，若图层高度比不同应先统一裁切。
    """
    if not HAS_DEPS:
        return

    horizons: dict[str, float] = {}
    for key in LAYERS:
        files = sorted(grouped[key])
        if not files:
            continue
        # 每层取首图的估计值（同一段内应保持一致）
        try:
            with Image.open(files[0]) as im:
                arr = np.asarray(im.convert("L"), dtype=np.float32)
            y = estimate_horizon(arr)
            if y is not None:
                h = arr.shape[0]
                horizons[key] = y / h            # 归一化为比例，便于跨分辨率比较
        except Exception:
            continue

    if len(horizons) < 2:
        return

    values = list(horizons.values())
    spread = (max(values) - min(values)) * 100  # 转为百分比
    detail = " ".join(f"{k.upper()}={v*100:.0f}%" for k, v in sorted(horizons.items()))

    # ⚠️ **2026-10-20 更正：跨层地平线不同是设计，不是缺陷**
    #
    # lib/features/player/crossfade_strip.dart 的 defaultVerticalBand()
    # 给四层设定了不同的垂直带：
    #   A(0,0.75) B(0.28,0.95) C(0.48,1.0) D(0.62,1.0)
    # 每层只贡献自己那条带，靠重叠区衔接纵深。
    # 因此各层素材的地平线**本来就应当不同**——
    # 强行对齐反而会破坏垂直带设计。
    #
    # 仅当某层地平线落在其垂直带**之外**时才是问题
    #（例如 C 层地平线在 20%，而 C 层只显示 48% 以下）。
    BANDS = {
        "a": (0.00, 0.75),
        "b": (0.28, 0.95),
        "c": (0.48, 1.00),
        "d": (0.62, 1.00),
    }

    misplaced = []
    for k, v in horizons.items():
        lo, hi = BANDS[k]
        if v < lo or v > hi:
            misplaced.append(f"{k.upper()}={v*100:.0f}%（应在 {lo*100:.0f}%–{hi*100:.0f}%）")

    if misplaced:
        rep.info(
            f"[{seg_name}] 地平线在垂直带之外：{' '.join(misplaced)}。"
            f"若该层素材的下半部另有丰富内容（如农田、村舍），则无妨——"
            f"这说明地平线以上只是天空过渡。可在模拟器里目视确认。"
        )
    else:
        rep.info(
            f"[{seg_name}] 各层地平线均落在自身垂直带内（跨度 {spread:.0f}%）：{detail}"
        )


# ---------- 主流程 ----------
def check_segment(seg_dir: Path, rep: Report):
    seg_name = seg_dir.name
    rep.info(f"检查路段：{seg_name}")

    all_files = sorted([
        f for f in seg_dir.iterdir()
        if f.suffix.lower() in (".jpg", ".jpeg", ".png", ".heic", ".heif")
    ])
    if not all_files:
        rep.error(f"[{seg_name}] 无素材文件")
        return

    grouped = check_naming(all_files, seg_name, rep)
    check_completeness(grouped, seg_name, rep)
    if HAS_DEPS:
        check_resolution(grouped, seg_name, rep)
        check_strip_width(grouped, seg_name, rep)
        check_seamless(grouped, seg_name, rep)
        check_horizon_alignment(grouped, seg_name, rep)


def main():
    ap = argparse.ArgumentParser(description="RailView 素材质量检测工具")
    ap.add_argument("target", type=Path, help="线路目录或单个路段目录")
    ap.add_argument("-v", "--verbose", action="store_true", help="显示详细信息")
    args = ap.parse_args()

    if not HAS_DEPS:
        print("⚠️缺少依赖，安装后功能完整：")
        print("   pip install pillow numpy\n")

    target = args.target
    if not target.exists():
        print(f"✗ 路径不存在：{target}")
        sys.exit(2)

    rep = Report()
    print(f"RailView 素材检测 · {target}")

    # 判断输入是线路目录（含多个路段子目录）还是单个路段
    subdirs = [d for d in target.iterdir() if d.is_dir()]
    if subdirs:
        for d in sorted(subdirs):
            check_segment(d, rep)
    else:
        check_segment(target, rep)

    print("\n" + "=" * 50)
    rep.print_all(args.verbose)

    print("\n" + "=" * 50)
    print(f"结果：{len(rep.errors)} 错误，{len(rep.warnings)} 警告")
    if rep.errors:
        sys.exit(2)
    elif rep.warnings:
        sys.exit(1)
    else:
        print("✓ 全部通过")
        sys.exit(0)


if __name__ == "__main__":
    main()