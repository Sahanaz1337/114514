import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/display_model.dart';
import '../core/monitor.dart';
import '../theme/app_theme.dart';
import 'monitor_preview.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key,
    required this.displays,
    required this.isDark,
    required this.onThemeChanged,
  });

  final DisplayModel displays;
  final bool isDark;
  final ValueChanged<bool> onThemeChanged;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _tab = 0;

  void _error(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(error.toString(), maxLines: 3,
          overflow: TextOverflow.ellipsis),
      ));
  }

  void _onAction(List<DesktopPoint> points, int buttons) {
    widget.displays.action(points, buttons).catchError(_error);
  }

  void _onScroll(DesktopPoint point, double delta) {
    widget.displays.scrollAt(point, delta).catchError(_error);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return AnimatedBuilder(
      animation: widget.displays,
      builder: (context, child) {
        return LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1000;
          return Scaffold(
            body: Row(children: [
              if (wide) ...[
                _SideNav(tab: _tab, onChange: (i) => setState(() => _tab = i)),
                VerticalDivider(width: 1,
                    color: t.colorScheme.outlineVariant.withValues(alpha: .36)),
              ],
              Expanded(child: _tab == 0
                  ? _mainContent(context)
                  : _settingsContent(context)),
            ]),
            bottomNavigationBar: wide ? null : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.space_dashboard_outlined),
                  selectedIcon: Icon(Icons.space_dashboard_rounded),
                  label: '控制台',
                ),
                NavigationDestination(
                  icon: Icon(Icons.tune_rounded), label: '偏好设置',
                ),
              ],
            ),
          );
        });
      },
    );
  }

  Widget _mainContent(BuildContext context) {
    final t = Theme.of(context);
    final colors = t.colorScheme;
    final d = widget.displays;
    return CustomScrollView(slivers: [
      SliverToBoxAdapter(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 32, 28, 46),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _header(context, '工作台', '在主屏幕查看与操作 Windows 扩展桌面'),
            const SizedBox(height: 26),
            _HeroCard(
              count: d.connectedCount,
              dark: widget.isDark,
              onRescan: d.detectNow,
            ),
            const SizedBox(height: 20),
            if (d.startupError != null) ...[
              _NoticeBar(
                icon: Icons.error_outline_rounded,
                text: d.startupError!,
                background: colors.errorContainer,
                foreground: colors.onErrorContainer,
              ),
              const SizedBox(height: 18),
            ],
            if (d.connectedCount <= 1) ...[
              _NoticeBar(
                icon: Icons.cable_rounded,
                text: d.connectedCount == 1
                    ? '当前仅识别到 1 台显示器。连接 HDMI 后，请按 Win + P 选择「扩展」，再点击重新检测。'
                    : '尚未检测到屏幕。请确认 Windows 已识别显示器。',
                background: colors.secondaryContainer,
                foreground: colors.onSecondaryContainer,
              ),
              const SizedBox(height: 20),
            ],
            _MetricRow(displays: d),
            const SizedBox(height: 28),
            LayoutBuilder(builder: (context, box) {
              final compact = box.maxWidth < 760;
              return Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                spacing: 14,
                runSpacing: 14,
                children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.isPreview ? '示例显示器' : '实时显示器',
                          style: t.textTheme.headlineSmall),
                      const SizedBox(height: 5),
                      Text('点击画面进行操作 · 鼠标拖拽会在松开后回放',
                        style: t.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant)),
                    ],
                  ),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    SegmentedButton<PreviewLayout>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: PreviewLayout.overview,
                          icon: Icon(Icons.view_column_rounded, size: 18),
                          label: Text('双屏')),
                        ButtonSegment(value: PreviewLayout.focus,
                          icon: Icon(Icons.crop_free_rounded, size: 18),
                          label: Text('聚焦')),
                      ],
                      selected: {d.layout},
                      onSelectionChanged: (items) => d.changeLayout(items.first),
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 10),
                      IconButton.filledTonal(
                        tooltip: '重新检测显示器',
                        onPressed: d.detectNow,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ]),
                ],
              );
            }),
            const SizedBox(height: 20),
            _screensSection(context),
            const SizedBox(height: 22),
            _operationsStrip(context),
            const SizedBox(height: 18),
            _NoticeBar(
              icon: Icons.info_outline_rounded,
              text: '安全优先：控制台所在屏幕默认不做自我镜像。点击扩展屏进行控制；两个屏幕共用一个 Windows 鼠标与键盘焦点。',
              background: colors.surfaceContainer,
              foreground: colors.onSurfaceVariant,
            ),
          ]),
        ),
      ))),
    ]);
  }

  Widget _screensSection(BuildContext context) {
    final d = widget.displays;
    final all = d.monitors;
    if (all.isEmpty) {
      return const _MissingMonitorCard(label: '等待 Windows 显示器',
        detail: '程序启动后会自动读取显示器拓扑');
    }
    if (d.layout == PreviewLayout.focus) {
      final selected = all.where((m) => m.id == d.activeMonitorId).firstOrNull
          ?? all.first;
      return Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040),
        child: _monitorCard(selected),
      ));
    }
    return LayoutBuilder(builder: (context, box) {
      final sideBySide = box.maxWidth >= 920;
      final cards = [
        for (final monitor in all) _monitorCard(monitor),
        if (all.length == 1)
          const _MissingMonitorCard(
            label: '扩展屏幕待连接',
            detail: '连接 HDMI / DP · Win + P → 扩展 · 重新检测',
          ),
      ];
      if (sideBySide) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 16),
            Expanded(child: cards[i]),
          ],
        ]);
      }
      return Column(children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          cards[i],
        ],
      ]);
    });
  }

  Widget _monitorCard(MonitorInfo monitor) {
    final d = widget.displays;
    return MonitorPreview(
      key: ValueKey(monitor.id),
      monitor: monitor,
      isPreview: d.isPreview,
      image: d.frameFor(monitor.id),
      paused: d.pausedIds.contains(monitor.id),
      error: d.issueFor(monitor.id),
      selected: d.activeMonitorId == monitor.id,
      onSelect: () {
        d.chooseMonitor(monitor.id);
      },
      onFocus: () {
        d.chooseMonitor(monitor.id);
        d.changeLayout(PreviewLayout.focus);
      },
      onAction: (points, buttons) async => _onAction(points, buttons),
      onScroll: (point, delta) async => _onScroll(point, delta),
    );
  }

  Widget _operationsStrip(BuildContext context) {
    final t = Theme.of(context);
    final d = widget.displays;
    final colors = t.colorScheme;
    return Card(child: Padding(
      padding: const EdgeInsets.all(22),
      child: Wrap(
        spacing: 20,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.shield_outlined, color: colors.primary),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('防递归与录屏', style: t.textTheme.titleMedium),
              Text(d.recordingMode ? '录屏兼容已开启' : '优先排除控制台自身画面',
                style: t.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant)),
            ]),
          ]),
          Switch.adaptive(
            value: d.recordingMode,
            onChanged: d.setRecordingMode,
          ),
          Text(d.recordingMode ? '录屏兼容' : '防套娃模式',
              style: t.textTheme.labelLarge),
          OutlinedButton.icon(
            onPressed: () => setState(() => _tab = 1),
            icon: const Icon(Icons.tune_rounded),
            label: const Text('更多设置'),
          ),
        ],
      ),
    ));
  }

  Widget _settingsContent(BuildContext context) {
    final t = Theme.of(context);
    final d = widget.displays;
    final scheme = t.colorScheme;
    return SingleChildScrollView(
      child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 32, 28, 52),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _header(context, '偏好设置', 'Material 3 外观 · 画面质量 · 兼容性'),
            const SizedBox(height: 28),
            _SettingsCard(
              icon: Icons.palette_rounded,
              title: '圆润设计语言',
              description: '统一粗体中文、M3 动态配色与大圆角',
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, icon: Icon(Icons.dark_mode_rounded),
                    label: Text('深色')),
                  ButtonSegment(value: false, icon: Icon(Icons.light_mode_rounded),
                    label: Text('浅色')),
                ],
                selected: {widget.isDark},
                onSelectionChanged: (values) =>
                    widget.onThemeChanged(values.first),
              ),
            ),
            const SizedBox(height: 16),
            _SettingsCard(
              icon: Icons.speed_rounded,
              title: '预览刷新频率',
              description: 'GDI 兼容捕获 · 不修改显示器真实刷新率',
              child: Row(children: [
                Expanded(child: Slider(
                  value: d.fps.toDouble(),
                  min: 2,
                  max: 15,
                  divisions: 13,
                  label: '${d.fps} FPS',
                  onChanged: (value) => d.changeFps(value.round()),
                )),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text('${d.fps} FPS',
                    style: t.textTheme.labelLarge?.copyWith(
                      color: scheme.onPrimaryContainer)),
                ),
              ]),
            ),
            const SizedBox(height: 16),
            _SettingsCard(
              icon: Icons.video_camera_back_rounded,
              title: '录屏兼容模式',
              description: '开启后允许 OBS 等工具录制控制台，并暂停本窗口所在屏幕的预览以防套娃',
              child: Switch.adaptive(
                value: d.recordingMode,
                onChanged: d.setRecordingMode,
              ),
            ),
            const SizedBox(height: 16),
            _SettingsCard(
              icon: Icons.shield_moon_rounded,
              title: '强化防套娃（默认开启）',
              description: '即使系统允许捕获排除，也始终暂停控制台所在屏幕，避免某些 GDI/录屏组合出现镜像循环',
              child: Switch.adaptive(
                value: d.forceSafePreview,
                onChanged: d.setForceSafePreview,
              ),
            ),
            const SizedBox(height: 16),
            _SettingsCard(
              icon: Icons.refresh_rounded,
              title: '重新检测显示器',
              description: '支持 HDMI 热插拔与屏幕位置变更，不自动修改 Windows 扩展模式',
              child: OutlinedButton.icon(
                onPressed: d.detectNow,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('立即检测'),
              ),
            ),
            const SizedBox(height: 22),
            _NoticeBar(
              icon: Icons.lock_outline_rounded,
              text: 'Windows 用户态权限范围内运行：无驱动、无注册表更改、无注入、无管理服务。受保护视频与 UAC 安全桌面不能保证捕获或输入。',
              background: scheme.surfaceContainer,
              foreground: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 18),
            Text('DUAL SCREEN STUDIO  ·  v0.5.0  ·  Flutter / Material 3',
                style: t.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant)),
          ]),
        ),
      )),
    );
  }

  Widget _header(BuildContext context, String heading, String subtitle) {
    final t = Theme.of(context);
    final colors = t.colorScheme;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 18,
      runSpacing: 12,
      children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.auto_awesome_rounded, size: 16, color: colors.primary),
            const SizedBox(width: 6),
            Text('MATERIAL 3 DESKTOP',
              style: t.textTheme.labelSmall?.copyWith(color: colors.primary)),
          ]),
          const SizedBox(height: 10),
          Text(heading, style: t.textTheme.headlineLarge),
          const SizedBox(height: 6),
          Text(subtitle, style: t.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant)),
        ]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton.filledTonal(
            tooltip: '切换${widget.isDark ? '浅色' : '深色'}模式',
            onPressed: () => widget.onThemeChanged(!widget.isDark),
            icon: Icon(widget.isDark
                ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(const ClipboardData(text: 'Win + P → 扩展'));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已复制 Windows 扩展屏操作提示')));
            },
            icon: const Icon(Icons.cable_rounded, size: 17),
            label: const Text('Win + P  扩展'),
          ),
        ]),
      ],
    );
  }
}

class _SideNav extends StatelessWidget {
  const _SideNav({required this.tab, required this.onChange});
  final int tab;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: 264,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 27, 14, 23),
          child: Row(children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [
                  AppTheme.accent, AppTheme.accentSky,
                ]),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.desktop_windows_rounded,
                  color: Colors.white, size: 25),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('双屏工作台', style: t.textTheme.titleMedium),
              Text('DESKTOP STUDIO', style: t.textTheme.labelSmall?.copyWith(
                  color: t.colorScheme.primary)),
            ]),
          ]),
        ),
        Expanded(child: NavigationRail(
          extended: true,
          labelType: NavigationRailLabelType.none,
          selectedIndex: tab,
          onDestinationSelected: onChange,
          leading: const SizedBox(height: 9),
          destinations: const [
            NavigationRailDestination(
              icon: Icon(Icons.space_dashboard_outlined),
              selectedIcon: Icon(Icons.space_dashboard_rounded),
              label: Text('控制台'),
            ),
            NavigationRailDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune_rounded),
              label: Text('偏好设置'),
            ),
          ],
        )),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(children: [
              Icon(Icons.verified_user_rounded,
                  color: t.colorScheme.primary, size: 20),
              const SizedBox(width: 9),
              Expanded(child: Text('不触碰系统底层',
                  style: t.textTheme.labelSmall)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.count,
      required this.dark, required this.onRescan});
  final int count;
  final bool dark;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF2B2954), Color(0xFF1A2A47), Color(0xFF1B2634)]
              : const [Color(0xFFE6E3FF), Color(0xFFE6F4FF), Color(0xFFF0EAFE)],
        ),
        borderRadius: BorderRadius.circular(32),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 27),
        child: Wrap(spacing: 24, runSpacing: 16,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('ONE DESKTOP · TWO SCREENS',
                style: t.textTheme.labelSmall?.copyWith(
                  color: dark ? const Color(0xFFBFBBFE) : const Color(0xFF6457C7))),
              const SizedBox(height: 10),
              Text('一个桌面，自在掌控双屏。',
                style: t.textTheme.headlineSmall?.copyWith(
                  color: dark ? Colors.white : const Color(0xFF272647))),
              const SizedBox(height: 7),
              Text('不改驱动，不动显示设置。在主屏控制扩展屏。',
                style: t.textTheme.bodyMedium?.copyWith(
                  color: dark ? const Color(0xFFD3D2E7) : const Color(0xFF56547F))),
            ]),
            FilledButton.tonalIcon(
              onPressed: onRescan,
              icon: const Icon(Icons.sync_rounded),
              label: Text(count >= 2 ? '已连接 $count 台 · 重新检测' : '检测扩展屏'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.displays});
  final DisplayModel displays;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, bounds) {
      final entries = [
        (Icons.monitor_rounded, '显示器', '${displays.connectedCount} 台',
            displays.isPreview ? '模拟显示器' : '真实物理屏幕'),
        (Icons.motion_photos_on_rounded, '预览速率', '${displays.fps} FPS', '兼容性优先'),
        (Icons.security_rounded, '画面保护', displays.recordingMode
            ? '录屏兼容' : '防套娃', '窗口安全排除'),
      ];
      if (bounds.maxWidth >= 790) {
        return Row(children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const SizedBox(width: 14),
            Expanded(child: _MetricCard(data: entries[i])),
          ],
        ]);
      }
      return Wrap(spacing: 12, runSpacing: 12, children: [
        for (final data in entries)
          SizedBox(width: bounds.maxWidth >= 490
              ? (bounds.maxWidth - 12) / 2 : bounds.maxWidth,
              child: _MetricCard(data: data)),
      ]);
    });
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.data});
  final (IconData, String, String, String) data;

  @override
  Widget build(BuildContext context) {
    final (icon, title, value, detail) = data;
    final t = Theme.of(context);
    final s = t.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(21),
        child: Row(children: [
          Container(width: 47, height: 47,
            decoration: BoxDecoration(
              color: s.primaryContainer.withValues(alpha: .6),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Icon(icon, color: s.primary, size: 23),
          ),
          const SizedBox(width: 14),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: t.textTheme.labelMedium?.copyWith(
                  color: s.onSurfaceVariant)),
              const SizedBox(height: 2),
              Text(value, style: t.textTheme.titleLarge),
              Text(detail, style: t.textTheme.labelSmall?.copyWith(
                  color: s.onSurfaceVariant)),
            ],
          )),
        ]),
      ),
    );
  }
}

class _MissingMonitorCard extends StatelessWidget {
  const _MissingMonitorCard({required this.label, required this.detail});
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = t.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(26),
        child: Column(children: [
          Container(
            width: 80, height: 80,
            decoration: BoxDecoration(
              color: s.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Icon(Icons.add_to_queue_rounded,
              color: s.primary, size: 38),
          ),
          const SizedBox(height: 16),
          Text(label, style: t.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(detail, textAlign: TextAlign.center,
            style: t.textTheme.bodyMedium?.copyWith(
              color: s.onSurfaceVariant)),
          const SizedBox(height: 14),
          Chip(avatar: const Icon(Icons.cable_rounded, size: 18),
              label: const Text('等待 HDMI 扩展屏')),
        ]),
      ),
    );
  }
}

class _NoticeBar extends StatelessWidget {
  const _NoticeBar({required this.icon, required this.text,
      required this.background, required this.foreground});
  final IconData icon;
  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 17),
    decoration: BoxDecoration(color: background,
        borderRadius: BorderRadius.circular(20)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: foreground, size: 21),
      const SizedBox(width: 12),
      Expanded(child: Text(text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: foreground))),
    ]),
  );
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.icon,
      required this.title, required this.description, required this.child});
  final IconData icon;
  final String title;
  final String description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = t.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: LayoutBuilder(builder: (context, bounds) {
          final details = Row(children: [
            Container(width: 48, height: 48,
              decoration: BoxDecoration(
                color: s.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(17),
              ),
              child: Icon(icon, color: s.primary),
            ),
            const SizedBox(width: 15),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.textTheme.titleMedium),
                const SizedBox(height: 3),
                Text(description, style: t.textTheme.bodySmall?.copyWith(
                    color: s.onSurfaceVariant)),
              ],
            )),
          ]);
          if (bounds.maxWidth < 630) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [details, const SizedBox(height: 16), child]);
          }
          return Row(children: [Expanded(child: details),
            const SizedBox(width: 16), Flexible(child: child)]);
        }),
      ),
    );
  }
}
