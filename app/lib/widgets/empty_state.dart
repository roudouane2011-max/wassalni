import 'package:flutter/material.dart';

import '../core/theme_mode.dart';

/// Drawn empty state (owner batch, 2026-11-22): a soft-3D-clay
/// illustration + title + optional subtitle, used by the list
/// screens instead of a bare grey line of text. [compact] shrinks
/// the illustration for in-column uses (e.g. the points history).
class EmptyState extends StatelessWidget {
  final String image;
  final String title;
  final String? subtitle;
  final bool compact;

  const EmptyState({
    super.key,
    required this.image,
    required this.title,
    this.subtitle,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final side = compact ? 118.0 : 188.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(compact ? 18 : 24),
            child: Image.asset(image,
                width: side, height: side, fit: BoxFit.cover),
          ),
          SizedBox(height: compact ? 10 : 16),
          Text(title,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: compact ? 14 : 16, fontWeight: FontWeight.w800)),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: S.muted, height: 1.5)),
          ],
        ],
      ),
    );
  }
}
