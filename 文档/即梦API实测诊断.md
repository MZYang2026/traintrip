# 即梦 API 接入：实测诊断报告

> 2026-10-14 · 用实际密钥连通性测试 · **结论：密钥有效，但未开通模型权限**

---

## 一、测试结论（一句话）

> **密钥格式正确、认证通过，但该密钥未绑定任何模型，所有 Seedream 模型均返回「无权限」。**

需要在火山方舟控制台**开通模型权限**后才能使用。

---

## 二、测试过程与证据

### 2.1 密钥类型判定

你提供的字符串：

```
VxCgNvLTE.ChBHT1JLZmRvQWlmaDVQdm1VEJKbi_kHGAEqELGq8Vps1EY6hqNkmlF4Y9g...
```

**特征**：单串、无 `.` 分隔的 AK/SK 对、长度符合方舟 API Key 格式。

**判定**：这是**火山方舟（Ark）的 API Key**，走 `Bearer Token` 认证，**不是**传统视觉服务的 AK/SK + HMAC 签名。

因此本项目的调用方式为：

```
Endpoint : https://ark.cn-beijing.volces.com/api/v3/images/generations
认证     : Authorization: Bearer <你的 API Key>
```

而非 `visual.volcengineapi.com` 的 HMAC-SHA256 签名。

### 2.2 实测记录

| 测试项 | 结果 | 说明 |
|---|---|---|
| Seedream 4.0 | ❌ InvalidEndpointOrModel.NotFound | 模型无权限 |
| Seedream 4.5 | ❌ 同上 | 模型无权限 |
| Seedream 5.0 | ❌ 同上 | 模型无权限 |
| Seedream 5.0 lite | ❌ 同上 | 模型无权限 |
| Seedream 3.0 | ❌ 同上 | 模型无权限 |
| chat 接口（3 个模型） | ❌ 同上 | 同样无权限 |

**关键**：错误码是 `InvalidEndpointOrModel.NotFound`（模型不存在或无权访问），**不是** `Unauthorized` 或 `InvalidApiKey`。

**这说明**：请求已被服务端正确解析、密钥认证通过，只是账号下没有开通这些模型。若密钥无效，错误码会是 `Unauthorized`。

### 2.3 未消耗额度

所有请求都在鉴权/权限阶段失败，**未生成图片、未计费**。

---

## 三、解决步骤（10 分钟内可完成）

### 步骤 1：进入方舟控制台的开通管理

```
https://console.volcengine.com/ark
→ 左侧「开通管理」
```

### 步骤 2：开通图片生成模型

在「开通管理」中查找并开通：

| 模型 | Model ID | 建议 |
|---|---|---|
| **Seedream 4.0** | `doubao-seedream-4-0-250828` | ⭐ **首选** —— 支持 1K/2K/4K，性价比高，适合大批量试构图 |
| Seedream 4.5 | `doubao-seedream-4-5-251128` | 备选 —— 仅 2K/4K，质量更高但成本高 |
| Seedream 5.0 | `doubao-seedream-5-0-260128` | 不推荐 —— 2K/3K，无1K，不适合试构图 |

**为什么首选 4.0**：它支持 **1K 分辨率**，这是本项目试构图阶段的关键——低分辨率意味着低成本。Seedream 5.0 只支持 2K 起，试用成本高。

### 步骤 3：确认密钥已关联

开通模型后，需确认 API Key 与模型关联。可选做法：

- 在「API Key 管理」中检查该密钥的「已开通服务」列表
- 或直接重新跑测试（见下）

### 步骤 4：验证

```bash
export ARK_API_KEY='你的密钥'
cd RailView && python3 脚本/gen_ark.py --test
```

---

## 四、脚本说明

产出 `脚本/gen_ark.py` —— 基于方舟端点的零依赖生成器（标准库实现，无需 requests）。

### 4.1 与 gen_jimeng.py 的关系

| 脚本 | 端点 | 认证 | 状态 |
|---|---|---|---|
| `gen_ark.py` | `ark.cn-beijing.volces.com` | Bearer Token | ✅ **推荐**（你的密钥类型） |
| `gen_jimeng.py` | `visual.volcengineapi.com` | HMAC-SHA256 签名 | 备选（若日后开通传统视觉服务） |

**先用 `gen_ark.py`** —— 它匹配你的密钥类型，且支持 1K 试构图。

### 4.2 用法

```bash
# 测试连通性（不消耗额度）
python3 脚本/gen_ark.py --test

# 单张生成（试构图 1K）
python3 脚本/gen_ark.py \
  --prompt "第一人称视角，从高铁车窗向外看..." \
  --out /tmp/a.jpg --size 1K

# 批量生成（从 Prompt 文件）
python3 脚本/gen_ark.py \
  --batch 素材/清单/prompts.txt \
  --out-dir 素材/线路/成都-拉萨/cp01 \
  --prefix cd-cp01-c --size 1K

# 高清成品（2K）
python3 脚本/gen_ark.py -b prompts.txt -d out/ --prefix c --size 2K
```

### 4.3 成本

| 模型 | 单价 | 试构图 480 张（1K） | 高清 120 张（2K） |
|---|---|---|---|
| Seedream 4.0 | ¥0.22/张 | ~¥106 | ~¥26 |
| **合计** | | **~¥132** | |

> 免费额度 200 张可覆盖试构图阶段的大部分。

### 4.4 尺寸对照

Seedream 4.0 支持精确像素值：

| 宽高比 | 1K 档 | 2K 档 | 用途 |
|---|---|---|---|
| 16:9 | `1280x720` | `2048x1152` | ✅ **本项目首选**（车窗宽幅） |
| 4:3 | `1136x864` | `2304x1728` | |
| 21:9 | `1568x672` | `3136x1344` | 超宽幅，接近车窗观感 |

**建议**：
- 试构图用 `1280x720`（1K，横向 16:9）
- 高清成品用 `2048x1152`（2K，横向 16:9）

> A层（天际线）需 ≥2400px 宽，2K 的 `2048x1152` 略窄。建议高清阶段用**精确像素值** `2560x1440` 或 `2848x1600`（16:9 的 4K 档）。

---

## 五、⚠️ 安全提醒

**你把 API Key 直接发在了对话里，该密钥应视为已泄露。**

建议：
1. **在火山方舟控制台重新生成密钥**（作废当前这把）
2. 新密钥**不要在对话中发送** —— 只写入本地环境变量或 `.env` 文件
3. `.env` 文件加入 `.gitignore`

本项目的密钥管理约定：

```bash
# .env（不提交到git）
ARK_API_KEY=新的密钥
```

```python
# 脚本中从环境变量读取，绝不硬编码
api_key = os.environ.get("ARK_API_KEY")
```

---

## 六、下一步

- [ ] 开通 Seedream 4.0 模型权限
- [ ] **重新生成密钥**（当前已泄露）
- [ ] 跑 `python3 脚本/gen_ark.py --test` 验证
- [ ] 生成 cp01 四层的试构图（1K，各 8-12 张）
- [ ] 人工筛选 → 高清成品（2K）
- [ ] 跑 `check_assets.py` 验收

---

*配套：`脚本/gen_ark.py` · `脚本/make_prompts.py` · `脚本/check_assets.py` ·《素材生产手册.md》*