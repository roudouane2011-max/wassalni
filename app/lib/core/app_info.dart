import 'package:flutter/services.dart';

/// Own-package facts from the Android side (MainActivity registers
/// the 'wassalni/appinfo' channel). Null when unavailable - every
/// caller must fail open.
class AppInfo {
  static const _ch = MethodChannel('wassalni/appinfo');

  static Future<int?> versionCode() async {
    try {
      return await _ch.invokeMethod<int>('versionCode');
    } catch (_) {
      return null;
    }
  }

  static String? _versionNameCache;
  static bool _versionNameTried = false;

  /// The installed version name (e.g. 5.4.2) from the native side;
  /// cached after the first read. Null when unavailable.
  static Future<String?> versionName() async {
    if (_versionNameTried) return _versionNameCache;
    _versionNameTried = true;
    try {
      _versionNameCache = await _ch.invokeMethod<String>('versionName');
    } catch (_) {}
    return _versionNameCache;
  }

  static Future<String?> packageName() async {
    try {
      return await _ch.invokeMethod<String>('packageName');
    } catch (_) {
      return null;
    }
  }

  /// The OS's own low-RAM verdict for this device (lite mode,
  /// 2026-11-22). False whenever the channel is unavailable.
  static Future<bool> lowRam() async {
    try {
      return await _ch.invokeMethod<bool>('lowRam') ?? false;
    } catch (_) {
      return false;
    }
  }
}
