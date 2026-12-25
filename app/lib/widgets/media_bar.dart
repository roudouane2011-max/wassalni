import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/radio_player.dart';
import '../core/mp3_player.dart';

/// The media mini bar (radio bar 2026-11-29, generalized to the
/// MP3 player the same day on the owner's «الزوج معاً» order):
/// slim controls on the home screens for whichever source is
/// active — the radio wins when it is loaded, else the MP3.
/// Previous / play-pause / next, the name (tap opens the full
/// screen) and a full stop. Renders nothing when neither source
/// is active, so it never costs the homes any room.
class MediaBar extends StatelessWidget {
  final VoidCallback onOpenRadio;
  final VoidCallback onOpenMp3;

  /// Breathing room under the bar when it sits inside a column
  /// (the driver home's bottom zone).
  final double bottomGap;
  const MediaBar({
    super.key,
    required this.onOpenRadio,
    required this.onOpenMp3,
    this.bottomGap = 0,
  });

  @override
  Widget build(BuildContext context) {
    final radio = RadioPlayer.instance;
    final mp3 = Mp3Player.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([radio, mp3]),
      builder: (context, _) {
        if (radio.currentUrl != null) {
          return _bar(
            player: radio.player,
            name: radio.currentName ?? '',
            onPrev: radio.previous,
            onNext: radio.next,
            onToggle: radio.toggleCurrent,
            onStop: radio.stop,
            onOpen: onOpenRadio,
          );
        }
        if (mp3.hasQueue) {
          return _bar(
            player: mp3.player,
            name: mp3.current?.title ?? '',
            onPrev: mp3.previous,
            onNext: mp3.next,
            onToggle: mp3.toggleCurrent,
            onStop: mp3.stop,
            onOpen: onOpenMp3,
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  Widget _bar({
    required AudioPlayer player,
    required String name,
    required VoidCallback onPrev,
    required VoidCallback onNext,
    required VoidCallback onToggle,
    required VoidCallback onStop,
    required VoidCallback onOpen,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: StreamBuilder<PlayerState>(
        stream: player.playerStateStream,
        builder: (context, snap) {
          final playing = snap.data?.playing ?? false;
          final buffering =
              snap.data?.processingState == ProcessingState.loading ||
                  snap.data?.processingState == ProcessingState.buffering;
          return ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: S.glass,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: S.border),
                ),
                child: Row(
                  children: [
                    // RTL flip (owner, from his screenshot
                    // 2026-11-29): in an Arabic layout "forward"
                    // points LEFT, so the left-pointing glyph
                    // (skip_previous shape) must trigger NEXT and
                    // the right-pointing one PREVIOUS - the
                    // glyphs stay, the actions swap.
                    IconButton(
                      icon: Icon(Icons.skip_previous, color: S.text),
                      onPressed: onNext,
                      tooltip: 'التالي',
                    ),
                    IconButton(
                      icon: buffering
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2))
                          : Icon(
                              playing
                                  ? Icons.pause_circle_filled
                                  : Icons.play_circle_filled,
                              color: T.gold,
                              size: 30),
                      onPressed: onToggle,
                    ),
                    IconButton(
                      icon: Icon(Icons.skip_next, color: S.text),
                      onPressed: onPrev,
                      tooltip: 'السابق',
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: onOpen,
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: S.text,
                              fontWeight: FontWeight.w700,
                              fontSize: 14),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.stop_circle_outlined, color: S.muted),
                      onPressed: onStop,
                      tooltip: 'إيقاف',
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
