// 哐当哐当 · 设置页
//
// 设计原则：**不打断沉浸**的延续——设置页不是"系统设置"，
// 而是从播放页「轻轻唤出」的一层浮层，避免用户从沉浸场景
// 掉进一个冰冷的表单界面。
//
// ⚠️ 本页**不含任何需要登录/联网**的内容——
//    解锁状态只读显示，真实凭据由 RevenueCat 提供（阶段 D）。

import 'package:flutter/material.dart';

import '../../core/purchase/purchase_controller.dart';
import '../../core/storage/preferences.dart';
import '../../core/storage/preferences_controller.dart';
import '../../ui/theme/app_theme.dart';

class SettingsScreen extends StatelessWidget {
  final PreferencesController controller;

  /// 付费控制器（可空——未启用内购时没有）
  final PurchaseController? purchaseController;

  const SettingsScreen({
    required this.controller,
    this.purchaseController,
    super.key,
  });

  /// 恢复购买
  Future<void> _restorePurchases(
    BuildContext context,
    PurchaseController controller,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await controller.restore();
    final msg = controller.message ?? '未找到可恢复的购买';
    messenger.showSnackBar(
      SnackBar(
        content: Text(result.isSuccess ? '已恢复购买内容' : msg),
        backgroundColor: const Color(0xFF2A2A2A),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final p = controller.prefs;
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: const Text(
              '设置',
              style: TextStyle(
                fontWeight: FontWeight.w300,
                letterSpacing: 3,
              ),
            ),
            centerTitle: true,
            backgroundColor: Colors.transparent,
            elevation: 0,
          ),
          // ⚠️ 强制横屏后，左侧会被刘海/灵动岛挖孔区域裁切
          //    （实测截图：文字左边被切掉）。必须按安全区内缩。
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              20 + MediaQuery.paddingOf(context).left,
              8,
              20 + MediaQuery.paddingOf(context).right,
              40 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              _SectionLabel('画面'),
              _QualityPicker(controller: controller, current: p.quality),
              const SizedBox(height: 8),
              _SwitchTile(
                icon: Icons.battery_saver_outlined,
                title: '强制省电模式',
                subtitle: '始终关闭近景层并降低帧率，不随系统自动切换',
                value: p.forceSaver,
                onChanged: controller.setForceSaver,
              ),

              const SizedBox(height: 24),
              _SectionLabel('旅途'),
              _SwitchTile(
                icon: Icons.alt_route_outlined,
                title: '旅途事件',
                subtitle: '隧道、进站减速、会车——在观赏中自然发生',
                value: p.eventsEnabled,
                onChanged: controller.setEventsEnabled,
              ),
              _SwitchTile(
                icon: Icons.cloud_outlined,
                title: '天气效果',
                subtitle: '阴天色调与玻璃水珠',
                value: p.weatherEnabled,
                onChanged: controller.setWeatherEnabled,
              ),
              _SwitchTile(
                icon: Icons.history_outlined,
                title: '记住播放进度',
                subtitle: p.memory.hasProgress
                    ? '上次看到 ${p.memory.segmentId} 第 ${p.memory.elapsedSeconds.round()} 秒'
                    : '下次打开可从上次的路段继续',
                value: p.rememberProgress,
                onChanged: controller.setRememberProgress,
              ),

              const SizedBox(height: 24),
              _SectionLabel('统计'),
              _StatsCard(memory: p.memory),

              // 「我的内容」同样只在真的启用了内购时显示
              if (purchaseController != null &&
                  purchaseController!.isConfigured) ...[
                const SizedBox(height: 24),
                _SectionLabel('我的内容'),
                _UnlocksCard(unlocks: controller.unlocks),
              ],

              // 恢复购买——用户换设备/重装后必需
              // ⚠️ 条件必须是 **isConfigured**（内购真的配置了才显示），
              //    不能只判 != null。v1.0 传进来的是 stub 实现，
              //    用 != null 会让审核员看到一个点了没反应的按钮
              //    （2026-11-04 Guideline 2.1(b) 拒审的诱因之一）。
              if (purchaseController != null &&
                  purchaseController!.isConfigured) ...[
                const SizedBox(height: 8),
                _ActionTile(
                  icon: Icons.restore,
                  label: '恢复购买',
                  description: '换了设备或重装后，重新取回已购买的线路',
                  onTap: () => _restorePurchases(
                    context,
                    purchaseController!,
                  ),
                ),
              ],

              const SizedBox(height: 24),
              _SectionLabel('重置'),
              _ResetTile(controller: controller),

              const SizedBox(height: 28),
              const _AboutBlock(),
            ],
          ),
        );
      },
    );
  }
}

/// 分组标题
class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 4),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white38,
            fontSize: 12,
            letterSpacing: 2,
          ),
        ),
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.high_quality_outlined,
                  color: Colors.white70, size: 20),
              const SizedBox(width: 12),
              const Text('素材质量',
                  style: TextStyle(fontSize: 15, color: Colors.white)),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<MaterialQuality>(
            segments: [
              for (final q in MaterialQuality.values)
                ButtonSegment(
                  value: q,
                  label: Text(q.label, style: const TextStyle(fontSize: 13)),
                ),
            ],
            selected: {current},
            onSelectionChanged: (s) => controller.setQuality(s.first),
            style: SegmentedButton.styleFrom(
              backgroundColor: const Color(0xFF242424),
              selectedBackgroundColor: AppTheme.dark().colorScheme.primary,
              selectedForegroundColor: Colors.black,
              foregroundColor: Colors.white70,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            current.description,
            style: const TextStyle(color: Colors.white38, fontSize: 12),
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
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1C),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: Colors.white70, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontSize: 15, color: Colors.white)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style:
                          const TextStyle(fontSize: 12, color: Colors.white38)),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: AppTheme.dark().colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

/// 统计卡片
class _StatsCard extends StatelessWidget {
  final PlaybackMemory memory;
  const _StatsCard({required this.memory});

  @override
  Widget build(BuildContext context) {
    final cells = [
      ('看过路段', '${memory.watchedSegments.length}'),
      ('累计时长', memory.totalWatchLabel),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 30,
                color: Colors.white12,
                margin: const EdgeInsets.symmetric(horizontal: 20),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(cells[i].$2,
                    style: const TextStyle(
                        fontSize: 20,
                        color: Colors.white,
                        fontWeight: FontWeight.w500)),
                const SizedBox(height: 3),
                Text(cells[i].$1,
                    style: const TextStyle(fontSize: 12, color: Colors.white38)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 解锁状态卡片（只读）
class _UnlocksCard extends StatelessWidget {
  final UnlockState unlocks;
  const _UnlocksCard({required this.unlocks});

  @override
  Widget build(BuildContext context) {
    final count =
        unlocks.allUnlocked ? -1 : unlocks.unlockedJourneys.length;
    final label = unlocks.allUnlocked
        ? '全部解锁'
        : count == 0
            ? '尚未解锁线路包'
            : '已解锁 $count 条线路';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            unlocks.allUnlocked ? Icons.all_inclusive : Icons.lock_outline,
            color: Colors.white54,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(fontSize: 15, color: Colors.white)),
                const SizedBox(height: 2),
                Text(
                  unlocks.allUnlocked
                      ? '感谢支持，所有风景都已打开'
                      : '更多线路将在后续版本开放',
                  style: const TextStyle(fontSize: 12, color: Colors.white38),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 重置区
class _ResetTile extends StatelessWidget {
  final PreferencesController controller;
  const _ResetTile({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _ActionTile(
          icon: Icons.restart_alt,
          label: '清除播放进度',
          description: '保留设置，仅清空"看到哪里"',
          onTap: () => _confirm(
            context,
            title: '清除播放进度？',
            body: '下次打开将从路段起点开始。',
            onConfirm: controller.clearProgress,
          ),
        ),
        const SizedBox(height: 8),
        _ActionTile(
          icon: Icons.settings_backup_restore,
          label: '恢复默认设置',
          description: '所有设置回到初始状态',
          onTap: () => _confirm(
            context,
            title: '恢复默认设置？',
            body: '画质、旅途事件、解锁记录都会重置。此操作不可撤销。',
            onConfirm: controller.resetAll,
          ),
        ),
      ],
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
            child: const Text('取消', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定',
                style: TextStyle(color: Color(0xFFD9A96E))),
          ),
        ],
      ),
    );
    if (ok == true) await onConfirm();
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
        color: const Color(0xFF1C1C1C),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: Colors.white54, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style:
                              const TextStyle(fontSize: 15, color: Colors.white)),
                      const SizedBox(height: 2),
                      Text(description,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white38)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right,
                    color: Colors.white24, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 关于
class _AboutBlock extends StatelessWidget {
  const _AboutBlock();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Text(
          '哐当哐当',
          style: TextStyle(
            fontSize: 16,
            color: Colors.white54,
            letterSpacing: 4,
          ),
        ),
        SizedBox(height: 4),
        Text(
          '在行驶列车的车窗里，看变换的风景',
          style: TextStyle(fontSize: 12, color: Colors.white24),
        ),
        SizedBox(height: 6),
        Text(
          'v1.0.0 (1)',
          style: TextStyle(fontSize: 11, color: Colors.white24),
        ),
      ],
    );
  }
}