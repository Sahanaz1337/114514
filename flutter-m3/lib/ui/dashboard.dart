import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../controller/display_model.dart';
import '../core/monitor.dart';
import 'device_card_grid.dart';
import 'empty_state.dart';
import 'screen_artwork.dart';
import 'windows_chrome.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.displays,
    required this.onOpen,
    this.previewTools,
    this.showWindowControls = false,
  });

  final DisplayModel displays;
  final Future<void> Function(MonitorInfo, String) onOpen;
  final Widget? previewTools;
  final bool showWindowControls;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  static const _favoritesKey = 'favoriteDisplays';
  static const _collapsedWidth = 64.0;
  final _favorites = <String>{};
  late final Future<SharedPreferences> _preferences;
  late final AnimationController _sidebar;
  Future<void> _pendingSave = Future.value();
  bool _favoritesOnly = false;
  bool _draggingSidebar = false;
  bool _grid = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _sidebar = AnimationController(vsync: this, value: 1);
    _preferences = SharedPreferences.getInstance();
    unawaited(_restoreFavorites());
  }

  @override
  void dispose() {
    _sidebar.dispose();
    super.dispose();
  }

  void _settleSidebar({required bool collapse}) {
    if (_draggingSidebar) setState(() => _draggingSidebar = false);
    final target = collapse ? 0.0 : 1.0;
    _sidebar.animateTo(
      target,
      duration: Duration(
        milliseconds: 150 + (120 * (_sidebar.value - target).abs()).round(),
      ),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _restoreFavorites() async {
    try {
      final preferences = await _preferences;
      if (!mounted) return;
      setState(
        () => _favorites.addAll(
          preferences.getStringList(_favoritesKey) ?? const [],
        ),
      );
    } catch (_) {
      // Displays are still available if preferences cannot be loaded.
    }
  }

  Future<void> _toggleFavorite(String id) async {
    try {
      final preferences = await _preferences;
      if (!mounted) return;
      setState(() {
        if (!_favorites.remove(id)) _favorites.add(id);
      });
      final snapshot = _favorites.toList();
      final save = _pendingSave.then(
        (_) => preferences.setStringList(_favoritesKey, snapshot),
      );
      _pendingSave = save.then<void>(
        (_) {},
        onError: (Object _, StackTrace __) {},
      );
      if (!await save) _showError('无法保存收藏');
    } catch (_) {
      _showError('无法保存收藏');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _open(MonitorInfo monitor, String title) async {
    if (!widget.displays.isPreview &&
        !widget.displays.liveCaptureEnabled) {
      _showError('当前为安全预览模式，请先点击“启动实时画面”');
      return;
    }
    try {
      await widget.onOpen(monitor, title);
    } catch (_) {
      _showError('无法打开$title');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (context, size) {
        final color = Theme.of(context).colorScheme;
        final travel =
            (size.maxWidth * .20).clamp(138.0, 240.0) - _collapsedWidth;
        return AnimatedBuilder(
          animation: _sidebar,
          child: ListenableBuilder(
            listenable: widget.displays,
            builder: (context, _) => _workspace(context),
          ),
          builder: (context, workspace) {
            final width = _collapsedWidth + _sidebar.value * travel;
            final labelOpacity = ((width - 86) / 46).clamp(0.0, 1.0);
            return Row(
              children: [
                SizedBox(
                  width: width,
                  child: Material(
                    color: color.surfaceContainer,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 18, 10, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _destination(
                            context,
                            '收藏',
                            Icons.star_outline_rounded,
                            true,
                            labelOpacity,
                          ),
                          const SizedBox(height: 4),
                          _destination(
                            context,
                            '设备',
                            Icons.desktop_windows_outlined,
                            false,
                            labelOpacity,
                          ),
                          const Spacer(),
                          _sidebarControl(context, travel),
                        ],
                      ),
                    ),
                  ),
                ),
                VerticalDivider(width: 1, color: color.outlineVariant),
                Expanded(child: workspace!),
              ],
            );
          },
        );
      },
    ),
  );

  Widget _sidebarControl(BuildContext context, double travel) {
    final colors = Theme.of(context).colorScheme;
    final collapsed = _sidebar.value == 0 && !_draggingSidebar;
    final rotation = Curves.easeInOut.transform(
      (1 - _sidebar.value / .7).clamp(0.0, 1.0),
    );
    void activate() => _settleSidebar(collapse: !collapsed);

    return SizedBox(
      height: 44,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Positioned.fill(
            top: 5,
            bottom: 5,
            child: IgnorePointer(
              child: Opacity(
                opacity: (_sidebar.value * 8).clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      colors.primary.withValues(alpha: .06),
                      colors.surfaceContainerHighest,
                    ),
                    border: Border.all(color: colors.outlineVariant),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: CustomPaint(
                    painter: _SidebarRailMarks(colors.outline),
                  ),
                ),
              ),
            ),
          ),
          Tooltip(
            message: collapsed ? '展开侧栏' : '向左拖动收起侧栏',
            excludeFromSemantics: true,
            child: Semantics(
              button: true,
              label: collapsed ? '展开侧栏' : '收起侧栏',
              onTap: activate,
              child: FocusableActionDetector(
                actions: {
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) {
                      activate();
                      return null;
                    },
                  ),
                },
                mouseCursor: collapsed
                    ? SystemMouseCursors.click
                    : _draggingSidebar
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab,
                child: GestureDetector(
                  key: const ValueKey('sidebar-thumb'),
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  dragStartBehavior: DragStartBehavior.down,
                  onTap: collapsed ? activate : null,
                  onHorizontalDragStart: collapsed
                      ? null
                      : (_) {
                          _sidebar.stop();
                          setState(() => _draggingSidebar = true);
                        },
                  onHorizontalDragUpdate: collapsed
                      ? null
                      : (details) {
                          _sidebar.value +=
                              (details.primaryDelta ?? 0) / travel;
                        },
                  onHorizontalDragEnd: collapsed
                      ? null
                      : (details) {
                          final momentum =
                              ((details.primaryVelocity ?? 0) * .16 / travel)
                                  .clamp(-.55, .55);
                          _settleSidebar(
                            collapse: _sidebar.value + momentum < .52,
                          );
                        },
                  onHorizontalDragCancel: collapsed
                      ? null
                      : () => _settleSidebar(collapse: false),
                  child: SizedBox.square(
                    dimension: 44,
                    child: Center(
                      child: Builder(
                        builder: (context) {
                          final focused = Focus.of(context).hasFocus;
                          return DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: focused
                                    ? colors.primary
                                    : const Color(0xFFE1E7E3),
                                width: focused ? 2 : 1,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x200A251B),
                                  blurRadius: 5,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: SizedBox.square(
                              dimension: 28,
                              child: Center(
                                child: Transform.rotate(
                                  key: const ValueKey('sidebar-arrow'),
                                  angle: rotation * math.pi,
                                  child: const Icon(
                                    Icons.keyboard_double_arrow_left_rounded,
                                    color: Color(0xFF28433A),
                                    size: 17,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _destination(
    BuildContext context,
    String label,
    IconData icon,
    bool favorites,
    double labelOpacity,
  ) {
    final color = Theme.of(context).colorScheme;
    final selected = _favoritesOnly == favorites;
    final foreground = selected ? color.onSecondaryContainer : color.onSurface;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Ink(
          decoration: BoxDecoration(
            color: selected ? color.secondaryContainer : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _favoritesOnly = favorites),
            child: SizedBox(
              height: 52,
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    SizedBox(width: 44, child: Icon(icon, color: foreground)),
                    if (labelOpacity > 0)
                      Expanded(
                        child: Opacity(
                          opacity: labelOpacity,
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: Theme.of(
                              context,
                            ).textTheme.bodyMedium?.copyWith(color: foreground),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _workspace(BuildContext context) {
    final monitors = widget.displays.monitors
        .where((monitor) => !monitor.primary)
        .toList();
    final entries = [
      for (final (index, monitor) in monitors.indexed)
        (monitor: monitor, title: '扩展屏 ${index + 1}', alternate: index.isOdd),
    ];
    final byId = {for (final entry in entries) entry.monitor.id: entry};
    final query = _query.trim().toLowerCase();
    final visible = entries
        .where(
          (entry) =>
              (!_favoritesOnly || _favorites.contains(entry.monitor.id)) &&
              (query.isEmpty ||
                  entry.title.toLowerCase().contains(query) ||
                  entry.monitor.subtitle.toLowerCase().contains(query)),
        )
        .toList();
    final theme = Theme.of(context);

    final toolbar = Align(
      alignment: Alignment.centerRight,
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          if (widget.previewTools case final previewTools?) previewTools,
          if (!widget.displays.isPreview)
            FilledButton.tonalIcon(
              onPressed: () => widget.displays.setLiveCaptureEnabled(
                !widget.displays.liveCaptureEnabled,
              ),
              icon: Icon(
                widget.displays.liveCaptureEnabled
                    ? Icons.pause_circle_outline_rounded
                    : Icons.play_circle_outline_rounded,
              ),
              label: Text(
                widget.displays.liveCaptureEnabled
                    ? '暂停实时画面'
                    : '启动实时画面',
              ),
            ),
          IconButton.filledTonal(
            tooltip: '刷新显示器',
            onPressed: widget.displays.detectNow,
            icon: const Icon(Icons.refresh_rounded),
          ),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: true,
                icon: Icon(Icons.grid_view_rounded),
                tooltip: '网格视图',
              ),
              ButtonSegment(
                value: false,
                icon: Icon(Icons.view_agenda_outlined),
                tooltip: '列表视图',
              ),
            ],
            selected: {_grid},
            onSelectionChanged: (items) => setState(() => _grid = items.first),
          ),
          SizedBox(
            width: 200,
            child: TextField(
              onChanged: (text) => setState(() => _query = text),
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search_rounded, size: 20),
                hintText: '搜索显示器',
              ),
            ),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showWindowControls)
            WindowsWindowToolbar(content: toolbar, controlsTopInset: 8)
          else
            toolbar,
          const SizedBox(height: 18),
          Text(
            _favoritesOnly ? '收藏的显示器' : '扩展显示器',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 16),
          if (visible.isEmpty)
            Expanded(child: _emptyWorkspace(query))
          else
            Expanded(
              child: DeviceCardGrid(
                ids: [for (final entry in visible) entry.monitor.id],
                favoritesOnly: _favoritesOnly,
                compact: !_grid,
                cardBuilder: (id) {
                  final entry = byId[id];
                  if (entry == null) return null;
                  final paused = widget.displays.pausedIds.contains(id);
                  return _DeviceCard(
                    title: entry.title,
                    detail: '${entry.monitor.width} × ${entry.monitor.height}',
                    status: paused
                        ? '画面已暂停'
                        : widget.displays.issueFor(id) != null
                        ? '画面异常'
                        : '扩展桌面',
                    image: paused || widget.displays.isPreview
                        ? null
                        : widget.displays.frameFor(id),
                    alternate: entry.alternate,
                    favorite: _favorites.contains(id),
                    compact: !_grid,
                    onOpen: () => _open(entry.monitor, entry.title),
                    onFavorite: () => _toggleFavorite(id),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyWorkspace(String query) {
    if (widget.displays.startupError case final error?) {
      return EmptyState(icon: Icons.error_outline_rounded, label: error);
    }
    if (query.isNotEmpty) {
      return const EmptyState(
        icon: Icons.search_off_rounded,
        label: '找不到匹配的显示器',
      );
    }
    return _favoritesOnly
        ? const EmptyState(icon: Icons.star_outline_rounded, label: '暂无收藏')
        : const EmptyState(icon: Icons.desktop_windows_outlined, label: '无显示器');
  }
}

class _SidebarRailMarks extends CustomPainter {
  const _SidebarRailMarks(this.outline);

  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    const start = 12.0;
    final end = size.width - 46;
    if (end <= start) return;
    final center = size.height / 2;
    final ink = Paint()..color = outline.withValues(alpha: .16);
    canvas.drawLine(Offset(start, center), Offset(end, center), ink);
    for (var x = start + 12; x < end; x += 14) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, center), width: 1.5, height: 5),
          const Radius.circular(1),
        ),
        ink,
      );
    }
  }

  @override
  bool shouldRepaint(_SidebarRailMarks oldDelegate) =>
      oldDelegate.outline != outline;
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.title,
    required this.detail,
    required this.status,
    required this.image,
    required this.alternate,
    required this.favorite,
    required this.compact,
    required this.onOpen,
    required this.onFavorite,
  });

  final String title;
  final String detail;
  final String status;
  final ui.Image? image;
  final bool alternate;
  final bool favorite;
  final bool compact;
  final VoidCallback onOpen;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme;
    final favoriteLabel = favorite ? '取消收藏$title' : '收藏$title';
    // Native M3 button: no third-party GPU shader or glass compositing.
    final favoriteButton = Tooltip(
      message: favoriteLabel,
      excludeFromSemantics: true,
      child: Semantics(
        selected: favorite,
        child: IconButton.filledTonal(
          onPressed: onFavorite,
          iconSize: 27,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          style: IconButton.styleFrom(
            backgroundColor: const Color(0xCC26312E),
            foregroundColor:
                favorite ? const Color(0xFFFFE29B) : Colors.white,
            shape: const CircleBorder(),
          ),
          icon: Icon(
            favorite ? Icons.star_rounded : Icons.star_outline_rounded,
          ),
        ),
      ),
    );
    final artwork = image == null
        ? ScreenArtwork(alternate: alternate)
        : RawImage(
            image: image,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.low,
          );
    final labels = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          style: theme.textTheme.bodySmall?.copyWith(
            color: const Color(0xFFE1EAE6),
          ),
        ),
      ],
    );
    return Material(
      color: color.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: color.outlineVariant.withValues(alpha: .65)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          artwork,
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x380F1513),
                  Color(0x000F1513),
                  Color(0xCC0F1513),
                ],
                stops: [0, .38, 1],
              ),
            ),
          ),
          if (!compact)
            Positioned(
              left: 12,
              top: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xDCEFF4F0),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  child: Text(
                    status,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: const Color(0xFF24352F),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(left: 16, right: 66, bottom: 12, child: labels),
          Material(
            type: MaterialType.transparency,
            child: Semantics(
              label: '打开$title',
              button: true,
              child: InkWell(onTap: onOpen),
            ),
          ),
          Positioned(right: 8, top: compact ? 22 : 8, child: favoriteButton),
        ],
      ),
    );
  }
}
