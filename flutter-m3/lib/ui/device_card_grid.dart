import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class DeviceCardGrid extends StatefulWidget {
  const DeviceCardGrid({
    super.key,
    required this.ids,
    required this.favoritesOnly,
    required this.compact,
    required this.cardBuilder,
  });

  final List<String> ids;
  final bool favoritesOnly;
  final bool compact;
  final Widget? Function(String id) cardBuilder;

  @override
  State<DeviceCardGrid> createState() => _DeviceCardGridState();
}

class _DeviceCardGridState extends State<DeviceCardGrid>
    with SingleTickerProviderStateMixin {
  static const _gap = 16.0;
  late final _transition = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 350),
  );
  List<String> _previousIds = const [];
  late Map<String, int> _entranceOrder = {
    for (final (index, id) in widget.ids.indexed) id: index,
  };

  @override
  void didUpdateWidget(DeviceCardGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.ids, widget.ids) &&
        oldWidget.compact == widget.compact) {
      return;
    }
    final previous = oldWidget.ids.toSet();
    final entering = widget.ids.where((id) => !previous.contains(id));
    _entranceOrder = {
      for (final id in oldWidget.ids) id: _entranceOrder[id] ?? 0,
      for (final (index, id) in entering.indexed) id: index,
    };
    if (widget.favoritesOnly &&
        !oldWidget.favoritesOnly &&
        widget.ids.isNotEmpty &&
        !MediaQuery.disableAnimationsOf(context)) {
      _previousIds = oldWidget.ids;
      _transition.forward(from: 0);
    } else {
      _previousIds = const [];
      _transition.value = 1;
    }
  }

  @override
  void dispose() {
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final columns = widget.compact || bounds.maxWidth < 610
          ? 1
          : bounds.maxWidth >= 1450
          ? 3
          : 2;
      final width = (bounds.maxWidth - (columns - 1) * _gap) / columns;
      final height = widget.compact ? 88.0 : width / 1.65;
      Rect slot(int index) => Rect.fromLTWH(
        (index % columns) * (width + _gap),
        (index ~/ columns) * (height + _gap),
        width,
        height,
      );
      final destinations = {
        for (final (index, id) in widget.ids.indexed) id: slot(index),
      };
      final previous = {
        if (!_transition.isCompleted)
          for (final (index, id) in _previousIds.indexed) id: slot(index),
      };
      final leaving = {
        for (final id in previous.keys)
          if (!destinations.containsKey(id)) id: widget.cardBuilder(id),
      };
      final cards = {for (final id in widget.ids) id: widget.cardBuilder(id)!};
      final reducedMotion = MediaQuery.disableAnimationsOf(context);

      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 24),
        child: AnimatedBuilder(
          animation: _transition,
          builder: (context, _) {
            final running = !_transition.isCompleted && !reducedMotion;
            final progress = running ? _transition.value : 1.0;
            final tuck = const Interval(
              0,
              .76,
              curve: Curves.easeInOutCubic,
            ).transform(progress);
            final shift = const Interval(
              .34,
              1,
              curve: Curves.easeInOutCubic,
            ).transform(progress);
            final fade = const Interval(.56, .83).transform(progress);
            final positions = destinations.map(
              (id, end) =>
                  MapEntry(id, Rect.lerp(previous[id] ?? end, end, shift)!),
            );
            final count = running
                ? math.max(widget.ids.length, _previousIds.length)
                : widget.ids.length;
            return SizedBox(
              width: bounds.maxWidth,
              height: count == 0 ? 0 : slot(count - 1).bottom,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (running && positions.isNotEmpty)
                    for (final entry in leaving.entries)
                      if (entry.value case final card?)
                        _leavingCard(
                          entry.key,
                          card,
                          previous,
                          positions,
                          tuck,
                          fade,
                        ),
                  for (final entry in cards.entries)
                    Positioned.fromRect(
                      key: ValueKey(entry.key),
                      rect: positions[entry.key]!,
                      child: _CardVisibility(
                        leaving: false,
                        opacity: 1,
                        reducedMotion: reducedMotion,
                        entranceOrder: _entranceOrder[entry.key] ?? 0,
                        child: entry.value,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      );
    },
  );

  Widget _leavingCard(
    String id,
    Widget card,
    Map<String, Rect> previous,
    Map<String, Rect> positions,
    double progress,
    double fade,
  ) {
    final start = previous[id]!;
    final target = positions.keys.reduce((closest, candidate) {
      double distance(String key) =>
          (start.center - (previous[key] ?? positions[key]!).center)
              .distanceSquared;
      return distance(candidate) < distance(closest) ? candidate : closest;
    });
    final cover = positions[target]!;
    final end = Rect.fromCenter(
      center: cover.center,
      width: cover.width * .82,
      height: cover.height * .82,
    );
    return Positioned.fromRect(
      key: ValueKey(id),
      rect: Rect.lerp(start, end, progress)!,
      child: _CardVisibility(
        leaving: true,
        opacity: 1 - fade,
        reducedMotion: false,
        entranceOrder: _entranceOrder[id] ?? 0,
        child: card,
      ),
    );
  }
}

class _CardVisibility extends StatelessWidget {
  const _CardVisibility({
    required this.leaving,
    required this.opacity,
    required this.reducedMotion,
    required this.entranceOrder,
    required this.child,
  });

  final bool leaving;
  final double opacity;
  final bool reducedMotion;
  final int entranceOrder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = entranceOrder * 80;
    final duration = delay + 300;
    final entrance = Interval(delay / duration, 1);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: leaving || reducedMotion ? 1 : 0, end: 1),
      duration: reducedMotion
          ? Duration.zero
          : Duration(milliseconds: duration),
      child: child,
      builder: (context, elapsed, child) {
        final progress = reducedMotion ? 1.0 : entrance.transform(elapsed);
        final fade = Curves.easeOutQuad.transform(progress);
        final movement = Curves.easeOutCubic.transform(progress);
        return IgnorePointer(
          ignoring: leaving || progress == 0,
          child: ExcludeSemantics(
            excluding: leaving || progress == 0,
            child: Opacity(
              opacity: opacity * fade,
              child: Transform.translate(
                offset: Offset(0, 42 * (1 - movement)),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
