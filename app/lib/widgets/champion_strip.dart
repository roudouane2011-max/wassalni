import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';

/// «سائق الأسبوع» strip (engagement plan idea 5, 2026-11-26): shown
/// at the top of the ☰ menu in both homes once the owner has
/// confirmed a champion. Pure display of the server payload - when
/// there is no confirmed champion the caller renders nothing.
class ChampionStrip extends StatelessWidget {
  final Map<String, dynamic> champion;
  final Map<String, dynamic>? mine;
  const ChampionStrip({super.key, required this.champion, this.mine});

  @override
  Widget build(BuildContext context) {
    final name = champion['name']?.toString() ?? '';
    final rides = (champion['ridesCount'] as num?)?.toInt() ?? 0;
    final rating = (champion['avgRating'] as num?)?.toDouble();
    final rank = (mine?['rank'] as num?)?.toInt();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: T.gold.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: T.gold.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(Icons.emoji_events, color: T.goldDeep, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('سائق الأسبوع',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: S.muted)),
                Text(name,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: S.text)),
                Text(
                    '$rides رحلة${rating != null ? ' • تقييم ${rating.toStringAsFixed(1)}' : ''}',
                    style: TextStyle(fontSize: 12, color: S.muted)),
                if (rank != null)
                  Text('ترتيبك: #$rank',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: T.goldDeep)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
