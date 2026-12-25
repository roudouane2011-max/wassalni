import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'api_client.dart';

/// FCM push registration (owner batch, 2026-11-22). Everything is
/// fail-soft: if Firebase is not configured in this build (no
/// google-services.json / init failure) every call silently no-ops
/// and the app behaves exactly as before - the in-app bell remains
/// the fallback. The server stores the token via
/// POST /me/device-token and pushes through the FCM HTTP v1 API.
@pragma('vm:entry-point')
Future<void> _bgMessageHandler(RemoteMessage message) async {
  // Background/killed delivery is rendered by the system tray from
  // the notification payload; nothing to do here.
}

class PushService {
  static bool _inited = false;
  static bool _registered = false;
  static bool _listenersSet = false;

  /// Notification routing (owner fix list, 2026-11-28): tapping a
  /// tray push must land on the thing it is about, and a push that
  /// arrives while the app is OPEN must be seen - Android shows no
  /// tray entry in the foreground and there was no onMessage
  /// listener at all, so pushes (chat messages included) vanished
  /// silently. The homes own navigation and install these.
  static void Function(Map<String, dynamic> data)? onOpenMessage;
  static void Function(
      String title, String body, Map<String, dynamic> data)?
      onForegroundMessage;

  /// Call once from main() before runApp.
  static Future<void> init() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_bgMessageHandler);
      _inited = true;
    } catch (_) {
      _inited = false;
    }
  }

  /// Call when a session exists (both homes do this in initState):
  /// asks permission once, fetches the token and posts it to the
  /// API; refreshes are re-posted automatically.
  static Future<void> register(ApiClient api) async {
    if (!_inited || _registered) return;
    _registered = true;
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(alert: true, badge: true, sound: true);
      if (!_listenersSet) {
        _listenersSet = true;
        fm.onTokenRefresh.listen((t) => _post(api, t));
        FirebaseMessaging.onMessage.listen((m) {
          final cb = onForegroundMessage;
          if (cb == null) return;
          cb(m.notification?.title ?? 'وصلني', m.notification?.body ?? '',
              Map<String, dynamic>.from(m.data));
        });
        FirebaseMessaging.onMessageOpenedApp.listen((m) {
          onOpenMessage?.call(Map<String, dynamic>.from(m.data));
        });
        final initial = await fm.getInitialMessage();
        if (initial != null) {
          onOpenMessage?.call(Map<String, dynamic>.from(initial.data));
        }
      }
      final token = await fm.getToken();
      if (token != null) await _post(api, token);
    } catch (_) {
      _registered = false;
    }
  }

  static Future<void> _post(ApiClient api, String token) async {
    try {
      await api.request('POST', '/me/device-token',
          body: {'token': token, 'platform': 'android'});
    } catch (_) {}
  }
}
