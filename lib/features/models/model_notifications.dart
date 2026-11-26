import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The single notification the app posts: "Models are ready."
///
/// Notifications are opt-in by the user at the system level; a failure here is
/// never allowed to break a download.
class ModelNotifications {
  ModelNotifications._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return;
    if (_ready) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestSoundPermission: false,
      requestBadgePermission: false,
      // Ask only when the user starts a download, not at first launch.
      defaultPresentAlert: true,
      defaultPresentSound: false,
    );
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(android: android, iOS: ios),
      );
      _ready = true;
    } on Object {
      _ready = false;
    }
  }

  /// Requests permission (iOS) — call right before a download starts, so the
  /// prompt is attached to an action the user just took.
  static Future<void> requestPermission() async {
    if (!_ready) await init();
    if (!_ready) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: false, sound: false);
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } on Object {
      // Permission is a nice-to-have; the in-app snackbar still reports.
    }
  }

  /// "Voces listas" — posted when a download finishes in the background.
  static Future<void> modelsReady() async {
    if (!_ready) await init();
    if (!_ready) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'ruway_models',
        'Modelos de voz',
        channelDescription: 'Avisa cuando las voces terminaron de descargarse.',
        importance: Importance.low,
        priority: Priority.low,
        showWhen: true,
      ),
      iOS: DarwinNotificationDetails(),
    );
    try {
      await _plugin.show(
        id: 1,
        title: 'Voces listas',
        body: 'Ya puedes leer y ensayar sin conexión.',
        notificationDetails: details,
      );
    } on Object {
      // Silent: the snackbar covers the foreground case.
    }
  }
}
