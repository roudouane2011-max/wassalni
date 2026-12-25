import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'audio_handler.dart';
import 'mp3_player.dart';

/// Radio Wassalni facade over the shared background player
/// (audio_handler.dart). ONE player for the whole app: the stream
/// keeps playing with the screen off and is controllable from
/// the system media notification / lock screen.
///
/// 551 package (owner, 2026-11-30) — the «stations stay silent
/// until one finally plays» fault: the old playbackEventStream
/// error listener stopped the player on ANY error event,
/// including STALE errors from a previous failed station, which
/// killed the next station's load mid-flight. Errors are now
/// handled only on the load path itself, guarded by a load
/// generation, with ONE automatic retry before surfacing
/// [lastError]. Stream errors during established playback are
/// ignored (ExoPlayer rides out most of them; if the stream
/// truly dies the state goes idle and the user taps again).
class RadioPlayer extends ChangeNotifier {
  RadioPlayer._();
  static final RadioPlayer instance = RadioPlayer._();

  AudioPlayer get player => AudioCore.player;
  String? currentUrl;
  String? currentName;

  /// Set when a station fails twice; the listening UI shows it
  /// once and calls clearError().
  String? lastError;

  /// The server-ordered stations (local then world), handed over
  /// by the radio screen after it loads them.
  List<Map<String, dynamic>> stations = [];

  int _loadGen = 0;

  void setStations(List<dynamic> list) {
    stations =
        list.whereType<Map>().map((s) => s.cast<String, dynamic>()).toList();
  }

  int get currentIndex => stations.indexWhere((s) => s['url'] == currentUrl);

  /// Tapping the playing station pauses it; tapping another one
  /// switches the stream.
  Future<void> toggle(String url, String name) async {
    if (currentUrl == url) {
      if (player.playing) {
        await player.pause();
      } else {
        player.play();
      }
      notifyListeners();
      return;
    }
    await _play(url, name);
  }

  Future<void> _play(String url, String name) async {
    final gen = ++_loadGen;
    lastError = null;
    currentUrl = url;
    currentName = name;
    notifyListeners();
    // One audible source: the MP3 facade yields its state.
    Mp3Player.instance.yieldToRadio();
    AudioCore.skipNext = () => next();
    AudioCore.skipPrevious = () => previous();
    AudioCore.publish(
      id: url,
      title: name,
      album: 'راديو وصلني',
      queueItems: stations
          .map((s) => MediaItem(
                id: s['url'] as String,
                title: s['name_ar'] as String,
                album: 'راديو وصلني',
              ))
          .toList(),
    );
    var ok = false;
    for (var attempt = 0; attempt < 2 && !ok; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (gen != _loadGen) return; // a newer tap superseded us
      }
      try {
        await player.setUrl(url).timeout(const Duration(seconds: 12));
        ok = true;
      } catch (_) {
        ok = false;
      }
    }
    if (gen != _loadGen) return;
    if (ok) {
      player.play();
    } else {
      lastError = 'المحطة لا ترد الآن — جرّب أخرى';
      await _dropCurrent();
    }
    notifyListeners();
  }

  Future<void> _dropCurrent() async {
    _loadGen++;
    try {
      await player.stop();
    } catch (_) {}
    currentUrl = null;
    currentName = null;
    notifyListeners();
  }

  Future<void> next() async {
    if (stations.isEmpty) return;
    final n = stations[(currentIndex + 1) % stations.length];
    await _play(n['url'] as String, n['name_ar'] as String);
  }

  Future<void> previous() async {
    if (stations.isEmpty) return;
    final i = currentIndex < 0 ? 0 : currentIndex;
    final p = stations[(i - 1 + stations.length) % stations.length];
    await _play(p['url'] as String, p['name_ar'] as String);
  }

  /// Play/pause for the mini bar, which only knows the current
  /// station.
  Future<void> toggleCurrent() async {
    final url = currentUrl;
    if (url == null) return;
    await toggle(url, currentName ?? '');
  }

  Future<void> stop() async {
    _loadGen++;
    await player.stop();
    currentUrl = null;
    currentName = null;
    notifyListeners();
  }

  /// A ride offer (or another priority sound) must be heard:
  /// pause the radio, never resume it silently afterwards.
  Future<void> pauseForPriority() async {
    if (player.playing) {
      await player.pause();
      notifyListeners();
    }
  }

  /// The MP3 player took over the shared player: forget the
  /// loaded station so the mini bar and screen follow the MP3.
  void yieldToMp3() {
    _loadGen++;
    currentUrl = null;
    currentName = null;
    notifyListeners();
  }

  void clearError() {
    lastError = null;
  }
}
