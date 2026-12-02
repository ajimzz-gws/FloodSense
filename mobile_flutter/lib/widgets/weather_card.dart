import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../models/station.dart';
import '../models/weather.dart';
import '../services/weather_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'level_widgets.dart';

/// MET Malaysia forecast for the district of the user's station.
class WeatherCard extends StatefulWidget {
  const WeatherCard({super.key, required this.app, required this.station});
  final AppState app;
  final Station station;

  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final st = widget.station;
    final s = app.s;
    final result = app.forecastFor(st);
    final loading = app.forecastLoading(st);
    final failed = app.forecastFailed(st);
    final text = Theme.of(context).textTheme;

    Widget body;
    if (result == null && loading) {
      body = Row(children: [
        const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
        const SizedBox(width: Space.md),
        Expanded(child: Text(s.weatherLoading, style: text.bodyLarge)),
      ]);
    } else if (result == null) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(failed ? s.weatherFailed : s.weatherLoading, style: text.bodyLarge),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          onPressed: () => app.loadForecast(force: true),
          icon: const Icon(Icons.refresh_rounded),
          label: Text(s.retry),
        ),
      ]);
    } else {
      body = _Forecast(
        result: result,
        s: s,
        expanded: _expanded,
        onToggle: () => setState(() => _expanded = !_expanded),
      );
    }

    return Section(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionHeader(
          s.weatherTitle,
          // Refresh is pull-down on the whole Home page; just show progress.
          trailing: result != null && loading
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : null,
        ),
        SourceLine(s.metSource(st.district)),
        const SizedBox(height: Space.md),
        body,
      ]),
    );
  }
}

class _Forecast extends StatelessWidget {
  const _Forecast({required this.result, required this.s, required this.expanded, required this.onToggle});
  final ForecastResult result;
  final S s;
  final bool expanded;
  final VoidCallback onToggle;

  String _t(String ms) => s.forecastText(ms, translateForecast);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final days = result.days;
    final today = days.first;
    final rest = days.skip(1).take(expanded ? 6 : 3).toList();
    final heavyToday = today.severity == RainSeverity.heavy;
    final heavySoon = days.skip(1).take(3).any((d) => d.severity == RainSeverity.heavy);

    final large = AppTheme.largeText(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (result.fromCache) ...[
        NoteBox(icon: Icons.cloud_off_rounded, text: s.offlineForecast(fmtDateTime(result.fetchedAt))),
        const SizedBox(height: Space.md),
      ],

      // ---- Today ----
      Semantics(
        container: true,
        label: '${s.today}. ${_t(today.summary)}. ${today.minTemp} to ${today.maxTemp} °C',
        child: ExcludeSemantics(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s.today} · ${s.weekday(today.date)}, ${s.shortDate(today.date)}', style: text.titleSmall),
            const SizedBox(height: Space.xs),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(weatherIconOf(today.summary), size: 40, color: AppTheme.ink),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_t(today.summary), style: text.titleMedium),
                  if (today.summaryWhen.isNotEmpty)
                    Text(s.forecastText(today.summaryWhen, translateWhen), style: text.bodyMedium),
                  Text('${today.minTemp}° – ${today.maxTemp}°C',
                      style: text.bodyLarge!.copyWith(fontWeight: FontWeight.w600)),
                ]),
              ),
            ]),
            const SizedBox(height: Space.sm),
            _PeriodRow(label: s.morning, ms: today.morning, translate: _t),
            _PeriodRow(label: s.afternoon, ms: today.afternoon, translate: _t),
            _PeriodRow(label: s.night, ms: today.night, translate: _t),
          ]),
        ),
      ),

      // ---- Flood-relevant rain note ----
      if (heavyToday || heavySoon) ...[
        const SizedBox(height: Space.md),
        NoteBox(
          icon: Icons.water_drop_rounded,
          strong: true,
          text: heavyToday ? s.rainNoteToday : s.rainNoteSoon,
        ),
      ],

      // ---- Next days ----
      if (rest.isNotEmpty) ...[
        const SizedBox(height: Space.lg),
        Text(s.nextDays, style: text.titleSmall),
        for (final d in rest) ...[
          _DayRow(day: d, s: s, translate: _t, large: large),
          if (d != rest.last) const Divider(),
        ],
        if (days.length > 4)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onToggle,
              icon: Icon(expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 24),
              label: Text(expanded ? s.showFewerDays : s.showAllDays),
            ),
          ),
      ],
      const SizedBox(height: Space.xs),
      SourceLine('${s.updated}: ${fmtDateTime(result.fetchedAt)}'),
    ]);
  }
}

/// One part of today: label above the forecast, so long words and large
/// text never collide with a fixed-width column.
class _PeriodRow extends StatelessWidget {
  const _PeriodRow({required this.label, required this.ms, required this.translate});
  final String label;
  final String ms;
  final String Function(String) translate;

  @override
  Widget build(BuildContext context) {
    if (ms.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(weatherIconOf(ms), size: 22, color: AppTheme.inkSoft),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '$label  ', style: const TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: translate(ms)),
            ]),
            style: text.bodyMedium,
          ),
        ),
      ]),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.day, required this.s, required this.translate, required this.large});
  final ForecastDay day;
  final S s;
  final String Function(String) translate;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final date = Text.rich(TextSpan(children: [
      TextSpan(text: s.weekday(day.date), style: const TextStyle(fontWeight: FontWeight.w600)),
      TextSpan(text: '  ${s.shortDate(day.date)}', style: text.bodySmall),
    ]), style: text.bodyLarge);
    final temp = Text('${day.minTemp}–${day.maxTemp}°',
        style: text.bodyLarge!.copyWith(fontWeight: FontWeight.w600));
    final summary = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(weatherIconOf(day.summary), size: 24, color: AppTheme.inkSoft),
      const SizedBox(width: Space.sm),
      Expanded(child: Text(translate(day.summary), style: text.bodyMedium)),
    ]);

    // Date and temperature on one line, the forecast under it. Fits any text
    // size without fixed column widths.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: date), temp]),
        SizedBox(height: large ? Space.xs : 2),
        summary,
      ]),
    );
  }
}
