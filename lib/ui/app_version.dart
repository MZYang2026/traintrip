// 哐当哐当 · 版本信息
//
// G17-C：设置页版本号不再硬编码 `v1.0.0 (1)`，改为读取构建产物
// 的 Info.plist / AndroidManifest（package_info_plus）。
// 读取失败时降级为空显示，不阻断设置页。

import 'package:package_info_plus/package_info_plus.dart';

class AppVersionInfo {
  final String version;
  final String buildNumber;

  const AppVersionInfo({
    required this.version,
    required this.buildNumber,
  });

  static const unknown = AppVersionInfo(version: '', buildNumber: '');

  bool get isKnown => version.isNotEmpty;

  /// 形如 `v1.1.0 (4)`
  String get display {
    if (!isKnown) return '';
    return buildNumber.isEmpty ? 'v$version' : 'v$version ($buildNumber)';
  }
}

typedef AppVersionLoader = Future<AppVersionInfo> Function();

Future<AppVersionInfo> loadAppVersion() async {
  try {
    final info = await PackageInfo.fromPlatform();
    return AppVersionInfo(
      version: info.version,
      buildNumber: info.buildNumber,
    );
  } catch (_) {
    return AppVersionInfo.unknown;
  }
}
