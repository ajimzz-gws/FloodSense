import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/level_widgets.dart';

/// Settings > About & data sources: the disclaimer, full credits, version.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>().s;
    final text = Theme.of(context).textTheme;
    final credits = [
      (Icons.water_rounded, s.creditLevels),
      (Icons.insights_rounded, s.creditForecast),
      (Icons.cloud_rounded, s.creditWeather),
      (Icons.map_rounded, s.creditMap),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(s.aboutTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xl),
        children: [
          NoteBox(icon: Icons.gpp_maybe_rounded, strong: true, text: s.disclaimer),
          const SizedBox(height: Space.xl),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xs),
            child: Text(s.dataSources, style: text.titleSmall),
          ),
          const SizedBox(height: Space.sm),
          Section(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final (icon, line) in credits) ...[
                Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(icon, size: 22, color: AppTheme.inkSoft),
                    const SizedBox(width: Space.md),
                    Expanded(child: Text(line, style: text.bodyMedium)),
                  ]),
                ),
                if (line != credits.last.$2) const Divider(),
              ],
            ]),
          ),
          const SizedBox(height: Space.lg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xs),
            child: Text('FloodSense · ${s.version(AppConfig.appVersion)}', style: text.bodySmall),
          ),
        ],
      ),
    );
  }
}
