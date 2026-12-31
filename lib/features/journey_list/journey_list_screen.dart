// 哐当哐当 · 线路列表（首页）
//
// G17-B：按 G16 方案改为响应式两栏：
//   · 手机横屏（< 900dp）：左栏 326 固定（线路标题 + 主行动卡）
//                         + 右栏 5 个紧凑路段行（一屏放下，不滚动）
//   · iPad / 宽屏（≥ 900dp）：左栏 336（标题 + 大主卡 + 全程进度）
//                         + 右侧 2 列网格路段卡
//   · 顶栏：品牌 + 「已看完 x / n 段」+ 设置齿轮（新增首页设置入口）
//
// 状态一律来自 G5：PlaybackMemory.statusFor / progressFractionFor /
// completedCountFor —— 不再从 memory.segmentId 反推每段状态。

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/journey/journey.dart';
import '../../core/storage/preferences.dart';
import '../../main.dart' show prefsController, purchaseController;
import '../../ui/layout_breakpoints.dart';
import '../../ui/theme/app_theme.dart';
import '../../ui/widgets/segment_progress_cells.dart';
import '../paywall/paywall_screen.dart';
import '../player/player_screen.dart';
import '../settings/settings_screen.dart';
import 'continue_card.dart';
import 'segment_card.dart';
import 'start_journey_card.dart';

class JourneyListScreen extends StatefulWidget {
  /// ⚠️ 仅调试：启动后自动打开购买页（--dart-define=OPEN_PAYWALL=true）
  final bool openPaywallOnStart;

  const JourneyListScreen({this.openPaywallOnStart = false, super.key});

  @override
  State<JourneyListScreen> createState() => _JourneyListScreenState();
}

class _JourneyListScreenState extends State<JourneyListScreen> {
  List<Journey> _journeys = const [];
  bool _loading = true;
  String? _error;

  /// 当前展示的线路 id（null = 未选择，回退到第一条）
  ///
  /// 持久化复用播放记忆的 `memory.journeyId`：
  /// 初始选中上次播放的线路；切换浏览不落盘，开始播放后自然写入。
  String? _selectedId;

  /// 演示线路清单
  static const _demoJourneys = ['chengdu-lhasa.json', 'xiamen-shenzhen.json'];

  /// 调试用：购买页只自动打开一次
  bool _debugPaywallShown = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await Journey.loadAll(_demoJourneys);
      if (!mounted) return;
      setState(() {
        _journeys = list;
        _loading = false;
        if (list.isEmpty) {
          _error = S.noJourneys;
        } else {
          // 默认选中上次播放的线路；记忆失效（线路下架）时回退第一条
          final memoryId = prefsController.prefs.memory.journeyId;
          _selectedId = list.any((j) => j.id == memoryId)
              ? memoryId
              : list.first.id;
          if (widget.openPaywallOnStart && !_debugPaywallShown) {
            // ⚠️ 仅调试：数据就绪后再打开购买页
            _debugPaywallShown = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _openPaywall(list.first);
            });
          } else {
            // 校验问题在控制台提示，不阻断浏览
            for (final j in list) {
              final issues = j.validate();
              if (issues.isNotEmpty) {
                debugPrint('⚠️ 线路 ${j.id} 校验：$issues');
              }
            }
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = S.loadFailed(e);
      });
    }
  }

  /// 当前展示的线路（未加载或找不到时回退第一条）
  Journey? get _displayed {
    if (_journeys.isEmpty) return null;
    for (final j in _journeys) {
      if (j.id == _selectedId) return j;
    }
    return _journeys.first;
  }

  /// 切换展示的线路
  void _selectJourney(String id) {
    if (_selectedId == id) return;
    setState(() => _selectedId = id);
  }

  /// 找到记忆对应的线路（线路可能已下架）
  Journey? _resumeJourney(PlaybackMemory memory) {
    if (!shouldShowContinue(memory)) return null;
    for (final j in _journeys) {
      if (j.id == memory.journeyId) return j;
    }
    return null;
  }

  /// 打开购买页
  void _openPaywall(Journey journey) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PaywallScreen(
          journey: journey,
          controller: purchaseController,
        ),
      ),
    );
  }

  /// 打开设置页（G17 新增首页入口）
  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          controller: prefsController,
          purchaseController: purchaseController,
          journey: _displayed,
        ),
      ),
    );
    // 设置页可能清除了进度 → 返回后刷新首页
    if (mounted) setState(() {});
  }

  Future<void> _openPlayer(
    Journey journey, {
    String? startSegmentId,
    double startSeconds = 0,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          journey: journey,
          startSegmentId: startSegmentId,
          startSeconds: startSeconds,
        ),
      ),
    );
    // 从播放页返回后刷新「继续观看」与各段进度
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: _loading
          ? Padding(
              padding: EdgeInsets.fromLTRB(
                pad.left + 16,
                pad.top,
                pad.right + 16,
                pad.bottom,
              ),
              child: const Center(child: CircularProgressIndicator()),
            )
          : _error != null
              ? Padding(
                  padding: EdgeInsets.fromLTRB(
                    pad.left + 16,
                    pad.top,
                    pad.right + 16,
                    pad.bottom,
                  ),
                  child: _ErrorView(message: _error!, onRetry: _load),
                )
              // 监听 prefsController——从播放页/设置页返回时进度已更新，需重绘
              : AnimatedBuilder(
                  animation: prefsController,
                  builder: (context, _) {
                    final memory = prefsController.prefs.memory;
                    final journey = _displayed;
                    if (journey == null) {
                      return _ErrorView(message: S.noJourneys, onRetry: _load);
                    }
                    final wide = isWideLayout(MediaQuery.sizeOf(context));
                    final completed = memory.completedCountFor(journey.id);

                    return Column(
                      children: [
                        SizedBox(height: pad.top),
                        _TopBar(
                          wide: wide,
                          completed: completed,
                          total: journey.segments.length,
                          pad: pad,
                          onSettings: _openSettings,
                        ),
                        if (_journeys.length > 1) ...[
                          const SizedBox(height: 6),
                          _JourneySwitcher(
                            journeys: _journeys,
                            selectedId: journey.id,
                            pad: pad,
                            wide: wide,
                            onSelect: _selectJourney,
                          ),
                        ],
                        Expanded(
                          child: wide
                              ? _buildWide(journey, memory, pad)
                              : _buildPhone(journey, memory, pad),
                        ),
                      ],
                    );
                  },
                ),
    );
  }

  // ---------------------------------------------------------------- 手机

  Widget _buildPhone(Journey journey, PlaybackMemory memory, EdgeInsets pad) {
    final segments = journey.segments;
    final locked = _isLocked(journey);

    final leftInset = pad.left > 0 ? pad.left : 18.0;
    final rightInset = pad.right > 22 ? pad.right : 22.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        leftInset,
        4,
        rightInset,
        pad.bottom > 18 ? pad.bottom : 18,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左栏：线路标题 + 主行动卡
          SizedBox(
            width: 326,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _JourneyHead(journey: journey, wide: false),
                const SizedBox(height: 12),
                Expanded(child: _mainActionCard(journey, memory)),
              ],
            ),
          ),
          const SizedBox(width: 18),
          // 右栏：5 个紧凑路段行（一屏放下）
          Expanded(
            child: Column(
              children: [
                for (var i = 0; i < segments.length; i++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        bottom: i == segments.length - 1 ? 0 : 7,
                      ),
                      child: _segmentCard(
                        journey,
                        memory,
                        i,
                        locked: locked,
                        wide: false,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 宽屏

  Widget _buildWide(Journey journey, PlaybackMemory memory, EdgeInsets pad) {
    final segments = journey.segments;
    final locked = _isLocked(journey);

    const rowGap = 16.0;
    const colGap = 16.0;
    final rows = (segments.length / 2).ceil();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        pad.left + 36,
        20,
        pad.right + 36,
        30,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左栏：标题 + 大主卡 + 全程进度
          SizedBox(
            width: 336,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _JourneyHead(journey: journey, wide: true),
                const SizedBox(height: 18),
                Expanded(child: _mainActionCard(journey, memory)),
                const SizedBox(height: 18),
                _RouteProgressCard(journey: journey, memory: memory),
              ],
            ),
          ),
          const SizedBox(width: 28),
          // 右侧：路段标题 + 2 列网格
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      S.segmentsWord,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text1,
                        letterSpacing: 1,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      S.segmentsMinutesTotal(
                          segments.length, journey.estimatedMinutes),
                      style: AppText.meta,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: Column(
                    children: [
                      for (var r = 0; r < rows; r++)
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: r == rows - 1 ? 0 : rowGap,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _segmentCard(
                                    journey,
                                    memory,
                                    r * 2,
                                    locked: locked,
                                    wide: true,
                                  ),
                                ),
                                SizedBox(width: colGap),
                                Expanded(
                                  child: (r * 2 + 1) < segments.length
                                      ? _segmentCard(
                                          journey,
                                          memory,
                                          r * 2 + 1,
                                          locked: locked,
                                          wide: true,
                                        )
                                      // 第 5 张左对齐单独占一格（G16 决策 6）
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 共用

  /// 主行动卡：记忆线路与展示线路一致时「继续观看」，
  /// 否则展示线路自己的「开始旅途」（多线路下避免串线）
  Widget _mainActionCard(Journey journey, PlaybackMemory memory) {
    final resumeJourney = _resumeJourney(memory);
    final locked = _isLocked(journey);
    if (resumeJourney != null && resumeJourney.id == journey.id) {
      return ContinueCard(
        journey: resumeJourney,
        memory: memory,
        onTap: () => _openPlayer(
          resumeJourney,
          startSegmentId: memory.segmentId,
          startSeconds: memory.elapsedSeconds,
        ),
      );
    }
    return StartJourneyCard(
      journey: journey,
      memory: memory,
      onTap: () => _openFromStart(journey, locked),
    );
  }

  bool _isLocked(Journey journey) =>
      !journey.isFree && !prefsController.unlocks.isUnlocked(journey.id);

  void _openFromStart(Journey journey, bool locked) {
    if (locked) {
      _openPaywall(journey);
      return;
    }
    _openPlayer(journey);
  }

  /// 单张路段卡（状态 / 进度一律取 G5 API）
  Widget _segmentCard(
    Journey journey,
    PlaybackMemory memory,
    int index, {
    required bool locked,
    required bool wide,
  }) {
    final seg = journey.segments[index];
    final status = memory.statusFor(journey.id, seg.id);
    final progress = memory.progressFractionFor(
      journey.id,
      seg.id,
      seg.durationSeconds,
    );
    // 「当前停留路段」：上次记忆在该段且未看完
    final current = !locked &&
        memory.segmentId == seg.id &&
        status != SegmentWatchStatus.unseen &&
        status != SegmentWatchStatus.completed;

    void onTap() {
      if (locked) {
        _openPaywall(journey);
        return;
      }
      _openPlayer(journey, startSegmentId: seg.id);
    }

    if (wide) {
      return SegmentCard.wide(
        segment: seg,
        index: index + 1,
        status: status,
        progress: progress,
        current: current,
        locked: locked,
        onTap: onTap,
      );
    }
    return SegmentCard(
      segment: seg,
      index: index + 1,
      status: status,
      progress: progress,
      current: current,
      locked: locked,
      onTap: onTap,
    );
  }
}

/// 顶栏：品牌 + 已完成计数 + 设置入口
class _TopBar extends StatelessWidget {
  final bool wide;
  final int completed;
  final int total;
  final EdgeInsets pad;
  final VoidCallback onSettings;

  const _TopBar({
    required this.wide,
    required this.completed,
    required this.total,
    required this.pad,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    final left = wide ? pad.left + 36 : (pad.left > 0 ? pad.left : 18.0);
    final right = wide ? pad.right + 36 : (pad.right > 24 ? pad.right : 24.0);

    return SizedBox(
      height: wide ? 56 : 44,
      child: Padding(
        padding: EdgeInsets.only(left: left, right: right),
        child: Row(
          children: [
            Text(
              S.brand,
              style: TextStyle(
                fontSize: wide ? 16 : 14,
                fontWeight: FontWeight.w300,
                letterSpacing: wide ? 5 : 4,
                color: wide ? AppColors.text3 : AppColors.text2,
              ),
            ),
            const Spacer(),
            Text(
              S.completedCount(completed, total),
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.text3,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            SizedBox(width: wide ? 16 : 14),
            Semantics(
              button: true,
              label: S.settings,
              child: InkResponse(
                onTap: onSettings,
                radius: 24,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.line),
                      ),
                      child: const Icon(
                        Icons.settings_outlined,
                        size: 16,
                        color: AppColors.text2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 线路标题区
class _JourneyHead extends StatelessWidget {
  final Journey journey;
  final bool wide;

  const _JourneyHead({required this.journey, required this.wide});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          journey.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: wide ? AppText.routeTitleWide : AppText.routeTitle,
        ),
        SizedBox(height: wide ? 6 : 3),
        Text(
          journey.subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: wide ? AppText.routeSub.copyWith(fontSize: 14) : AppText.routeSub,
        ),
        SizedBox(height: wide ? 4 : 3),
        Text(
          S.segmentsAndMinutes(
              journey.segments.length, journey.estimatedMinutes),
          style: wide ? AppText.meta.copyWith(fontSize: 13) : AppText.meta,
        ),
      ],
    );
  }
}

/// 线路切换器：顶栏下方的胶囊组（多线路时显示）
class _JourneySwitcher extends StatelessWidget {
  final List<Journey> journeys;
  final String selectedId;
  final EdgeInsets pad;
  final bool wide;
  final ValueChanged<String> onSelect;

  const _JourneySwitcher({
    required this.journeys,
    required this.selectedId,
    required this.pad,
    required this.wide,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final left = wide ? pad.left + 36 : (pad.left > 0 ? pad.left : 18.0);
    final right = wide ? pad.right + 36 : (pad.right > 24 ? pad.right : 24.0);

    return SizedBox(
      height: wide ? 40 : 34,
      child: Padding(
        padding: EdgeInsets.only(left: left, right: right),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < journeys.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              _capsule(journeys[i]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _capsule(Journey journey) {
    final selected = journey.id == selectedId;
    return Semantics(
      button: true,
      selected: selected,
      label: selected
          ? S.currentJourneyLabel(journey.name)
          : S.switchToJourney(journey.name),
      child: InkWell(
        onTap: selected ? null : () => onSelect(journey.id),
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : AppColors.neutralSoft,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppColors.accentBorder : Colors.transparent,
            ),
          ),
          child: Text(
            journey.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? AppColors.text1 : AppColors.text3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

/// 全程进度卡（仅宽屏左栏底部）
class _RouteProgressCard extends StatelessWidget {
  final Journey journey;
  final PlaybackMemory memory;

  const _RouteProgressCard({required this.journey, required this.memory});

  @override
  Widget build(BuildContext context) {
    final segments = journey.segments;
    final done = memory.completedCountFor(journey.id);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                S.overallProgress,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.text3,
                  letterSpacing: 1,
                ),
              ),
              const Spacer(),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$done',
                      style: const TextStyle(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(text: S.doneOfSuffix(segments.length)),
                  ],
                ),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.text2,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SegmentProgressCells(journey: journey, memory: memory, height: 4),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < segments.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    segments[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.text3,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, color: AppColors.text3, size: 40),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.text2, fontSize: 13),
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton(onPressed: onRetry, child: Text(S.retry)),
        ],
      ),
    );
  }
}
