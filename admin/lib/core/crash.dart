import 'dart:ui';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Crash + error reporting for the admin app (2026-11-29): same
/// contract as the main app - framework + uncaught async errors
/// to Firebase Crashlytics, tagged 'admin', internal user id
/// only (never a phone number), off in debug builds. Init runs
/// after Firebase.initializeApp and never blocks startup.
class CrashService {
  static Future<void> init() async {
    await FirebaseCrashlytics.instance
        .setCrashlyticsCollectionEnabled(!kDebugMode);
    FlutterError.onError =
        FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };
    await FirebaseCrashlytics.instance.setCustomKey('entry_role', 'admin');
  }

  static Future<void> tagUser(int id) async {
    try {
      await FirebaseCrashlytics.instance.setUserIdentifier('$id');
    } catch (_) {}
  }

  static Future<void> clearUser() async {
    try {
      await FirebaseCrashlytics.instance.setUserIdentifier('');
    } catch (_) {}
  }
}
