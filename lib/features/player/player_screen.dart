// 哐当哐当 · 播放页

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/build_flags.dart';
import '../../core/engine/journey_engine.dart';
import '../../core/engine/segment_transition.dart';
import '../../core/fx/fx_director.dart';
import '../../core/fx/journey_event.dart';
import '../../core/fx/weather_overlay.dart';
import '../../core/i18n.dart';
import '../../core/journey/journey.dart';
import '../../core/journey/segment.dart';
import '../../core/journey/subscene.dart';
import '../../core/storage/preferences.dart';
import '../../main.dart' show prefsController, purchaseController;
import '../../platform/display/keep_awake.dart';
import '../settings/settings_screen.dart';
import '../../ui/a11y.dart';
import '../../ui/widgets/common.dart';
import 'chapter_sheet.dart';
import 'segment_transition_view.dart';
import 'player_controls.dart';
import 'subscene_overlay.dart';

/// 调试快进：跳到路段内的指定时刻（毫秒）
///
/// ⚠️ iOS 不支持 double 型 dart-define，故用**毫秒整数**。
/// 用 `flutter build --dart-define=SEEK_MS=124000` 传递。
const int seekMs = int.fromEnvironment('SEEK_MS');

class PlayerScreen extends StatefulWidget {
  final Journey journey;

  /// 起始路段 ID（null = 从头开始）
  ///
  /// 用于「继续上次观看」——从上次离开的路段继续，而非回到起点。
  final String? startSegmentId;

  /// 起始时刻（路段内秒数，默认 0）
  final double startSeconds;

  /// 是否恢复上次速度偏好
  final bool restoreSpeed;

  const PlayerScreen({
    required this.journey,
    this.startSegmentId,
    this.startSeconds = 0,
    this.restoreSpeed = true,
    super.key,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with TickerProviderStateMixin {
  late final JourneyEngine _engine;
  Timer? _hideTimer;

  /// 已抵达终点（立即置位，含 0.4 s 停顿与卡片淡入阶段）
  ///
  /// 与 [_showCompletion] 分开：抵达瞬间就停止响应背景点击与控件唤出，
  /// 卡片到 0.4 s 后才挂载并开始 0.8 s 淡入。
  bool _arrived = false;

  /// 抵达页 0.8 s 淡入控制器
  late final AnimationController _arrivalController;
  late final Animation<double> _arrivalOpacity;

  /// 抵达后 0.4 s 停顿计时器
  Timer? _arrivalTimer;

  /// 控件是否可见
  bool _controlsVisible = true;

  /// 首次使用提示（「轻点画面显示控制」）是否正在显示
  bool _showHint = false;

  /// 本次进入是否已经触发过首次提示（避免同一会话重复出现）
  bool _hintHandled = false;

  Timer? _hintTimer;

  /// 是否正在退出（防止连点重复 pop）
  bool _exiting = false;

  /// 退出前是否已写盘（避免 pop 与 dispose 重复保存）
  bool _progressSaved = false;

  /// 过渡期间点了暂停：等过渡走完到稳定画面后再真正暂停
  bool _pauseAfterTransition = false;

  /// 抵达页是否已开始显示（0.4 s 停顿结束后为 true）
  bool _showCompletion = false;

  /// 完播回调是否已排队（避免每帧重复调度）
  bool _completionPending = false;

  /// App 是否在前台（退到后台时自动暂停并释放常亮）
  bool _inForeground = true;

  /// 当前是否已请求屏幕常亮
  bool _keepAwakeOn = false;

  /// 生命周期监听（省电模式：退到后台时降级渲染）
  ///
  /// 首帧后才创建——构造它需要读 [A11yScope]，而 initState 阶段不允许。
  AppLifecycleListener? _lifecycle;

  /// 已接线的无障碍配置（首帧后赋值）
  A11yConfig? _a11y;

/// 旅途事件调度器
  late final FxDirector _fx;

  /// 子场景叙事状态机（G14：前半程节点文案）
  final SubsceneNarrator _subscenes = SubsceneNarrator();

  /// 起始路段（从「继续观看」进入时非 null）
  late final Segment _startSegment;

  /// 段落切换控制器（时长驱动 + 过渡）
  late final SegmentTransitionController _transition;

  /// 当前事件调度所对应的路段 ID
  ///
  /// ⚠️ 段落切换后**必须**同步更新，否则旧路段的事件
  ///   （如进站减速）会继续作用在新画面上——
  ///   实测出现过「画面已是 cp02，速度却仍是 cp01 的 0.41×」。
  String? _fxSegmentId;

  @override
  void initState() {
    super.initState();

    _arrivalController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _arrivalOpacity = CurvedAnimation(
      parent: _arrivalController,
      curve: Curves.easeOutCubic,
    );

    // ⚠️ 调试快进（--dart-define=SEEK_MS）优先级最高，用于验证事件时刻
    final seek = seekMs / 1000.0;

    // 定位起始路段：「继续观看」指定的路段 > 默认第一段
    final segs = widget.journey.segments;
    _startSegment =
        segs.firstWhere(
          (s) => s.id == widget.startSegmentId,
          orElse: () => segs.firstOrNull!,
        );
    final startIndex = segs.indexOf(_startSegment);
    final startAt = seek > 0 ? seek : widget.startSeconds;

    _engine = JourneyEngine(vsync: this, startTime: startAt);
    _engine.loadJourney(segs);

    // 跳到起始路段
    if (startIndex > 0) _engine.jumpToSegment(startIndex);

    // 恢复上次速度偏好
    if (widget.restoreSpeed) {
      final s = prefsController.prefs.lastSpeed;
      if (s != 1.0) _engine.setSpeed(s);
    }

    // 段落切换控制器：到段末自动切换 + 交叉淡化过渡
    _transition = SegmentTransitionController(
      journey: widget.journey,
      startIndex: startIndex,
      stopAtEnd: true,
    );

    // 旅途事件调度：把事件时间轴写进引擎（darkness / speedScale）
    _fx = FxDirector(_engine);
    _fx.loadSegment(
      director: JourneyEventDirector.forSegment(
        segmentId: _startSegment.id,
        segmentSeconds: _startSegment.durationSeconds,
        events: _startSegment.events,
      ),
      startAt: startAt,
    );
    _fxSegmentId = _startSegment.id;

    // ⚠️ 这里**不能**调用 A11yScope.of(context)——
    // InheritedWidget 的 dependOnInheritedWidgetOfExactType 在
    // initState 中属非法调用，会抛
    // "dependOnInheritedWidgetOfExactType<A11yScope>() was called
    //  before _PlayerScreenState.initState() completed"。
    // 与 precacheImage 是同一类陷阱。正确做法：推迟到首帧之后。

    // 应用用户偏好（画质等）
    prefsController.applyTo(_engine);

    // 播放进度自动保存（每 5 秒一次）
    //
    // ⚠️ 路段与时间必须取**当前**段落状态：
    //   旧写法固定用 _startSegment.id + 引擎总时长，
    //   自动换段后会把「cp02 第 30 秒」错记成「cp01 第 800 秒」。
    prefsController.startAutosave(
      journeyId: widget.journey.id,
      segmentId: _startSegment.id,
      segmentIdProvider: () => _transition.state.segment.id,
      segmentDurationProvider: () =>
          _transition.state.segment.durationSeconds,
      elapsedSeconds: () => _transition.state.localSeconds,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final a11y = A11yScope.of(context);
      _a11y = a11y;
      a11y.applyTo(_engine);
      // G18：a11y.applyTo 按「后台省电」重设画质，会覆盖用户的
      // 强制省电 / 省电档设置 → 统一在之后按两者取或重新判定。
      _applyQuality();
      a11y.addListener(_onA11yChanged);
      // 读取 iOS 原生的「减弱透明度」（非 iOS 走保守回落）
      final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      a11y.refresh(reduceMotion: reduceMotion);
      _transition.reduceMotion = a11y.reduceMotion || reduceMotion;
      _preloadCurrentSegment();
      // 暂停/继续时同步屏幕常亮（首帧后再接线，避免 initState 中途发起桥接调用）
      _engine.addListener(_onEngineChanged);
      _syncKeepAwake();
    });

    // 省电模式：App 退到后台时降低画质，并自动暂停播放。
    // ⚠️ 这里不能碰 A11yScope，故延迟到首帧后再注册。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _lifecycle = AppLifecycleListener(
        onInactive: _handleAppInactive,
        onResume: _handleAppResume,
      );
    });

    _scheduleHide();
  }

  /// 无障碍设置变化 → 应用到引擎
  void _onA11yChanged() {
    if (!mounted || _a11y == null) return;
    _a11y!.applyTo(_engine);
    _applyQuality();
    _transition.reduceMotion = _a11y!.reduceMotion;
  }

  /// 统一画质判定：后台省电 OR 用户强制省电/省电档，任一开启即降级
  void _applyQuality() {
    final reduced =
        prefsController.prefs.saverActive || (_a11y?.powerSave ?? false);
    _engine.setQualityLevel(
      reduced ? RenderQuality.reduced : RenderQuality.full,
    );
  }

  /// 过渡刚结束（帧后回调）：应用待暂停、刷新 HUD/控件
  void _onTransitionEnded() {
    if (!mounted) return;
    final shouldPause = _pauseAfterTransition;
    if (shouldPause) {
      _pauseAfterTransition = false;
      _hideTimer?.cancel();
      _engine.setPaused(true);
    }
    setState(() {
      if (shouldPause) _controlsVisible = true;
    });
    if (shouldPause) _syncKeepAwake();
  }

  /// 引擎状态变化（主要是暂停/继续）→ 同步屏幕常亮
  void _onEngineChanged() => _syncKeepAwake();

  /// 只在「前台且正在播放」时保持屏幕常亮（抵达终点后强制关闭）
  void _syncKeepAwake() {
    if (!mounted) return;
    final shouldKeep =
        _inForeground && !_engine.isPaused && !_exiting && !_arrived;
    if (shouldKeep == _keepAwakeOn) return;
    _keepAwakeOn = shouldKeep;
    KeepAwake.setEnabled(shouldKeep);
  }

  /// 立即结束当前子场景文案并刷新界面（不补播同一节点）
  void _dismissSubsceneCopy() {
    final wasVisible = _subscenes.dismissCurrent();
    if (wasVisible && mounted) setState(() {});
  }

  /// 退到后台 / 被来电等中断：
  /// 降低画质、释放常亮，并自动暂停，避免回来后时间直接跳过。
  void _handleAppInactive() {
    if (!mounted) return;
    A11yScope.of(context).setPowerSave(true);
    _inForeground = false;
    final hadSubsceneCopy = _subscenes.dismissCurrent();
    _hideTimer?.cancel();
    _hintTimer?.cancel();
    _hintTimer = null;
    _pauseAfterTransition = false;
    // 过渡中退后台/来电：直接进入新段稳定画面，不留在半黑屏/半雾幕
    if (_transition.isTransitioning) {
      _transition.finishTransitionImmediately();
      _recordCurrentProgress(persist: true);
    }
    if (!_engine.isPaused) {
      _engine.setPaused(true);
    }
    // 暂停后让控件保持可见，用户回来能直接看到「继续」
    // 已抵达终点时不重新唤出控件（抵达页接管画面）
    if (!_arrived && (!_controlsVisible || _showHint)) {
      setState(() {
        _controlsVisible = true;
        _showHint = false;
      });
    } else if (hadSubsceneCopy) {
      setState(() {});
    }
    _syncKeepAwake();
  }

  /// 回到前台：恢复渲染质量，但**不自动继续播放**，由用户主动点「继续」
  void _handleAppResume() {
    if (!mounted) return;
    A11yScope.of(context).setPowerSave(false);
    _inForeground = true;
    if (!_arrived && !_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _syncKeepAwake();
  }

  /// 保存当前进度（当前路段 + 段内秒数）
  void _saveProgress() {
    if (_progressSaved) return;
    _progressSaved = true;
    final state = _transition.state;
    prefsController.stopAutosave(
      journeyId: widget.journey.id,
      segmentId: state.segment.id,
      segmentDurationSeconds: state.segment.durationSeconds,
      elapsedSeconds: state.localSeconds,
    );
  }

  /// 显式退出播放：暂停 → 保存进度 → 返回上一页
  void _exitPlayer() {
    if (_exiting) return;
    _exiting = true;
    _hideTimer?.cancel();
    _engine.setPaused(true);
    _saveProgress();

    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      // 调试直达播放页（无上一页）时不要卡死
      _exiting = false;
      _progressSaved = false;
      _engine.setPaused(false);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _hintTimer?.cancel();
    _arrivalTimer?.cancel();
    _arrivalController.dispose();
    _lifecycle?.dispose();
    _a11y?.removeListener(_onA11yChanged);
    _engine.removeListener(_onEngineChanged);

    // 退出播放必须恢复系统息屏策略（含系统返回手势等非显式退出路径）
    KeepAwake.setEnabled(false);

    // ⚠️ 必须在此写盘：dispose 是同步的，不能 await
    _saveProgress();

    _fx.dispose();
    _transition.dispose();
    _engine.dispose();
    super.dispose();
  }

  /// 暂停/继续：过渡中先走完过渡到稳定画面，再真正暂停
  void _togglePause() {
    if (_arrived) return;
    if (_pauseAfterTransition) {
      // 过渡中再次点击 = 取消待暂停，继续正常播放
      setState(() => _pauseAfterTransition = false);
      _scheduleHide();
      return;
    }
    if (_engine.isPaused) {
      _engine.setPaused(false);
      _scheduleHide();
      return;
    }
    if (_transition.isTransitioning) {
      setState(() => _pauseAfterTransition = true);
      _hideTimer?.cancel();
      return;
    }
    _engine.setPaused(true);
    _scheduleHide();
  }

  /// 段落切换回调：同步引擎索引与旅途事件调度器
  ///
  /// ⚠️ 两件事都必须做：
  ///   1. 同步引擎的段索引——否则 `engine.currentSegment` 与实际画面不符，
  ///      会出现「画面已是 cp03，标签仍写雅安 · 峡谷」，且预载窗口不更新。
  ///   2. 同步事件调度——否则旧段事件（进站减速等）继续作用在新画面上，
  ///      实测出现过「画面已是 cp02，速度却仍是 cp01 的 0.41×」。
  void _onSegmentChanged(Segment segment, double localSeconds) {
    final idx = widget.journey.segments.indexOf(segment);
    if (segment.id == _fxSegmentId && idx == _engine.segmentIndex) return;
    _fxSegmentId = segment.id;

    // ⚠️ 该回调发生在 build 阶段：engine.jumpToSegment / fx.loadSegment
    //    都会 notifyListeners()，直接调用会触发
    //    "setState() or markNeedsBuild() called during build"。
    //    因此推迟到帧后执行，仅延迟一帧，不影响画面（渲染用 transition 状态）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_fxSegmentId != segment.id) return; // 已被更新的切换取代
      final latest = _transition.state;
      if (latest.segment.id != segment.id) return;

      // G18：自然换段时把上一段补记为「已看完」。
      //
      // ⚠️ 自动保存每 5 秒一次，而换段发生在段末边界：
      //    最后一次自动保存可能停在 55s/60s（91.7% < 97% 完播阈值），
      //    换段后状态已指向新段 → 旧段永远停在「观看中」，
      //    首页「已看完 x/5 段」与路段胶囊因此少计。
      //    手动跳段（上一段/下一段/列表）不算看完，须排除。
      final prev = latest.previous;
      if (!latest.isManual &&
          latest.isTransitioning &&
          prev != null &&
          prev.id != segment.id &&
          prefsController.prefs.memory.statusFor(widget.journey.id, prev.id) !=
              SegmentWatchStatus.completed) {
        prefsController.recordProgressNow(
          journeyId: widget.journey.id,
          segmentId: prev.id,
          segmentDurationSeconds: prev.durationSeconds,
          elapsedSeconds: prev.durationSeconds,
          persist: true,
        );
      }

      if (idx >= 0 && idx != _engine.segmentIndex) {
        _engine.jumpToSegment(idx);
      }
      _fx.loadSegment(
        director: JourneyEventDirector.forSegment(
          segmentId: segment.id,
          segmentSeconds: segment.durationSeconds,
          events: segment.events,
        ),
        startAt: latest.localSeconds,
      );
    });
  }

  // ───── 章节导航与完播 ─────

  /// 记录当前路段进度（不停止自动保存）
  void _recordCurrentProgress({bool persist = false}) {
    final st = _transition.state;
    if (st.localSeconds <= 0) return;
    prefsController.recordProgressNow(
      journeyId: widget.journey.id,
      segmentId: st.segment.id,
      segmentDurationSeconds: st.segment.durationSeconds,
      elapsedSeconds: st.localSeconds,
      persist: persist,
    );
  }

  /// 跳转到指定路段（立即切换，无交叉淡化）
  ///
  /// [startSeconds] 用于从该路段已保存的位置继续播放。
  void _jumpToSegment(int index, {double startSeconds = 0}) {
    final segs = widget.journey.segments;
    if (index < 0 || index >= segs.length) return;
    final seg = segs[index];
    final total = seg.durationSeconds;
    var start = startSeconds.isFinite && startSeconds > 0 ? startSeconds : 0.0;
    if (total > 0) start = start.clamp(0.0, total).toDouble();

    // 离开当前段前先记录进度，避免最多 5 秒的播放丢失
    _recordCurrentProgress();

    // G14：换段/重播时重置子场景叙事，允许新节点文案重新出现
    _subscenes.reset();

    if (index == _transition.index || segs.length <= 1) {
      _transition.restartCurrent(startSeconds: start);
    } else {
      // G9：手动跳段使用 0.7s 交叉淡化（减弱动态效果 0.35s）
      _transition.jumpTo(index, animate: true, startSeconds: start);
    }

    // 同步引擎窗口、事件时间轴与素材预载
    _engine.jumpToSegment(index);
    _fxSegmentId = seg.id;
    _fx.loadSegment(
      director: JourneyEventDirector.forSegment(
        segmentId: seg.id,
        segmentSeconds: seg.durationSeconds,
        events: seg.events,
      ),
      startAt: start,
    );
    _preloadCurrentSegment();

    if (mounted) setState(() {});
    _hideTimer?.cancel();
    if (_controlsVisible && !_engine.isPaused) _scheduleHide();
  }

  /// 选择某路段时从哪一秒开始：观看中路段续播，已看完/未看从 0 开始
  double _startSecondsFor(int index) {
    final segs = widget.journey.segments;
    if (index < 0 || index >= segs.length) return 0;
    final seg = segs[index];
    if (index == _transition.index) return 0;
    final memory = prefsController.prefs.memory;
    if (memory.statusFor(widget.journey.id, seg.id) !=
        SegmentWatchStatus.watching) {
      return 0;
    }
    final p = memory.progressOf(widget.journey.id, seg.id);
    final elapsed = p?.elapsedSeconds ?? 0;
    if (elapsed <= PlaybackMemory.minSegmentProgressSeconds) return 0;
    return elapsed < seg.durationSeconds ? elapsed : 0;
  }

  void _goPreviousSegment() {
    final i = _transition.index - 1;
    if (i >= 0) _jumpToSegment(i);
  }

  void _goNextSegment() {
    final i = _transition.index + 1;
    if (i < widget.journey.segments.length) _jumpToSegment(i);
  }

  Future<int?> _openChapterSheet() {
    final st = _transition.state;
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => ChapterSheet(
        journey: widget.journey,
        currentIndex: _transition.index,
        currentLocalSeconds: st.localSeconds,
        memory: prefsController.prefs.memory,
      ),
    );
  }

  /// 从控制栏打开路段列表：打开期间暂停，关闭后按原状态恢复
  Future<void> _openChaptersFromControls() async {
    _hideTimer?.cancel();
    // 打开列表即结束当前文案；关闭后不重复播放同一节点
    _dismissSubsceneCopy();
    final wasPaused = _engine.isPaused;
    if (!wasPaused) _engine.setPaused(true);

    final selected = await _openChapterSheet();
    if (!mounted) return;

    if (selected == null) {
      if (!wasPaused) _engine.setPaused(false);
      if (_controlsVisible) _scheduleHide();
      return;
    }

    final start = _startSecondsFor(selected);
    _jumpToSegment(selected, startSeconds: start);
    if (!wasPaused) _engine.setPaused(false);
    if (_controlsVisible) _scheduleHide();
  }

  /// 末段进入完播状态时由 SegmentTransitionView 在 build 内回调，
  /// 这里只排队，等帧末再暂停引擎并进入抵达状态。
  void _maybeScheduleCompletion() {
    if (_arrived || _showCompletion || _completionPending) return;
    _completionPending = true;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _handleJourneyCompleted(),
    );
  }

  /// 到达线路终点（G12）：暂停、保存完播、关闭常亮，
  /// 停留终点画面 0.4 s 后让抵达页 0.8 s 淡入。
  void _handleJourneyCompleted() {
    _completionPending = false;
    if (!mounted || _arrived || _showCompletion) return;
    final seg = widget.journey.segments.last;
    _hideTimer?.cancel();
    _hintTimer?.cancel();
    _hintTimer = null;
    _pauseAfterTransition = false;
    _subscenes.dismissCurrent();
    _engine.setPaused(true);
    prefsController.recordProgressNow(
      journeyId: widget.journey.id,
      segmentId: seg.id,
      segmentDurationSeconds: seg.durationSeconds,
      elapsedSeconds: seg.durationSeconds,
      persist: true,
    );
    setState(() {
      _arrived = true;
      _controlsVisible = false;
      _showHint = false;
    });
    _syncKeepAwake();

    // 停顿 0.4 s 后卡片 0.8 s 淡入（抵达页挂载后由 FadeTransition 驱动）
    _arrivalTimer?.cancel();
    _arrivalTimer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted || !_arrived) return;
      setState(() => _showCompletion = true);
      _arrivalController.forward(from: 0);
    });
  }

  /// 清空抵达状态（再次出发 / 从抵达页选择路段前调用）
  void _resetArrival() {
    _arrivalTimer?.cancel();
    _arrivalTimer = null;
    _arrivalController.reset();
    _arrived = false;
    _showCompletion = false;
    _completionPending = false;
    _pauseAfterTransition = false;
  }

  /// 抵达页「再次出发」：从第一段开头重新播放
  void _replayJourney() {
    if (widget.journey.segments.isEmpty) return;
    _resetArrival();
    setState(() {
      _controlsVisible = true;
    });
    _jumpToSegment(0);
    _engine.setPaused(false);
    _syncKeepAwake();
    _scheduleHide();
  }

  /// 抵达页「选择路段」
  Future<void> _chooseSegmentFromCompletion() async {
    final selected = await _openChapterSheet();
    if (!mounted || selected == null) return;
    final start = _startSecondsFor(selected);
    _resetArrival();
    setState(() {
      _controlsVisible = true;
    });
    _jumpToSegment(selected, startSeconds: start);
    _engine.setPaused(false);
    _syncKeepAwake();
    _scheduleHide();
  }

  /// 打开设置页
  Future<void> _openSettings() async {
    _hideTimer?.cancel();
    _dismissSubsceneCopy();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          controller: prefsController,
          purchaseController: purchaseController,
          journey: widget.journey,
        ),
      ),
    );
    if (!mounted) return;
    // 设置页里改过强制省电 / 素材质量 → 返回播放页立即生效
    _applyQuality();
    // 关闭设置返回播放页后恢复自动隐藏，避免控件一直停留
    if (_controlsVisible) _scheduleHide();
  }

  /// 预载当前段及相邻段的素材
  void _preloadCurrentSegment() {
    final window = _engine.loader.window(
      _engine.segmentIndex,
      widget.journey.segments,
    );
    final files = <String>[];
    for (final id in window) {
      final seg = widget.journey.segments.where((s) => s.id == id).firstOrNull;
      if (seg == null) continue;
      for (final spec in seg.orderedLayers) {
        files.addAll(spec.files);
      }
    }
    // 静默预载，不阻塞首帧
    for (final f in files) {
      precacheImage(AssetImage(f), context).catchError((_) {});
    }
  }

  /// 控件淡出：默认 3.5 秒后
  void _scheduleHide() {
    _hideTimer?.cancel();
    // 过渡中待暂停时不要提前隐藏控件，等过渡结束显示「继续」
    if (_pauseAfterTransition) return;
    _hideTimer = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted) return;
      // VoiceOver / 无障碍导航开启时控件常显：
      // 否则 3.5s 后控件连同语义节点一起消失，读屏用户无法再操作播放。
      if (MediaQuery.accessibleNavigationOf(context)) return;
      if (!_engine.isPaused &&
          !_pauseAfterTransition &&
          !_transition.isTransitioning) {
        setState(() => _controlsVisible = false);
        // 控件刚隐藏时正是提示「轻点画面显示控制」的最佳时机
        _maybeShowFirstUseHint();
      }
    });
  }

  /// 首次进入播放页时提示一次「轻点画面显示控制」
  ///
  /// ⚠️ 只提示一次：展示后立即持久化标记，再次进入播放页不再出现。
  void _maybeShowFirstUseHint() {
    if (_hintHandled || prefsController.prefs.playerHintSeen) return;
    _hintHandled = true;
    prefsController.markPlayerHintSeen();
    if (!mounted) return;
    setState(() => _showHint = true);
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showHint) setState(() => _showHint = false);
    });
  }

  void _toggleControls() {
    // 抵达后卡片接管画面，点击背景不再唤出控件
    if (_arrived || _showCompletion) return;
    final next = !_controlsVisible;
    if (next) {
      _hintTimer?.cancel();
      _hintTimer = null;
    }
    setState(() {
      _controlsVisible = next;
      if (next) _showHint = false;
    });
    if (next) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
      _maybeShowFirstUseHint();
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    // 无障碍 + 省电：两者任一开启都应关闭近景层
    // ⚠️ _a11y 首帧后才就绪，此时按"完整渲染"处理
    final showForeground =
        (_a11y == null || _a11y!.shouldRenderForeground) &&
            _engine.shouldRenderForeground;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: _toggleControls,
        // 背景点击只用于唤出控件；VoiceOver 下控件常显，无需此语义动作
        excludeFromSemantics: true,
        // ⚠️ 不能在这里包一层 ExcludeSemantics：
        //    G18 回归发现外层 ExcludeSemantics 会连同播放控件、子场景文案、
        //    章节 HUD 与抵达页一起从语义树剔除，VoiceOver 在整个播放页
        //    读不到任何可操作项。改为只对装饰性画面层（下方 1–4 层）排除。
        // ⚠️ 必须监听 engine.elapsed（ValueNotifier），不能监听 _engine
        //    （ChangeNotifier）——后者每帧不通知，会让段名标签与调试面板
        //    永久冻结（实测：段内时间一直停在 718s，段名不更新）。
        child: ValueListenableBuilder<double>(
            valueListenable: _engine.elapsed,
            builder: (context, _, _) => LayoutBuilder(
              builder: (context, box) {
                final vw = box.maxWidth;
                final vh = box.maxHeight;

                // ⚠️ 这里**不能**推进 _transition.tick()——
                //    外层 AnimatedBuilder 监听的是 _engine（ChangeNotifier），
                //    而引擎每帧只更新 elapsed（ValueNotifier），
                //    不调用 notifyListeners()，故本 builder 不会每帧重建。
                //    时间推进交给 SegmentTransitionView 内部的
                //    ValueListenableBuilder(engine.elapsed) 完成。

                // ⚠️ 段名标签取 transition 的状态，而非 engine.currentSegment。
                //
                // 原因：段落切换由 SegmentTransitionController 驱动，
                // 它有自己的索引；engine.jumpToSegment 虽在回调里同步了，
                // 但那是"事后"动作，可能出现标签滞后一帧甚至不更新。
                // 以 transition 为唯一真相源，标签与画面必然一致。
                final transState = _transition.state;
                final transitioning = transState.isTransitioning;
                final segs = widget.journey.segments;
                final segIndex = _transition.index
                    .clamp(0, segs.isEmpty ? 0 : segs.length - 1);

                // G8/G9：章节标题延后到过渡结束再更新，避免遮挡中途提前跳变
                final hudSegment = transitioning && transState.previous != null
                    ? transState.previous!
                    : transState.segment;
                final hudIndex = transitioning && transState.previous != null
                    ? segs.indexOf(hudSegment).clamp(0, segs.length - 1)
                    : segIndex;
                final hudLocal = transitioning && transState.previous != null
                    ? transState.previousSeconds
                    : transState.localSeconds;

                final screenReader = MediaQuery.accessibleNavigationOf(context);
                final controlsVisible = (_controlsVisible || screenReader) &&
                    !_arrived &&
                    !_showCompletion;

                // G14 子场景文案：过渡、抵达、退后台期间中断且不补播；
                // 其余时间按稳定路段的段内时间推进（随 0.5×～3× 缩放、暂停即停）。
                final subsceneInterrupted = transitioning ||
                    _arrived ||
                    _showCompletion ||
                    !_inForeground;
                SubsceneDisplay? subsceneDisplay;
                if (subsceneInterrupted) {
                  _subscenes.dismissCurrent();
                } else {
                  subsceneDisplay = _subscenes.update(
                    segment: transState.segment,
                    localSeconds: transState.localSeconds,
                    eventActive: _fx.state.activeEvent != null,
                  );
                }

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1. 段落画面（过渡期间叠加新旧两段）
                    //
                    // ⚠️ 会车抖动作用在这一层：整体左右微移，
                    //    模拟两车交会时的车厢晃动
                      ExcludeSemantics(
                        child: Transform.translate(
                        offset: Offset(_fx.shakeOffset(3.0), 0),
                        child: SegmentTransitionView(
                          controller: _transition,
                          engine: _engine,
                          viewportWidth: vw,
                          viewportHeight: vh,
                          showForeground: showForeground,
                          // 省电模式关闭雨滴，雨雾过渡改用实色冷灰雾幕
                          rainEnabled: _a11y?.powerSave != true,
                          // ⚠️ 段落切换后同步事件调度器——
                          //    否则旧段事件（进站减速等）会继续作用在新画面上。
                          onSegmentChanged: _onSegmentChanged,
                          onCompleted: _maybeScheduleCompletion,
                          onTransitionEnded: _onTransitionEnded,
                        ),
                        ),
                      ),

                    // 2. 天气层（独立于风景，不随图带滚动；装饰性，语义跳过）
                    ExcludeSemantics(
                      child: WeatherOverlay(
                        kind: _fx.weather.kind,
                        opacity: _fx.weather.opacity,
                        shakeSeed: _engine.elapsedSeconds,
                        // 省电模式关闭雨滴绘制
                        rainEnabled: _a11y?.powerSave != true,
                      ),
                    ),

                    // 3. 隧道黑场
                    //
                    // ⚠️ 必须位于图层**之上**才能遮挡；
                    //    但**不影响**图层滚动（见 FxDirector 注释）
                    ExcludeSemantics(
                      child: TunnelOverlay(darkness: _engine.darkness),
                    ),

                    // 4. 车窗框（装饰性）
                    const ExcludeSemantics(child: WindowFrame()),

                    // 4.5 子场景文案（不拦截触控，位于车窗框之上、控件之下）
                    if (subsceneDisplay != null)
                      Positioned(
                        left: media.padding.left + 28,
                        right: media.padding.right + 28,
                        bottom: media.padding.bottom + 100,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: SubsceneCaption(display: subsceneDisplay),
                        ),
                      ),

                    // 5. 章节信息（第 x/y 段 + 段内进度 + 剩余时间）
                    Positioned(
                      top: media.padding.top + 12,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Center(
                          child: AnimatedOpacity(
                            opacity: controlsVisible ? 1.0 : 0.0,
                            duration: (_a11y?.reduceMotion ?? false)
                                ? Duration.zero
                                : const Duration(milliseconds: 400),
                            child: _ChapterHud(
                              journey: widget.journey,
                              segmentIndex: hudIndex,
                              segment: hudSegment,
                              localSeconds: hudLocal,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 5.5 首次使用提示（只出现一次，不拦截点击）
                    if (_showHint && !_showCompletion)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: media.padding.bottom + 104,
                        child: IgnorePointer(
                          child: Center(
                            child: _FirstUseHint(
                              reduceMotion: _a11y?.reduceMotion ?? false,
                            ),
                          ),
                        ),
                      ),

                    // 6. 控制栏
                    //
                    // ⚠️ 隐藏时必须同时忽略触控与无障碍焦点：
                    //    AnimatedOpacity 只改透明度，控件仍留在命中测试树里，
                    //    用户点画面底部想要唤出控件，反而会误触看不见的
                    //    暂停/加速按钮。IgnorePointer 解决误触，
                    //    ExcludeSemantics 防止 VoiceOver 读到不可见按钮。
                    IgnorePointer(
                      ignoring: !controlsVisible,
                      child: ExcludeSemantics(
                        excluding: !controlsVisible,
                        child: PlayerControls(
                          engine: _engine,
                          visible: controlsVisible,
                          pausePending: _pauseAfterTransition,
                          onToggleVisibility: _scheduleHide,
                          onTogglePause: _togglePause,
                          onPreviousSegment:
                              segIndex > 0 ? _goPreviousSegment : null,
                          onNextSegment: segIndex < segs.length - 1
                              ? _goNextSegment
                              : null,
                          // 过渡中禁止打开路段列表，等稳定画面后再放开
                          onOpenChapters:
                              transitioning ? null : _openChaptersFromControls,
                        ),
                      ),
                    ),

                    // 7. 返回与设置入口
                    // ⚠️ 平时隐藏（不打断沉浸），点击画面才随控件一起淡入；
                    //    左上角返回按钮显式可点，不依赖用户知道侧滑手势。
                    Positioned(
                      top: media.padding.top + 14,
                      left: media.padding.left + 16,
                      child: _TopBarButton(
                        icon: Icons.arrow_back,
                        label: S.exitPlayback,
                        visible: controlsVisible,
                        reduceMotion: _a11y?.reduceMotion ?? false,
                        onTap: _exitPlayer,
                      ),
                    ),
                    Positioned(
                      top: media.padding.top + 14,
                      right: media.padding.right + 16,
                      child: _TopBarButton(
                        icon: Icons.tune,
                        label: S.settings,
                        visible: controlsVisible,
                        enabled: !transitioning,
                        reduceMotion: _a11y?.reduceMotion ?? false,
                        onTap: _openSettings,
                      ),
                    ),

                    // 8. 调试面板（仅 debug；语义排除在 DebugPanel 内部）
                    if (kShowDebugPanel)
                      DebugPanel(
                        engine: _engine,
                        viewportWidth: vw,
                        fx: _fx,
                      ),

                    // 9. 抵达页（最上层；抵达瞬间先由 _arrived 拦截背景点击，
                    //    0.4 s 停顿后挂载卡片并开始 0.8 s 淡入）
                    if (_showCompletion)
                      Positioned.fill(
                        child: _ArrivalOverlay(
                          journey: widget.journey,
                          opacity: _arrivalOpacity,
                          visible: _showCompletion,
                          reduceMotion: _a11y?.reduceMotion ?? false,
                          onRestart: _replayJourney,
                          onChooseSegment: _chooseSegmentFromCompletion,
                          onExit: _exitPlayer,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
      ),
    );
  }

}

/// 首次使用提示：告诉用户「轻点画面显示控制」
class _FirstUseHint extends StatelessWidget {
  final bool reduceMotion;

  const _FirstUseHint({required this.reduceMotion});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOut,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 6),
          child: child,
        ),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.touch_app, size: 16, color: primary),
            const SizedBox(width: 6),
            Text(
              S.tapToShowControls,
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 章节信息条：第 x/y 段 · 路段名 · 当前段进度 · 轻量路线进度 · 剩余时间
class _ChapterHud extends StatelessWidget {
  final Journey journey;
  final int segmentIndex;
  final Segment segment;
  final double localSeconds;

  const _ChapterHud({
    required this.journey,
    required this.segmentIndex,
    required this.segment,
    required this.localSeconds,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final total = journey.segments.length;
    final durationSeconds = segment.durationSeconds;
    final safeLocal = localSeconds.isFinite && localSeconds > 0
        ? localSeconds
        : 0.0;
    final fraction = durationSeconds > 0
        ? (safeLocal / durationSeconds).clamp(0.0, 1.0)
        : 0.0;
    final remaining = durationSeconds > safeLocal
        ? durationSeconds - safeLocal
        : 0.0;
    final nodeIndex = segment.subsceneIndexAt(safeLocal);
    final nodeCount = segment.subscenes.length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                S.segmentPosition(segmentIndex + 1, total),
                style: TextStyle(
                  color: primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.5,
                ),
              ),
              Container(
                width: 1,
                height: 11,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                color: Colors.white24,
              ),
              Text(
                segment.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          SizedBox(
            width: 190,
            height: 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Stack(
                children: [
                  Container(color: Colors.white24),
                  FractionallySizedBox(
                    widthFactor: fraction,
                    child: Container(color: primary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          // G14：5 个路段 × 3 个节点的轻量路线进度（仅展示）
          SizedBox(
            width: 210,
            child: RouteProgressRail(
              journey: journey,
              segmentIndex: segmentIndex,
              segmentLocalSeconds: safeLocal,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                S.remainingClock(_formatClock(remaining)),
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
              if (nodeCount > 0 && nodeIndex >= 0) ...[
                const SizedBox(width: 10),
                Container(width: 1, height: 9, color: Colors.white24),
                const SizedBox(width: 10),
                Text(
                  S.nodeProgress(nodeIndex + 1, nodeCount),
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 10,
                    letterSpacing: 0.3,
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

String _formatClock(double seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.ceil() : 0;
  final m = total ~/ 60;
  final s = total % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// 抵达页（G12）：终点停留后 0.4 s 挂载，0.8 s 淡入
///
/// 三个入口：再次出发 / 选择路段 / 返回线路。
/// 挂载瞬间即拦截背景点击（避免抵达后误唤出播放控件）。
class _ArrivalOverlay extends StatelessWidget {
  final Journey journey;
  final Animation<double> opacity;
  final bool visible;
  final bool reduceMotion;
  final VoidCallback onRestart;
  final VoidCallback onChooseSegment;
  final VoidCallback onExit;

  const _ArrivalOverlay({
    required this.journey,
    required this.opacity,
    required this.visible,
    required this.reduceMotion,
    required this.onRestart,
    required this.onChooseSegment,
    required this.onExit,
  });

  /// 从线路名取终点（"成都 → 拉萨" → "拉萨"；无箭头时回退为整名）
  String get _destination {
    final parts = journey.name.split('→');
    final last = parts.last.trim();
    return last.isEmpty ? journey.name : last;
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final count = journey.segments.length;
    final minutes = journey.estimatedMinutes;
    final meta = S.arrivalMeta(journey.name, count, minutes);

    // 减弱动态效果：保留透明度淡入（不产生位移），避免位移动画
    final slideOffset = reduceMotion ? 0.0 : 10.0;

    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: FadeTransition(
          key: const ValueKey('arrivalFade'),
          opacity: opacity,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.72),
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: AnimatedBuilder(
                        animation: opacity,
                        builder: (context, child) {
                          final t = opacity.value.clamp(0.0, 1.0);
                          return Transform.translate(
                            offset: Offset(0, (1 - t) * slideOffset),
                            child: child,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
                          decoration: BoxDecoration(
                            color: const Color(0xF2161616),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Colors.white12),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black54,
                                blurRadius: 28,
                                offset: Offset(0, 12),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Icon(
                                  Icons.flag_rounded,
                                  color: accent,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                S.journeyCompleted,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 2,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Semantics(
                                header: true,
                                child: Text(
                                  S.arrivedAt(_destination),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: 1.5,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                meta,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _ArrivalChip(
                                    icon: Icons.check_circle_rounded,
                                    label: S.allSegmentsLabel(count),
                                    accent: accent,
                                  ),
                                  _ArrivalChip(
                                    icon: Icons.schedule_rounded,
                                    label: S.approxMinutes(minutes),
                                    accent: accent,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: onRestart,
                                  icon: const Icon(
                                    Icons.replay_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    S.rideAgain,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 1,
                                    ),
                                  ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: accent,
                                    foregroundColor: Colors.black,
                                    minimumSize: const Size.fromHeight(48),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: onChooseSegment,
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white70,
                                        side: const BorderSide(
                                          color: Colors.white24,
                                        ),
                                        minimumSize: const Size(0, 46),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                      ),
                                      child: Text(
                                        S.chooseSegment,
                                        style: TextStyle(fontSize: 13),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: onExit,
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white54,
                                        side: const BorderSide(
                                          color: Colors.white12,
                                        ),
                                        minimumSize: const Size(0, 46),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                      ),
                                      child: Text(
                                        S.backToJourneys,
                                        style: TextStyle(fontSize: 13),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 抵达页信息标签
class _ArrivalChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color accent;

  const _ArrivalChip({
    required this.icon,
    required this.label,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// 顶部角落按钮（返回 / 设置）
///
/// 44×44 触控区满足 iOS 最小点击目标；隐藏时用 IgnorePointer 彻底让出点击，
/// 否则透明的按钮仍会截获手势。
class _TopBarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool visible;
  final bool enabled;
  final bool reduceMotion;
  final VoidCallback onTap;

  const _TopBarButton({
    required this.icon,
    required this.label,
    required this.visible,
    required this.reduceMotion,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0,
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 280),
          child: Semantics(
            button: true,
            enabled: enabled,
            label: label,
            child: InkResponse(
              onTap: enabled ? onTap : null,
              radius: 24,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  icon,
                  color: Colors.white
                      .withValues(alpha: enabled ? 0.7 : 0.24),
                  size: 22,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}