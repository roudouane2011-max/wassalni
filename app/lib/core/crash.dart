import 'dart:ui';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Crash + error reporting (owner request, 2026-11-29): Flutter
/// framework errors and uncaught async errors go to Firebase
/// Crashlytics, tagged with the entry role (passenger/driver -
/// ONE app, two doors, so the tag is what tells them apart) and
/// the internal user id. The phone number is never sent.
/// Collection is off in debug builds so our own test runs do not
/// pollute the reports. Init must run AFTER Firebase.initializeApp
/// (PushService.init does it) and never blocks startup.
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
  }

  static Future<void> tagUser({required int id, required String role}) async {
    try {
      await FirebaseCrashlytics.instance.setUserIdentifier('$id');
      await FirebaseCrashlytics.instance.setCustomKey('entry_role', role);
    } catch (_) {
      // Reporting must never break the session it observes.
    }
  }

  static Future<void> clearUser() async {
    try {
      await FirebaseCrashlytics.instance.setUserIdentifier('');
      await FirebaseCrashlytics.instance.setCustomKey('entry_role', '');
    } catch (_) {}
  }
}
