import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'audio_handler.dart';
import 'radio_player.dart';

/// One playable MP3: either a server track (url) or a file picked
/// from the phone (path).
class Mp3Item {
  final String title;
  final String? url;
  final String? path;
  const Mp3Item({required this.title, this.url, this.path});
  bool get isLocal => path != null;
}

/// MP3 player facade over the shared background player
/// (audio_handler.dart): a queue with wrap-around prev/next,
/// auto-advance on completion and seek (MP3s have durations,
/// live radio does not). Playback survives the screen locking
/// and is controllable from the system media notification /
/// lock screen, like the radio.
///
/// One audible source at a time — starting an MP3 makes the
/// radio facade yield its state and vice versa; a ride offer
/// pauses playback (pauseForPriority, called from the driver
/// home). Errors surface through [lastError] instead of a silent
/// stall, and loads carry the same generation guard as the
/// radio (551): a stale failure can never kill a newer load.
class Mp3Player extends ChangeNotifier {
  Mp3Player._() {
    AudioCore.player.processingStateStream.listen((s) {
      if (s == ProcessingState.completed) next();
    });
  }
  static final Mp3Player instance = Mp3Player._();

  AudioPlayer get player => AudioCore.player;
  List<Mp3Item> queue = [];

  /// Which list the queue came from ('server' | 'local'), so the
  /// screen can highlight the right section.
  String queueTag = '';
  int currentIndex = -1;
  String? lastError;

  int _loadGen = 0;

  Mp3Item? get current =>
      (currentIndex >= 0 && currentIndex < queue.length)
          ? queue[currentIndex]
          : null;

  bool get hasQueue => queue.isNotEmpty && currentIndex >= 0;

  /// Seed the queue from the persisted local library at screen
  /// open (owner, 2026-11-30): the list comes back WITHOUT
  /// playing — the user taps what he wants. Never clobbers a
  /// queue that is already loaded (e.g. a server track playing).
  void restoreLocalQueue(List<Mp3Item> items) {
    if (items.isEmpty) return;
    if (currentIndex >= 0 || (queueTag != '' && queueTag != 'local')) return;
    queue = List.of(items);
    queueTag = 'local';
    notifyListeners();
  }

  Future<void> playQueue(List<Mp3Item> items, int start,
      {required String tag}) async {
    queue = items;
    queueTag = tag;
    await _playAt(start);
  }

  Future<void> _playAt(int i) async {
    if (i < 0 || i >= queue.length) return;
    final gen = ++_loadGen;
    lastError = null;
    currentIndex = i;
    notifyListeners();
    // One audible source: the radio facade yields its state.
    RadioPlayer.instance.yieldToMp3();
    AudioCore.skipNext = () => next();
    AudioCore.skipPrevious = () => previous();
    final item = queue[i];
    AudioCore.publish(
      id: item.url ?? item.path ?? item.title,
      title: item.title,
      album: 'مشغّل MP3 — وصلني',
      queueItems: queue
          .map((q) => MediaItem(
                id: q.url ?? q.path ?? q.title,
                title: q.title,
                album: 'مشغّل MP3 — وصلني',
              ))
          .toList(),
    );
    var ok = false;
    for (var attempt = 0; attempt < 2 && !ok; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 800));
        if (gen != _loadGen) return;
      }
      try {
        if (item.isLocal) {
          await player
              .setFilePath(item.path!)
              .timeout(const Duration(seconds: 12));
        } else {
          await player
              .setUrl(item.url!)
              .timeout(const Duration(seconds: 15));
        }
        ok = true;
      } catch (_) {
        ok = false;
      }
    }
    if (gen != _loadGen) return;
    if (ok) {
      player.play();
    } else {
      lastError = 'تعذّر تشغيل المقطع — جرّب آخر';
      await _dropCurrent();
    }
    notifyListeners();
  }

  Future<void> _dropCurrent() async {
    _loadGen++;
    try {
      await player.stop();
    } catch (_) {}
    currentIndex = -1;
    notifyListeners();
  }

  Future<void> next() async {
    if (queue.isEmpty || currentIndex < 0) return;
    await _playAt((currentIndex + 1) % queue.length);
  }

  Future<void> previous() async {
    if (queue.isEmpty || currentIndex < 0) return;
    await _playAt((currentIndex - 1 + queue.length) % queue.length);
  }

  Future<void> toggleCurrent() async {
    if (!hasQueue) return;
    if (player.playing) {
      await player.pause();
    } else {
      player.play();
    }
    notifyListeners();
  }

  Future<void> seek(Duration pos) async {
    await player.seek(pos);
  }

  Future<void> stop() async {
    _loadGen++;
    await player.stop();
    currentIndex = -1;
    notifyListeners();
  }

  /// A ride offer must be heard: pause, never auto-resume.
  Future<void> pauseForPriority() async {
    if (player.playing) {
      await player.pause();
      notifyListeners();
    }
  }

  /// The radio took over the shared player: forget the loaded
  /// queue position so the mini bar and screen follow the radio.
  void yieldToRadio() {
    _loadGen++;
    currentIndex = -1;
    notifyListeners();
  }

  void clearError() {
    lastError = null;
  }
}
