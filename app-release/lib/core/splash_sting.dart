import 'dart:async';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

/// Splash audio signature (owner pick, 2026-11-30): an engine
/// starting, a double horn beep and a spoken «وصلني» - 3 s, the
/// same length as the splash ident. Played ONCE, in parallel with
/// the cold-start splash, and only then: the gate lives in
/// SplashGate's initState, which runs once per process.
///
/// The owner's condition: respect the phone. When the Android
/// ringer mode is not NORMAL (silent or vibrate), nothing plays.
/// The mode comes from the native side over the existing
/// wassalni/sound channel; ANY failure to read it means no sound
/// (fail silent) - the visual splash never depends on audio.
///
/// A dedicated throwaway [AudioPlayer] is used on purpose: the
/// shared AudioCore player belongs to the radio/MP3 session and
/// must never be hijacked (or restored over) by a 3 s sting.
class SplashSting {
  static bool _played = false;
  static AudioPlayer? _player;

  /// AudioManager ringer modes: 0 silent, 1 vibrate, 2 normal.
  static const int _ringerNormal = 2;

  static Future<void> playOnce() async {
    if (_played) return;
    _played = true;
    try {
      const ch = MethodChannel('wassalni/sound');
      final mode = await ch
          .invokeMethod<int>('ringerMode')
          .timeout(const Duration(seconds: 2));
      if (mode != _ringerNormal) return;
      final p = AudioPlayer();
      _player = p;
      await p.setAsset('assets/audio/splash_sting.mp3');
      // play() completes when the sting ends; dispose right after
      // so the player never lingers into the app.
      unawaited(p.play().whenComplete(() async {
        try {
          await p.dispose();
        } catch (_) {}
        if (identical(_player, p)) _player = null;
      }));
    } catch (_) {
      // Fail silent: no ringer info or no audio = visual splash.
    }
  }
}
