// 哐当哐当 · 用户偏好模型
//
// ⚠️ 纯 Dart，**不依赖 Flutter / SharedPreferences**——
//    这样偏好逻辑可完整单测，持久化实现可替换
//    （SharedPreferences / SQLite / 云同步）而不影响上层。
//
// 参照《技术规格说明书》："core/storage —— 解锁状态、用户偏好"。

import 'dart:convert';

import '../engine/journey_engine.dart';
import '../i18n.dart';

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
        MaterialQuality.saver => S.isEn ? 'Saver' : '省电',
        MaterialQuality.standard => S.isEn ? 'Standard' : '标准',
        MaterialQuality.high => S.isEn ? 'High' : '高清',
      };

  String get description => switch (this) {
        MaterialQuality.saver => S.isEn
            ? 'Hides the foreground layer and lowers the frame rate to save battery'
            : '关闭近景层并降低帧率，延长续航',
        MaterialQuality.standard => S.isEn
            ? 'All four parallax layers, default'
            : '完整四层视差，默认',
        MaterialQuality.high => S.isEn
            ? 'All four layers with higher decoding precision'
            : '完整四层并提高素材解码精度',
      };
}

/// 单个路段的观看状态
enum SegmentWatchStatus {
  /// 未看（没有有效进度）
  unseen,

  /// 观看中（有过进度但尚未看完）
  watching,

  /// 已看完（完播后保持，重看不会退回观看中）
  completed,
}

extension SegmentWatchStatusLabel on SegmentWatchStatus {
  String get label => switch (this) {
        SegmentWatchStatus.unseen => S.unseenBadge,
        SegmentWatchStatus.watching => S.isEn ? 'Watching' : '观看中',
        SegmentWatchStatus.completed => S.seenLabel,
      };
}

/// 单个路段的独立进度
///
/// 与旧版只记「最后停留的一个路段」不同，每个路段各存一份，
/// 换段、重看、看完再回看都不会互相覆盖。
class SegmentProgress {
  /// 段内最后位置（秒）
  final double elapsedSeconds;

  /// 是否已看完（粘性：完成后不会因为重看而降级）
  final bool completed;

  const SegmentProgress({
    this.elapsedSeconds = 0,
    this.completed = false,
  });

  static const empty = SegmentProgress();

  /// 进度比例 0~1；已看完恒为 1
  double progressFraction(double segmentSeconds) {
    if (completed) return 1.0;
    if (segmentSeconds <= 0) return 0.0;
    return (elapsedSeconds / segmentSeconds).clamp(0.0, 1.0);
  }

  SegmentProgress copyWith({
    double? elapsedSeconds,
    bool? completed,
  }) =>
      SegmentProgress(
        elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
        completed: completed ?? this.completed,
      );

  Map<String, Object?> toJson() => {
        'elapsed': elapsedSeconds,
        'completed': completed,
      };

  factory SegmentProgress.fromJson(Object? raw) {
    if (raw is! Map) return const SegmentProgress();
    final rawElapsed = raw['elapsed'];
    final elapsed = rawElapsed is num && rawElapsed.toDouble().isFinite &&
            rawElapsed > 0
        ? rawElapsed.toDouble()
        : 0.0;
    return SegmentProgress(
      elapsedSeconds: elapsed,
      completed: raw['completed'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SegmentProgress &&
      other.elapsedSeconds == elapsedSeconds &&
      other.completed == completed;

  @override
  int get hashCode => Object.hash(elapsedSeconds, completed);

  @override
  String toString() =>
      'SegmentProgress(${elapsedSeconds.toStringAsFixed(1)}s, '
      '${completed ? '已完成' : '未完成'})';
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

  /// 每路段独立进度
  ///
  /// key 为 `journeyId/segmentId`（见 [progressKey]）。
  /// 旧版本没有该字段时，读取阶段会由 [migrateLegacyProgress] 自动迁移。
  final Map<String, SegmentProgress> segmentProgress;

  /// 有效进度阈值：超过 5 秒才算「看过」
  static const double minSegmentProgressSeconds = 5.0;

  /// 完播阈值：达到路段总长的 97% 视为看完（与「继续观看」隐藏阈值一致）
  static const double segmentCompletionRatio = 0.97;

  const PlaybackMemory({
    this.journeyId,
    this.segmentId,
    this.elapsedSeconds = 0,
    this.watchedSegments = const {},
    this.totalWatchSeconds = 0,
    this.segmentProgress = const {},
  });

  static const empty = PlaybackMemory();

  /// 路段进度键
  static String progressKey(String journeyId, String segmentId) =>
      '$journeyId/$segmentId';

  /// 取某路段进度（不存在返回 null）
  SegmentProgress? progressOf(String journeyId, String segmentId) =>
      segmentProgress[progressKey(journeyId, segmentId)];

  /// 某路段观看状态
  SegmentWatchStatus statusFor(String journeyId, String segmentId) {
    final p = progressOf(journeyId, segmentId);
    if (p == null) return SegmentWatchStatus.unseen;
    if (p.completed) return SegmentWatchStatus.completed;
    return SegmentWatchStatus.watching;
  }

  /// 某路段进度比例 0~1（需传入路段总时长）
  double progressFractionFor(
    String journeyId,
    String segmentId,
    double segmentSeconds,
  ) {
    final p = progressOf(journeyId, segmentId);
    if (p == null) return 0.0;
    return p.progressFraction(segmentSeconds);
  }

  /// 某线路已看完的路段数
  int completedCountFor(String journeyId) {
    final prefix = '$journeyId/';
    return segmentProgress.entries
        .where((e) => e.key.startsWith(prefix) && e.value.completed)
        .length;
  }

  /// 序列化每路段进度
  static String encodeProgressMap(Map<String, SegmentProgress> map) =>
      jsonEncode(map.map((k, v) => MapEntry(k, v.toJson())));

  /// 反序列化每路段进度（损坏数据安全降级为空）
  static Map<String, SegmentProgress> decodeProgressMap(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return const {};
      final out = <String, SegmentProgress>{};
      data.forEach((key, value) {
        if (key is String && key.isNotEmpty) {
          out[key] = SegmentProgress.fromJson(value);
        }
      });
      return out;
    } catch (_) {
      return const {};
    }
  }

  /// 旧版本数据迁移
  ///
  /// 旧版只有「最后路段 + 秒数」和「看过路段集合」：
  ///   · 最后路段保留秒数；
  ///   · 其余看过的路段保留「观看中」状态（秒数按 0 处理，不编造进度）；
  ///   · 不推断完播——旧数据没有可靠的路段时长做依据。
  static Map<String, SegmentProgress> migrateLegacyProgress({
    required String? journeyId,
    required String? segmentId,
    required double elapsedSeconds,
    required Set<String> watchedSegments,
  }) {
    final out = <String, SegmentProgress>{};
    if (journeyId == null || journeyId.isEmpty) return out;
    final safeElapsed = elapsedSeconds.isFinite && elapsedSeconds > 0
        ? elapsedSeconds
        : 0.0;

    for (final id in watchedSegments) {
      if (id.isEmpty) continue;
      out[progressKey(journeyId, id)] = SegmentProgress(
        elapsedSeconds: id == segmentId ? safeElapsed : 0,
      );
    }

    if (segmentId != null && segmentId.isNotEmpty) {
      final key = progressKey(journeyId, segmentId);
      if (!out.containsKey(key) && safeElapsed > 0) {
        out[key] = SegmentProgress(elapsedSeconds: safeElapsed);
      }
    }
    return out;
  }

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
    Map<String, SegmentProgress>? segmentProgress,
    bool clearJourney = false,
    bool clearSegment = false,
  }) =>
      PlaybackMemory(
        journeyId: clearJourney ? null : (journeyId ?? this.journeyId),
        segmentId: clearSegment ? null : (segmentId ?? this.segmentId),
        elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
        watchedSegments: watchedSegments ?? this.watchedSegments,
        totalWatchSeconds: totalWatchSeconds ?? this.totalWatchSeconds,
        segmentProgress: segmentProgress ?? this.segmentProgress,
      );

  /// 累计观看时长的人类可读表述
  String get totalWatchLabel {
    final h = totalWatchSeconds / 3600;
    if (h >= 1) return S.hours(h);
    final m = totalWatchSeconds / 60;
    if (m >= 1) return S.minutes(m.round());
    return S.secondsLabel(totalWatchSeconds.round());
  }

  @override
  String toString() =>
      'PlaybackMemory($journeyId/$segmentId @${elapsedSeconds.round()}s, '
      '已看 ${watchedSegments.length} 段, 独立进度 ${segmentProgress.length} 条, '
      '共 $totalWatchLabel)';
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

  /// 是否已经展示过播放页的首次使用提示（「轻点画面显示控制」）
  ///
  /// ⚠️ 只提示一次：用户学会手势后重复出现会干扰沉浸感。
  final bool playerHintSeen;

  final PlaybackMemory memory;

  const UserPreferences({
    this.quality = MaterialQuality.standard,
    this.forceSaver = false,
    this.eventsEnabled = true,
    this.weatherEnabled = true,
    this.rememberProgress = true,
    this.lastSpeed = 1.0,
    this.playerHintSeen = false,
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
    bool? playerHintSeen,
    PlaybackMemory? memory,
  }) =>
      UserPreferences(
        quality: quality ?? this.quality,
        forceSaver: forceSaver ?? this.forceSaver,
        eventsEnabled: eventsEnabled ?? this.eventsEnabled,
        weatherEnabled: weatherEnabled ?? this.weatherEnabled,
        rememberProgress: rememberProgress ?? this.rememberProgress,
        lastSpeed: lastSpeed ?? this.lastSpeed,
        playerHintSeen: playerHintSeen ?? this.playerHintSeen,
        memory: memory ?? this.memory,
      );
}