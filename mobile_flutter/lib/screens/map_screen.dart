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
  bool _legendOpen = false;
  String? _centredOn;

  VoidCallback get onChosen => widget.onChosen;

  void _goToMyStation(AppState app) {
    if (!_ready) return;
    _map.move(app.myStation.location, _stationZoom);
  }

  void _showAll(AppState app) {
    if (!_ready) return;
    _map.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints([for (final st in app.stations) st.location]),
      padding: const EdgeInsets.all(70),
    ));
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
      body: Stack(children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: app.myStation.location,
            initialZoom: _stationZoom,
            onMapReady: () => _ready = true,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.floodsense.floodsense',
            ),
            CircleLayer(circles: [
              for (final st in app.stations)
                CircleMarker(
                  point: st.location,
                  radius: st.zoneRadiusKm * 1000,
                  useRadiusInMeter: true,
                  color: LevelStyle.of(st.level).background.withValues(alpha: 0.22),
                  borderColor: LevelStyle.of(st.level).background,
                  borderStrokeWidth: 2,
                ),
            ]),
            MarkerLayer(markers: [
              if (pos != null)
                Marker(
                  point: pos,
                  width: 64,
                  height: 64,
                  child: Semantics(label: s.you, child: _UserPin(label: s.you)),
                ),
              // Stations drawn after "You" so a station pin stays tappable.
              for (final st in app.stations)
                Marker(
                  point: st.location,
                  width: 60,
                  height: 60,
                  child: Semantics(
                    button: true,
                    label: '${st.name}, ${s.levelName(st.level)}, ${fmtMetres(st.currentLevel)}',
                    child: GestureDetector(
                      onTap: () => _showStation(context, app, st),
                      child: _StationPin(level: st.level, selected: st.id == app.myStation.id),
                    ),
                  ),
                ),
            ]),
            const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
          ],
        ),
        Positioned(
          left: 12,
          top: 12,
          child: _legendOpen
              ? GestureDetector(onTap: () => setState(() => _legendOpen = false), child: _Legend(app: app))
              : _MapButton(
                  icon: Icons.info_outline_rounded,
                  label: s.legend,
                  onTap: () => setState(() => _legendOpen = true),
                ),
        ),
        Positioned(
          right: 12,
          bottom: 40,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            _MapButton(icon: Icons.place_rounded, label: s.myStationMap, onTap: () => _goToMyStation(app)),
            const SizedBox(height: 10),
            _MapButton(icon: Icons.zoom_out_map_rounded, label: s.allStations, onTap: () => _showAll(app)),
          ]),
        ),
      ]),
    );
  }

  void _showStation(BuildContext context, AppState app, Station st) {
    final s = app.s;
    final km = app.distanceKm(st);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              LevelChip(level: st.level, s: s, large: true),
              const Spacer(),
              Text(fmtMetres(st.currentLevel), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 12),
            Text(st.name, style: Theme.of(ctx).textTheme.headlineSmall),
            Text(
              '${st.district} · ${st.river}'
              '${km != null ? ' · ${km < 0.1 ? s.youAreHere : s.kmAway(km.toStringAsFixed(1))}' : ''}',
              style: Theme.of(ctx).textTheme.bodyLarge!.copyWith(color: AppTheme.inkSoft),
            ),
            if (st.isSample) ...[const SizedBox(height: 8), InfoTag(s.sampleData)],
            const SizedBox(height: 12),
            Text(s.levelAdvice(st.level), style: Theme.of(ctx).textTheme.bodyLarge),
            const SizedBox(height: 16),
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
          ]),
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
      elevation: 3,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 24, color: AppTheme.primary),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.ink)),
          ]),
        ),
      ),
    );
  }
}

class _StationPin extends StatelessWidget {
  const _StationPin({required this.level, required this.selected});
  final FloodLevel level;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final st = LevelStyle.of(level);
    return Container(
      decoration: BoxDecoration(
        color: st.background,
        shape: BoxShape.circle,
        border: Border.all(color: selected ? AppTheme.ink : Colors.white, width: selected ? 5 : 3),
        boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black38, offset: Offset(0, 2))],
      ),
      child: Icon(st.icon, color: st.foreground, size: 30),
    );
  }
}

class _UserPin extends StatelessWidget {
  const _UserPin({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: AppTheme.ink, borderRadius: BorderRadius.circular(6)),
        child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 2),
      Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: const Color(0xFF2979FF),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
          boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black38)],
        ),
      ),
    ]);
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text(s.legend, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(width: 24),
            const Icon(Icons.close_rounded, size: 24, color: AppTheme.inkSoft),
          ]),
          const SizedBox(height: 4),
          for (final l in FloodLevel.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(color: LevelStyle.of(l).background, shape: BoxShape.circle),
                  child: Icon(LevelStyle.of(l).icon, size: 16, color: LevelStyle.of(l).foreground),
                ),
                const SizedBox(width: 8),
                Text(s.levelName(l), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ]),
            ),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 26,
              height: 14,
              decoration: BoxDecoration(
                border: Border.all(color: AppTheme.inkSoft, width: 2),
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            const SizedBox(width: 8),
            Text('${s.alertZone} (5 km)', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ]),
        ]),
      ),
    );
  }
}
