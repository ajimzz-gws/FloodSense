import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../models/flood_level.dart';
import '../models/station.dart';
import '../theme/app_theme.dart';

String fmtMetres(double m) => '${m.toStringAsFixed(2)} m';

String _two(int n) => n.toString().padLeft(2, '0');

String fmtDateTime(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year} ${fmtTime(d)}';

String fmtTime(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

const _tabular = [FontFeature.tabularFigures()];

/// Stage badge: icon + stage word on the JPS stage colour.
class LevelChip extends StatelessWidget {
  const LevelChip({super.key, required this.level, required this.s, this.large = false});
  final FloodLevel level;
  final S s;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final st = LevelStyle.of(level);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 12 : 8, vertical: large ? 6 : 4),
      decoration: BoxDecoration(
        color: st.background,
        borderRadius: BorderRadius.circular(Radii.sm),
        // Keeps the pale stages (Waspada, Normal) visible on white.
        border: Border.all(color: Colors.black.withValues(alpha: 0.18)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(st.icon, color: st.foreground, size: large ? 22 : 18),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            s.levelName(level),
            style: TextStyle(color: st.foreground, fontWeight: FontWeight.w600, fontSize: large ? 18 : 15),
          ),
        ),
      ]),
    );
  }
}

/// Square stage marker (colour + icon) to sit next to ink text.
class StageSwatch extends StatelessWidget {
  const StageSwatch({super.key, required this.level, this.size = 28});
  final FloodLevel level;
  final double size;

  @override
  Widget build(BuildContext context) {
    final st = LevelStyle.of(level);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: st.background,
        borderRadius: BorderRadius.circular(Radii.sm),
        border: Border.all(color: Colors.black.withValues(alpha: 0.18)),
      ),
      child: Icon(st.icon, color: st.foreground, size: size * 0.64),
    );
  }
}

/// A white section with a hairline border. Home and Settings group content in
/// these; inside a section, use dividers rather than nested boxes.
class Section extends StatelessWidget {
  const Section({super.key, required this.child, this.padding = const EdgeInsets.all(Space.lg)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  // semanticContainer: false keeps each row its own TalkBack node; a Card
  // otherwise merges everything inside it into one.
  Widget build(BuildContext context) =>
      Card(semanticContainer: false, child: Padding(padding: padding, child: child));
}

/// Section title, optional trailing widget (progress, action).
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
      ?trailing,
    ]);
  }
}

/// Small grey line under a section title or value: where the data comes from
/// and when. Every data block carries one.
class SourceLine extends StatelessWidget {
  const SourceLine(this.text, {super.key, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    if (icon == null) return Text(text, style: style);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 16, color: AppTheme.inkSoft),
      ),
      const SizedBox(width: Space.xs),
      Expanded(child: Text(text, style: style)),
    ]);
  }
}

/// Small grey outlined tag, e.g. "Sample data".
class InfoTag extends StatelessWidget {
  const InfoTag(this.text, {super.key, this.icon = Icons.info_outline});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: AppTheme.border),
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: AppTheme.inkSoft),
        const SizedBox(width: Space.xs),
        Flexible(
          child: Text(text,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.inkSoft)),
        ),
      ]),
    );
  }
}

/// "DEMO" label for anything made up by Demo mode (same purple as the bar).
class DemoTagChip extends StatelessWidget {
  const DemoTagChip({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.demo,
        border: Border.all(color: Colors.white, width: 2),
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.science_rounded, size: 20, color: Colors.white),
        const SizedBox(width: 6),
        Flexible(
          child: Text(label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
        ),
      ]),
    );
  }
}

/// Horizontal bar coloured by the four ranges, with a marker for "now".
class LevelGauge extends StatelessWidget {
  const LevelGauge({super.key, required this.station, required this.s});
  final Station station;
  final S s;

  @override
  Widget build(BuildContext context) {
    final st = station;
    final lo = [st.normalLevel - 0.6, st.currentLevel - 0.3].reduce((a, b) => a < b ? a : b);
    final hi = [st.dangerLevel + 0.4, st.currentLevel + 0.3].reduce((a, b) => a > b ? a : b);
    double frac(double v) => ((v - lo) / (hi - lo)).clamp(0.0, 1.0);

    final segments = <(double, double, FloodLevel)>[
      (lo, st.alertLevel, FloodLevel.normal),
      (st.alertLevel, st.warningLevel, FloodLevel.alert),
      (st.warningLevel, st.dangerLevel, FloodLevel.warning),
      (st.dangerLevel, hi, FloodLevel.danger),
    ];
    final labelStyle = TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.w600,
      fontSize: MediaQuery.textScalerOf(context).scale(14).clamp(14.0, 20.0),
      fontFeatures: _tabular,
    );

    return Semantics(
      label: '${s.waterLevel} ${fmtMetres(st.currentLevel)}, ${s.levelName(st.level)}',
      child: ExcludeSemantics(
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          final x = frac(st.currentLevel) * w;
          final labelH = labelStyle.fontSize! * 1.6;
          final labelW = labelStyle.fontSize! * 6;
          final labelLeft = (x - labelW / 2).clamp(0.0, (w - labelW).clamp(0.0, w));
          final barTop = labelH + 14;
          return SizedBox(
            height: barTop + 24,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned(
                left: labelLeft,
                top: 0,
                width: labelW,
                height: labelH,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: AppTheme.ink, borderRadius: BorderRadius.circular(Radii.sm)),
                  child: Text(fmtMetres(st.currentLevel),
                      textScaler: TextScaler.noScaling, style: labelStyle, maxLines: 1),
                ),
              ),
              Positioned(
                left: x - 12,
                top: labelH - 6,
                child: const Icon(Icons.arrow_drop_down, size: 24, color: AppTheme.ink),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: barTop,
                height: 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.sm),
                  child: Row(children: [
                    for (final (a, b, l) in segments)
                      Expanded(
                        flex: ((frac(b) - frac(a)) * 1000).round().clamp(1, 1000),
                        child: Container(color: LevelStyle.of(l).background),
                      ),
                  ]),
                ),
              ),
              Positioned(
                left: x - 2,
                top: barTop - 4,
                width: 4,
                height: 24,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.ink,
                    border: Border.all(color: Colors.white, width: 1),
                  ),
                ),
              ),
            ]),
          );
        }),
      ),
    );
  }
}

/// Table of thresholds, highest first, with the current row marked.
class ThresholdTable extends StatelessWidget {
  const ThresholdTable({super.key, required this.station, required this.s});
  final Station station;
  final S s;

  @override
  Widget build(BuildContext context) {
    final current = station.level;
    final rows = FloodLevel.values.reversed.toList();
    return Column(children: [
      for (final l in rows) ...[
        Container(
          color: l == current ? LevelStyle.of(l).tint : null,
          padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.sm),
          child: Row(children: [
            StageSwatch(level: l),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.levelName(l),
                    style: TextStyle(
                        fontSize: 17, fontWeight: l == current ? FontWeight.w600 : FontWeight.w400)),
                if (l == current)
                  Text(s.nowShort, style: Theme.of(context).textTheme.bodySmall)
                else if (l == FloodLevel.normal)
                  Text(s.usualLevel(fmtMetres(station.normalLevel)), style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            Text(
              l == FloodLevel.normal
                  ? '< ${fmtMetres(station.alertLevel)}'
                  : '≥ ${fmtMetres(station.thresholdFor(l))}',
              style: const TextStyle(fontSize: 17, fontFeatures: _tabular),
            ),
          ]),
        ),
        if (l != rows.last) const Divider(),
      ],
    ]);
  }
}

/// Full-width message with an icon (offline / stale / heavy-rain notes).
/// [strong] adds a dark edge and bold text, for things the user must not miss
/// (e.g. an old reading). It never uses a stage colour.
class NoteBox extends StatelessWidget {
  const NoteBox({
    super.key,
    required this.icon,
    required this.text,
    this.color = AppTheme.note,
    this.strong = false,
  });
  final IconData icon;
  final Color color;
  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: color,
        // A one-sided border cannot have rounded corners in Flutter.
        borderRadius: strong ? null : BorderRadius.circular(Radii.md),
        border: strong ? const Border(left: BorderSide(color: AppTheme.ink, width: 4)) : null,
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 24, color: AppTheme.ink),
        const SizedBox(width: Space.sm + 2),
        Expanded(
          child: Text(text,
              style: TextStyle(
                  fontSize: 16,
                  height: 1.35,
                  color: AppTheme.ink,
                  fontWeight: strong ? FontWeight.w600 : FontWeight.w400)),
        ),
      ]),
    );
  }
}
