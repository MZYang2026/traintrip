// 哐当哐当 · 图层角色
//
// 四层结构自远及近：A 天际线 → B 中景 → C 主体 → D 近景

/// 图层角色。顺序即绘制顺序（自远及近）。
enum LayerRole {
  /// A · 天际线：雪山天际线、远山轮廓。数公里外，几乎不动。
  skyline,

  /// B · 中景：丘陵、河谷、树林。数百米，可辨形状。
  midground,

  /// C · 主体：田野、麦浪、村落。数十米，是"主舞台"。
  subject,

  /// D · 近景：电线杆、护栏、树影。数米，每帧位移最大。
  foreground,
}

extension LayerRoleX on LayerRole {
  /// 清单 JSON 中的键名
  String get key => switch (this) {
        LayerRole.skyline => 'a',
        LayerRole.midground => 'b',
        LayerRole.subject => 'c',
        LayerRole.foreground => 'd',
      };

  /// 中文名（用于调试面板与日志）
  String get label => switch (this) {
        LayerRole.skyline => 'A 天际线',
        LayerRole.midground => 'B 中景',
        LayerRole.subject => 'C 主体',
        LayerRole.foreground => 'D 近景',
      };

  /// 视差系数（文档用；运行时以 kinematics.kBaseSpeeds 为准）
  double get parallax => switch (this) {
        LayerRole.skyline => 0.04,
        LayerRole.midground => 0.22,
        LayerRole.subject => 0.80,
        LayerRole.foreground => 2.40,
      };

  /// 素材文件名字母
  String get fileLetter => key;

  static LayerRole fromKey(String key) => switch (key.toLowerCase()) {
        'a' || 'skyline' => LayerRole.skyline,
        'b' || 'midground' => LayerRole.midground,
        'c' || 'subject' => LayerRole.subject,
        'd' || 'foreground' => LayerRole.foreground,
        _ => throw ArgumentError('未知图层键名：$key（应为 a/b/c/d）'),
      };
}
