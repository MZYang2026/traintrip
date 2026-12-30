# 域名注册与即梦 API 接入

> 2026-10-14 · 两件实操事的完整指引

---

# 第一部分：注册 trainview.app

## 1.1 关键前提：.app 强制 HTTPS

`.app` 是 Google Registry 运营的顶级域（2018 年上线），**被预载入浏览器 HSTS 列表**——意味着：

> **所有 .app 域名必须提供 HTTPS，浏览器根本不会尝试用 HTTP 连接。**

这不是可选项，服务器配置无法关闭。**好消息**：Cloudflare / Vercel / Netlify 等托管平台都会自动签发免费证书，通常不用额外配置。

## 1.2 价格与注册商选择

| 项 | 价格（2026） |
|---|---|
| 注册 | **$12~$20/年** |
| 续费 | $16~$24/年（与注册价接近，无首年低价陷阱） |
| Cloudflare Registrar | **$10~$12（接近成本价，无加价）** |

**推荐注册商**：

| 注册商 | 价格 | 说明 |
|---|---|---|
| **Cloudflare Registrar** | ~$10~12 | 成本价，加盟商；域名管理在 Cloudflare，DNS 一并搞定 |
| Namecheap | ~$13 | 界面友好 |
| GoDaddy / NameSilo | ~$15~20 | 促销多，但续费常涨价 |

> **建议用 Cloudflare** —— 域名 + DNS + 静态托管 + HTTPS 证书一套搞定，隐私保护（WHOIS 隐藏）默认开启。
>
> ⚠️ 注意：Google 已弃用 .app 的公开 WHOIS，改用 RDAP，域名查询工具需支持 RDAP。

## 1.3 注册步骤

```
① 打开 Cloudflare Registrar（dash.cloudflare.com）
② 注册 Cloudflare 账号（免费）
③ 左侧 Domains → Register Domains
④ 搜索 trainview.app
⑤ 加入购物车 → 结账
   · 首次注册约 $10~12
   · 建议同时勾选 10 年锁定价（Registry Lock 防劫持）
⑥ 完成支付
```

**降低风险的三个可选设置**：
- **Registrar Lock**：防止域名被恶意转移
- **Auto Renew**：自动续费，避免忘记导致域名失效
- **DNSSEC**：防 DNS 伪造（Cloudflare 支持）

## 1.4 备份域名（建议同时买）

| 域名 | 状态 | 用途 |
|---|---|---|
| trainview.app | 三域名均可注册 | **主域** — 隐私政策页 |
| trainview.com | 可注册 | 品牌保护 + 防止抢注 |
| kuangdang.app | 可注册 | 中文品牌备份 |

> 三个域名加起来约 $30~45/年。**主域必买，.com 强烈建议买**（防止他人抢注后用于品牌干扰）。

## 1.5 域名用途规划

| 用途 | 方案 |
|---|---|
| **隐私政策页**（必需） | 静态页 + Cloudflare Pages 托管，免费 |
| 商店页外链 | v1.1 再做 |
| 官网 | v2.0 |

隐私政策是 App Store 与 Google Play 的**硬性必填项**，必须有可访问的 HTTPS 网址。Cloudflare Pages 部署一个 `index.html` 即可，无需服务器。

---

# 第二部分：即梦 API

## 2.1 结论：可以，且官方支持

即梦通过**火山引擎（Volcengine）**提供官方 API。这是正规渠道，无需逆向网页端。

## 2.2 开通流程

```
① 访问即梦官网 jimeng.jianying.com，登录
② 左侧边栏底部找到「API」按钮
③ 自动跳转至火山引擎即梦产品页（volcengine.com/product/jimeng）
④ 选择「立即开通」
⑤ 控制台路径：模型广场 → 即梦AI → 即梦AI-图片生成4.0系列 → 开通服务
⑥ 选择方案：
   · 免费试用：200 张额度（个人测试用）
   · 正式调用：按量计费（商业应用）
⑦ 创建 AK/SK 密钥（Access Key / Secret Key）
```

⚠️ **火山引擎需要实名认证**（个人身份证即可）。

## 2.3 计费（2026-10 核实）

### 按量计费

| 模型 | 计费方式 | 单价 |
|---|---|---|
| 图片生成 4.0 / 4.6 | 按生成张数 | **¥0.22/张** |
| 文生图 3.0 / 3.1 | 按调用次数 | ¥0.20/次 |
| 交互编辑 inpainting | 按调用次数 | ¥0.20/次 |
| 智能超清 | 按调用次数 | ¥0.40/次 |

**只有调用成功（正常返回图片）才计费。**

### 资源包（可选）

| 规格 | 价格 | 折算单价 |
|---|---|---|
| 10 万次 | ¥18,000 | ¥0.18/次 |
| 5 万次 | ¥80,000 | ¥0.16/次 |

**结论：本项目不需要买资源包** —— 用按量计费即可。

### 免费额度

**200 张**（免费试用）。够跑一个路段试构图。

### 并发

- 免费状态：并发 1
- 付费状态：并发 1~2
- 并发扩充：**¥500/日/并发** 或 ¥10,000/月/并发 —— **本项目完全不需要**

## 2.4 成本对比：API vs 网页手工

以 MVP 素材量（480 张试构图 + 120 张高清 = 600 张）计：

| 方案 | 成本 | 说明 |
|---|---|---|
| **A 网页手工**（已订会员） | ¥0 | 消耗会员积分，480 张×4 积分 = 1,920 积分，占年额度 22% |
| **B 全走 API** | ~¥88 | 600 张 × ¥0.22，扣 200 张免费额度 |
| **C 混合（推荐）** | **~¥106** | 试构图走 API，高清走会员 |

### 关键：API 的价值不在成本，在自动化

即使成本只有 ¥106，API 带来的时间收益远超这个数字：

| 收益 | 网页手工 | API |
|---|---|---|
| **无人值守** | ❌ 需守在电脑前 | ✅ 脚本跑一夜 |
| **失败重试** | ❌ 手动再生成 | ✅ 自动重试 |
| **生成记录** | ❌ 无结构化记录 | ✅ Prompt 与结果全部留档 |
| **串成流水线** | ❌ 手工搬运 | ✅ 生成 → 检测 → 入库自动串联 |

> **结论：推荐方案 C** —— 试构图阶段走 API（量大、可自动重试），高清成品走会员（质量可控、人工精挑）。

## 2.5 调用示例

### 开通所需

- Volcengine Access Key（AK）
- Secret Key（SK）
- Endpoint：`ark.cn-beijing.volces.com`

### Python 调用骨架

```python
import os
import time
import requests
from pathlib import Path

VOLC_ENDPOINT = "ark.cn-beijing.volces.com"
AK = os.environ["VOLC_ACCESS_KEY"]
SK = os.environ["VOLC_SECRET_KEY"]
MODEL = "doubao-seedream-4-0-250828"  # 以控制台实际模型 ID 为准


def generate(prompt: str, out_path: Path, width=2048, height=1152):
    """调用即梦 API 生成一张图。

    注意：鉴权签名请按火山引擎官方文档实现（AK/SK → X-Date + Signature）。
    """
    # 实际实现需完成 Volcengine 签名逻辑，此处省略
    raise NotImplementedError("请参考火山引擎官方文档实现签名")


def batch_generate(prompts: list[str], out_dir: Path, retries: int = 3):
    """批量生成，自动重试。"""
    out_dir.mkdir(parents=True, exist_ok=True)
    results = []

    for i, p in enumerate(prompts):
        out = out_dir / f"{i + 1:03d}.jpg"
        if out.exists():
            print(f"跳过（已存在）{out.name}")
            results.append(out)
            continue

        for attempt in range(retries):
            try:
                generate(p, out)
                results.append(out)
                print(f"✓ [{i + 1}/{len(prompts)}] {out.name}")
                break
            except Exception as e:
                print(f"✗ [{i + 1}] 第 {attempt + 1} 次失败：{e}")
                time.sleep(2 ** attempt)  # 指数退避
        else:
            print(f"✗ [{i + 1}] 最终失败，已跳过")

        time.sleep(0.5)  # 避免触发限流

    return results
```

**完整脚本待办**：
1. 补全火山引擎鉴权签名（AK/SK → X-Date + Signature HMAC-SHA256）
2. 接入 `make_prompts.py` 输出的 Prompt 列表
3. 生成后自动重命名为规范格式
4. 串接 `check_assets.py` 自动检测
5. 生成记录写入 JSON 留档（Prompt + 参数 + 时间 + 成本）

> ⚠️ 完整的签名实现需参照火山引擎官方文档，此处不臆造。接入时用 WorkBuddy 辅助实现签名部分最高效——把官方文档给到它即可。

## 2.6 API 与会员的分工

```
┌─────────────────────────────────────────────────────┐
│ 512px 试构图阶段（480 张）                            │
│ → 走 API：量大、失败自动重试、无人值守¥106│
└─────────────────────────────────────────────────────┘
                        ↓ 人工筛选
┌─────────────────────────────────────────────────────┐
│ 2K 高清成品阶段（约 120 张）                          │
│ → 走会员积分：质量可控、人工精挑      消耗会员额度  │
└─────────────────────────────────────────────────────┘
```

**注意**：API 生成的图片**不消耗会员积分**，两套额度独立。这正是混合方案成立的原因。

---

# 第三部分：执行清单

## 本周必做

- [ ] **注册 Cloudflare 账号**
- [ ] **注册 trainview.app**（$10~12）← 优先
- [ ] 考虑同时注册 trainview.com + kuangdang.app（防抢注）
- [ ] 开启自动续费 + Registrar Lock

## 素材生产

- [ ] **开通火山引擎 API**（免费 200 张额度）
- [ ] 完成实名认证（个人身份证）
- [ ] 创建 AK/SK
- [ ] 验证一次调用成功
- [ ] 用 WorkBuddy 补全签名逻辑，完成批量脚本
- [ ] 串联 `make_prompts.py` → 生成 → `check_assets.py`
- [ ] **首跑 cp01 一个路段验证流程**

## 站点部署（可在素材生产期间做）

- [ ] Cloudflare Pages 部署隐私政策静态页
- [ ] 确认 HTTPS 正常（.app 强制要求）
- [ ] 提交至 App Store Connect 与 Play Console

---

## 成本更新

| 项 | 费用 |
|---|---|
| Apple 开发者账号 | $99/年 |
| Google Play 开发者账号 | $25 一次性 |
| 即梦基础会员 | ¥393/年 |
| **即梦 API**（试构图 480 张） | **~¥106** |
| Cloudflare Registrar + 3 域名 | ~¥300/年 |
| RevenueCat | ¥0（免费额度内） |
| **合计首年** | **约 ¥1,800** |

---

*配套：《素材生产手册.md》· `脚本/make_prompts.py` · `脚本/check_assets.py`*