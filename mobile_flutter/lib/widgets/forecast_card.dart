import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../models/flood_level.dart';
import '../models/prediction.dart';
import '../models/station.dart';
import '../services/prediction_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'level_widgets.dart';

/// A 6 h change smaller than this is shown as "steady".
const _steadyM = 0.05;

/// Opacity of the typical-error band and the predicted-area shading.
const _bandAlpha = 0.18;
const _areaAlpha = 0.05;

/// The LSTM's 12-hour forecast for a live station. Everything in this section
/// is a prediction, and is labelled as one; the observed reading lives in the
/// status block above.
class ForecastCard extends StatelessWidget {
  const ForecastCard({super.key, required this.app, required this.station});
  final AppState app;
  final Station station;

  @override
  Widget build(BuildContext context) {
    final s = app.s;
    final text = Theme.of(context).textTheme;
    final result = app.predictionFor(station);
    final loading = app.predictionLoading(station);

    Widget body;
    if (!app.predictionsConfigured) {
      body = Text(s.forecastNotConnected, style: text.bodyLarge);
    } else if (result == null) {
      body = loading
          ? Row(
              children: [
                const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
                const SizedBox(width: Space.md),
                Expanded(child: Text(s.forecastLoading, style: text.bodyLarge)),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.forecastFailed, style: text.bodyLarge),
                const SizedBox(height: Space.sm),
                OutlinedButton.icon(
                  onPressed: app.loadPredictions,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(s.retry),
                ),
              ],
            );
    } else {
      body = _ForecastBody(result: result, station: station, s: s);
    }

    return Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            s.forecastTitle,
            // Refresh is pull-down on the whole Home page; just show progress.
            trailing: result != null && loading
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : null,
          ),
          SourceLine(s.forecastSubtitle),
          const SizedBox(height: Space.md),
          body,
        ],
      ),
    );
  }
}

class _ForecastBody extends StatelessWidget {
  const _ForecastBody({required this.result, required this.station, required this.s});
  final PredictionResult result;
  final Station station;
  final S s;

  @override
  Widget build(BuildContext context) {
    final p = result.prediction;
    final text = Theme.of(context).textTheme;
    // Peak from the forecast itself (first highest hour), so the card never
    // depends on the stored peak fields matching the list.
    final peak = p.forecast.isEmpty
        ? LevelPoint(p.peakTime, p.peakLevel)
        : p.forecast.reduce((a, b) => b.level > a.level ? b : a);
    final peakLevel = station.classify(peak.level);
    final nowLevel = station.classify(p.observedLevel);
    final ageH = p.age(DateTime.now().toUtc()).inMinutes / 60;

    // First forecast hour that reaches the peak stage, if that is a rise.
    final firstRise = peakLevel > nowLevel
        ? p.forecast.firstWhere((pt) => station.classify(pt.level) == peakLevel, orElse: () => peak)
        : null;
    final summary = firstRise != null
        ? s.forecastReach(s.levelName(peakLevel), fmtTime(myt(firstRise.time)), fmtMetres(firstRise.level))
        : s.forecastStay(s.levelName(peakLevel), fmtMetres(peak.level), fmtTime(myt(peak.time)));

    final rmse6 = p.testRmse['6h'], rmse12 = p.testRmse['12h'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (result.fromCache) ...[
          NoteBox(icon: Icons.cloud_off_rounded, text: s.forecastCached(fmtDateTime(myt(p.issuedAt)))),
          const SizedBox(height: Space.md),
        ] else if (ageH > 3) ...[
          NoteBox(icon: Icons.schedule_rounded, strong: true, text: s.forecastStale(ageH.floor())),
          const SizedBox(height: Space.md),
        ],
        if (station.isDemoValue) ...[
          NoteBox(icon: Icons.science_rounded, color: AppTheme.demoTint, text: s.demoForecastNote),
          const SizedBox(height: Space.md),
        ],

        // Observed now vs predicted in 6 h, side by side.
        if (p.at(6) != null) ...[_NowVsSixHours(p: p, station: station, s: s), const SizedBox(height: Space.lg)],

        // Plain-language summary of the whole 12 h, marked with its highest stage.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StageSwatch(level: peakLevel),
            const SizedBox(width: Space.md),
            Expanded(child: Text(summary, style: text.titleMedium)),
          ],
        ),
        const SizedBox(height: Space.md),
        NoteBox(icon: Icons.info_outline_rounded, text: s.forecastCaveat),
        const SizedBox(height: Space.lg),

        // Chart
        Semantics(
          label: '${s.forecastTitle}. $summary',
          child: ExcludeSemantics(
            child: SizedBox(
              height: 220,
              child: CustomPaint(
                size: Size.infinite,
                painter: _ChartPainter(p, station, s, MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3)),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.lg,
          runSpacing: Space.xs,
          children: [
            _LegendLine(color: AppTheme.ink, label: s.observedLabel),
            _LegendLine(color: AppTheme.forecast, label: s.forecastLabel, dashed: true),
            if (rmse6 != null && rmse12 != null) _LegendBand(label: s.errorBand),
          ],
        ),
        const SizedBox(height: Space.lg),

        // Predicted level at 3 and 12 h (6 h is above), as rows that reflow.
        Text(s.predictedLevels, style: text.titleSmall),
        const SizedBox(height: Space.xs),
        for (final h in const [3, 12]) ...[
          if (p.at(h) != null) _HourRow(point: p.at(h)!, hours: h, station: station, s: s),
          if (h != 12) const Divider(),
        ],
        const SizedBox(height: Space.md),
        SourceLine('${s.updated}: ${fmtDateTime(myt(p.issuedAt))}'),
        if (rmse6 != null && rmse12 != null)
          SourceLine(s.forecastAccuracy(rmse6.toStringAsFixed(2), rmse12.toStringAsFixed(2))),
      ],
    );
  }
}

/// The last observation next to the 6 h prediction. Each side carries the
/// same line style as the chart (solid = observed, dashed = predicted).
class _NowVsSixHours extends StatelessWidget {
  const _NowVsSixHours({required this.p, required this.station, required this.s});
  final Prediction p;
  final Station station;
  final S s;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final at6 = p.at(6)!;
    final d = at6.level - p.observedLevel;
    final (IconData trendIcon, String trend) = d >= _steadyM
        ? (Icons.trending_up_rounded, s.trendRising(fmtMetres(d)))
        : d <= -_steadyM
        ? (Icons.trending_down_rounded, s.trendFalling(fmtMetres(-d)))
        : (Icons.trending_flat_rounded, s.trendSteady);

    Widget side({
      required bool predicted,
      required String label,
      required DateTime time,
      required double level,
      Widget? extra,
    }) {
      final lvl = station.classify(level);
      return Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _LineGlyph(color: predicted ? AppTheme.forecast : AppTheme.ink, dashed: predicted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(label, style: text.bodySmall!.copyWith(color: AppTheme.ink)),
                ),
              ],
            ),
            // Time on its own line on both sides, so the values line up.
            Text(fmtTime(myt(time)), style: text.bodySmall),
            const SizedBox(height: Space.xs),
            Text(
              fmtMetres(level),
              style: text.headlineSmall!.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            const SizedBox(height: Space.xs),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StageSwatch(level: lvl, size: 20),
                const SizedBox(width: 6),
                Flexible(child: Text(s.levelName(lvl), style: text.bodyMedium)),
              ],
            ),
            ?extra,
          ],
        ),
      );
    }

    final now = side(predicted: false, label: s.observedLabel, time: p.basedOn, level: p.observedLevel);
    final later = side(
      predicted: true,
      label: s.predictedIn6,
      time: at6.time,
      level: at6.level,
      extra: Padding(
        padding: const EdgeInsets.only(top: Space.xs),
        child: Row(
          children: [
            Icon(trendIcon, size: 20, color: AppTheme.ink),
            const SizedBox(width: 6),
            Expanded(child: Text(trend, style: text.bodyMedium)),
          ],
        ),
      ),
    );

    return Semantics(
      container: true,
      label:
          '${s.observedLabel} ${fmtTime(myt(p.basedOn))}: ${fmtMetres(p.observedLevel)}. '
          '${s.predictedIn6} ${fmtTime(myt(at6.time))}: ${fmtMetres(at6.level)}. $trend',
      child: ExcludeSemantics(
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: AppTheme.divider),
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: AppTheme.largeText(context)
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [now, const Divider(), later])
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: now),
                      const VerticalDivider(width: 1, color: AppTheme.divider),
                      Expanded(child: later),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _HourRow extends StatelessWidget {
  const _HourRow({required this.point, required this.hours, required this.station, required this.s});
  final LevelPoint point;
  final int hours;
  final Station station;
  final S s;

  @override
  Widget build(BuildContext context) {
    final lvl = station.classify(point.level);
    final text = Theme.of(context).textTheme;
    final when = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: s.inHours(hours),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(text: '  ${fmtTime(myt(point.time))}', style: text.bodySmall),
        ],
      ),
      style: text.bodyLarge,
    );
    final value = Text(
      fmtMetres(point.level),
      style: text.titleMedium!.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
    final stage = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        StageSwatch(level: lvl, size: 22),
        const SizedBox(width: 6),
        Text(s.levelName(lvl), style: text.bodyMedium),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: AppTheme.largeText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                when,
                const SizedBox(height: Space.xs),
                Wrap(
                  spacing: Space.md,
                  runSpacing: Space.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [value, stage],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: when),
                value,
                const SizedBox(width: Space.md),
                SizedBox(width: 112, child: stage),
              ],
            ),
    );
  }
}

/// A short solid or dashed line, matching the chart's line styles.
class _LineGlyph extends StatelessWidget {
  const _LineGlyph({required this.color, this.dashed = false});
  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 3,
      child: dashed
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(width: 9, color: color),
                Container(width: 9, color: color),
              ],
            )
          : ColoredBox(color: color),
    );
  }
}

class _LegendBand extends StatelessWidget {
  const _LegendBand({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 24, height: 12, color: AppTheme.forecast.withValues(alpha: _bandAlpha)),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: AppTheme.ink)),
      ],
    );
  }
}

class _LegendLine extends StatelessWidget {
  const _LegendLine({required this.color, required this.label, this.dashed = false});
  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _LineGlyph(color: color, dashed: dashed),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: AppTheme.ink)),
      ],
    );
  }
}

/// Observed (last 24 h, solid navy) + predicted (next 12 h, dashed teal) with
/// the Waspada / Amaran / Bahaya lines and a "Now" marker.
class _ChartPainter extends CustomPainter {
  _ChartPainter(this.p, this.station, this.s, this.fontScale);
  final Prediction p;
  final Station station;
  final S s;
  final double fontScale;

  @override
  void paint(Canvas canvas, Size size) {
    final fs = 12.5 * fontScale;
    final left = 36 + 12 * fontScale, right = 8.0, top = 8.0, bottom = 14 + fs;
    final w = size.width - left - right, h = size.height - top - bottom;

    final t0 = p.basedOn.subtract(const Duration(hours: 24));
    final t1 = p.basedOn.add(Duration(hours: p.forecast.length));
    final pad = p.testRmse['12h'] ?? 0; // room for the error band
    final all = [
      ...p.recent.map((e) => e.level),
      ...p.forecast.map((e) => e.level + pad),
      ...p.forecast.map((e) => e.level - pad),
      p.observedLevel,
    ];
    var lo = all.reduce((a, b) => a < b ? a : b) - 0.2;
    var hi = all.reduce((a, b) => a > b ? a : b) + 0.2;
    if (hi < station.alertLevel + 0.1) hi = station.alertLevel + 0.1; // always show the Waspada line
    if (hi - lo < 1) lo = hi - 1;

    double x(DateTime t) => left + w * t.difference(t0).inMinutes / t1.difference(t0).inMinutes;
    double y(double v) => top + h * (1 - (v - lo) / (hi - lo));

    final grid = Paint()
      ..color = AppTheme.divider
      ..strokeWidth = 1;
    final label = TextStyle(fontSize: fs, color: AppTheme.inkSoft);

    // Y grid + labels every 0.5 m
    final start = (lo * 2).ceil() / 2;
    for (var v = start; v <= hi; v += 0.5) {
      canvas.drawLine(Offset(left, y(v)), Offset(left + w, y(v)), grid);
      _text(canvas, '${v.toStringAsFixed(1)} m', Offset(0, y(v) - fs * 0.65), label);
    }

    // Threshold lines in the JPS colour; the label (ink, with a swatch) names
    // the stage, so the line never relies on colour alone.
    for (final (lvl, value) in [
      (FloodLevel.alert, station.alertLevel),
      (FloodLevel.warning, station.warningLevel),
      (FloodLevel.danger, station.dangerLevel),
    ]) {
      if (value > hi || value < lo) continue;
      final style = LevelStyle.of(lvl);
      _dashed(
        canvas,
        Offset(left, y(value)),
        Offset(left + w, y(value)),
        Paint()
          ..color = style.background
          ..strokeWidth = 3,
        8,
        4,
      );
      final ly = y(value) - fs - 6;
      final sw = fs * 0.8;
      final r = Rect.fromLTWH(left + 4, ly + (fs * 1.2 - sw) / 2, sw, sw);
      canvas.drawRect(r, Paint()..color = style.background);
      canvas.drawRect(
        r,
        Paint()
          ..color = Colors.black26
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      _text(
        canvas,
        s.levelName(lvl),
        Offset(r.right + 4, ly),
        TextStyle(fontSize: fs, fontWeight: FontWeight.w600, color: AppTheme.ink),
      );
    }

    final xn = x(p.basedOn);

    // Predicted area: a faint wash right of "Now", so the eye separates the
    // observed past from the predicted future even without the legend.
    canvas.drawRect(
      Rect.fromLTRB(xn, top, left + w, top + h),
      Paint()..color = AppTheme.forecast.withValues(alpha: _areaAlpha),
    );

    // Typical-error band around the prediction, from the model's own test
    // RMSE (6 h value for hours 1-6, 12 h value for 7-12). It is the average
    // test error, not a guaranteed range.
    final e6 = p.testRmse['6h'], e12 = p.testRmse['12h'];
    if (e6 != null && e12 != null && p.forecast.isNotEmpty) {
      double err(int i) => i < 6 ? e6 : e12; // forecast[i] is hour i + 1
      final band = ui.Path()..moveTo(xn, y(p.observedLevel));
      for (var i = 0; i < p.forecast.length; i++) {
        band.lineTo(x(p.forecast[i].time), y(p.forecast[i].level + err(i)));
      }
      for (var i = p.forecast.length - 1; i >= 0; i--) {
        band.lineTo(x(p.forecast[i].time), y(p.forecast[i].level - err(i)));
      }
      band.close();
      canvas.drawPath(band, Paint()..color = AppTheme.forecast.withValues(alpha: _bandAlpha));
    }

    // Now marker
    canvas.drawLine(
      Offset(xn, top),
      Offset(xn, top + h),
      Paint()
        ..color = AppTheme.inkSoft
        ..strokeWidth = 1,
    );
    _text(
      canvas,
      s.nowShort,
      Offset(xn - fs, top + h + 6),
      label.copyWith(fontWeight: FontWeight.w600, color: AppTheme.ink),
    );
    _text(canvas, '-24h', Offset(left - 6, top + h + 6), label);
    _text(canvas, '+12h', Offset(left + w - fs * 2.6, top + h + 6), label);

    // Observed
    if (p.recent.length > 1) {
      final path = ui.Path()..moveTo(x(p.recent.first.time), y(p.recent.first.level));
      for (final pt in p.recent.skip(1)) {
        path.lineTo(x(pt.time), y(pt.level));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = AppTheme.ink
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Predicted (dashed), starting from the last observation
    final fc = Paint()
      ..color = AppTheme.forecast
      ..strokeWidth = 3;
    var prev = Offset(xn, y(p.observedLevel));
    for (final pt in p.forecast) {
      final next = Offset(x(pt.time), y(pt.level));
      _dashed(canvas, prev, next, fc, 7, 4);
      prev = next;
    }
    canvas.drawCircle(Offset(xn, y(p.observedLevel)), 4.5, Paint()..color = AppTheme.ink);
  }

  void _text(Canvas c, String t, Offset o, TextStyle st) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: st),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, o);
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p, double dash, double gap) {
    final d = (b - a).distance;
    if (d == 0) return;
    final dir = (b - a) / d;
    var pos = 0.0;
    while (pos < d) {
      final end = (pos + dash).clamp(0, d).toDouble();
      c.drawLine(a + dir * pos, a + dir * end, p);
      pos = end + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => old.p != p || old.s.lang != s.lang || old.fontScale != fontScale;
}
