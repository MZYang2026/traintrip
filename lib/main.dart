// 哐当哐当 TrainView
// 在行驶列车的车窗里，看变换的风景。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui' show PlatformDispatcher;

import 'features/journey_list/journey_list_screen.dart';
import 'features/player/player_screen.dart';
import 'features/settings/settings_screen.dart';
import 'platform/purchase/revenuecat_service.dart';
import 'core/i18n.dart';
import 'core/journey/journey.dart';
import 'core/purchase/purchase_controller.dart';
import 'core/purchase/purchase_service.dart';
import 'core/storage/preferences_controller.dart';
import 'ui/a11y.dart';
import 'ui/theme/app_theme.dart';

/// 调试用：编译时传入 AUTO_PLAY，直接跳过列表进入播放页
///
/// ```bash
/// flutter run --dart-define=AUTO_PLAY=true
/// ```
const bool _autoPlay = bool.fromEnvironment('AUTO_PLAY');

/// 调试用：直接进入设置页
const bool _openSettings = bool.fromEnvironment('OPEN_SETTINGS');

/// 调试用：从指定路段开始播放（如 cp03），用于验证各段素材与跨段恢复
const String _startSeg = String.fromEnvironment('START_SEG');

/// 调试用：注入模拟播放进度，用于验证「继续观看」卡片
const int _fakeProgressSec = int.fromEnvironment('FAKE_PROGRESS_SEC');

/// 调试用：直接进入设置页


/// 全局付费服务
///
/// ⚠️ 没有配置 API Key 时回退到 [NoopPurchaseService]——
///    付费功能不可用，但 App 照常能看免费内容。
final PurchaseService purchaseService =
    RevenueCatPurchaseService.fromEnvironment() ?? NoopPurchaseService();

/// 全局偏好控制器（单例）
///
/// 用单例而非逐级注入：本项目的层级不深，
/// 单例能避免为传递一个控制器而污染所有构造函数签名。
final PreferencesController prefsController = PreferencesController.shared();

/// 调试用：启动后直接打开购买页
///
/// 用于验证付费 UI（模拟器上无法完成真实购买，
/// 但界面状态、降级表现可以看）。
/// 正式构建时为 false，**不会被执行**。
const bool _openPaywallOnStart = bool.fromEnvironment('OPEN_PAYWALL');

/// 全局付费控制器
///
/// ⚠️ 与 [purchaseService] 分离：服务是无状态的 SDK 适配，
///    控制器持有 UI 需要的状态（商品列表、忙碌标记）。
final PurchaseController purchaseController = PurchaseController(
  service: purchaseService,
  prefs: prefsController,
);

/// 包内已知线路清单（须与首页 `_demoJourneys` 保持一致）
const _knownJourneyFiles = ['chengdu-lhasa.json', 'xiamen-shenzhen.json'];

/// 按播放记忆加载默认线路
///
/// 多线路后，启动/调试入口不再硬编码某一条，
/// 而是优先加载 `memory.journeyId` 对应的线路；
/// 记忆失效（线路下架）时回退第一条。
Future<Journey> loadDefaultJourney() async {
  final memoryId = prefsController.prefs.memory.journeyId;
  Journey? first;
  for (final f in _knownJourneyFiles) {
    try {
      final j = await Journey.load(f);
      first ??= j;
      if (j.id == memoryId) return j;
    } catch (e) {
      debugPrint('⚠️ 线路加载失败 $f：$e');
    }
  }
  if (first != null) return first;
  throw StateError('未找到任何可用线路');
}



Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 语言在启动时按系统 locale 解析一次
  //（iOS「按 App 设置语言」会重启进程，运行中无需监听变化）
  S.initFromLanguageCode(
      PlatformDispatcher.instance.locale.languageCode);

  // 播放页强制横屏：车窗是 16:9 宽幅，竖屏会破坏构图
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));

  runApp(const TrainViewApp());
}

class TrainViewApp extends StatefulWidget {
  const TrainViewApp({super.key});

  @override
  State<TrainViewApp> createState() => _TrainViewAppState();
}

class _TrainViewAppState extends State<TrainViewApp>
    with WidgetsBindingObserver {
  final A11yConfig _a11y = A11yConfig();
  bool _prefsReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 系统低电量模式变化（iOS Low Power Mode）→ 原生推送后写入 A11yConfig
    PlatformBridge.observeLowPowerMode(_a11y.setLowPowerMode);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 读取系统无障碍设置（含需原生桥接的「减弱透明度」）
      final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      _a11y.refresh(reduceMotion: reduceMotion);

      // ⚠️ 偏好载入失败不得阻塞启动——controller 内部已 try/catch，
      //    此处即使异常也继续进入 App（Storage 层的降级保证）
      prefsController.load().then((_) async {
        // ⚠️ 付费权益同步——本地只作缓存，真实凭据以服务端为准。
        //    失败不阻塞启动（已在 resolver 内部降级）。
        await prefsController.syncUnlocksFromService(purchaseService);

        // ⚠️ 仅调试：注入模拟进度以验证「继续观看」卡片
        if (_fakeProgressSec > 0) {
          prefsController.debugSeedProgress(
            journeyId: 'chengdu-lhasa',
            segmentId: 'cp01',
            elapsedSeconds: _fakeProgressSec.toDouble(),
          );
        }
        if (mounted) setState(() => _prefsReady = true);
      }).catchError((e) {
        debugPrint('⚠️ 偏好载入异常（继续启动）：$e');
        if (mounted) setState(() => _prefsReady = true);
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _a11y.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return A11yScope(
      config: _a11y,
      child: MaterialApp(
        title: S.brand,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        // 偏好未就绪时显示短暂占位，避免用默认值渲染后再跳变
        home: _prefsReady
            ? (_openSettings
                ? const _SettingsGate()
                : _autoPlay
                    ? const _AutoPlayGate()
                    : JourneyListScreen(
                        openPaywallOnStart: _openPaywallOnStart,
                      ))
            : const _BootSplash(),
      ),
    );
  }
}

/// 启动占位（偏好载入期间的极短过渡）
class _BootSplash extends StatelessWidget {
  const _BootSplash();

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: Colors.black,
        body: SizedBox.shrink(),
      );
}

/// 直达设置页（仅调试）：先加载线路，便于验证可读副标题与统计口径
class _SettingsGate extends StatefulWidget {
  const _SettingsGate();

  @override
  State<_SettingsGate> createState() => _SettingsGateState();
}

class _SettingsGateState extends State<_SettingsGate> {
  late final Future<Journey> _journey;

  @override
  void initState() {
    super.initState();
    _journey = loadDefaultJourney();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Journey>(
      future: _journey,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(
            backgroundColor: Colors.black,
            body: SizedBox.shrink(),
          );
        }
        return SettingsScreen(
          controller: prefsController,
          purchaseController: purchaseController,
          journey: snap.data,
        );
      },
    );
  }
}

/// 直达播放页（仅调试）
class _AutoPlayGate extends StatefulWidget {
  const _AutoPlayGate();

  @override
  State<_AutoPlayGate> createState() => _AutoPlayGateState();
}

class _AutoPlayGateState extends State<_AutoPlayGate> {
  late final Future<Journey> _journey;

  @override
  void initState() {
    super.initState();
    _journey = loadDefaultJourney();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Journey>(
      future: _journey,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return PlayerScreen(
          journey: snap.data!,
          startSegmentId: _startSeg.isEmpty ? null : _startSeg,
        );
      },
    );
  }
}