/// Shared display helpers for the admin console.
String formatDzd(int centimes) {
  final dzd = centimes / 100;
  return dzd == dzd.roundToDouble()
      ? '${dzd.round()} دج'
      : '${dzd.toStringAsFixed(2)} دج';
}

/// '2026-11-20T07:12:33.000Z' -> '20/11 07:12' (local time).
String formatWhen(dynamic iso) {
  if (iso == null) return '';
  final d = DateTime.tryParse(iso.toString())?.toLocal();
  if (d == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
}
