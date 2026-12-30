// 哐当哐当 · 线路列表

import 'package:flutter/material.dart';

import '../../core/journey/journey.dart';
import '../../core/journey/segment.dart';
import '../../core/storage/preferences.dart';
import '../../main.dart' show prefsController, purchaseController;
import '../paywall/paywall_screen.dart';
import '../player/player_screen.dart';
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

  /// 演示线路清单
  static const _demoJourneys = ['chengdu-lhasa.json'];

  /// 调试用：购买页只自动打开一次
  bool _debugPaywallShown = false;

  /// 调试用：购买页只自动打开一次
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
          _error = '未加载到线路';
        } else if (widget.openPaywallOnStart && !_debugPaywallShown) {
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
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败：$e';
      });
    }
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
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text(
          '哐当哐当',
          style: TextStyle(letterSpacing: 4, fontWeight: FontWeight.w300),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _ErrorView(message: _error!, onRetry: _load)
              // 监听 prefsController——从播放页返回时进度已更新，需重绘
              : AnimatedBuilder(
                  animation: prefsController,
                  builder: (context, _) {
                    final memory = prefsController.prefs.memory;
                    final resumeJourney = _resumeJourney(memory);

                    // ⚠️ 强制横屏 + 刘海屏：左侧会被挖孔区域裁切
                    //    （实测截图："已观看 42%"的"已"字被切）。
                    //    与设置页同样的处理。
                    final pad = MediaQuery.paddingOf(context);

                    // 线路内展开为路段列表——现在有 5 个路段，
                    // 用户应能直接挑想看的那一段。
                    final journey = _journeys.isEmpty ? null : _journeys.first;
                    final segments = journey?.segments ?? const [];

                    // 未解锁判定：免费线路永远可看
                    final locked = journey != null &&
                        !journey.isFree &&
                        !prefsController.unlocks.isUnlocked(journey.id);

                    return ListView(
                      padding: EdgeInsets.fromLTRB(
                        16 + pad.left,
                        8,
                        16 + pad.right,
                        16 + pad.bottom,
                      ),
                      children: [
                        if (journey != null) _JourneyHeader(journey: journey),

                        // 「继续观看」优先；
                        // 没有可继续的进度（首次进入或已全部看完）时，
                        // 显示明确的「开始旅途」入口，避免用户不知道从哪里开始。
                        if (resumeJourney != null)
                          ContinueCard(
                            journey: resumeJourney,
                            memory: memory,
                            onTap: () => _openPlayer(
                              resumeJourney,
                              startSegmentId: memory.segmentId,
                              startSeconds: memory.elapsedSeconds,
                            ),
                          )
                        else if (journey != null)
                          StartJourneyCard(
                            journey: journey,
                            onTap: () {
                              if (locked) {
                                _openPaywall(journey);
                                return;
                              }
                              _openPlayer(journey);
                            },
                          ),

                        // 路段列表
                        //
                        // ⚠️ 只在 journey 非空时渲染——否则下面用到的
                        //    journey 仍是可空类型，Dart 不允许传进
                        //    要求非空参数的函数。
                        if (journey != null)
                          for (var i = 0; i < segments.length; i++)
                            SegmentCard(
                              segment: segments[i],
                              index: i + 1,
                              progress: _segmentProgress(memory, segments[i]),
                              watched: memory.watchedSegments
                                  .contains(segments[i].id),
                              locked: locked,
                              onTap: () {
                                // 未解锁 → 先去购买页，不进播放
                                if (locked) {
                                  _openPaywall(journey);
                                  return;
                                }
                                _openPlayer(
                                  journey,
                                  startSegmentId: segments[i].id,
                                );
                              },
                            ),
                      ],
                    );
                  },
                ),
    );
  }

  /// 某段的观看进度
  ///
  /// ⚠️ 只有"上次停留的那段"有精确进度（记忆里存了段内秒数）；
  ///    其余段只能标"看过"——没有段内进度的概念。
  double _segmentProgress(PlaybackMemory memory, Segment segment) {
    if (memory.segmentId != segment.id) return 0;
    if (!memory.hasProgress) return 0;
    return memory.progressFraction;
  }
}

/// 线路头部
class _JourneyHeader extends StatelessWidget {
  final Journey journey;

  const _JourneyHeader({required this.journey});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            journey.name,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            journey.subtitle,
            style: const TextStyle(fontSize: 13, color: Colors.white54),
          ),
          const SizedBox(height: 8),
          Text(
            '${journey.segments.length} 个路段 · ${journey.estimatedMinutes} 分钟',
            style: const TextStyle(fontSize: 11, color: Colors.white38),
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
          const Icon(Icons.error_outline, color: Colors.white24, size: 40),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}