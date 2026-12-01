import 'package:flutter/material.dart';

import '../controller/preview_display_controller.dart';

class MacPreviewShell extends StatelessWidget {
  const MacPreviewShell({
    super.key,
    required this.displays,
    required this.child,
  });

  final PreviewDisplayController displays;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Material(
          color: theme.colorScheme.surfaceContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text('macOS UI 预览 · 模拟数据',
                      style: theme.textTheme.labelLarge),
                ),
                const SizedBox(width: 12),
                Semantics(
                  label: '预览场景',
                  child: ListenableBuilder(
                    listenable: displays,
                    builder: (context, child) =>
                        DropdownButton<PreviewScenario>(
                      value: displays.scenario,
                      items: [
                        for (final scenario in PreviewScenario.values)
                          DropdownMenuItem(
                            value: scenario,
                            child: Text(scenario.label),
                          ),
                      ],
                      onChanged: (scenario) {
                        if (scenario != null) displays.changeScenario(scenario);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}
