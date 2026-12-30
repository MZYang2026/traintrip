// 哐当哐当 · 路段预载管理
//
// 职责：控制内存占用。
//
// 策略：仅保留当前段与相邻段的素材，其余释放。
// 原因：全量加载 5 段 × 4 层 × 3 张 = 60 张高清图，
//       解码后内存峰值会超 180MB 预算。
//
// ⚠️ 本文件属 core 层，**不依赖 dart:ui**——只计算"哪些路段该被预载"，
// 实际的 precache 调用属 UI 层职责（features/player/）。
// 这样保证 core 可单测且不绑定 Flutter UI。

import '../journey/segment.dart';

class SegmentLoader {
  /// 前后各保留几段
  static const int keepAdjacent = 1;

  /// 当前已标记为"应加载"的路段 ID
  final Set<String> _loaded = {};

  /// 上次计算的窗口（用于避免重复通知）
  Set<String>? _lastWindow;

  /// 计算应预载的路段 ID 集合。
  ///
  /// 以 [currentIndex] 为中心，向前后各取 [keepAdjacent] 段。
  Set<String> window(int currentIndex, List<Segment> segments) {
    final needed = <String>{};
    final lo = (currentIndex - keepAdjacent).clamp(0, segments.length);
    final hi = (currentIndex + keepAdjacent).clamp(0, segments.length - 1);
    for (var i = lo; i <= hi; i++) {
      needed.add(segments[i].id);
    }
    return needed;
  }

  /// 计算窗口并返回是否发生变化。
  ///
  /// 播放器应据此决定是否触发 precache / 释放，避免无谓的磁盘与内存操作。
  bool update(int currentIndex, List<Segment> segments) {
    final next = window(currentIndex, segments);
    if (_lastWindow != null && setEquals(next, _lastWindow!)) return false;
    _lastWindow = next;
    evict(next);
    return true;
  }

  /// 释放窗口外的路段。
  ///
  /// 实际清理由 UI 层执行（Flutter 纹理缓存自动管理），
  /// 此处仅维护"应保留"的状态集合。
  void evict(Set<String> needed) {
    _loaded.removeWhere((id) => !needed.contains(id));
    _loaded.addAll(needed);
  }

  /// 当前应保留的路段 ID（只读）
  Set<String> get loaded => Set.unmodifiable(_loaded);

  /// 某路段是否在当前窗口内
  bool isLoaded(String segmentId) => _loaded.contains(segmentId);

  /// 重置（切换线路时调用）
  void reset() {
    _loaded.clear();
    _lastWindow = null;
  }

  /// 预载窗口内的素材文件总数（用于估算内存与进度）
  int fileCountInWindow(int currentIndex, List<Segment> segments) {
    var n = 0;
    for (final id in window(currentIndex, segments)) {
      final seg = segments.where((s) => s.id == id).firstOrNull;
      if (seg == null) continue;
      for (final spec in seg.orderedLayers) {
        n += spec.files.length;
      }
    }
    return n;
  }

  static bool setEquals(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
