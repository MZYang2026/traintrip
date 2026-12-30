#!/usr/bin/env python3
"""
RailView 即梦（方舟 Ark）素材批量生成器

零依赖，仅用 Python 标准库。

端点  : https://ark.cn-beijing.volces.com/api/v3/images/generations
认证  : Authorization: Bearer <ARK_API_KEY>
模型  : doubao-seedream-4-0-250828（默认，支持 1K/2K/4K）

用法：
    # 连通性测试（权限未开通时返回明确提示）
    python3 gen_ark.py --test

    # 单张生成
    python3 gen_ark.py -p "Prompt内容" -o out.jpg --size 1K

    # 批量生成
    python3 gen_ark.py -b prompts.txt -d 素材/线路/成都-拉萨/cp01 --prefix cd-cp01-c

尺寸建议：
    试构图  1K / 1280x720      成本低，快速筛构图
    高清成品 2K / 2048x1152    正式素材
    A层特写 4K / 2560x1440     天际线需≥2400px 宽
"""

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ENDPOINT = "https://ark.cn-beijing.volces.com/api/v3/images/generations"

# 实测（2026-10-14）：仅 5.0-flash 无需推理接入点即可调用
# 其余 Seedream 模型虽在 /api/v3/models 列表中，但直接调用返回 NotFound
MODELS = {
    "5.0-flash": "doubao-seedream-5-0-flash-260915",  # ✅ 实测可用
    "4.0": "doubao-seedream-4-0-250828",  # 需在方舟开通/接入点
    "4.5": "doubao-seedream-4-5-251128",  # 需在方舟开通/接入点
    "5.0": "doubao-seedream-5-0-260128",  # 需在方舟开通/接入点
}

# 实测约束：图片面积不得小于 921,600 像素
MIN_AREA = 921_600

# 方舟官方定价（元/张，2026-10 核实）
# 注意：与即梦网页会员的积分折算价（¥0.22）不同，以方舟计费为准
PRICE_PER_IMAGE = 0.12


class ArkError(Exception):
    pass


def _post(payload: dict, api_key: str, timeout: int = 180) -> dict:
    """调用方舟图片生成接口。"""
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        ENDPOINT,
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {api_key}",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", errors="replace")
        try:
            err = json.loads(raw).get("error", {})
            code = err.get("code", "")
            msg = err.get("message", raw)
        except json.JSONDecodeError:
            code, msg = "Unknown", raw
        raise ArkError(f"[{code}] {msg}") from e
    except urllib.error.URLError as e:
        raise ArkError(f"网络错误：{e.reason}") from e


def test_connection(api_key: str) -> bool:
    """连通性测试。不消耗额度。"""
    print("=" * 60)
    print(" 连通性测试")
    print("=" * 60)

    # 先测一个必然失败的模型名，确认认证链路通不通
    print("\n[1] 验证认证链路")
    try:
        _post({"model": "__probe__", "prompt": "test"}, api_key)
        print("  异常：探测请求竟然成功了")
    except ArkError as e:
        text = str(e)
        if "InvalidApiKey" in text or "Unauthorized" in text:
            print(f"  ✗ 密钥无效：{text[:100]}")
            return False
        if "NotFound" in text or "not exist" in text.lower():
            print("  ✓ 认证通过（探测模型如预期返回 NotFound）")
        else:
            print(f"  ? 返回：{text[:100]}")

    print("\n[2] 探测 Seedream 模型权限")
    available = []
    for label, model in MODELS.items():
        payload = {
            "model": model,
            "prompt": "写实摄影，中国西南地区青稞田，横向构图",
            "size": "1K",
            "response_format": "url",
            "watermark": False,
        }
        try:
            d = _post(payload, api_key)
            url = d["data"][0]["url"]
            print(f"  ✅ Seedream {label}  可用")
            print(f"     {url[:80]}")
            available.append((label, model, url))
        except ArkError as e:
            print(f"  ❌ Seedream {label}  {str(e)[:70]}")

    print("\n" + "=" * 60)
    if available:
        print(f"✓ 有 {len(available)} 个模型可用，可开始生成")
        print("=" * 60)
        return True

    print("✗ 所有模型均无权限")
    print("=" * 60)
    print("""
请按以下步骤开通：

1. 打开 https://console.volcengine.com/ark
2. 左侧「开通管理」→ 查找并开通「图片生成」服务
3. 推荐开通 Seedream 4.0（支持 1K，试构图成本低）
   模型 ID: doubao-seedream-4-0-250828
4. 确认 API Key 已关联该服务
   （API Key 管理 → 该密钥的「已开通服务」）
5. 重跑本脚本验证
""")
    return False


def generate_one(prompt: str, size: str, dest: Path, api_key: str,
                 model: str, retries: int = 3) -> bool:
    """生成一张并保存。"""
    if dest.exists() and dest.stat().st_size > 0:
        print(f"  ⏭跳过（已存在）{dest.name}")
        return True

    payload = {
        "model": model,
        "prompt": prompt,
        "size": size,
        "response_format": "url",
        "watermark": False,
        # 注意：5.0-flash 不支持 sequential_image_generation，勿加
    }

    for attempt in range(1, retries + 1):
        try:
            d = _post(payload, api_key)
            url = d["data"][0]["url"]

            # 下载（URL 有效期约 24h，需及时保存）
            req = urllib.request.Request(
                url, headers={"User-Agent": "Mozilla/5.0"})
            dest.parent.mkdir(parents=True, exist_ok=True)
            with urllib.request.urlopen(req, timeout=120) as resp:
                dest.write_bytes(resp.read())

            kb = dest.stat().st_size // 1024
            print(f"  ✓ {dest.name}  ({kb} KB)")
            return True

        except ArkError as e:
            text = str(e)
            # 权限类错误重试无意义，直接失败
            if "NotFound" in text or "Unauthorized" in text:
                print(f"  ✗ 权限问题：{text[:100]}")
                return False
            print(f"  ✗ 第 {attempt}/{retries} 次失败：{text[:90]}")
            if attempt < retries:
                time.sleep(2 ** attempt)
        except Exception as e:  # noqa: BLE001
            print(f"  ✗ 第 {attempt}/{retries} 次异常：{str(e)[:90]}")
            if attempt < retries:
                time.sleep(2 ** attempt)

    return False


def main():
    ap = argparse.ArgumentParser(
        description="RailView 即梦（方舟）素材生成器",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
示例：
  # 连通性测试
  python3 gen_ark.py --test

  # 试构图（1K 横屏）
  python3 gen_ark.py -b prompts.txt -d 素材/线路/成都-拉萨/cp01 \\
      --prefix cd-cp01-c --size 1K

  # 高清成品
  python3 gen_ark.py -b prompts.txt -d 素材/线路/成都-拉萨/cp01 \\
      --prefix cd-cp01-c --size 2048x1152
""")
    ap.add_argument("--test", action="store_true", help="连通性测试")
    ap.add_argument("-p", "--prompt", help="单条 Prompt")
    ap.add_argument("-b", "--batch", type=Path, help="Prompt 文件（每行一条）")
    ap.add_argument("-o", "--out", type=Path, help="单张输出路径")
    ap.add_argument("-d", "--out-dir", type=Path, help="批量输出目录")
    ap.add_argument("--prefix", default="img", help="输出文件名前缀")
    ap.add_argument("--size", "-s", default="1K",
                    help="1K / 2K / 4K 或精确像素如 2048x1152；面积须≥921600px")
    ap.add_argument("--model", "-m", default="5.0-flash", choices=list(MODELS),
                    help="模型版本，默认 5.0-flash（实测唯一免接入点可用）")
    ap.add_argument("--max-total", type=int, default=0,
                    help="本次最多生成张数（硬上限），0=不限制")
    ap.add_argument("--budget", type=float, default=0.0,
                    help=f"费用上限（元）。超过则中止。单价 ¥{PRICE_PER_IMAGE}/张")
    ap.add_argument("--retries", type=int, default=2)
    ap.add_argument("--delay", type=float, default=0.5, help="每张间隔秒")
    args = ap.parse_args()

    api_key = os.environ.get("ARK_API_KEY")
    if not api_key:
        print("✗ 未设置 ARK_API_KEY")
        print("\n请先设置（不要把密钥写进代码或提交到 git）：")
        print("  export ARK_API_KEY='你的密钥'")
        print("\n或写入项目根目录的 .env 文件（记得加入 .gitignore）")
        sys.exit(1)

    if args.test:
        sys.exit(0 if test_connection(api_key) else 1)

    model_id = MODELS[args.model]
    print("=" * 60)
    print(" RailView 即梦素材生成器")
    print(f" 模型：Seedream {args.model}  ({model_id})")
    print(f" 尺寸：{args.size}")
    print("=" * 60)
    print()

    # 单张模式
    if args.prompt:
        if not args.out:
            print("✗ 单张模式需指定 -o/--out")
            sys.exit(1)
        ok = generate_one(args.prompt, args.size, args.out,
                          api_key, model_id, args.retries)
        sys.exit(0 if ok else 1)

    # 批量模式
    if not args.batch or not args.batch.exists():
        print("✗ 需指定 -b/--batch（Prompt 文件）")
        sys.exit(1)
    if not args.out_dir:
        print("✗ 批量模式需指定 -d/--out-dir")
        sys.exit(1)

    # 支持两种格式：.json（推荐）或 .txt（每行一条）
    if args.batch.suffix == ".json":
        data = json.loads(args.batch.read_text(encoding="utf-8"))
        prompts = [it["prompt"] for it in data["items"]]
        layer_hint = data.get("layer", "")
        if layer_hint:
            print(f"图层：{data.get('layerName','')}（{layer_hint} 层）")
    else:
        prompts = [
            line.strip()
            for line in args.batch.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.strip().startswith("#")
            and line.strip() != "---"
        ]
    if not prompts:
        print(f"✗ {args.batch} 中无有效 Prompt")
        sys.exit(1)

    print(f"共 {len(prompts)} 条 Prompt")
    print(f"预估成本：最多 ¥{len(prompts) * PRICE_PER_IMAGE:.2f}"
          f"（按 ¥{PRICE_PER_IMAGE}/张）")
    print()

    # 额度保护
    if args.max_total > 0 and len(prompts) > args.max_total:
        print(f"⚠️ 额度保护：Prompt 有 {len(prompts)} 条，本次只生成前 {args.max_total} 条")
        print(f"   剩余 {len(prompts) - args.max_total} 条留待下次执行\n")
        prompts = prompts[:args.max_total]

    ok_count, fail_count = 0, 0
    started = time.time()
    spent = 0.0

    for i, prompt in enumerate(prompts, 1):
        # 费用熔断：达到预算上限立即中止
        if args.budget > 0 and spent >= args.budget:
            print(f"\n💰 预算熔断：已达 ¥{spent:.2f}（上限 ¥{args.budget:.2f}），中止。")
            print(f"   已生成 {ok_count} 张，本次中止于第 {i}/{len(prompts)} 条。")
            break

        dest = args.out_dir / f"{args.prefix}_{i:03d}.jpg"
        print(f"[{i}/{len(prompts)}]  已花费 ¥{spent:.2f}")
        if generate_one(prompt, args.size, dest, api_key, model_id, args.retries):
            ok_count += 1
            spent += PRICE_PER_IMAGE
        else:
            fail_count += 1
            # 权限问题立刻中止，避免无谓消耗
            if fail_count == 1 and i == 1:
                print("\n⚠️ 首张即失败，中止。请先检查模型权限。")
                break
        if i < len(prompts):
            time.sleep(args.delay)

    elapsed = time.time() - started
    print()
    print("=" * 60)
    print(f" 完成：成功 {ok_count} 张，失败 {fail_count} 张")
    print(f" 耗时：{elapsed / 60:.1f} 分钟")
    print(f" 实际成本：约 ¥{ok_count * PRICE_PER_IMAGE:.2f}"
          f"（单价 ¥{PRICE_PER_IMAGE}/张）")
    print("=" * 60)

    if ok_count:
        print(f"\n下一步：检查 {args.out_dir} → 人工筛选 → 高清重生成")

    sys.exit(0 if fail_count == 0 else 1)


if __name__ == "__main__":
    main()