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

/// Home, ordered by what matters most in a flood:
///   1. status + what to do (one card)   2. am I affected (one line)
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

    return Scaffold(
      appBar: AppBar(title: const Text('FloodSense')),
      body: RefreshIndicator(
        onRefresh: app.refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            // ---- Station header (with Change station right here) ----
            Text(s.myStation.toUpperCase(),
                style: text.bodySmall!.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1)),
            const SizedBox(height: 4),
            Text(st.name, style: text.headlineSmall),
            Text('${st.river} · ${st.district}',
                style: text.bodyMedium!.copyWith(color: AppTheme.inkSoft)),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                onPressed: widget.onChangeStation,
                icon: const Icon(Icons.swap_horiz_rounded, size: 24),
                label: Text(s.changeStation,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              if (st.isSample) InfoTag(s.sampleData),
            ]),
            const SizedBox(height: 6),

            // ---- 1. Status + what to do ----
            _StatusCard(station: st, s: s),
            const SizedBox(height: 10),

            // ---- 2. Am I affected? ----
            _AreaLine(app: app),
            const SizedBox(height: 12),

            // ---- 3. LSTM river level forecast (live stations) ----
            if (st.liveForecast) ...[
              ForecastCard(app: app, station: st),
              const SizedBox(height: 12),
            ],

            // ---- 4. Weather (MET Malaysia) ----
            WeatherCard(app: app, station: st),
            const SizedBox(height: 12),

            // ---- 5. Level details: gauge always, table on demand ----
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.water_rounded, size: 26, color: AppTheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(s.levelsTitle, style: text.titleLarge)),
                  ]),
                  const SizedBox(height: 12),
                  LevelGauge(station: st, s: s),
                  if (_showLevels) ...[
                    const SizedBox(height: 14),
                    ThresholdTable(station: st, s: s),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                      onPressed: () => setState(() => _showLevels = !_showLevels),
                      icon: Icon(_showLevels ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                          size: 28),
                      label: Text(_showLevels ? s.hideLevels : s.showLevels,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            Text(st.liveForecast && st.hasLiveReading ? s.sourceLive : s.dataSource,
                style: text.bodySmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// The level, the stage, WHEN it was read, and what to do - in one card, so
/// the instruction is never more than a glance away from the alert.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.station, required this.s});
  final Station station;
  final S s;

  @override
  Widget build(BuildContext context) {
    final st = station;
    final level = st.level;
    final style = LevelStyle.of(level);
    final fg = style.foreground;

    final String when;
    if (st.isDemoValue) {
      when = s.demoValueNote;
    } else if (st.liveForecast && st.hasLiveReading) {
      final t = st.updatedAt; // Malaysian time
      final today = myt(DateTime.now().toUtc()); // not the phone's own zone
      final sameDay = t.year == today.year && t.month == today.month && t.day == today.day;
      when = s.liveAsOf(sameDay ? fmtTime(t) : fmtDateTime(t));
    } else {
      when = s.readingOf(fmtDateTime(st.updatedAt));
    }

    return Semantics(
      container: true,
      label: '${s.levelName(level)}. ${s.waterLevel} ${fmtMetres(st.currentLevel)}. $when. '
          '${s.whatToDo}: ${s.levelAdvice(level)}',
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: style.background, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(style.icon, size: 64, color: fg),
              const SizedBox(width: 14),
              Expanded(
                child: Text(s.levelName(level).toUpperCase(),
                    style: TextStyle(color: fg, fontSize: 38, fontWeight: FontWeight.w900, letterSpacing: 1)),
              ),
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Text(s.waterLevel,
                    style: TextStyle(color: fg, fontSize: 20, fontWeight: FontWeight.w600)),
              ),
              Text(fmtMetres(st.currentLevel),
                  style: TextStyle(color: fg, fontSize: 40, fontWeight: FontWeight.w900)),
            ]),
            Row(children: [
              Icon(st.isDemoValue
                      ? Icons.tune_rounded
                      : (st.liveForecast && st.hasLiveReading ? Icons.sensors_rounded : Icons.schedule_rounded),
                  size: 18, color: fg),
              const SizedBox(width: 6),
              Text(when, style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 14),
            // What to do, on a white panel so it reads clearly on any colour.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.directions_run_rounded, size: 28, color: AppTheme.ink),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.whatToDo,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.inkSoft)),
                    const SizedBox(height: 2),
                    Text(s.levelAdvice(level),
                        style: const TextStyle(fontSize: 20, height: 1.35, color: AppTheme.ink,
                            fontWeight: FontWeight.w600)),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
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
    var icon = Icons.my_location_rounded;
    var tint = const Color(0xFFE8F0FB);
    final d = app.distanceKm(st);
    final located = app.pretendAtStationId != null || app.locationStatus == LocationStatus.on;

    if (!located || d == null) {
      msg = app.locationStatus == LocationStatus.waiting ? s.locationWaiting : s.locationOff;
      icon = Icons.location_disabled_rounded;
      tint = const Color(0xFFECEFF1);
    } else {
      final inZone = app.isInZone(st);
      msg = d < 0.1
          ? s.atStation(r)
          : (inZone ? s.inZone(d.toStringAsFixed(1), r) : s.outZone(d.toStringAsFixed(1), r));
      if (app.pretendAtStationId != null) msg = '${s.pretendingHere} $msg';
      if (inZone && st.level >= FloodLevel.alert) {
        icon = Icons.warning_amber_rounded;
        tint = LevelStyle.of(st.level).background.withValues(alpha: 0.22);
      } else if (inZone) {
        icon = Icons.place_rounded;
      } else {
        icon = Icons.check_circle_outline_rounded;
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(16)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 26, color: AppTheme.ink),
        const SizedBox(width: 10),
        Expanded(child: Text(msg, style: const TextStyle(fontSize: 17, height: 1.35, color: AppTheme.ink))),
      ]),
    );
  }
}
