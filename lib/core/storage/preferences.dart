// 哐当哐当 · 用户偏好模型
//
// ⚠️ 纯 Dart，**不依赖 Flutter / SharedPreferences**——
//    这样偏好逻辑可完整单测，持久化实现可替换
//    （SharedPreferences / SQLite / 云同步）而不影响上层。
//
// 参照《技术规格说明书》："core/storage —— 解锁状态、用户偏好"。

import '../engine/journey_engine.dart';

/// 素材质量档位
///
/// 对应引擎的 [RenderQuality]，但**独立定义**——
/// 存储层不应依赖引擎的运行时枚举（引擎可能被重构）。
enum MaterialQuality {
  /// 省电：关闭近景层，30fps
  saver,

  /// 标准：完整 4 层
  standard,

  /// 高清：完整 4 层 + 提高解码缩放（预留）
  high;

  static MaterialQuality fromName(String? s) => switch (s) {
        'saver' => MaterialQuality.saver,
        'high' => MaterialQuality.high,
        _ => MaterialQuality.standard,
      };

  String get name {
    switch (this) {
      case MaterialQuality.saver:
        return 'saver';
      case MaterialQuality.standard:
        return 'standard';
      case MaterialQuality.high:
        return 'high';
    }
  }

  /// 对应引擎画质档位
  RenderQuality toRenderQuality() =>
      this == MaterialQuality.saver
          ? RenderQuality.reduced
          : RenderQuality.full;

  String get label => switch (this) {
        MaterialQuality.saver => '省电',
        MaterialQuality.standard => '标准',
        MaterialQuality.high => '高清',
      };

  String get description => switch (this) {
        MaterialQuality.saver => '关闭近景层并降低帧率，延长续航',
        MaterialQuality.standard => '完整四层视差，默认',
        MaterialQuality.high => '完整四层并提高素材解码精度',
      };
}

/// 播放记忆
///
/// ⚠️ 为什么这是**最值钱**的一类：用户可能一天只看一次，
///    每次都从 cp01 重看 8 分钟体验很差。
class PlaybackMemory {
  /// 上次线路 ID
  final String? journeyId;

  /// 上次路段 ID
  final String? segmentId;

  /// 上次路段内的位置（秒）
  final double elapsedSeconds;

  /// 累计观看过的路段 ID（发现记录的基础）
  final Set<String> watchedSegments;

  /// 累计播放时长（秒）——用于"你已看过 X 小时风景"
  final double totalWatchSeconds;

  const PlaybackMemory({
    this.journeyId,
    this.segmentId,
    this.elapsedSeconds = 0,
    this.watchedSegments = const {},
    this.totalWatchSeconds = 0,
  });

  static const empty = PlaybackMemory();

  bool get hasProgress => segmentId != null && elapsedSeconds > 5;

  /// 进度比例 0~1（用于列表页显示进度条）
  double progressFor(String segmentId, double segmentSeconds) {
    if (this.segmentId != segmentId || segmentSeconds <= 0) return 0;
    return (elapsedSeconds / segmentSeconds).clamp(0.0, 1.0);
  }

  /// 当前进度比例 0~1
  ///
  /// ⚠️ [progressFor] 需要路段总时长，而 UI 层往往拿不到（记忆里只存了 ID）。
  /// 故提供一个"乐观估算"版本：按**典型路段 8 分钟**折算。
  /// 展示用途足够——进度条只需大致比例。
  double get progressFraction =>
      (elapsedSeconds / _typicalSegmentSeconds).clamp(0.0, 1.0);

  /// 指定线路是否有进度（列表页给每条线路显示进度条）
  bool hasProgressFor(String journeyId) =>
      journeyId == this.journeyId && hasProgress;

  /// 指定线路的进度比例 0~1（列表页进度条）
  double progressForSegment(String journeyId) =>
      journeyId == this.journeyId ? progressFraction : 0;

  /// 典型路段时长（秒）——用于无路段上下文时的进度估算
  static const double _typicalSegmentSeconds = 8 * 60;

  PlaybackMemory copyWith({
    String? journeyId,
    String? segmentId,
    double? elapsedSeconds,
    Set<String>? watchedSegments,
    double? totalWatchSeconds,
    bool clearJourney = false,
    bool clearSegment = false,
  }) =>
      PlaybackMemory(
        journeyId: clearJourney ? null : (journeyId ?? this.journeyId),
        segmentId: clearSegment ? null : (segmentId ?? this.segmentId),
        elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
        watchedSegments: watchedSegments ?? this.watchedSegments,
        totalWatchSeconds: totalWatchSeconds ?? this.totalWatchSeconds,
      );

  /// 累计观看时长的人类可读表述
  String get totalWatchLabel {
    final h = totalWatchSeconds / 3600;
    if (h >= 1) return '${h.toStringAsFixed(1)} 小时';
    final m = totalWatchSeconds / 60;
    if (m >= 1) return '${m.round()} 分钟';
    return '${totalWatchSeconds.round()} 秒';
  }

  @override
  String toString() =>
      'PlaybackMemory($journeyId/$segmentId @${elapsedSeconds.round()}s, '
      '已看 ${watchedSegments.length} 段, 共 $totalWatchLabel)';
}

/// 解锁状态
///
/// ⚠️ **本地只作缓存**，真实凭据必须以 RevenueCat entitlement 为准。
///    本地数据丢失/被篡改时，应重新拉取服务端校验，而非直接信任。
class UnlockState {
  /// 已解锁的线路 ID
  final Set<String> unlockedJourneys;

  /// 是否已全解锁
  final bool allUnlocked;

  /// 上次成功向 RevenueCat 校验的时间戳（epoch 秒）
  final DateTime? lastVerifiedAt;

  const UnlockState({
    this.unlockedJourneys = const {},
    this.allUnlocked = false,
    this.lastVerifiedAt,
  });

  static const none = UnlockState();

  bool isUnlocked(String journeyId) => allUnlocked || unlockedJourneys.contains(journeyId);

  /// 校验是否过期（超过 7 天应重新拉取）
  bool get needsRevalidation {
    if (lastVerifiedAt == null) return true;
    return DateTime.now().difference(lastVerifiedAt!).inDays >= 7;
  }

  UnlockState copyWith({
    Set<String>? unlockedJourneys,
    bool? allUnlocked,
    DateTime? lastVerifiedAt,
  }) =>
      UnlockState(
        unlockedJourneys: unlockedJourneys ?? this.unlockedJourneys,
        allUnlocked: allUnlocked ?? this.allUnlocked,
        lastVerifiedAt: lastVerifiedAt ?? this.lastVerifiedAt,
      );

  /// 校验一致性——本地数据不可信时的自检
  ///
  /// ⚠️ **空状态是合法的**（新用户未购买任何内容），不判为异常。
  ///
  /// 真正需要防的是「解锁了不存在的线路」——通常源于：
  ///   · 线路改版后被移除，但解锁记录还在
  ///   · 本地被篡改
  ///   · 写盘中断导致的部分写入
  List<String> validate(Set<String>? knownJourneyIds) {
    final issues = <String>[];
    if (knownJourneyIds == null) return issues;

    for (final id in unlockedJourneys) {
      if (!knownJourneyIds.contains(id)) {
        issues.add('解锁记录指向不存在的线路：$id');
      }
    }
    return issues;
  }
}

/// 完整用户偏好
class UserPreferences {
  final MaterialQuality quality;

  /// 是否强制开启省电模式（用户主动锁定，不随系统）
  final bool forceSaver;

  /// 是否启用旅途事件（隧道/进站/会车）
  final bool eventsEnabled;

  /// 是否启用天气效果
  final bool weatherEnabled;

  /// 记住上次播放进度
  final bool rememberProgress;

  /// 上次使用的速度倍率
  final double lastSpeed;

  final PlaybackMemory memory;

  const UserPreferences({
    this.quality = MaterialQuality.standard,
    this.forceSaver = false,
    this.eventsEnabled = true,
    this.weatherEnabled = true,
    this.rememberProgress = true,
    this.lastSpeed = 1.0,
    this.memory = PlaybackMemory.empty,
  });

  static const defaults = UserPreferences();

  /// 是否应进入省电模式
  bool get saverActive =>
      forceSaver || quality == MaterialQuality.saver;

  UserPreferences copyWith({
    MaterialQuality? quality,
    bool? forceSaver,
    bool? eventsEnabled,
    bool? weatherEnabled,
    bool? rememberProgress,
    double? lastSpeed,
    PlaybackMemory? memory,
  }) =>
      UserPreferences(
        quality: quality ?? this.quality,
        forceSaver: forceSaver ?? this.forceSaver,
        eventsEnabled: eventsEnabled ?? this.eventsEnabled,
        weatherEnabled: weatherEnabled ?? this.weatherEnabled,
        rememberProgress: rememberProgress ?? this.rememberProgress,
        lastSpeed: lastSpeed ?? this.lastSpeed,
        memory: memory ?? this.memory,
      );
}