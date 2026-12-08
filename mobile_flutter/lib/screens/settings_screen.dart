import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../l10n/strings.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/level_widgets.dart';
import 'about_screen.dart';
import 'demo_screen.dart';

/// Settings in three groups: Display, Alerts, About.
/// Explanations stay visible (one line, "Learn more" for detail); nothing is
/// hidden behind tap-to-expand. A toggle row flips when tapped anywhere.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    final text = Theme.of(context).textTheme;
    final denied = app.trackingEnabled &&
        (app.locationStatus == LocationStatus.denied ||
            app.locationStatus == LocationStatus.serviceDisabled);

    return Scaffold(
      appBar: AppBar(title: Text(s.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xl),
        children: [
          // ---- Display ----
          _GroupHeader(s.sectionDisplay),
          Section(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Block(
                title: s.language,
                child: SegmentedButton<AppLanguage>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: AppLanguage.en, label: Text('English')),
                    ButtonSegment(value: AppLanguage.ms, label: Text('Bahasa Melayu')),
                  ],
                  selected: {app.language},
                  onSelectionChanged: (v) => app.setLanguage(v.first),
                ),
              ),
              const Divider(),
              _Block(
                title: s.textSize,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SegmentedButton<double>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 1.0, label: Text(s.sizeNormal)),
                      ButtonSegment(value: 1.2, label: Text(s.sizeLarge)),
                      ButtonSegment(value: 1.4, label: Text(s.sizeXL)),
                    ],
                    selected: {app.textScale},
                    onSelectionChanged: (v) => app.setTextScale(v.first),
                  ),
                  const SizedBox(height: Space.sm),
                  Text(s.textPreview, style: text.bodyLarge),
                ]),
              ),
            ]),
          ),

          // ---- Alerts ----
          _GroupHeader(s.sectionAlerts),
          Section(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Kept in full: it explains why the app asks for location.
              _SwitchRow(
                title: s.locationTracking,
                subtitle: kIsWeb ? s.locationTrackingHintWeb : s.locationTrackingHint,
                value: app.trackingEnabled,
                onChanged: app.setTrackingEnabled,
              ),
              if (denied)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    NoteBox(
                        icon: Icons.error_outline_rounded,
                        strong: true,
                        text: LocationService.canOpenSettings ? s.permissionDenied : s.permissionDeniedWeb),
                    if (LocationService.canOpenSettings) ...[
                      const SizedBox(height: Space.sm),
                      OutlinedButton.icon(
                        onPressed: app.openPhoneSettings,
                        icon: const Icon(Icons.settings_rounded),
                        label: Text(s.openSettings),
                      ),
                    ],
                  ]),
                ),
              const Divider(),
              _SwitchRow(
                title: s.alertMyStation,
                subtitle: s.alertMyStationShort,
                learnMore: s.alertMyStationHint,
                value: app.alertMyStation,
                onChanged: app.setAlertMyStation,
              ),
              if (!NotificationService.supported)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
                  child: NoteBox(icon: Icons.info_outline_rounded, text: s.webLimits),
                ),
            ]),
          ),

          // ---- About ----
          _GroupHeader(s.sectionAbout),
          Section(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _LinkRow(
                title: s.aboutTitle,
                subtitle: s.aboutSubtitle,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutScreen())),
              ),
              const Divider(),
              _SwitchRow(
                title: s.demoMode,
                subtitle: s.demoModeShort,
                learnMore: s.demoModeHint,
                value: app.demoMode,
                onChanged: app.setDemoMode,
              ),
              if (app.demoMode)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AppTheme.demo),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => DemoScreen(initialStationId: app.myStation.id)),
                    ),
                    icon: const Icon(Icons.tune_rounded),
                    label: Text(s.demoTitle),
                  ),
                ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.all(Space.lg),
                child: Text(s.version(AppConfig.appVersion), style: text.bodyMedium!.copyWith(color: AppTheme.inkSoft)),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.xl, Space.xs, Space.sm),
      child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
    );
  }
}

/// A titled control inside a group.
class _Block extends StatelessWidget {
  const _Block({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: Space.sm),
        child,
      ]),
    );
  }
}

/// Title + explanation + switch. The whole row is the tap target.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.learnMore,
  });
  final String title;
  final String subtitle;
  final String? learnMore;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final more = learnMore;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MergeSemantics(
        child: InkWell(
          onTap: () => onChanged(!value),
          child: Padding(
            padding: EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.sm, more == null ? Space.lg : 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: text.titleMedium),
                  const SizedBox(height: 2),
                  Text(subtitle, style: text.bodyMedium!.copyWith(color: AppTheme.inkSoft)),
                ]),
              ),
              Switch(value: value, onChanged: onChanged),
            ]),
          ),
        ),
      ),
      if (more != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.lg, Space.xs),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _showMore(context, title, more),
              child: Text(context.read<AppState>().s.learnMore),
            ),
          ),
        ),
    ]);
  }

  static void _showMore(BuildContext context, String title, String body) {
    final s = context.read<AppState>().s;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body, style: Theme.of(ctx).textTheme.bodyLarge),
        actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(s.close))],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.title, required this.subtitle, required this.onTap});
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.md, Space.lg),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: text.titleMedium),
              const SizedBox(height: 2),
              Text(subtitle, style: text.bodyMedium!.copyWith(color: AppTheme.inkSoft)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, size: 28, color: AppTheme.inkSoft),
        ]),
      ),
    );
  }
}
