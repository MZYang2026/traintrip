// 哐当哐当 · 路段素材辅助
//
// ⚠️ 缩略图用 **C 层（主体层）** 而非 A 层：
//    A 层是天空（实测天空占 87%），缩略图会是一片蓝白，没有辨识度；
//    C 层才是该段风景的主体。

import '../../core/journey/layer_role.dart';
import '../../core/journey/segment.dart';

/// 该段缩略图素材路径（C 层优先，缺省回退 B / D 层），无素材时返回 null
String? segmentThumbAsset(Segment segment) {
  final spec = segment.layers[LayerRole.subject] ??
      segment.layers[LayerRole.midground] ??
      segment.layers[LayerRole.skyline];
  final files = spec?.files ?? const <String>[];
  return files.isEmpty ? null : files.first;
}
