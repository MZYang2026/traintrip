// 哐当哐当 · 双语字符串表（轻量 i18n）
//
// ⚠️ 设计取舍：不引入 flutter_localizations / intl / .arb——
//    本 App 的文案量级（约 100 条）与双内容源（Dart UI + 线路 JSON）
//    用一张静态表更直接，且 core 层（purchase 消息、时长单位）也能用。
//
// 规则：
//   · 语言在启动时按系统 locale 的 languageCode 解析一次
//     （iOS「按 App 设置语言」会重启进程，运行中无需监听变化）；
//   · 非 en 一律回退中文；
//   · 线路内容（JSON）通过 `nameEn / subtitleEn / titleEn ...`
//     可选字段提供英文，缺省回退中文（见 journey.dart）。
//
// ⚠️ 纯 Dart，不依赖 Flutter——可完整单测。

/// 支持的语言
enum AppLang { zh, en }

class S {
  S._();

  /// 当前语言（默认中文；测试可直接赋值）
  static AppLang lang = AppLang.zh;

  static bool get isEn => lang == AppLang.en;

  /// 按系统 languageCode 解析语言（仅识别 en，其余回退中文）
  static void initFromLanguageCode(String code) {
    lang = code.toLowerCase().startsWith('en') ? AppLang.en : AppLang.zh;
  }

  // ─────────── 品牌 / 通用 ───────────

  static String get brand => isEn ? 'Clack Clack' : '哐当哐当';

  static String get settings => isEn ? 'Settings' : '设置';
  static String get back => isEn ? 'Back' : '返回';
  static String get retry => isEn ? 'Retry' : '重试';
  static String get close => isEn ? 'Close' : '关闭';
  static String get cancel => isEn ? 'Cancel' : '取消';
  static String get confirm => isEn ? 'OK' : '确定';
  static String get segmentsWord => isEn ? 'Segments' : '路段';

  // ─────────── 时长与计数 ───────────

  static String minutes(int n) => isEn ? '$n min' : '$n 分钟';
  static String hours(double h) => isEn ? '${h.toStringAsFixed(1)} h' : '${h.toStringAsFixed(1)} 小时';
  static String secondsLabel(int n) => isEn ? '$n s' : '$n 秒';

  static String tunnels(int n) => isEn ? '$n tunnels' : '$n 隧道';
  static String stations(int n) => isEn ? '$n stations' : '$n 进站';
  static String passings(int n) => isEn ? '$n passings' : '$n 会车';

  static String segmentsAndMinutes(int count, int minutes) => isEn
      ? '$count segments · about $minutes min'
      : '$count 个路段 · 约 $minutes 分钟';

  static String segmentsMinutesTotal(int count, int minutes) => isEn
      ? '$count segments · $minutes min in total'
      : '$count 个路段 · 共 $minutes 分钟';

  static String segmentsMinutes(int count, int minutes) =>
      isEn ? '$count segments · $minutes min' : '$count 个路段 · $minutes 分钟';

  static String approxMinutes(int minutes) =>
      isEn ? 'About $minutes min' : '约 $minutes 分钟';

  // ─────────── 首页 ───────────

  static String completedCount(int done, int total) => isEn
      ? '$done / $total completed'
      : '已看完 $done / $total 段';

  static String get noJourneys =>
      isEn ? 'No journeys loaded' : '未加载到线路';

  static String loadFailed(Object e) =>
      isEn ? 'Failed to load: $e' : '加载失败：$e';

  static String get overallProgress =>
      isEn ? 'Overall progress' : '全程进度';

  static String segmentsDoneOf(int done, int total) => isEn
      ? '$done / $total segments completed'
      : '$done / $total 段已看完';

  static String doneOfSuffix(int total) =>
      isEn ? ' / $total completed' : ' / $total 段已看完';

  static String currentJourneyLabel(String name) => isEn
      ? 'Current journey: $name'
      : '当前线路：$name';

  static String switchToJourney(String name) =>
      isEn ? 'Switch to journey: $name' : '切换到线路：$name';

  static String journeyMetaA11y(String name, int count, int minutes) => isEn
      ? '$name, $count segments, about $minutes minutes'
      : '$name，$count 个路段，约 $minutes 分钟';

  static String segmentA11y(int index, String name, String meta, bool locked) =>
      isEn
          ? 'Segment $index, $name, $meta${locked ? ', locked' : ''}'
          : '第 $index 段，$name，$meta${locked ? '，未解锁' : ''}';

  // ─────────── 状态 ───────────

  static String get unseenBadge => isEn ? 'Unwatched' : '未看';
  static String watchingPct(int pct) =>
      isEn ? 'Watching $pct%' : '观看中 $pct%';
  static String get completedBadge => isEn ? 'Completed' : '已看完';
  static String get lockedBadge => isEn ? 'Locked' : '未解锁';

  static String watchedPct(int pct) =>
      isEn ? 'Watched $pct%' : '已观看 $pct%';
  static String seenPct(int pct) => isEn ? 'Seen $pct%' : '已看 $pct%';
  static String get seenLabel => isEn ? 'Seen' : '已看';

  // ─────────── 主行动卡 ───────────

  static String get startJourney => isEn ? 'Start journey' : '开始旅途';
  static String departFrom(String name) =>
      isEn ? 'Depart from $name' : '从「$name」出发';
  static String startSubtitle(int minutes, int count) => isEn
      ? 'About $minutes min · $count segments · pause anytime'
      : '全程约 $minutes 分钟 · $count 个路段 · 随时可暂停';

  static String get continueWatching =>
      isEn ? 'Continue watching' : '继续观看';
  static String lastSeen(String elapsed, String remaining) => isEn
      ? 'Last at $elapsed · $remaining left'
      : '上次看到 $elapsed · 剩余 $remaining';
  static String totalWatchPrefix(String label) =>
      isEn ? 'Total $label' : '累计 $label';

  static String continueA11y(
          String journeyName, String segName, int pct, String remaining) =>
      isEn
          ? 'Continue $journeyName, $segName, watched $pct%, $remaining left'
          : '继续观看 $journeyName，$segName，已观看 $pct%，剩余 $remaining';

  static String get narrationFallback =>
      isEn ? 'Scenery along the way' : '这段路途的风景';

  // ─────────── 章节面板 ───────────

  static String chapterCount(int done, int total) => isEn
      ? '$done/$total completed'
      : '$done/$total 已看完';

  static String get currentLabel => isEn ? 'Current' : '当前';
  static String get watchAgain => isEn ? 'Watch again' : '再次观看';
  static String get resumeShort => isEn ? 'Resume' : '继续';
  static String get playShort => isEn ? 'Play' : '播放';
  static String get nowPlaying => isEn ? 'Now playing' : '正在播放';

  // ─────────── 播放页 ───────────

  static String get exitPlayback => isEn ? 'Exit playback' : '退出播放';
  static String get tapToShowControls =>
      isEn ? 'Tap the screen to show controls' : '轻点画面显示控制';
  static String segmentPosition(int index, int total) => isEn
      ? 'Segment $index/$total'
      : '第 $index/$total 段';
  static String remainingClock(String clock) =>
      isEn ? '$clock left' : '剩余 $clock';
  static String nodeProgress(int index, int total) => isEn
      ? 'Node $index/$total'
      : '节点 $index/$total';
  static String arrivalMeta(String name, int count, int minutes) => isEn
      ? '$name · $count segments · about $minutes min'
      : '$name · $count 个路段 · 全程约 $minutes 分钟';
  static String get journeyCompleted =>
      isEn ? 'Journey completed' : '全程已看完';
  static String arrivedAt(String destination) =>
      isEn ? 'Arrived at $destination' : '已抵达$destination';
  static String allSegmentsLabel(int count) => isEn
      ? '$count / $count segments'
      : '$count / $count 路段';
  static String get rideAgain => isEn ? 'Ride again' : '再次出发';
  static String get chooseSegment => isEn ? 'Choose segment' : '选择路段';
  static String get backToJourneys =>
      isEn ? 'Back to journeys' : '返回线路';

  static String routeProgressA11y(int index, int total) => isEn
      ? 'Route progress: segment $index/$total'
      : '路线进度：第 $index/$total 段';

  // ─────────── 播放控件 ───────────

  static String get segmentList => isEn ? 'Segment list' : '路段列表';
  static String get prevSegment => isEn ? 'Previous segment' : '上一段';
  static String get pause => isEn ? 'Pause' : '暂停';
  static String get nextSegment => isEn ? 'Next segment' : '下一段';
  static String get slower => isEn ? 'Slower' : '减速';
  static String get faster => isEn ? 'Faster' : '加速';
  static String speedLabel(double speed) => isEn
      ? 'Speed ${speed.toStringAsFixed(1)}×'
      : '当前速度 ${speed.toStringAsFixed(1)} 倍';
  static String get tooFast => isEn ? 'Fast' : '偏快';

  // ─────────── 设置页 ───────────

  static String get sectionDisplay => isEn ? 'Display' : '画面';
  static String get sectionJourney => isEn ? 'Journey' : '旅途';

  static String get forceSaver => isEn ? 'Force power saver' : '强制省电模式';
  static String get forceSaverDesc => isEn
      ? 'Always hide the foreground layer and lower the frame rate; never switches automatically'
      : '始终关闭近景层并降低帧率，不随系统自动切换';

  static String get eventsTitle => isEn ? 'Journey events' : '旅途事件';
  static String get eventsDesc => isEn
      ? 'Tunnels, station deceleration and passing trains happen naturally along the way'
      : '隧道、进站减速、会车，在观赏中自然发生';

  static String get weatherTitle => isEn ? 'Weather effects' : '天气效果';
  static String get weatherDesc => isEn
      ? 'Overcast tones and droplets on the glass'
      : '阴天色调与玻璃水珠';

  static String get rememberProgress =>
      isEn ? 'Remember playback position' : '记住播放进度';
  static String get rememberDescDefault => isEn
      ? 'Resume from your last segment next time'
      : '下次打开可从上次的路段继续';
  static String lastSeenAt(String label, String clock) => isEn
      ? 'Last at · $label $clock'
      : '上次看到 · $label $clock';

  static String get materialQuality =>
      isEn ? 'Render quality' : '素材质量';

  static String get clearProgress =>
      isEn ? 'Clear playback progress' : '清除播放进度';
  static String get clearProgressTitle =>
      isEn ? 'Clear playback progress?' : '清除播放进度？';
  static String get clearProgressBody => isEn
      ? 'Playback will start from the beginning of the segment next time.'
      : '下次打开将从路段起点开始。';

  static String get resetSettings =>
      isEn ? 'Restore default settings' : '恢复默认设置';
  static String get resetSettingsTitle =>
      isEn ? 'Restore default settings?' : '恢复默认设置？';
  static String get resetSettingsBody => isEn
      ? 'Quality, journey events and unlock records will be reset. This cannot be undone.'
      : '画质、旅途事件、解锁记录都会重置。此操作不可撤销。';

  static String statCompletedUnit(int total) =>
      isEn ? '/ $total segments' : '/ $total 段';
  static String get statCompleted => isEn ? 'Completed' : '已看完';
  static String get statTotalWatch => isEn ? 'Total watch time' : '累计观看';

  static String get unlockAll => isEn ? 'All unlocked' : '全部解锁';
  static String get unlockNone =>
      isEn ? 'No journey packs unlocked yet' : '尚未解锁线路包';
  static String unlockCount(int count) => isEn
      ? '$count journey${count == 1 ? '' : 's'} unlocked'
      : '已解锁 $count 条线路';
  static String get unlockAllDesc => isEn
      ? 'Thanks for your support — every journey is open now'
      : '感谢支持，所有风景都已打开';
  static String get unlockMoreDesc => isEn
      ? 'More journeys are coming in future updates'
      : '更多线路将在后续版本开放';

  static String get restorePurchases =>
      isEn ? 'Restore purchases' : '恢复购买';
  static String get restoreDesc => isEn
      ? 'Get back your purchases on a new device or after reinstalling'
      : '换了设备或重装后，重新取回已购买的线路';
  static String get restoredOk =>
      isEn ? 'Purchases restored' : '已恢复购买内容';
  static String get restoreNone =>
      isEn ? 'No purchases to restore' : '未找到可恢复的购买';

  // ─────────── 购买页 / 内购消息 ───────────

  static String get fullJourney => isEn ? 'Full journey' : '完整旅程';
  static String get iapDisabled => isEn
      ? 'In-app purchases are not enabled in this version'
      : '当前版本未启用内购';
  static String get nothingToBuy =>
      isEn ? 'Nothing available to purchase' : '暂无可购买内容';
  static String get onceOwnedForever =>
      isEn ? 'Buy once, own forever' : '一次购买，永久拥有';
  static String get familySharing =>
      isEn ? 'Supports Apple Family Sharing' : '支持 Apple 家庭共享';
  static String get fullPack => isEn ? 'Full journey pack' : '完整线路包';
  static String get buy => isEn ? 'Buy' : '购买';

  static String get unlockedMsg => isEn ? 'Unlocked' : '已解锁';
  static String get pendingMsg =>
      isEn ? 'Pending confirmation' : '等待确认中';
  static String get alreadyOwnedMsg =>
      isEn ? 'Already owned' : '已拥有该内容';
  static String get purchaseFailedMsg =>
      isEn ? 'Purchase failed' : '购买失败';
}
