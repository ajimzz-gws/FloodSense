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

String _hhmm(DateTime utc) {
  final d = myt(utc);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// The LSTM's 12-hour forecast for a live station.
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
          ? Row(children: [
              const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
              const SizedBox(width: 14),
              Text(s.forecastLoading, style: text.bodyLarge),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.forecastFailed, style: text.bodyLarge),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: app.loadPredictions,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(s.retry),
              ),
            ]);
    } else {
      body = _ForecastBody(result: result, station: station, s: s);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.insights_rounded, size: 26, color: AppTheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(s.forecastTitle, style: text.titleLarge)),
            // Refresh is pull-down on the whole Home page; just show progress.
            if (result != null && loading)
              const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          ]),
          Text(s.forecastSubtitle, style: text.bodySmall),
          const SizedBox(height: 12),
          body,
        ]),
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
    final peakLevel = station.classify(p.peakLevel);
    final nowLevel = station.classify(p.observedLevel);
    final ageH = p.age(DateTime.now().toUtc()).inMinutes / 60;

    // First forecast hour that reaches a higher stage than now, if any.
    LevelPoint? firstRise;
    if (peakLevel > nowLevel) {
      firstRise = p.forecast.firstWhere((pt) => station.classify(pt.level) == peakLevel);
    }
    final style = LevelStyle.of(peakLevel);
    final summary = firstRise != null
        ? s.forecastReach(s.levelName(peakLevel), _hhmm(firstRise.time), fmtMetres(firstRise.level))
        : s.forecastStay(s.levelName(peakLevel), fmtMetres(p.peakLevel), _hhmm(p.peakTime));

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (result.fromCache) ...[
        _Note(icon: Icons.cloud_off_rounded, color: const Color(0xFFECEFF1),
            text: s.forecastCached(fmtDateTime(myt(p.issuedAt)))),
        const SizedBox(height: 10),
      ] else if (ageH > 3) ...[
        _Note(icon: Icons.schedule_rounded, color: const Color(0xFFECEFF1),
            text: s.forecastStale(ageH.floor())),
        const SizedBox(height: 10),
      ],

      // Plain-language summary, coloured by the highest forecast stage.
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: peakLevel == FloodLevel.normal ? const Color(0xFFE8F0FB) : style.background,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(style.icon, size: 30,
              color: peakLevel == FloodLevel.normal ? AppTheme.primary : style.foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Text(summary,
                style: TextStyle(
                  fontSize: 19, fontWeight: FontWeight.w700, height: 1.3,
                  color: peakLevel == FloodLevel.normal ? AppTheme.ink : style.foreground,
                )),
          ),
        ]),
      ),
      const SizedBox(height: 14),

      // Chart
      Semantics(
        label: '${s.forecastTitle}. $summary',
        child: ExcludeSemantics(
          child: SizedBox(
            height: 220,
            child: CustomPaint(
              size: Size.infinite,
              painter: _ChartPainter(p, station, s),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Row(children: [
        _LegendDot(color: AppTheme.ink, label: s.observedLabel),
        const SizedBox(width: 16),
        _LegendDot(color: const Color(0xFF1E88E5), label: s.forecastLabel, dashed: true),
      ]),
      const SizedBox(height: 12),

      // 3 / 6 / 12 h tiles
      Row(children: [
        for (final h in const [3, 6, 12]) ...[
          if (h != 3) const SizedBox(width: 8),
          Expanded(child: _HourTile(point: p.at(h), hours: h, station: station, s: s)),
        ],
      ]),
      const SizedBox(height: 10),
      Text('${s.updated}: ${fmtDateTime(myt(p.issuedAt))}', style: text.bodySmall),
      if (p.testRmse['6h'] != null && p.testRmse['12h'] != null)
        Text(s.forecastAccuracy(p.testRmse['6h']!.toStringAsFixed(2), p.testRmse['12h']!.toStringAsFixed(2)),
            style: text.bodySmall),
    ]);
  }
}

class _HourTile extends StatelessWidget {
  const _HourTile({required this.point, required this.hours, required this.station, required this.s});
  final LevelPoint? point;
  final int hours;
  final Station station;
  final S s;

  @override
  Widget build(BuildContext context) {
    final pt = point;
    if (pt == null) return const SizedBox.shrink();
    final lvl = station.classify(pt.level);
    final st = LevelStyle.of(lvl);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: st.tint,
        border: Border.all(color: st.outline, width: 2.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: [
        Text(s.inHours(hours), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        Text(_hhmm(pt.time), style: const TextStyle(fontSize: 13, color: AppTheme.inkSoft)),
        const SizedBox(height: 4),
        Text(fmtMetres(pt.level), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(st.icon, size: 16, color: st.outline),
          const SizedBox(width: 3),
          Flexible(
            child: Text(s.levelName(lvl),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          ),
        ]),
      ]),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label, this.dashed = false});
  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 22, height: 4,
        decoration: BoxDecoration(color: dashed ? null : color, borderRadius: BorderRadius.circular(2)),
        child: dashed
            ? Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Container(width: 8, color: color), Container(width: 8, color: color),
              ])
            : null,
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
    ]);
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 24, color: AppTheme.ink),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 15, height: 1.35))),
      ]),
    );
  }
}

/// Observed (last 24 h, solid) + forecast (next 12 h, dashed) with the
/// alert / warning / danger lines and a "Now" marker.
class _ChartPainter extends CustomPainter {
  _ChartPainter(this.p, this.station, this.s);
  final Prediction p;
  final Station station;
  final S s;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 44.0, right = 8.0, top = 8.0, bottom = 26.0;
    final w = size.width - left - right, h = size.height - top - bottom;

    final t0 = p.basedOn.subtract(const Duration(hours: 24));
    final t1 = p.basedOn.add(Duration(hours: p.forecast.length));
    final all = [...p.recent.map((e) => e.level), ...p.forecast.map((e) => e.level), p.observedLevel];
    var lo = all.reduce((a, b) => a < b ? a : b) - 0.2;
    var hi = all.reduce((a, b) => a > b ? a : b) + 0.2;
    if (hi < station.alertLevel + 0.1) hi = station.alertLevel + 0.1; // always show the alert line
    if (hi - lo < 1) lo = hi - 1;

    double x(DateTime t) =>
        left + w * t.difference(t0).inMinutes / t1.difference(t0).inMinutes;
    double y(double v) => top + h * (1 - (v - lo) / (hi - lo));

    final grid = Paint()..color = const Color(0xFFE3E8EE)..strokeWidth = 1;
    final label = TextStyle(fontSize: 12, color: AppTheme.inkSoft.withValues(alpha: 0.9));

    // Y grid + labels every 0.5 m
    final start = (lo * 2).ceil() / 2;
    for (var v = start; v <= hi; v += 0.5) {
      canvas.drawLine(Offset(left, y(v)), Offset(left + w, y(v)), grid);
      _text(canvas, '${v.toStringAsFixed(1)} m', Offset(0, y(v) - 8), label);
    }

    // Threshold lines
    for (final (lvl, value) in [
      (FloodLevel.alert, station.alertLevel),
      (FloodLevel.warning, station.warningLevel),
      (FloodLevel.danger, station.dangerLevel),
    ]) {
      if (value > hi || value < lo) continue;
      final c = LevelStyle.of(lvl).background;
      final paint = Paint()..color = c..strokeWidth = 2;
      _dashed(canvas, Offset(left, y(value)), Offset(left + w, y(value)), paint, 6, 4);
      _text(canvas, s.levelName(lvl), Offset(left + 4, y(value) - 17),
          TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c == const Color(0xFFFDD835) ? const Color(0xFF9A7B00) : c));
    }

    // Now marker
    final xn = x(p.basedOn);
    canvas.drawLine(Offset(xn, top), Offset(xn, top + h), Paint()..color = AppTheme.inkSoft..strokeWidth = 1.5);
    _text(canvas, s.nowShort, Offset(xn - 12, top + h + 6), label.copyWith(fontWeight: FontWeight.w800));
    _text(canvas, '-24h', Offset(left - 6, top + h + 6), label);
    _text(canvas, '+12h', Offset(left + w - 30, top + h + 6), label);

    // Observed
    if (p.recent.length > 1) {
      final path = ui.Path()..moveTo(x(p.recent.first.time), y(p.recent.first.level));
      for (final pt in p.recent.skip(1)) {
        path.lineTo(x(pt.time), y(pt.level));
      }
      canvas.drawPath(path, Paint()
        ..color = AppTheme.ink..strokeWidth = 3..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round);
    }

    // Forecast (dashed), starting from the last observation
    final fc = Paint()..color = const Color(0xFF1E88E5)..strokeWidth = 3.5;
    var prev = Offset(xn, y(p.observedLevel));
    for (final pt in p.forecast) {
      final next = Offset(x(pt.time), y(pt.level));
      _dashed(canvas, prev, next, fc, 7, 4);
      prev = next;
    }
    canvas.drawCircle(Offset(xn, y(p.observedLevel)), 5, Paint()..color = AppTheme.ink);
  }

  void _text(Canvas c, String t, Offset o, TextStyle st) {
    final tp = TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.ltr)..layout();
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
  bool shouldRepaint(covariant _ChartPainter old) => old.p != p || old.s.lang != s.lang;
}
