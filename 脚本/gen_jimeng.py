#!/usr/bin/env python3
"""
RailView 即梦（火山引擎）素材批量生成器

零依赖，仅用 Python 标准库实现 HMAC-SHA256 签名。

接口规格（据火山引擎官方文档）：
  Endpoint : https://visual.volcengineapi.com
  Action   : CVSync2AsyncSubmitTask
  Version  : 2022-08-31
  Region   : cn-north-1（固定）
  Service  : cv（固定）
  req_key  : jimeng_t2i_v40（图片生成4.0）

注意：即梦为异步任务接口，提交后需轮询取结果。

用法：
    # 单张测试
    python3 gen_jimeng.py --prompt "测试" --out /tmp/test.jpg

    # 批量（从文件读 Prompt，每行一个）
    python3 gen_jimeng.py --batch prompts.txt --out-dir 素材/线路/成都-拉萨/cp01

    # 试构图阶段（512px，便宜）
    python3 gen_jrompts.py --batch p.txt --out-dir out/ --size 1024x576

    # 高清成品（2K）
    python3 gen_jimeng.py --batch p.txt --out-dir out/ --size 2048x1152
"""

import argparse
import hashlib
import hmac
import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timezone
from pathlib import Path

# ============ 配置 ============

ENDPOINT = "visual.volcengineapi.com"
REGION = "cn-north-1"
SERVICE = "cv"
ACTION = "CVSync2AsyncSubmitTask"
VERSION = "2022-08-31"

# 图片生成 4.0 的服务标识
REQ_KEY_T2I_V40 = "jimeng_t2i_v40"


class JimengError(Exception):
    pass


# ============ 签名 ============

def _sign(ak: str, sk: str, path: str, query: str, body: str) -> dict:
    """火山引擎 V4 签名（HMAC-SHA256）。"""
    now = datetime.now(timezone.utc)
    x_date = now.strftime("%Y%m%dT%H%M%SZ")
    short_date = x_date[:8]

    # 步骤1：规范请求
    signed_headers = "content-type;host;x-content-sha256;x-date"
    payload_hash = hashlib.sha256(body.encode("utf-8")).hexdigest()

    canonical_headers = (
        f"content-type:application/json\n"
        f"host:{ENDPOINT}\n"
        f"x-content-sha256:{payload_hash}\n"
        f"x-date:{x_date}\n"
    )
    canonical_request = "\n".join([
        "POST",
        path,
        query,
        canonical_headers,
        signed_headers,
        payload_hash,
    ])

    # 步骤2：待签名串
    credential_scope = f"{short_date}/{REGION}/{SERVICE}/request"
    string_to_sign = "\n".join([
        "HMAC-SHA256",
        x_date,
        credential_scope,
        hashlib.sha256(canonical_request.encode("utf-8")).hexdigest(),
    ])

    # 步骤3：派生签名密钥
    k_date = hmac.new(
        sk.encode(), short_date.encode(), hashlib.sha256
    ).digest()
    k_region = hmac.new(k_date, REGION.encode(), hashlib.sha256).digest()
    k_service = hmac.new(k_region, SERVICE.encode(), hashlib.sha256).digest()
    k_signing = hmac.new(k_service, b"request", hashlib.sha256).digest()

    # 步骤4：计算签名
    signature = hmac.new(
        k_signing, string_to_sign.encode(), hashlib.sha256
    ).hexdigest()

    authorization = (
        f"HMAC-SHA256 Credential={ak}/{credential_scope}, "
        f"SignedHeaders={signed_headers}, Signature={signature}"
    )

    return {
        "Content-Type": "application/json",
        "Host": ENDPOINT,
        "X-Date": x_date,
        "X-Content-Sha256": payload_hash,
        "Authorization": authorization,
    }


# ============ API 调用 ============

def _post(path: str, query: str, body: str, ak: str, sk: str,
          timeout: int = 60) -> dict:
    """发起签名请求。"""
    headers = _sign(ak, sk, path, query, body)
    url = f"https://{ENDPOINT}{path}?{query}"

    req = urllib.request.Request(
        url, data=body.encode("utf-8"), headers=headers, method="POST"
    )

    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        detail = e.read().decode("utf-8", errors="replace")
        raise JimengError(f"HTTP {e.code}: {detail[:500]}") from e
    except urllib.error.URLError as e:
        raise JimengError(f"网络错误：{e}") from e


def submit_task(prompt: str, size: str, ak: str, sk: str,
                seed: int | None = None) -> str:
    """提交生成任务，返回 task_id。"""
    req = {
        "req_key": REQ_KEY_T2I_V40,
        "prompt": prompt,
        "size": size,
        # 强制单张出图，便于按张计费与文件管理
        "force_single": True,
    }
    if seed is not None:
        req["seed"] = seed

    body = json.dumps({"request": req}, ensure_ascii=False)
    query = f"Action={ACTION}&Version={VERSION}"

    result = _post("/", query, body, ak, sk)

    if "error" in result:
        raise JimengError(f"接口报错：{result['error']}")

    data = result.get("data") or {}
    task_id = data.get("task_id")
    if not task_id:
        raise JimengError(f"未返回 task_id：{result}")

    return task_id


def fetch_result(task_id: str, ak: str, sk: str,
                 timeout: int = 300, interval: float = 3.0) -> list[str]:
    """轮询任务，返回图片 URL 列表。"""
    deadline = time.time() + timeout
    body = json.dumps({
        "request": {"req_key": REQ_KEY_T2I_V40, "task_id": task_id}
    }, ensure_ascii=False)
    query = f"Action=CVSync2AsyncGetResult&Version={VERSION}"

    while time.time() < deadline:
        result = _post("/", query, body, ak, sk)

        if "error" in result:
            raise JimengError(f"查询报错：{result['error']}")

        data = result.get("data") or {}

        # 状态码 1000 表示完成
        if str(data.get("resp_code", "")) == "1000" or data.get("status") == "done":
            urls = []
            for item in data.get("image_urls", []) or data.get("binary_data_base64", []):
                if isinstance(item, str) and item.startswith("http"):
                    urls.append(item)
            if urls:
                return urls
            # base64 格式
            b64 = data.get("binary_data_base64")
            if b64:
                return ["__base64__" + b64[0]] if isinstance(b64, list) else \
                       ["__base64__" + b64]

        time.sleep(interval)

    raise JimengError(f"任务超时（{timeout}s）：{task_id}")


def download(url: str, dest: Path) -> None:
    """下载图片到指定路径。"""
    dest.parent.mkdir(parents=True, exist_ok=True)

    if url.startswith("__base64__"):
        import base64
        payload = base64.b64decode(url[len("__base64__"):])
        dest.write_bytes(payload)
        return

    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=120) as resp:
        dest.write_bytes(resp.read())


def generate_one(prompt: str, size: str, dest: Path, ak: str, sk: str,
                 retries: int = 3) -> bool:
    """生成一张图（含重试）。"""
    if dest.exists() and dest.stat().st_size > 0:
        print(f"  跳过（已存在）{dest.name}")
        return True

    for attempt in range(1, retries + 1):
        try:
            task_id = submit_task(prompt, size, ak, sk)
            urls = fetch_result(task_id, ak, sk)
            download(urls[0], dest)
            print(f"  ✓ {dest.name}  ({dest.stat().st_size // 1024} KB)")
            return True
        except JimengError as e:
            print(f"  ✗ 第 {attempt}/{retries} 次失败：{str(e)[:120]}")
            if attempt < retries:
                time.sleep(2 ** attempt)  # 指数退避
        except Exception as e:  # noqa: BLE001
            print(f"  ✗ 第 {attempt}/{retries} 次异常：{str(e)[:120]}")
            if attempt < retries:
                time.sleep(2 ** attempt)

    return False


# ============ 主流程 ============

def main():
    ap = argparse.ArgumentParser(description="RailView 即梦素材生成器")
    ap.add_argument("--prompt", "-p", help="单条Prompt")
    ap.add_argument("--batch", "-b", type=Path, help="Prompt 文件（每行一条）")
    ap.add_argument("--out", "-o", type=Path, help="单张输出路径")
    ap.add_argument("--out-dir", "-d", type=Path, help="批量输出目录")
    ap.add_argument("--size", "-s", default="1024x576",
                    help="图片尺寸，默认 1024x576（试构图）；高清用 2048x1152")
    ap.add_argument("--prefix", default="img", help="输出文件名前缀")
    ap.add_argument("--retries", type=int, default=3, help="失败重试次数")
    ap.add_argument("--delay", type=float, default=1.0, help="每张间隔秒数")
    args = ap.parse_args()

    # 密钥从环境变量读取，不写在代码里
    ak = os.environ.get("VOLC_ACCESS_KEY")
    sk = os.environ.get("VOLC_SECRET_KEY")
    if not ak or not sk:
        print("✗ 未检测到密钥环境变量")
        print("  请先设置：")
        print("    export VOLC_ACCESS_KEY='你的AK'")
        print("    export VOLC_SECRET_KEY='你的SK'")
        sys.exit(1)

    print("=" * 60)
    print(" RailView 即梦素材生成器")
    print(f" 尺寸：{args.size}   重试：{args.retries} 次")
    print("=" * 60)
    print()

    # 单张模式
    if args.prompt:
        if not args.out:
            print("✗ 单张模式需指定 --out")
            sys.exit(1)
        ok = generate_one(args.prompt, args.size, args.out, ak, sk, args.retries)
        sys.exit(0 if ok else 1)

    # 批量模式
    if not args.batch or not args.batch.exists():
        print("✗ 需指定 --batch（Prompt 文件）")
        sys.exit(1)
    if not args.out_dir:
        print("✗ 批量模式需指定 --out-dir")
        sys.exit(1)

    prompts = [
        line.strip()
        for line in args.batch.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]

    if not prompts:
        print(f"✗ {args.batch} 中没有有效 Prompt")
        sys.exit(1)

    print(f"共 {len(prompts)} 条 Prompt")
    print(f"预估成本：约 ¥{len(prompts) * 0.22:.2f}（按 ¥0.22/张）")
    print()

    success, failed = 0, 0
    started = time.time()

    for i, p in enumerate(prompts, 1):
        dest = args.out_dir / f"{args.prefix}_{i:03d}.jpg"
        print(f"[{i}/{len(prompts)}]")
        if generate_one(p, args.size, dest, ak, sk, args.retries):
            success += 1
        else:
            failed += 1
        if i < len(prompts):
            time.sleep(args.delay)

    elapsed = time.time() - started
    print()
    print("=" * 60)
    print(f" 完成：成功 {success} 张，失败 {failed} 张")
    print(f" 耗时：{elapsed / 60:.1f} 分钟")
    print(f" 实际成本：约 ¥{success * 0.22:.2f}")
    print("=" * 60)

    if success:
        print("\n下一步：")
        print(f"  1. 检查产出：ls {args.out_dir}")
        print("  2. 人工筛选构图与地平线")
        print("  3. 选定后用 --size 2048x1152 生成高清成品")

    sys.exit(0 if failed == 0 else 1)


if __name__ == "__main__":
    main()