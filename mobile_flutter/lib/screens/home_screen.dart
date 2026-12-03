import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/strings.dart';
import '../models/flood_level.dart';
import '../models/prediction.dart' show myt;
import '../models/station.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/forecast_card.dart';
import '../widgets/level_widgets.dart';
import '../widgets/weather_card.dart';

/// A live reading older than this gets a prominent warning on Home.
const _staleReadingHours = 3;

/// Home, ordered by what matters most in a flood:
///   1. status + what to do (one block)   2. am I affected (one line)
///   3. river forecast   4. weather   5. level details (folded)
/// Pull down anywhere to refresh. Demo mode lives in Settings.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onChangeStation});
  final VoidCallback onChangeStation;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _showLevels = false;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    final st = app.myStation;
    final text = Theme.of(context).textTheme;
    final hasReading = st.hasReading;

    return Scaffold(
      appBar: AppBar(title: const Text('FloodSense')),
      body: RefreshIndicator(
        onRefresh: app.refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xl),
          children: [
            // ---- Location: the place name people know, river underneath ----
            Text(s.myStation, style: text.titleSmall),
            const SizedBox(height: 2),
            Text(st.shortName, style: text.headlineMedium),
            Text('${st.river} · ${st.district}', style: text.bodyMedium!.copyWith(color: AppTheme.inkSoft)),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: Space.sm, children: [
              TextButton.icon(
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: Space.xs)),
                onPressed: widget.onChangeStation,
                icon: const Icon(Icons.swap_horiz_rounded, size: 22),
                label: Text(s.changeStation),
              ),
              if (st.isSample) InfoTag(s.sampleData),
            ]),
            const SizedBox(height: Space.xs),

            // ---- 1. Status + what to do ----
            hasReading
                ? _StatusCard(station: st, s: s)
                : _NoReadingCard(s: s, loading: app.predictionLoading(st)),
            const SizedBox(height: Space.md),

            // ---- 2. Am I affected? ----
            _AreaLine(app: app),
            const SizedBox(height: Space.md),

            // ---- 3. LSTM river level forecast (live stations) ----
            if (st.liveForecast) ...[
              ForecastCard(app: app, station: st),
              const SizedBox(height: Space.md),
            ],

            // ---- 4. Weather (MET Malaysia) ----
            WeatherCard(app: app, station: st),
            const SizedBox(height: Space.md),

            // ---- 5. Level details: gauge always, table on demand ----
            Section(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SectionHeader(s.levelsTitle),
                SourceLine(s.officialName(st.name)),
                const SizedBox(height: Space.md),
                if (hasReading) ...[
                  LevelGauge(station: st, s: s),
                  const SizedBox(height: Space.sm),
                ],
                if (_showLevels || !hasReading) ...[
                  const SizedBox(height: Space.sm),
                  ThresholdTable(station: st, s: s),
                ],
                if (hasReading)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _showLevels = !_showLevels),
                      icon: Icon(_showLevels ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 24),
                      label: Text(_showLevels ? s.hideLevels : s.showLevels),
                    ),
                  ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// The level, the stage, WHEN and WHERE it was read, and what to do, in one
/// block, so the instruction is never more than a glance away from the stage.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.station, required this.s});
  final Station station;
  final S s;

  @override
  Widget build(BuildContext context) {
    final st = station;
    final level = st.level;
    final style = LevelStyle.of(level);
    final text = Theme.of(context).textTheme;
    final nowMyt = myt(DateTime.now().toUtc()); // not the phone's own zone

    final String when;
    final IconData whenIcon;
    if (st.isDemoValue) {
      when = s.demoValueNote;
      whenIcon = Icons.tune_rounded;
    } else if (st.hasLiveReading) {
      final t = st.updatedAt; // Malaysian time
      final sameDay = t.year == nowMyt.year && t.month == nowMyt.month && t.day == nowMyt.day;
      when = s.observedBy(sameDay ? fmtTime(t) : fmtDateTime(t));
      whenIcon = Icons.sensors_rounded;
    } else {
      when = s.readingOf(fmtDateTime(st.updatedAt));
      whenIcon = Icons.schedule_rounded;
    }
    final ageH = nowMyt.difference(st.updatedAt).inMinutes / 60;
    final stale = st.hasLiveReading && !st.isDemoValue && ageH > _staleReadingHours;

    return Semantics(
      container: true,
      label: '${s.levelName(level)}. ${s.waterLevel} ${fmtMetres(st.currentLevel)}. $when. '
          '${stale ? '${s.readingStale(ageH.floor())} ' : ''}'
          '${s.whatToDo}: ${s.levelAdvice(level)}',
      child: ExcludeSemantics(
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Stage band: the classification, in the JPS colour.
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              color: style.background,
              padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
              child: Row(children: [
                Icon(style.icon, size: 32, color: style.foreground),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(s.levelName(level),
                      style: TextStyle(color: style.foreground, fontSize: 26, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
            // Body on the stage's soft tint, so the level and the advice read
            // as part of the classification, with dark text (>= 11.6:1).
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              color: style.tint,
              padding: const EdgeInsets.all(Space.lg),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: Space.md,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(s.waterLevel, style: text.bodyLarge!.copyWith(color: AppTheme.inkSoft)),
                    ),
                    Text(fmtMetres(st.currentLevel),
                        style: text.displaySmall!.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  ],
                ),
                const SizedBox(height: Space.xs),
                SourceLine(when, icon: whenIcon),
                if (stale) ...[
                  const SizedBox(height: Space.md),
                  NoteBox(icon: Icons.history_rounded, strong: true, text: s.readingStale(ageH.floor())),
                ],
                const Padding(padding: EdgeInsets.symmetric(vertical: Space.md), child: Divider()),
                Text(s.whatToDo, style: text.titleSmall),
                const SizedBox(height: Space.xs),
                Text(s.levelAdvice(level), style: text.bodyLarge!.copyWith(fontWeight: FontWeight.w500)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A live station before its first reading: say so, show no stage or level.
class _NoReadingCard extends StatelessWidget {
  const _NoReadingCard({required this.s, required this.loading});
  final S s;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Section(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          loading
              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
              : const Icon(Icons.sensors_off_rounded, size: 26, color: AppTheme.inkSoft),
          const SizedBox(width: Space.md),
          Expanded(child: Text(s.noReading, style: text.titleLarge)),
        ]),
        const SizedBox(height: Space.sm),
        Text(s.noReadingBody, style: text.bodyMedium),
        const SizedBox(height: Space.sm),
        SourceLine(s.sourceJps),
      ]),
    );
  }
}

/// One line: am I inside this station's alert zone?
class _AreaLine extends StatelessWidget {
  const _AreaLine({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final s = app.s;
    final st = app.myStation;
    final r = st.zoneRadiusKm.toStringAsFixed(0);

    String msg;
    Widget lead = const Icon(Icons.my_location_rounded, size: 24, color: AppTheme.ink);
    var emphasis = false;
    final d = app.distanceKm(st);
    final located = app.pretendAtStationId != null || app.locationStatus == LocationStatus.on;

    if (!located || d == null) {
      msg = app.locationStatus == LocationStatus.waiting ? s.locationWaiting : s.locationOff;
      lead = const Icon(Icons.location_disabled_rounded, size: 24, color: AppTheme.inkSoft);
    } else {
      final inZone = app.isInZone(st);
      msg = d < 0.1
          ? s.atStation(r)
          : (inZone ? s.inZone(d.toStringAsFixed(1), r) : s.outZone(d.toStringAsFixed(1), r));
      if (app.pretendAtStationId != null) msg = '${s.pretendingHere} $msg';
      if (inZone && st.hasReading && st.level >= FloodLevel.alert) {
        lead = StageSwatch(level: st.level, size: 26);
        emphasis = true;
      } else if (inZone) {
        lead = const Icon(Icons.place_rounded, size: 24, color: AppTheme.ink);
      } else {
        lead = const Icon(Icons.check_circle_outline_rounded, size: 24, color: AppTheme.ink);
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        lead,
        const SizedBox(width: Space.md),
        Expanded(
          child: Text(msg,
              style: TextStyle(
                  fontSize: 16,
                  height: 1.4,
                  color: AppTheme.ink,
                  fontWeight: emphasis ? FontWeight.w600 : FontWeight.w400)),
        ),
      ]),
    );
  }
}
