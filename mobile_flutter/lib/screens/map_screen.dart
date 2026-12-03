import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:provider/provider.dart';

import '../models/flood_level.dart';
import '../models/station.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/level_widgets.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.onChosen});
  final VoidCallback onChosen;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  /// Zoom where a 5 km alert zone fills a good part of the screen.
  static const _stationZoom = 11.0;

  final _map = MapController();
  bool _ready = false;

  /// Station names under the pins only when zoomed in enough that nearby
  /// stations (Bukit Tumbuh and Drawbridge are ~5 km apart) do not collide.
  static const _labelZoom = 10.0;
  bool _showNames = true;
  bool _legendOpen = false;
  String? _centredOn;

  VoidCallback get onChosen => widget.onChosen;

  void _goToMyStation(AppState app) {
    if (!_ready) return;
    _map.move(app.myStation.location, _stationZoom);
  }

  void _showAll(AppState app) {
    if (!_ready) return;
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([for (final st in app.stations) st.location]),
        padding: const EdgeInsets.all(70),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.s;
    final pos = app.position;

    // Follow "my station" when it changes in another tab.
    if (_centredOn != app.myStation.id) {
      final first = _centredOn == null;
      _centredOn = app.myStation.id;
      if (!first) WidgetsBinding.instance.addPostFrameCallback((_) => _goToMyStation(app));
    }

    return Scaffold(
      appBar: AppBar(title: Text(s.mapTitle)),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: app.myStation.location,
              initialZoom: _stationZoom,
              onMapReady: () => _ready = true,
              onPositionChanged: (camera, _) {
                final show = camera.zoom >= _labelZoom;
                if (show != _showNames) setState(() => _showNames = show);
              },
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.floodsense.floodsense',
              ),
              CircleLayer(
                circles: [
                  for (final st in app.stations)
                    CircleMarker(
                      point: st.location,
                      radius: st.zoneRadiusKm * 1000,
                      useRadiusInMeter: true,
                      color: st.hasReading
                          ? LevelStyle.of(st.level).background.withValues(alpha: 0.18)
                          : AppTheme.inkSoft.withValues(alpha: 0.10),
                      borderColor: st.hasReading ? LevelStyle.of(st.level).background : AppTheme.inkSoft,
                      borderStrokeWidth: 2,
                    ),
                ],
              ),
              MarkerLayer(
                markers: [
                  if (pos != null)
                    Marker(
                      point: pos,
                      width: 64,
                      height: 64,
                      child: Semantics(
                        label: s.you,
                        child: _UserPin(label: s.you),
                      ),
                    ),
                  // Stations drawn after "You" so a station pin stays tappable.
                  // Least severe first, so a higher stage (and then my station) is
                  // drawn on top where pins overlap.
                  for (final st in _paintOrder(app))
                    Marker(
                      point: st.location,
                      width: _StationPin.boxW,
                      height: _StationPin.boxH,
                      child: Semantics(
                        button: true,
                        label: st.hasReading
                            ? '${st.shortName}, ${s.levelName(st.level)}, ${fmtMetres(st.currentLevel)}'
                            : '${st.shortName}, ${s.noReading}',
                        child: GestureDetector(
                          onTap: () => _showStation(context, app, st),
                          child: _StationPin(
                            level: st.hasReading ? st.level : null,
                            selected: st.id == app.myStation.id,
                            name: _showNames ? st.shortName : null,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
            ],
          ),
          Positioned(
            left: 12,
            top: 12,
            child: _legendOpen
                ? GestureDetector(
                    onTap: () => setState(() => _legendOpen = false),
                    child: _Legend(app: app),
                  )
                : _MapButton(
                    icon: Icons.info_outline_rounded,
                    label: s.legend,
                    onTap: () => setState(() => _legendOpen = true),
                  ),
          ),
          Positioned(
            right: 12,
            bottom: 40,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _MapButton(icon: Icons.place_rounded, label: s.myStationMap, onTap: () => _goToMyStation(app)),
                const SizedBox(height: 10),
                _MapButton(icon: Icons.zoom_out_map_rounded, label: s.allStations, onTap: () => _showAll(app)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Station> _paintOrder(AppState app) {
    int rank(Station st) => (st.hasReading ? st.level.index + 1 : 0) * 2 + (st.id == app.myStation.id ? 1 : 0);
    return [...app.stations]..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  void _showStation(BuildContext context, AppState app, Station st) {
    final s = app.s;
    final km = app.distanceKm(st);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(st.shortName, style: Theme.of(ctx).textTheme.headlineSmall),
              Text(
                '${st.river} · ${st.district}'
                '${km != null ? ' · ${km < 0.1 ? s.youAreHere : s.kmAway(km.toStringAsFixed(1))}' : ''}',
                style: Theme.of(ctx).textTheme.bodyMedium!.copyWith(color: AppTheme.inkSoft),
              ),
              // Full official name, for JPS officers.
              SourceLine(s.officialName(st.name)),
              if (st.isSample) ...[const SizedBox(height: Space.sm), InfoTag(s.sampleData)],
              const SizedBox(height: Space.lg),
              if (st.hasReading) ...[
                Wrap(
                  spacing: Space.md,
                  runSpacing: Space.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    LevelChip(level: st.level, s: s, large: true),
                    Text(
                      fmtMetres(st.currentLevel),
                      style: Theme.of(
                        ctx,
                      ).textTheme.headlineSmall!.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
                const SizedBox(height: Space.md),
                Text(s.levelAdvice(st.level), style: Theme.of(ctx).textTheme.bodyLarge),
              ] else
                Text(s.noReading, style: Theme.of(ctx).textTheme.bodyLarge),
              const SizedBox(height: Space.lg),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    app.setMyStation(st.id);
                    Navigator.of(ctx).pop();
                    onChosen();
                  },
                  icon: const Icon(Icons.check_rounded),
                  label: Text(s.setAsMyStation),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Big, labelled map control (icon + word, 56 dp tall).
class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        side: const BorderSide(color: AppTheme.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: Space.md),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: AppTheme.ink),
              const SizedBox(width: Space.sm),
              Text(
                label,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StationPin extends StatelessWidget {
  const _StationPin({required this.level, required this.selected, required this.name});

  static const _pin = 46.0;
  static const boxW = 120.0;
  static const boxH = 112.0; // pin centred; room for the name below
  /// Null hides the name (zoomed out).
  final String? name;

  /// Null when the station has no reading yet (white pin, no stage).
  final FloodLevel? level;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l = level;
    final st = l == null ? null : LevelStyle.of(l);
    // The pin sits at the centre of the box (the map point); the name hangs
    // below it, so places can be read without tapping each pin.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: (boxW - _pin) / 2,
          top: (boxH - _pin) / 2,
          width: _pin,
          height: _pin,
          child: Container(
            decoration: BoxDecoration(
              color: st?.background ?? Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: selected ? AppTheme.ink : Colors.white, width: selected ? 4 : 3),
              boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26, offset: Offset(0, 1))],
            ),
            child: Icon(st?.icon ?? Icons.sensors_off_rounded, color: st?.foreground ?? AppTheme.inkSoft, size: 26),
          ),
        ),
        if (name != null)
          Positioned(
            left: 0,
            right: 0,
            top: (boxH + _pin) / 2 + 2,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(Radii.sm),
                  border: Border.all(color: selected ? AppTheme.ink : AppTheme.border),
                ),
                child: Text(
                  name!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: TextScaler.noScaling, // fixed marker box; the pin's label is in Semantics
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.ink,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _UserPin extends StatelessWidget {
  const _UserPin({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: AppTheme.ink, borderRadius: BorderRadius.circular(Radii.sm)),
          child: Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 2),
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: AppTheme.ink, // not a stage colour
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
            boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26)],
          ),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final s = app.s;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.legend, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(width: 24),
                const Icon(Icons.close_rounded, size: 24, color: AppTheme.inkSoft),
              ],
            ),
            const SizedBox(height: 4),
            for (final l in FloodLevel.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StageSwatch(level: l, size: 24),
                    const SizedBox(width: Space.sm),
                    Text(s.levelName(l), style: const TextStyle(fontSize: 16)),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 26,
                  height: 14,
                  decoration: BoxDecoration(
                    border: Border.all(color: AppTheme.inkSoft, width: 2),
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
                const SizedBox(width: 8),
                Text('${s.alertZone} (5 km)', style: const TextStyle(fontSize: 14)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
