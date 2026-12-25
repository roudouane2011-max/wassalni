import 'package:flutter/services.dart';

/// Native foreground service for driver mode (owner batch 2026-11-22).
///
/// While the driver is online, Android would otherwise throttle the GPS
/// stream and the WebSocket as soon as the app leaves the foreground,
/// and the driver silently vanishes from the passenger map. The native
/// service (WassalniFgsService, see app-src/android-overlay/) keeps the
/// process at foreground priority behind the persistent notification
/// Android requires («أنت متصل — تستقبل طلبات الرحلات»).
///
/// The channel is implemented in MainActivity ('wassalni/fgs').
/// Every failure is swallowed: publishing stays best-effort and the
/// ride flow never depends on this.
class Fgs {
  static const MethodChannel _ch = MethodChannel('wassalni/fgs');

  static Future<void> start() async {
    try {
      await _ch.invokeMethod('start');
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }

  /// True when the app is exempt from battery optimization. On any
  /// error we answer true - a broken check must never nag the driver.
  static Future<bool> batteryExempt() async {
    try {
      return await _ch.invokeMethod<bool>('batteryIsExempt') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens the system dialog that exempts the app from battery
  /// optimization (Android keeps strangling GPS + socket otherwise,
  /// Honor/MagicOS most of all).
  static Future<void> requestBatteryExemption() async {
    try {
      await _ch.invokeMethod('batteryRequest');
    } catch (_) {}
  }
}
