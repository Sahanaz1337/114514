import 'package:flutter/material.dart';

import '../controller/preview_display_controller.dart';

class MacPreviewScenarioMenu extends StatelessWidget {
  const MacPreviewScenarioMenu({super.key, required this.displays});

  final PreviewDisplayController displays;

  @override
  Widget build(BuildContext context) => PopupMenuButton<PreviewScenario>(
        tooltip: '预览场景',
        icon: const Icon(Icons.science_outlined),
        initialValue: displays.scenario,
        itemBuilder: (context) => [
          for (final scenario in PreviewScenario.values)
            PopupMenuItem(value: scenario, child: Text(scenario.label)),
        ],
        onSelected: displays.changeScenario,
      );
}
