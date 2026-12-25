import 'package:flutter/services.dart';

/// Premium in-app alert tones (owner, 2026-11-22): short warm
/// chimes synthesised for Wassalni - offer (new ride request),
/// arrival (driver arriving / arrived) and a soft general pluck
/// for the remaining events. The native side plays them from
/// bundled raw resources; every call is fail-soft so a missing
/// channel never breaks a flow.
class SoundService {
  static const _ch = MethodChannel('wassalni/sound');

  static Future<void> offer() => _play('offer');
  static Future<void> arrival() => _play('arrival');
  static Future<void> general() => _play('general');

  static Future<void> _play(String tone) async {
    try {
      await _ch.invokeMethod('play', {'tone': tone});
    } catch (_) {}
  }
}
