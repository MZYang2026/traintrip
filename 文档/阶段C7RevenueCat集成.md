# 阶段 C7 · RevenueCat 集成（2026-10-22）

> 付费服务从"只有本地缓存骨架"变成**可用的完整链路**。
> `flutter analyze` 零问题，**137 项单测全通过**（新增 18 项），
> iOS 构建通过（RevenueCat SDK 已链接）。

---

## 一、架构：core 不碰任何插件

```
lib/core/purchase/purchase_service.dart      ← 纯 Dart 抽象（可单测）
lib/core/purchase/unlock_resolver.dart       ← 纯 Dart 解析（可单测）
lib/platform/purchase/revenuecat_service.dart ← 唯一依赖 purchases_flutter 的地方
```

**为什么这样分**：`purchases_flutter` 依赖原生 SDK，core 层一旦依赖它，
整个 core 就无法单测（本项目 137 项测试里有 137 项依赖 core 可测）。

好处：
- 换付费 SDK 只改 platform 层一个文件
- 解锁逻辑（最易出错的部分）100% 可测
- 没配 API key 时自动降级，App 照常能看免费内容

---

## 二、三条不可违背的规则

### 规则 1：用 entitlement 判断，不用 product ID

```dart
// ❌ 错误：product ID 是商店商品编号
if (info.allPurchasedProductIdentifiers.contains('lifetime_cd_lhasa')) ...

// ✅ 正确：entitlement 才是"用户拥有什么权限"
return info.entitlements.active.keys.toSet();
```

用 product ID 判断会在**订阅过期、退款、跨平台**时判错。
entitlement 是服务端定义的权限，语义稳定。

### 规则 2：服务不可用时保留本地缓存，**不清空**

```dart
// 服务不可用 → 用缓存，不清空
final resolution = await UnlockResolver.refresh(service, cached: _unlocks);
if (resolution.fromServer) {
  _unlocks = resolution.state;   // 只有拿到服务端数据才覆盖
}
```

否则网络抖动会让**已付费用户突然看到"未解锁"**——这是最伤付费体验的 bug。

### 规则 3：超过 7 天必须重新校验

```dart
static bool needsRevalidation(UnlockState state) {
  if (state.lastVerifiedAt == null) return true;
  return DateTime.now().difference(state.lastVerifiedAt!).inDays >= 7;
}
```

否则用户退款/订阅过期后仍能永久使用。

---

## 三、entitlement 命名约定

| entitlement ID | 含义 |
|---|---|
| `all_journeys` | 全解锁（买断所有线路包）|
| `journey_cd-lhasa` | 解锁"成都 → 拉萨"单条线路 |

⚠️ **必须与 RevenueCat 后台配置的名字完全一致**，两处要同步改。
命名规则集中在 `Entitlements` 类里，不散落在各处。

---

## 四、解决了 CocoaPods 装不上的问题

### 问题现象

```
CDN: trunk URL couldn't be downloaded:
https://cdn.jsdelivr.net/cocoa/Specs/9/a/d/PurchasesHybridCommon/17.46.1/...
Response: SSL connect error
```

**所有** CocoaPods CDN（jsdelivr / cdn.cocoapods.org / 华为 / 腾讯镜像）
在本机网络下都拿不到内容。Ruby 的 SSL 握手被中断：
`OpenSSL::SSL::SSLError: unexpected eof while reading`。

（curl 能连通是因为系统代理，Ruby 走的不是同一条路。）

### 排查发现

本机 CocoaPods 缓存里**已经有**这两个 Pod：

```
~/Library/Caches/CocoaPods/Pods/Release/PurchasesHybridCommon/14.3.0-7f094/
~/Library/Caches/CocoaPods/Pods/Release/RevenueCat/5.32.0-7e1d0/
```

而且 `purchases_flutter 8.11.0` 的 podspec 要求的正是
`PurchasesHybridCommon', '14.3.0'`（**精确版本**），完全对得上。

问题只在于：缓存里**缺 podspec 文件**（CocoaPods 缓存只存源码），
所以 CocoaPods 判定副本不完整，仍去 CDN 拉取版本列表。

### 解决方案（两处）

**1. 从 Specs 缓存补 podspec 到 Pod 缓存**

```bash
cp ~/.cocoapods/repos/trunk/Specs/9/a/d/PurchasesHybridCommon/14.3.0/PurchasesHybridCommon.podspec.json \
   ~/Library/Caches/CocoaPods/Pods/Release/PurchasesHybridCommon/14.3.0-7f094/
```

**2. Podfile 加本地兜底（网络正常时自动回退 CDN）**

```ruby
def local_revenuecat_pods
  cache = File.expand_path('~/Library/Caches/CocoaPods/Pods/Release')
  # 在缓存里找 "Name/VERSION-HASH" 目录，且**必须有 podspec**
  ...
end

REVENUECAT_LOCAL = local_revenuecat_pods
if REVENUECAT_LOCAL.empty?
  puts '[Podfile] 未找到本地 RevenueCat Pod 缓存，走标准 CDN'
else
  puts "[Podfile] 使用本地 RevenueCat Pod：..."
end
```

> ⚠️ Ruby 陷阱：嵌套 `def` **不捕获外层局部变量**，
> `cache` 必须作为**参数**传入，否则报 `undefined local variable`。
> 另一个坑：只有 podspec 才算"完整副本"——
> 目录里有源码但没 podspec，CocoaPods 仍会去下载。

结果：

```
Installing PurchasesHybridCommon (14.3.0)
Installing RevenueCat (5.32.0)
Installing purchases_flutter (8.11.0)
Pod installation complete! 5 dependencies
```

---

## 五、RevenueCat 后台配置步骤（需你操作）

> 账号：`mingzheyang@hotmail.com`
> 以下步骤必须在 RevenueCat 后台 + App Store Connect 完成，我无法代做。

### 5.1 RevenueCat 后台

1. 登录 [app.revenuecat.com](https://app.revenuecat.com)
2. **Projects → New Project**
   - Name: `哐当哐当`
   - App Store Connect App：先在 ASC 建好 App 再选
3. 进入项目 → **API Keys** → 复制 **Public SDK Key**（形如 `appl_xxx`）
   - ⚠️ 是 **Public** 的那个（`appl_` 开头），**不是** Secret（`secret_` 开头）
4. **Products** → 新建
   - iOS → 非消耗型（Non-Consumable）
   - Product ID 建议：`lifetime_cd_lhasa`
5. **Entitlements** → 新建两个
   - `all_journeys`（全解锁）
   - `journey_cd-lhasa`（成都→拉萨）
   - ⚠️ **名字必须与代码里的完全一致**
6. 把 `journey_cd-lhasa` 这个 entitlement **挂到** 产品上
   （Entitlement → Attach to products）
7. **Offerings** → 新建 offering（如 `default`）
   - 把产品加进去

### 5.2 App Store Connect

1. 我的 App → **App 内购买项目** → 新建
2. 参考 ID 填 `lifetime_cd_lhasa`
3. 类型选**非消耗型**
4. 上传 1024×1024 的商品图
5. 定价与可用地区

### 5.3 填入代码

```bash
flutter run --dart-define=REVENUECAT_API_KEY=appl_你的公钥
```

或写进 `ios/Flutter/Generated.xcconfig`（**不要提交到仓库**）：

```bash
# flutter build ios --dart-define=REVENUECAT_API_KEY=appl_xxx
```

未配置时的行为：自动回退 `NoopPurchaseService`，
付费入口显示"当前版本未启用内购"，**App 照常可用**。

---

## 六、还没做的部分

| 项 | 说明 |
|---|---|
| **购买 UI（paywall）** | `features/paywall` 还不存在。需展示 offering、触发购买、处理结果 |
| **购买入口** | 目前线路卡没有锁图标/购买按钮 |
| **恢复购买入口** | `restore()` 已实现但无 UI 入口（应放在设置页）|
| **真实购买测试** | RevenueCat 无法在模拟器完成购买，必须真机 + Sandbox 账号 |

### 建议的后续顺序

1. 先做**设置页的"恢复购买"**（改动最小，且解决用户换设备的刚需）
2. 再做**paywall 页面** + 线路卡上的锁标记
3. 真机测试购买流程

---

## 七、交付物

| 文件 | 行数 | 说明 |
|---|---|---|
| `lib/core/purchase/purchase_service.dart` | 141 | 抽象接口 + 降级实现 |
| `lib/core/purchase/unlock_resolver.dart` | 150 | entitlement → 解锁状态 |
| `lib/platform/purchase/revenuecat_service.dart` | 213 | RevenueCat 适配 |
| `test/purchase_test.dart` | 213 | 18 项测试 |
| `ios/Podfile` | +45 | 本地缓存兜底 |
| `lib/core/storage/preferences_controller.dart` | +30 | `syncUnlocksFromService` |
| `lib/main.dart` | +12 | 启动时同步权益 |