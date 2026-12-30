#!/usr/bin/env python3
"""
RailView 素材 Prompt 批量生成器

用途：为「即梦（Dreamina）」生成批量复制用的 Prompt 文本，
      避免手工重复粘贴上百次。

用法：
    # 查看某路段全部四层的 Prompt
    python3 make_prompts.py 成都-拉萨 cp01

    # 只看某一层
    python3 make_prompts.py 成都-拉萨 cp01 a

    # 导出到文件
    python3 make_prompts.py 成都-拉萨 cp01 --out 素材/清单/cp01-prompts.txt

    # 列出所有已定义线路
    python3 make_prompts.py --list
"""

import argparse
from pathlib import Path

# ============ 通用风格锚点（每层必须完整包含，不可删改）============

STYLE_ANCHOR = """第一人称视角，从高速列车车窗向外看，横向宽幅构图，地平线位于画面上方三分之一处，无车窗边框，无人物。写实摄影风格，自然光，无滤镜，照片级真实。黄昏前一小时，暖色侧光，光线柔和。低饱和度，自然色调。"""

# ============ 线路定义============

JOURNEYS = {
    "成都-拉萨": {
        "id": "cd",
        "region": "中国西南地区地貌",
        "c_subject": "开阔的青稞田地貌，作物有明确的纹理走向与波浪感。远处可见零星树木与农舍剪影，尺度极小",
    },
    "上海-昆明": {
        "id": "sh",
        "region": "中国西南地区地貌，水网密布",
        "c_subject": "开阔的稻田与梯田地貌，水面反射天光，纹理呈层叠的走向。远处可见零星树木与白墙灰瓦的农舍剪影，尺度极小",
    },
    "北京-哈尔滨": {
        "id": "bh",
        "region": "中国东北地区地貌，平原辽阔",
        "c_subject": "开阔的玉米田与草原地貌，作物有明确的行列走向。远处可见零星树木与农舍剪影，尺度极小",
    },
}

# ============ 四层定义 ============

LAYERS = {
    "a": {
        "name": "天际线",
        "min_width": 2400,
        "content": (
            "远处雪山群的天际线，仅露出连绵的山脊线轮廓，山体细节被大气透视软化，"
            "不可见纹理与岩石细节。天际线清晰，下方为过渡的山影。层次：至少三层递远的山脊，"
            "越远越淡。画面下方三分之二为柔和的过渡地带，不出现明显地物。"
        ),
    },
    "b": {
        "name": "中景",
        "min_width": 1600,
        "content": (
            "中景丘陵与河谷地貌，可辨认出成片的树林轮廓与少量建筑屋顶。"
            "山体形态柔和，覆盖植被，纹理层次清晰但不过分精细。"
            "画面下方三分之一为完整的地形区域，含谷地与缓坡。"
        ),
    },
    "c": {
        "name": "主体",
        "min_width": 1600,
        "content": None,  # 动态生成，按线路替换
    },
    "d": {
        "name": "近景",
        "min_width": 800,
        # 实测修订：原Prompt 生成了完整丘陵背景（属 B/C 层内容），导致
        # 四层叠加时 D 层后方穿透出中景。改为强调纯剪影 + 虚化背景。
        "content": (
            "近景掠过物，纯深色剪影，逆光。"
            "背景为纯净的模糊虚化天空，不含任何地形、山体、植被、地貌细节。"
            "画面中仅三个物体：一根电线杆（带横担）、一段护栏立柱、一丛路旁树影。"
            "物体呈近乎黑色的剪影，无内部细节，仅在逆光边缘有一圈光晕。"
            "物体占画面下方三分之一，不遮挡上方天空。"
        ),
    },
}

LAYER_ORDER = ["a", "b", "c", "d"]


def build_prompt(journey_key: str, layer: str) -> str:
    """拼接单个 Prompt"""
    journey = JOURNEYS[journey_key]
    spec = LAYERS[layer]

    if layer == "c":
        content = journey["c_subject"] + "。画面有近处到远处的层次递退感。"
    else:
        content = spec["content"]

    # 风格锚点中的地区替换为线路对应地区
    anchor = f"{STYLE_ANCHOR}{journey['region']}。"

    return f"{anchor}\n\n{content}"


def show(journey_key: str, segment: str, only_layer: str | None = None) -> str:
    lines = []
    layers = [only_layer] if only_layer else LAYER_ORDER
    prefix = f"{JOURNEYS[journey_key]['id']}-{segment}"

    lines.append("=" * 70)
    lines.append(f" RailView 素材 Prompt · {journey_key} · 路段 {segment}")
    lines.append("=" * 70)
    lines.append("")

    for layer in layers:
        spec = LAYERS[layer]
        prompt = build_prompt(journey_key, layer)
        width = spec["min_width"]

        lines.append(f"─" * 70)
        lines.append(f"【{layer.upper()} 层 · {spec['name']}】  成品最低 {width}px  ·  首轮生成 1K 档")
        lines.append(f"─" * 70)
        lines.append(prompt)
        lines.append("")
        lines.append(f"  文件命名：{prefix}-{layer}_01.jpg")
        lines.append("")

    lines.append("=" * 70)
    lines.append("使用提示")
    lines.append("=" * 70)
    lines.append(f"""
1. 首轮用 **1K 档**（如1536x864）试构图 —— 注意即梦限制最小面积 921,600px，
   512x288 这类小尺寸会被拒绝。只筛三件事：
   - 地平线是否在上方 1/3 处
   - 主体是否在正确的层（C 层不应出现电线杆）
   - 色调与其他层是否协调

2. 每层生成 8-12 张，淘汰率约 75%，选 2-3 张

3. 选定构图后再用 2K（2048x1152）高清重生成；A 层需4K（2560x1440）

4. 生成后立即命名并入库，跑质量检测：
   python3 脚本/check_assets.py 素材/线路/{journey_key}

⚠️  Prompt 中的风格锚点必须完整复制，不可删减任何一句。
    这是四层素材风格一致性的唯一保障。
""")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description="RailView 素材 Prompt 生成器")
    ap.add_argument("journey", nargs="?", help="线路名，如成都-拉萨")
    ap.add_argument("segment", nargs="?", help="路段ID，如 cp01")
    ap.add_argument("--layer", "-l", choices=LAYER_ORDER, help="只输出某一层")
    ap.add_argument("--out", "-o", type=Path, help="导出到文件")
    ap.add_argument("--list", "-L", action="store_true", help="列出所有线路")
    args = ap.parse_args()

    if args.list:
        print("已定义线路：")
        for k, v in JOURNEYS.items():
            print(f"  · {k}  (ID: {v['id']})")
        print("\n可用层：a 天际线 / b 中景 / c 主体 / d 近景")
        return

    if not args.journey:
        ap.print_help()
        print("\n提示：用 --list 查看已定义线路")
        return

    if args.journey not in JOURNEYS:
        print(f"✗ 未知线路：{args.journey}")
        print(f"  已定义：{', '.join(JOURNEYS.keys())}")
        return

    segment = args.segment or "cp01"
    text = show(args.journey, segment, args.layer)

    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(text, encoding="utf-8")
        print(f"✓ 已导出：{args.out}")
    else:
        print(text)


if __name__ == "__main__":
    main()