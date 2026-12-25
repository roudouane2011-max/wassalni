import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';

/// Demand bulletin strip (engagement plan idea 7, 2026-11-26): the
/// city's usual peak windows, shown at the top of the driver menu.
/// Rule-based honesty: the text always says «عادة» - these are the
/// admin's city-rhythm windows, not a prediction. The caller renders
/// nothing when there is neither an active nor an upcoming window.
class DemandStrip extends StatelessWidget {
  final Map<String, dynamic>? active;
  final Map<String, dynamic>? next;
  const DemandStrip({super.key, this.active, this.next});

  @override
  Widget build(BuildContext context) {
    final a = active;
    final n = next;
    late final String title;
    late final String sub;
    if (a != null) {
      title = 'الطلب مرتفع عادة دروك';
      sub = '${a['name_ar']} • ${a['from']}–${a['to']}';
    } else if (n != null) {
      final when = (n['dayOffset'] as num?)?.toInt() == 1 ? 'غدوة' : 'اليوم';
      title = 'الطلب يزيد عادة $when ${n['from']}–${n['to']}';
      sub = '${n['name_ar']} — اتصل قبلها';
    } else {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: S.field,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: S.border),
      ),
      child: Row(
        children: [
          Icon(a != null ? Icons.local_fire_department : Icons.schedule,
              color: T.goldDeep, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: S.text)),
                Text(sub, style: TextStyle(fontSize: 12, color: S.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
