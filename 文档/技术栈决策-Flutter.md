# 技术栈决策：改用 Flutter

> 决策日期：2026-10-10 · 取代原SwiftUI + iOS 17方案 · 状态：已采纳

---

## 一、决策摘要

原方案为 SwiftUI + iOS 17 专属，现改为 **Flutter 3.x + Dart**。

**核心判断：适配成本低，收益明确。** 本项目的主体是"4 层图片横向滚动"，这属于 Flutter 的优势区间；而素材是静态图片而非视频，渲染方式与框架无关，不需要推倒重来。

| 层面 | 适配度 | 说明 |
|---|---|---|
| 4 层视差渲染 | ★★★★★ | Flutter 的强项，比 SwiftUI 更可控 |
| 素材管理管线 | ★★★★★ | 完全不受影响（Python 侧） |
| 后台播放 | ★★★★☆ | 需原生桥接，比纯 Flutter 多一层 |
| 动态壁纸 | ★★☆☆☆ | **无法用 Flutter 实现，最终仍需 Swift** |
| 内购（StoreKit） | ★★★★☆ | 有成熟插件 |
| 包体控制 | ★★★☆☆ | Flutter 引擎额外增加约 8~15MB |

---

## 二、收益分析

### 2.1 直接收益

**1. 跨平台能力（最主要价值）**
一个代码基同时覆盖 iOS 与 Android。若后续上Android，4 层视差的实现成本为零。

**2. 渲染一致性**
Flutter 用 Impeller/Skia 自绘，不受系统版本与设备差异影响。SwiftUI 方案中`drawingGroup()` 的栅格化时机、`TimelineView` 行为在不同系统版本上偶有差异，Flutter 无此问题。

**3. 动画控制更精确**
4 层视差需要每帧精确控制位移。Flutter 的 `Ticker` + `CustomPainter` 组合比 SwiftUI 的隐式动画更适合做"逐帧驱动 + 自定义插值"，调参反馈更直接。

**4. 开发工具链**
`flutter run --profile` 可实时查看帧耗时曲线，热重载调参比 Xcode 更快。对"反复调视差系数"这个核心工作有实际意义。

### 2.2 需要接受的代价

**1. 包体增加 8~15MB**
Flutter 引擎（libflutter.so + Flutter.framework）需随包发布。可通过拆分 ABI（仅 arm64）和 App Bundle 缓解，但无法消除。原文案估算的 70MB 上限需上调至约 **85MB**。

**2. 动态壁纸必须写Swift**
这是**最需要提前认知的一点**。iOS 动态壁纸系统只接受 `.heic` 静态图或 `.mov` 视频，Flutter 无法直接写入系统壁纸库。方案：

```
Flutter App（主 App，4层视差播放）
    ↓ 导出
Swift 原生模块（AVFoundation 导出 HEVC 循环视频）
    ↓ 产出
.mov 文件 → 用户添加到壁纸库
```

工作量：约 3~5 天 Swift + AVFoundation 经验。这是 Flutter 方案无法绕开的成本。

**3. 后台播放需原生桥接**
静音音频轨 + `AVAUDiosession` 配置需通过 MethodChannel 调用原生 API。比 SwiftUI 方案多一层桥接成本，但不复杂。

---

## 三、技术栈调整

### 3.1 替换项

| 层 | 原方案 | 新方案 |
|---|---|---|
| 框架 | SwiftUI | Flutter 3.x |
| 语言 | Swift | Dart |
| 最低版本 | iOS 17.0 | iOS 13.0（Flutter 最低支持） |
| 动画驱动 | `TimelineView(.animation)` | `Ticker` + `AnimationController` |
| 渲染 | SwiftUI `Image` + `offset` | `CustomPainter` + `Transform.translate` |
| 状态管理 | `@Observable` | `ChangeNotifier` / `Riverpod` |
| 数据 | JSON + Bundle | JSON + `rootBundle` |

**最低版本从 iOS 17 降到 13 是意外收益**：原本 iOS 17 会放弃约 8% 用户，降到 iOS 13 后覆盖率达99% 以上。

### 3. 保留项

| 层 | 方案 | 说明 |
|---|---|---|
| 素材管线 | Python + Pillow/Numpy | 完全不受影响 |
| 素材检测 | `脚本/check_assets.py` | 完全不受影响 |
| 动态壁纸导出 | Swift + AVFoundation | 仍需原生 |
| 后台音频 | Swift + AVAudioSession | 通过 MethodChannel 调用 |
| 内购 | `purchases_flutter` 或 `in_app_purchase` | 成熟插件 |
| 数据格式 | JSON 线路清单 | 不变 |

### 3.3 推荐依赖

```yaml
dependencies:
  flutter:
    sdk: flutter
  # 状态管理
  flutter_riverpod: ^2.5.1        # 编译期安全的 DI + 状态
  # 内购
  purchases_flutter: ^8.1.0      # RevenueCat，跨平台且简化 StoreKit 审核
  # 本地持久化
  shared_preferences: ^2.3.0
  path_provider: ^2.1.0          # 壁纸视频等大文件存储
  # 性能
  flutter_cache_manager: ^3.3.0   # 图片缓存管理，替代 Flutter 自带的 GlobalKey 方案

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^4.0.0
```

> **关于内购**：若选择 RevenueCat（`purchases_flutter`），可大幅简化 StoreKit 2 的复杂度，且其免费额度足以覆盖 MVP 阶段。但需注意这会引入第三方 SDK 依赖与约 1~2% 的收入抽成（免费额度内为 0）。若倾向零依赖，可直接用 `in_app_purchase`。

---

## 四、核心架构调整

### 4.1 图层渲染模型

原SwiftUI 方案依赖系统 `Image` 的纹理缓存。Flutter 方案改为**显式预加载 + 自定义绘制**：

```dart
class ParallaxLayer extends StatefulWidget {
  final List<String> imagePaths;   // 横向连续素材序列
  final double parallaxFactor;
  final Alignment alignment;
  // ...
}

class _ParallaxLayerState extends State<ParallaxLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(days: 1),  // 长周期，靠手动 offset 驱动
    )..repeat();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final elapsed = _controller.value * widget.elapsedSeconds;
        return Transform.translate(
          offset: Offset(-elapsed * widget.parallaxFactor, 0),
          child: child,
        );
      },
      child: _LayerImageStrip(paths: widget.imagePaths),
    );
  }
}
```

### 4.2 单 Ticker 驱动全部图层（关键优化）

不要给每个图层各开一个 `AnimationController`——4 个独立 Ticker 会产生同步开销。正确做法是**一个 Ticker 驱动引擎，引擎计算所有图层位移**：

```dart
class JourneyEngine extends ChangeNotifier with TickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _elapsed = Duration.zero;
  double globalSpeed = 1.0;

  double offsetFor(ParallaxLayerSpec layer) {
    final px = _elapsed.inMicroseconds / 1e6 * layer.baseSpeed * globalSpeed;
    return px % layer.loopWidth;
  }

  @override
  void notifyListeners() { /* 通知各图层重绘 */ }
}
```

这样 4 层共享同一时间基准，**不存在层间相位漂移**——这是 SwiftUI 方案里需要额外处理的问题。

### 4.3 内存管理

Flutter 的图片解码由 Skia/Impeller 管理，需显式控制解码尺寸：

```dart
// 按视差系数反比分配解码分辨率（与素材反向分辨率原则一致）
Image.asset(
  path,
  cacheWidth: (screenWidth * layer.decodeScale).round(),
  cacheHeight: (screenHeight * layer.decodeScale).round(),
  fit: BoxFit.cover,
)
```

**这是 Flutter 方案的一个额外优势**：`cacheWidth` 可以在解码阶段就降采样，比 SwiftUI 方案先解码再缩放更省内存和功耗。

### 4.4 后台播放桥接

```dart
// Dart 侧
class BackgroundAudioBridge {
  static const _channel = MethodChannel('railview/background_audio');

  static Future<void> startSilentTrack() async {
    await _channel.invokeMethod('startSilentTrack');
  }

  static Future<void> stop() async {
    await _channel.invokeMethod('stop');
  }
}
```

```swift
// iOS 侧（Swift）
@objc class BackgroundAudioPlugin: NSObject {
  @objc func startSilentTrack(_ call: FlutterMethodCall) {
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .default)
    try? session.setActive(true)
    // 播放静音音频轨，维持后台存活
  }
}
```

需在 `Info.plist` 声明 `UIBackgroundModes: [audio]`。

---

## 五、对排期的影响

| 项目 | 原估 | 新估 | 变化 |
|---|---|---|---|
| W1 原型 | 3 天 | 3 天 | 不变 |
| W2 素材管线 | 5 天 | 5 天 | 不变（Python 侧） |
| W3 核心引擎 | 5 天 | 4 天 | Flutter 渲染更直接，略减 |
| W4 播放器 UI | 5 天 | 5 天 | 不变 |
| W5 内购+后台+壁纸 | 5 天 | **8 天** | **+3 天**：原生桥接 + Swift 壁纸导出 |
| W6 联调优化提审 | 5 天 | 5 天 | 不变 |
| **合计** | **28 天** | **30 天** | **+2 天** |

**风险变化**：
- 动态壁纸从"可选功能"变为"需原生开发"——**建议将其从 MVP 移至 v1.1**，可省3 天并降低MVP 风险
- 多平台维护成本上升（若上 Android，需额外适配测试）

---

## 六、建议调整范围

基于 Flutter 方案的成本特性，建议明确划定 MVP 边界：

| 功能 | 版本 | 理由 |
|---|---|---|
| 4 层视差播放 | **MVP** | 核心，不可裁剪 |
| 线路列表 | **MVP** | 核心 |
| 路段过渡 | **MVP** | 核心 |
| 速度调节 | **MVP** | 简单，纯 Dart |
| 内购 | **MVP** | 有成熟插件 |
| 后台播放 | **MVP** | 桥接成本低（约 1 天） |
| 无障碍降级 | **MVP** | 审核相关 |
| **动态壁纸** | **移至 v1.1** | **需写 Swift，约 3~5 天，建议不上 MVP** |
| 夜间模式 | v1.1 | |
| 随机漫游 | v1.2 | |

**这样 MVP 回到 27 天，且首版交付物完全由 Flutter 承担**，Swift 需求延后到验证出付费意愿之后再投入。

---

## 七、待确认问题

1. **是否接受动画像延后？** 若坚持放进 MVP，需额外 3~5 天 Swift 开发
2. **是否需要 Android 版本？** 若需要，动态壁纸需再评估 Android 的 Live Wallpaper 实现（成本更低，Flutter 支持更好）
3. **内购是否引入 RevenueCat？** 简化开发但引入第三方依赖与潜在抽成
4. **是否需要重写 Prototype？** 现有 Swift 原型需转为 Dart，建议保留 Swift 版作为运动学参考

---

*决策于 2026-10-10 采纳。文档 v2.0。*