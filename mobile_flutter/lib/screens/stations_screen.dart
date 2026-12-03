import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/strings.dart';
import '../models/station.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/level_widgets.dart';

class StationsScreen extends StatelessWidget {
  const StationsScreen({super.key, required this.onChosen});
  final VoidCallback onChosen;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    final text = Theme.of(context).textTheme;
    final stations = app.stations;

    return Scaffold(
      appBar: AppBar(title: Text(s.stationsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xl),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xs),
            child: Text(s.tapToChoose, style: text.bodyMedium!.copyWith(color: AppTheme.inkSoft)),
          ),
          const SizedBox(height: Space.md),
          Section(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final st in stations) ...[
                  _StationRow(
                    station: st,
                    s: s,
                    selected: st.id == app.myStation.id,
                    km: app.distanceKm(st),
                    onTap: () {
                      app.setMyStation(st.id);
                      onChosen();
                    },
                  ),
                  if (st != stations.last) const Divider(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StationRow extends StatelessWidget {
  const _StationRow({
    required this.station,
    required this.s,
    required this.selected,
    required this.km,
    required this.onTap,
  });
  final Station station;
  final S s;
  final bool selected;
  final double? km;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final st = station;
    final text = Theme.of(context).textTheme;
    final hasReading = st.hasReading;

    // One status tag: what kind of data this is.
    final (IconData tagIcon, String tag) = st.isDemoValue
        ? (Icons.tune_rounded, s.demoValue)
        : st.isSample
        ? (Icons.info_outline, s.sampleData)
        : hasReading
        ? (Icons.sensors_rounded, s.liveData)
        : (Icons.sensors_off_rounded, s.noReading);
    final place = km == null ? null : (km! < 0.1 ? s.youAreHere : s.kmAway(km!.toStringAsFixed(1)));

    final large = AppTheme.largeText(context);
    final level = !hasReading
        ? Text('—', style: text.titleMedium)
        : large
        // Under the name at large sizes: "1.19 m · Normal", left-aligned.
        ? Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: fmtMetres(st.currentLevel),
                  style: text.titleMedium!.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
                TextSpan(text: ' · ${s.levelName(st.level)}', style: text.bodyMedium),
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                fmtMetres(st.currentLevel),
                style: text.titleMedium!.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              Text(s.levelName(st.level), style: text.bodyMedium),
            ],
          );

    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: selected
              ? const BoxDecoration(
                  border: Border(left: BorderSide(color: AppTheme.teal, width: 4)),
                )
              : null,
          padding: EdgeInsets.fromLTRB(selected ? Space.md : Space.lg, Space.md, Space.lg, Space.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: hasReading
                    ? StageSwatch(level: st.level, size: 32)
                    : const SizedBox(
                        width: 32,
                        height: 32,
                        child: Icon(Icons.sensors_off_rounded, color: AppTheme.inkSoft),
                      ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(st.shortName, style: text.titleMedium),
                    Text('${st.river} · ${st.district}', style: text.bodySmall),
                    const SizedBox(height: Space.xs),
                    Wrap(
                      spacing: Space.sm,
                      runSpacing: Space.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (selected)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.place_rounded, size: 18, color: AppTheme.tealText),
                              const SizedBox(width: 2),
                              Text(
                                s.myStation,
                                style: text.bodySmall!.copyWith(color: AppTheme.tealText, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        InfoTag(tag, icon: tagIcon),
                        if (place != null) Text(place, style: text.bodySmall),
                      ],
                    ),
                    // At large text sizes the level moves under the name.
                    if (large) ...[const SizedBox(height: Space.xs), level],
                  ],
                ),
              ),
              if (!large) ...[const SizedBox(width: Space.md), level],
            ],
          ),
        ),
      ),
    );
  }
}
