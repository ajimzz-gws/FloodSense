import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/flood_level.dart';

/// Shows system notifications for flood alerts.
///
/// In this prototype the phone decides when to alert. Later the same
/// [showFloodAlert] call can be fired by a Firebase topic message instead.
///
/// Web (evaluation build): system notifications are off. Browser
/// notifications need a service worker and a user gesture, iPhone Safari only
/// allows them for an installed home-screen app, and the Android-only details
/// below (Int64List vibration pattern, drawable icons) do not exist in a
/// browser. The in-app full-screen alert still appears while the page is open.
class NotificationService {
  /// Whether this platform shows system notifications at all.
  static const supported = !kIsWeb;

  final _plugin = FlutterLocalNotificationsPlugin();

  static const _channelId = 'flood_alerts';
  static const _channelName = 'Flood alerts';

  Future<void> init() async {
    if (!supported) return;
    const settings = InitializationSettings(
      // White silhouette of the logo (Android tints small icons itself).
      android: AndroidInitializationSettings('@drawable/ic_stat_flood'),
    );
    await _plugin.initialize(settings: settings);
  }

  Future<bool> requestPermission() async {
    if (!supported) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? true;
  }

  /// Android's FLAG_INSISTENT: repeat the sound until the user responds.
  static const _flagInsistent = 4;

  Future<void> showFloodAlert({
    required int id,
    required FloodLevel level,
    required String title,
    required String body,
    required Color color,
  }) async {
    if (!supported) return;
    // Android ignores the colour on ordinary notifications, so a coloured
    // stage icon (res/drawable-nodpi/ic_level_*.png) carries it instead.
    final details = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Warnings when a river near you rises',
      importance: Importance.max,
      priority: Priority.high,
      category: AndroidNotificationCategory.alarm,
      color: color,
      colorized: true,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 600, 300, 600, 300, 600]),
      styleInformation: BigTextStyleInformation(body),
      ticker: title,
      largeIcon: level == FloodLevel.normal ? null : DrawableResourceAndroidBitmap('ic_level_${level.name}'),
      // Danger keeps sounding until the user opens or dismisses it.
      additionalFlags: level == FloodLevel.danger ? Int32List.fromList([_flagInsistent]) : null,
    );
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(android: details),
    );
  }

  Future<void> cancel(int id) async {
    if (!supported) return;
    await _plugin.cancel(id: id);
  }
}
