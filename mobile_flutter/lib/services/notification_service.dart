import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/flood_level.dart';

/// Shows system notifications for flood alerts.
///
/// In this prototype the phone decides when to alert. Later the same
/// [showFloodAlert] call can be fired by a Firebase topic message instead.
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();

  static const _channelId = 'flood_alerts';
  static const _channelName = 'Flood alerts';

  Future<void> init() async {
    const settings = InitializationSettings(
      // White silhouette of the logo (Android tints small icons itself).
      android: AndroidInitializationSettings('@drawable/ic_stat_flood'),
    );
    await _plugin.initialize(settings: settings);
  }

  Future<bool> requestPermission() async {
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

  Future<void> cancel(int id) => _plugin.cancel(id: id);
}
