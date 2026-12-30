#!/usr/bin/env python3
"""哐当哐当 · 素材格式转换（PNG → JPG）

## 为什么必须转

即梦默认输出 PNG。80 张 2048×1152 的 PNG 合计 **278 MB**，
会让 App 包体无法接受（iOS 超过 200MB 需 Wi-Fi 下载，且影响审核）。

转为 JPG(q90) 后约 **40 MB**，视觉上无损——
照片类图像用 JPEG 优于 PNG，PNG 的无损压缩只对纯色/线条图有意义。

## 分层质量策略

| 层 | 质量 | 理由 |
|---|---|---|
| A 天空 | 92 | 大面积渐变，低质量会产生色带（banding）|
| B 中景 | 90 | 常规 |
| C 主景 | 92 | 占画面主要面积，细节最多 |
| D 剪影 | 94 | 强边缘，低质量会在轮廓处产生振铃 |

## 用法

    python3 脚本/convert_assets.py            # 转换（原 PNG 移入备份）
    python3 脚本/convert_assets.py --dry-run  # 只报告，不改动
    python3 脚本/convert_assets.py --rm       # 转换后删除原 PNG（不备份）

⚠️ 默认**保留**原 PNG 到 `素材/原始PNG/`，确认效果后可自行删除。
"""

import argparse
import io
import os
import re
import shutil
import sys

try:
    from PIL import Image
except ImportError:
    print("✗ 需要 Pillow：pip install pillow")
    sys.exit(2)

RV = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINES = os.path.join(RV, "assets", "lines")
BACKUP = os.path.join(RV, "素材", "原始PNG")

NAME_RE = re.compile(r"^(cd-(cp\d+)-([abcd])_(\d+))\.png$", re.I)

# 各层质量
QUALITY = {"a": 92, "b": 90, "c": 92, "d": 94}


def convert(dry_run=False, remove_originals=False):
    if not os.path.isdir(LINES):
        print(f"✗ 目录不存在：{LINES}")
        return 2

    targets = []
    for f in sorted(os.listdir(LINES)):
        m = NAME_RE.match(f)
        if m:
            targets.append((f, m.group(2), m.group(3).lower(), m.group(1)))

    if not targets:
        print("未找到待转换的 PNG（可能已转换过）")
        return 0

    total_orig = sum(os.path.getsize(os.path.join(LINES, f)) for f, *_ in targets)
    print("═" * 62)
    print("  素材格式转换 PNG → JPG")
    print("═" * 62)
    print(f"  待转换 {len(targets)} 张 · 当前 {total_orig/1024/1024:.1f} MB")
    if dry_run:
        print("  （dry-run：不写入任何文件）\n")
    else:
        print()

    os.makedirs(BACKUP, exist_ok=True)
    total_new = 0
    done = 0

    for fname, seg, layer, stem in targets:
        src = os.path.join(LINES, fname)
        dst = os.path.join(LINES, stem + ".jpg")
        q = QUALITY.get(layer, 90)

        if dry_run:
            sz = os.path.getsize(src)
            im = Image.open(src).convert("RGB")
            buf = io.BytesIO()
            im.save(buf, "JPEG", quality=q, optimize=True, progressive=True)
            nsz = buf.tell()
            total_new += nsz
            print(f"  {fname}  {sz/1024:>6.0f} → {nsz/1024:>5.0f} KB  (q{q})")
            continue

        try:
            im = Image.open(src).convert("RGB")
            # 若尺寸超出 2048 宽则等比缩放（防止个别 4K 素材）
            if im.size[0] > 2048:
                ratio = 2048 / im.size[0]
                im = im.resize(
                    (2048, int(im.size[1] * ratio)), Image.LANCZOS)

            im.save(dst, "JPEG", quality=q, optimize=True, progressive=True)
            nsz = os.path.getsize(dst)
            total_new += nsz
            done += 1

            if remove_originals:
                os.remove(src)
            else:
                shutil.move(src, os.path.join(BACKUP, fname))
        except Exception as e:
            print(f"  ✗ {fname} 转换失败：{e}")

    if dry_run:
        print(f"\n  预计转换后 {total_new/1024/1024:.1f} MB"
              f"（{total_new/total_orig*100:.0f}%）")
        return 0

    print(f"\n  完成 {done} 张 · {total_orig/1024/1024:.1f} MB → "
          f"{total_new/1024/1024:.1f} MB（{total_new/total_orig*100:.0f}%）")
    if remove_originals:
        print("  原 PNG 已删除")
    else:
        print(f"  原 PNG 备份至 素材/原始PNG/（{len(targets)} 个文件）")
        print(f"  确认效果后可删除：rm -rf 素材/原始PNG")

    return 0


def main():
    ap = argparse.ArgumentParser(description="PNG → JPG 素材转换")
    ap.add_argument("--dry-run", action="store_true", help="只报告不写入")
    ap.add_argument("--rm", action="store_true", help="转换后删除原 PNG")
    args = ap.parse_args()
    return convert(dry_run=args.dry_run, remove_originals=args.rm)


if __name__ == "__main__":
    sys.exit(main())