import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// Top-level builder for [AudioService.init]: audio_service needs a
/// builder it can register as a callback handle — a closure created
/// inside a method may fail that registration, so the builder is a
/// plain top-level function passed as a tear-off.
WassalniAudioHandler buildWassalniAudioHandler() => WassalniAudioHandler();

/// Background audio core (owner order 2026-11-30, 551 package):
/// ONE AudioPlayer behind an audio_service handler, shared by the
/// radio and the MP3 player, so playback survives the screen
/// locking / the app going to background AND the system media
/// notification + lock screen offer play/pause, previous/next
/// and stop — no need to reopen the app to control the sound.
///
/// The two facades (RadioPlayer / Mp3Player) keep their existing
/// APIs for the screens; they only borrow [AudioCore.player] and
/// publish their queue / current item here. Notification skip
/// buttons route back to whichever facade is active through
/// [AudioCore.skipNext] / [AudioCore.skipPrevious].
class WassalniAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  final AudioPlayer player = AudioPlayer();

  WassalniAudioHandler() {
    // Explicit listen instead of pipe(): a pipe dies permanently on
    // the first transform error, which would freeze the system-side
    // playback state forever; listen with cancelOnError:false keeps
    // the state stream alive across transient errors.
    player.playbackEventStream.map(_transformEvent).listen(
      (s) => playbackState.add(s),
      onError: (Object e) {
        debugPrint('AUDIO_STATE_ERR: $e');
      },
      cancelOnError: false,
    );
  }

  PlaybackState _transformEvent(PlaybackEvent event) {
    final playing = player.playing;
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.stop,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
        MediaAction.stop,
      },
      androidCompactActionIndices: const [0, 1, 3],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[player.processingState]!,
      playing: playing,
      updatePosition: player.position,
      bufferedPosition: player.bufferedPosition,
      speed: player.speed,
      queueIndex: event.currentIndex,
    );
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> stop() async {
    await player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> skipToNext() async => AudioCore.skipNext?.call();

  @override
  Future<void> skipToPrevious() async => AudioCore.skipPrevious?.call();

  @override
  Future<void> onTaskRemoved() async {
    await player.stop();
    await super.onTaskRemoved();
  }
}

/// Static access + init. [init] runs in main() before runApp; if
/// the platform service cannot start, a standalone handler still
/// wraps the player (in-app playback keeps working, only the
/// system notification is missing) — audio must never take the
/// app down with it.
class AudioCore {
  static WassalniAudioHandler? _handler;

  /// Skip routing for the notification buttons, owned by the
  /// currently active facade.
  static void Function()? skipNext;
  static void Function()? skipPrevious;

  static WassalniAudioHandler get handler =>
      _handler ??= WassalniAudioHandler();

  static AudioPlayer get player => handler.player;

  static Future<void> init() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}
    try {
      _handler = await AudioService.init(
        builder: buildWassalniAudioHandler,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.wassalni.client.audio',
          androidNotificationChannelName: 'تشغيل الصوت',
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: true,
        ),
      );
      debugPrint('AUDIO_INIT_OK');
    } catch (e, s) {
      debugPrint('AUDIO_INIT_FAIL: $e\n$s');
      _handler ??= WassalniAudioHandler();
    }
  }

  /// Publish the now-playing item + queue to the system
  /// notification / lock screen.
  static void publish({
    required String id,
    required String title,
    required String album,
    required List<MediaItem> queueItems,
  }) {
    debugPrint('AUDIO_PUBLISH: $title');
    handler.mediaItem.add(MediaItem(
      id: id,
      title: title,
      album: album,
    ));
    if (queueItems.isNotEmpty) {
      handler.queue.add(queueItems);
    }
  }
}
