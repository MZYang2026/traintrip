# 阶段 C8 · 付费 UI 与解锁闭环（2026-10-22）

> 付费链路从"只有服务层"变成**用户可见可用**：
> paywall 页面 + 锁标记 + 恢复购买 + 付费状态诊断。
>
> `flutter analyze` 零问题，**148 项单测全通过**（新增 11 项）。

---

## 一、⚠️ 重要：你的 API Key 不被识别

用你提供的 `test_BZdegJLUjAYIolhXpnxbyIFvtEm` 实测，RevenueCat 原生层报：

```
ERROR: 😿‼️ The specified API Key is not recognized.
Ensure that you are using the public app-specific API key,
which should look like 'appl_1a2b3c4d5e6f7h'.
```

**原因**：`test_` 开头的 key 是 RevenueCat 的 **Test API Key**，
只用于配合 StoreKit 配置文件做自动化测试；
而 SDK 的 `configure()` 期望的是 **`appl_` 开头的 Public SDK Key**。

**你需要做的**：RevenueCat 后台 → 项目 → API Keys → 复制
**Public SDK Key**（形如 `appl_xxx`，不是 `secret_` 也不是 `test_`）。

代码侧已完全就绪，填上正确的 key 即可：

```bash
flutter run --dart-define=REVENUECAT_API_KEY=appl_你的公钥
```

---

## 二、本轮最重要的代码改进：把静默失败变成可见

### 问题

RevenueCat SDK 在 key 无效时**只写原生日志，不抛异常**：

```
[com.kuangdang.kuangdang:configure] ERROR: The specified API Key is not recognized.
```

`Purchases.configure()` **正常返回**，`getCustomerInfo()` 也不抛。

后果：代码误判"初始化成功" → 后续每个操作都静默失败 →
用户看到"暂无可购买内容"，开发者也一头雾水。

### 改进一：主动验证 + 错误分类

```dart
await Purchases.configure(configuration);
await Purchases.getCustomerInfo();   // ← 真正验证 key 是否被认可
await Purchases.logIn(appUserId);
```

并把 `PlatformException` 翻译成可读中文：

| RevenueCat 错误码 | 显示 |
|---|---|
| `configurationError` | 付费服务配置有误（API Key 无效或未配置）|
| `networkError` | 网络异常，请稍后重试 |
| `offlineConnectionError` | 当前无网络连接 |

> ⚠️ Dart 插件**没有** delegate 错误回调（只有 `setLogLevel`），
> 所以只能靠"主动调一个会失败的操作"来探测。

### 改进二：设置页的付费状态卡

既然可能静默失败，就把状态**显式展示**给用户：

| 状态 | 圆点 | 文案 |
|---|---|---|
| 未配置 | 灰 | 付费服务未配置 / 构建时未传入 REVENUECAT_API_KEY |
| 连接异常 | 红 | 显示具体错误 |
| 连接中 | 黄 | 正在与服务器同步 |
| 已连接 | 绿 | 当前权益 N 条 |

右侧有刷新按钮——**配好 key 后不用重启 App 即可重试**。

---

## 三、本轮交付

| 文件 | 行数 | 说明 |
|---|---|---|
| `lib/features/paywall/paywall_screen.dart` | 380 | 购买页 |
| `lib/core/purchase/purchase_controller.dart` | 216 | 付费状态机 |
| `lib/features/settings/settings_screen.dart` | +150 | 状态卡 + 恢复购买 |
| `lib/features/journey_list/segment_card.dart` | +45 | 锁标记 |
| `test/purchase_controller_test.dart` | 220 | 11 项测试 |

### paywall 的设计原则：不打断、不促销

氛围类 App 的付费页若做成"限时五折""立即抢购"，会毁掉整个调性。
所以刻意克制：

- ❌ 无倒计时、无花哨动效、无弹窗轰炸
- ✅ 陈述内容 + 一个价格 + 一个按钮
- ✅ 文案："一次购买，永久拥有" / "支持 Apple 家庭共享"

### 免费线路规则

```dart
// 清单里用 "free": true 声明，缺省视为免费
isFree: json['free'] as bool? ?? true,
```

**当前唯一线路「成都 → 拉萨」必须免费**——
否则 App 装上后完全无法使用，没有任何可观赏内容。
新用户没有付费意愿前也要能看。

---

## 四、真机验证

### 锁标记

临时把 `free` 设为 false，5 张段卡全部正确显示：
缩略图压暗 + 锁图标 + "未解锁"文字 ✅

### paywall

`--dart-define=OPEN_PAYWALL=true` 直接打开（新增的调试能力，保留下来方便日后调付费 UI）：

```
完整旅程
成都 → 拉萨
5 个路段 · 51 分钟

  暂无可购买内容          ← key 无效时的降级表现

一次购买，永久拥有
支持 Apple 家庭共享

     恢复购买
```

**降级表现正确**：不崩溃、不空白、不误导——
温和说明无可购买内容，同时保留恢复购买入口。

### 单元测试 148 项全通过

新增 11 项守住：
- 未配置时进入 unavailable 不崩溃
- **购买成功后重新同步权益**（以服务端为准，不能只信本地）
- 购买中不重复触发
- **用户取消不弹提示**（不打扰）
- 缓存有效且非 force 时不拉取 / force 时强制覆盖
- `initialize()` 走 force——用户可能刚在别的设备买了

---

## 五、还没做的

| 项 | 说明 |
|---|---|
| **真实购买流程** | 模拟器无法完成，需真机 + Sandbox 测试账号 |
| StoreKit 配置文件 | 想用 `test_` key 做自动化测试才需要 |
| 试用期 | 后台可配，产品上暂不需要 |
| 家庭共享 | paywall 已写文案，RevenueCat 侧需开启 |

### 后台配置提醒

除了换对 API Key，还需要在 RevenueCat 后台建：
- Products（非消耗型，如 `journey_cd-lhasa`）
- Entitlements（`all_journeys`、`journey_cd-lhasa`）
- 把 entitlement 挂到产品上
- Offerings（把产品加进去）

⚠️ **entitlement 名字必须与代码完全一致**，见 `Entitlements` 类。