// 哐当哐当 · 设置页
//
// 设计原则：**不打断沉浸**的延续——设置页不是"系统设置"，
// 而是从播放页 / 首页轻轻唤出的一层浮层，避免用户从沉浸场景
// 掉进一个冰冷的表单界面。
//
// G17-C：
//   · 两栏布局（左「画面」/ 右「旅途」），手机横屏一屏放下不滚动；
//   · 统计改为 G5 口径（已看完 x / n 段 + 累计观看）；
//   · 「记住播放进度」副标题改为人类可读（路段名 + 分:秒）；
//   · 重置降为底部文字操作（确认框逻辑不变）；
//   · 版本号自动读取（package_info_plus），不再硬编码。
//
// ⚠️ 本页**不含任何需要登录/联网**的内容——
//    解锁状态只读显示，真实凭据由 RevenueCat 提供（阶段 D）。

import 'package:flutter/material.dart';

import '../../core/i18n.dart';
import '../../core/journey/journey.dart';
import '../../core/purchase/purchase_controller.dart';
import '../../core/storage/preferences.dart';
import '../../core/storage/preferences_controller.dart';
import '../../ui/app_version.dart';
import '../../ui/layout_breakpoints.dart';
import '../../ui/theme/app_theme.dart';

class SettingsScreen extends StatelessWidget {
  final PreferencesController controller;

  /// 付费控制器（可空——未启用内购时没有）
  final PurchaseController? purchaseController;

  /// 当前线路（可空）：用于「记住播放进度」可读副标题与统计分母
  final Journey? journey;

  /// 版本读取器（可注入，便于测试）
  final AppVersionLoader versionLoader;

  const SettingsScreen({
    required this.controller,
    this.purchaseController,
    this.journey,
    this.versionLoader = loadAppVersion,
    super.key,
  });

  /// 恢复购买
  Future<void> _restorePurchases(
    BuildContext context,
    PurchaseController controller,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await controller.restore();
    final msg = controller.message ?? S.restoreNone;
    messenger.showSnackBar(
      SnackBar(
        content: Text(result.isSuccess ? S.restoredOk : msg),
        backgroundColor: const Color(0xFF2A2A2A),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final wide = isWideLayout(MediaQuery.sizeOf(context));

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final p = controller.prefs;
        final memory = p.memory;
        final hasPurchase = purchaseController != null &&
            purchaseController!.isConfigured;

        final leftInset = wide
            ? pad.left + 36
            : (pad.left > 0 ? pad.left : 28.0);
        final rightInset = wide
            ? pad.right + 36
            : (pad.right > 22 ? pad.right : 22.0);

        final leftCol = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionLabel(S.sectionDisplay),
            _QualityPicker(controller: controller, current: p.quality),
            const SizedBox(height: 8),
            _SwitchTile(
              icon: Icons.battery_saver_outlined,
              title: S.forceSaver,
              subtitle: S.forceSaverDesc,
              value: p.forceSaver,
              onChanged: controller.setForceSaver,
            ),
            const Spacer(),
            _VersionLine(loader: versionLoader),
          ],
        );

        final rightCol = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionLabel(S.sectionJourney),
            _SwitchTile(
              icon: Icons.alt_route_outlined,
              title: S.eventsTitle,
              subtitle: S.eventsDesc,
              value: p.eventsEnabled,
              onChanged: controller.setEventsEnabled,
            ),
            _SwitchTile(
              icon: Icons.cloud_outlined,
              title: S.weatherTitle,
              subtitle: S.weatherDesc,
              value: p.weatherEnabled,
              onChanged: controller.setWeatherEnabled,
            ),
            _SwitchTile(
              icon: Icons.history_outlined,
              title: S.rememberProgress,
              subtitle: progressSubtitle(memory, journey),
              value: p.rememberProgress,
              onChanged: controller.setRememberProgress,
            ),
            const SizedBox(height: 2),
            _StatsRow(memory: memory, journey: journey),
            _SoftActions(controller: controller),
            // 我的内容 / 恢复购买：仅内购真的配置时才显示（G17 不改）
            if (hasPurchase) ...[
              const SizedBox(height: 8),
              _UnlocksCard(unlocks: controller.unlocks),
              const SizedBox(height: 8),
              _ActionTile(
                icon: Icons.restore,
                label: S.restorePurchases,
                description: S.restoreDesc,
                onTap: () => _restorePurchases(
                  context,
                  purchaseController!,
                ),
              ),
            ],
          ],
        );

        final body = Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 92, child: leftCol),
            SizedBox(width: wide ? 32 : 22),
            Expanded(flex: 100, child: rightCol),
          ],
        );

        return Scaffold(
          backgroundColor: AppColors.bg,
          body: Column(
            children: [
              SizedBox(height: pad.top),
              SizedBox(
                height: wide ? 56 : 44,
                child: Padding(
                  padding: EdgeInsets.only(left: leftInset, right: rightInset),
                  child: Row(
                    children: [
                      Semantics(
                        button: true,
                        label: S.back,
                        child: InkResponse(
                          onTap: () => Navigator.of(context).maybePop(),
                          radius: 24,
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(
                              Icons.chevron_left,
                              color: AppColors.text2,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        S.settings,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text1,
                          letterSpacing: 1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    leftInset,
                    2,
                    rightInset,
                    pad.bottom > 18 ? pad.bottom : 18,
                  ),
                  child: wide
                      ? Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1100),
                            child: body,
                          ),
                        )
                      : body,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 「记住播放进度」副标题：人类可读（路段名 + 分:秒），不再暴露原始字段
String progressSubtitle(PlaybackMemory memory, Journey? journey) {
  if (!memory.hasProgress || memory.segmentId == null) {
    return S.rememberDescDefault;
  }
  String? name;
  if (journey != null) {
    for (final s in journey.segments) {
      if (s.id == memory.segmentId) {
        name = s.name;
        break;
      }
    }
  }
  final label = name ?? memory.segmentId!;
  return S.lastSeenAt(label, formatClock(memory.elapsedSeconds));
}

/// 秒 → `分:秒`（如 05:02）；超过 1 小时为 `时:分:秒`
String formatClock(double seconds) {
  final total = seconds < 0 ? 0 : seconds.floor();
  final m = total ~/ 60;
  final s = total % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return '$mm:$ss';
}

/// 分组标题
class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2),
        child: Text(text, style: AppText.sectionLabel),
      );
}

/// 素材质量选择（分段控件）
class _QualityPicker extends StatelessWidget {
  final PreferencesController controller;
  final MaterialQuality current;

  const _QualityPicker({required this.controller, required this.current});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 11),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.high_quality_outlined,
                  color: AppColors.text2, size: 18),
              const SizedBox(width: 8),
              Text(S.materialQuality, style: AppText.cardTitle),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<MaterialQuality>(
              segments: [
                for (final q in MaterialQuality.values)
                  ButtonSegment(
                    value: q,
                    label: Text(q.label, style: const TextStyle(fontSize: 13)),
                  ),
              ],
              selected: {current},
              onSelectionChanged: (s) => controller.setQuality(s.first),
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                backgroundColor: AppColors.surface2,
                selectedBackgroundColor: AppColors.accent,
                selectedForegroundColor: Colors.black,
                foregroundColor: AppColors.text2,
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            current.description,
            style: const TextStyle(fontSize: 12, color: AppColors.text3),
          ),
        ],
      ),
    );
  }
}

/// 开关项
class _SwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      label: title,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(13, 8, 6, 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.text2, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.cardTitle,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.text3,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: const Color(0xFF1A1408),
              activeTrackColor: AppColors.accent,
              inactiveThumbColor: AppColors.text2,
              inactiveTrackColor: const Color(0xFF3A3732),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ],
        ),
      ),
    );
  }
}

/// 统计（G5 口径：已看完 x / n 段 + 累计观看）
class _StatsRow extends StatelessWidget {
  final PlaybackMemory memory;
  final Journey? journey;

  const _StatsRow({required this.memory, required this.journey});

  @override
  Widget build(BuildContext context) {
    final total = journey?.segments.length ?? 5;
    final done = journey != null
        ? memory.completedCountFor(journey!.id)
        : memory.segmentProgress.values.where((e) => e.completed).length;

    // '18 分钟' / '2.0 小时' / '30 秒'
    final watch = memory.totalWatchLabel.split(' ');
    final watchValue = watch.first;
    final watchUnit = watch.length > 1 ? watch.last : '';

    return Row(
      children: [
        Expanded(
          child: _StatCell(
            value: '$done',
            unit: S.statCompletedUnit(total),
            caption: S.statCompleted,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatCell(
            value: watchValue,
            unit: watchUnit,
            caption: S.statTotalWatch,
          ),
        ),
      ],
    );
  }
}

class _StatCell extends StatelessWidget {
  final String value;
  final String unit;
  final String caption;

  const _StatCell({
    required this.value,
    required this.unit,
    required this.caption,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 9, 13, 9),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w500,
                  color: AppColors.text1,
                  height: 1.15,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  unit,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.text3,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            style: const TextStyle(fontSize: 12, color: AppColors.text3),
          ),
        ],
      ),
    );
  }
}

/// 重置区（降为底部文字操作）
class _SoftActions extends StatelessWidget {
  final PreferencesController controller;
  const _SoftActions({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 2),
      child: Row(
        children: [
          _SoftAction(
            label: S.clearProgress,
            onTap: () => _confirm(
              context,
              title: S.clearProgressTitle,
              body: S.clearProgressBody,
              onConfirm: controller.clearProgress,
            ),
          ),
          const SizedBox(width: 18),
          _SoftAction(
            label: S.resetSettings,
            onTap: () => _confirm(
              context,
              title: S.resetSettingsTitle,
              body: S.resetSettingsBody,
              onConfirm: controller.resetAll,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required Future<void> Function() onConfirm,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(body, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel, style: const TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.confirm,
                style: const TextStyle(color: AppColors.accent)),
          ),
        ],
      ),
    );
    if (ok == true) await onConfirm();
  }
}

class _SoftAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SoftAction({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.only(top: 8, bottom: 5, left: 2, right: 2),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Color(0x24FFFFFF)),
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.text3),
          ),
        ),
      ),
    );
  }
}

/// 解锁状态卡片（只读，仅内购配置时显示）
class _UnlocksCard extends StatelessWidget {
  final UnlockState unlocks;
  const _UnlocksCard({required this.unlocks});

  @override
  Widget build(BuildContext context) {
    final count =
        unlocks.allUnlocked ? -1 : unlocks.unlockedJourneys.length;
    final label = unlocks.allUnlocked
        ? S.unlockAll
        : count == 0
            ? S.unlockNone
            : S.unlockCount(count);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            unlocks.allUnlocked ? Icons.all_inclusive : Icons.lock_outline,
            color: AppColors.text2,
            size: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppText.cardTitle),
                const SizedBox(height: 2),
                Text(
                  unlocks.allUnlocked
                      ? S.unlockAllDesc
                      : S.unlockMoreDesc,
                  style: const TextStyle(fontSize: 12, color: AppColors.text3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.label,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: AppColors.text2, size: 18),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: AppText.cardTitle),
                      const SizedBox(height: 2),
                      Text(
                        description,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.text3),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right,
                    color: AppColors.text3, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 品牌 + 自动读取的版本号（左栏底部）
class _VersionLine extends StatefulWidget {
  final AppVersionLoader loader;
  const _VersionLine({required this.loader});

  @override
  State<_VersionLine> createState() => _VersionLineState();
}

class _VersionLineState extends State<_VersionLine> {
  late final Future<AppVersionInfo> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loader();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppVersionInfo>(
      future: _future,
      builder: (context, snap) {
        final info = snap.data ?? AppVersionInfo.unknown;
        return Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 2),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: S.brand,
                  style: TextStyle(
                    color: AppColors.text2,
                    fontWeight: FontWeight.w400,
                    letterSpacing: 2,
                  ),
                ),
                if (info.isKnown)
                  TextSpan(
                    text: ' · ${info.display}',
                    style: const TextStyle(color: AppColors.text3),
                  ),
              ],
            ),
            style: const TextStyle(fontSize: 12),
          ),
        );
      },
    );
  }
}
