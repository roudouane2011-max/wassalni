import 'package:flutter/material.dart';
import 'tokens.dart';
import 'theme_mode.dart';

/// Shared building blocks for the admin console screens: one AppBar
/// style, visible loading / error / empty states (never a silent
/// blank), a confirm dialog, and the brand buttons.
/// Floating-glass shadows (owner-approved model, 2026-11-30 - the
/// same language as the client app): a deep drop shadow separates
/// the element from the page, the gradient stops fake the top sheen
/// and inner shade (light neumorphism).
List<BoxShadow> get adminFloatShadow => S.dark
    ? const [
        BoxShadow(
            color: Color(0x8C000000), blurRadius: 22, offset: Offset(0, 12)),
        BoxShadow(
            color: Color(0x59000000), blurRadius: 6, offset: Offset(0, 2)),
      ]
    : const [
        BoxShadow(
            color: Color(0x2E000000), blurRadius: 18, offset: Offset(0, 10)),
        BoxShadow(color: Color(0xFFC9CEDA), blurRadius: 12, offset: Offset(0, 4)),
      ];

/// Inner-page card glass for the admin console: translucent lift +
/// light border + the shared soft shadows.
BoxDecoration adminGlassDeco({double radius = 20}) {
  return BoxDecoration(
    color: S.cardGlass,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: S.border),
    boxShadow: S.shadow,
  );
}

AppBar adminAppBar(String title, {List<Widget>? actions}) {
  return AppBar(
    backgroundColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    foregroundColor: S.text,
    // Owner (2026-11-20): no back-arrow icon - he navigates with the
    // system back button; the arrow is clutter. (This Flutter SDK
    // names the parameter automaticallyImplyLeading.)
    automaticallyImplyLeading: false,
    // Floating glass title pill (owner-approved model, 2026-11-30):
    // no stretched bar - the title floats over the page background.
    title: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [S.floatHi, S.floatLo],
        ),
        border: Border.all(
            color: S.dark
                ? Colors.white.withValues(alpha: 0.18)
                : const Color(0xFFD8DCE6)),
        boxShadow: adminFloatShadow,
      ),
      child: Text(title,
          style: TextStyle(
              color: S.text, fontSize: 16.5, fontWeight: FontWeight.w800)),
    ),
    actions: actions,
  );
}

Widget stateView({
  required bool loading,
  required String? error,
  required bool empty,
  required String emptyText,
  required VoidCallback onRetry,
  required Widget child,
}) {
  if (loading) {
    return const Center(
        child: CircularProgressIndicator(color: T.goldDeep, strokeWidth: 2.5));
  }
  if (error != null) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: S.error)),
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: onRetry,
              style: ElevatedButton.styleFrom(
                backgroundColor: T.gold,
                foregroundColor: T.ink,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('أعد المحاولة',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
  if (empty) {
    return Center(
      child: Text(emptyText,
          style: TextStyle(fontSize: 15.5, color: S.muted)),
    );
  }
  return child;
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: S.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(title,
          style: TextStyle(
              fontWeight: FontWeight.w800, color: S.text, fontSize: 17)),
      content: Text(body, style: TextStyle(color: S.softText, fontSize: 14.5)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('تراجع', style: TextStyle(color: S.muted)),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: ElevatedButton.styleFrom(
            backgroundColor: danger ? T.danger : T.gold,
            foregroundColor: danger ? Colors.white : T.ink,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(confirmLabel,
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
  return r == true;
}

/// Approval-with-gaps warning (owner rule, 2026-11-28: «عندما
/// أقبل يجب أن يقبل الطلب، وقم بتنبيهي فقط بأن له ملفات ناقصة»).
/// The approval has ALREADY gone through when this shows; it only
/// lists what the driver's file is still missing.
Future<void> showMissingWarning(
    BuildContext context, List<dynamic> missing) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: S.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text('تم القبول — ملف ناقص',
          style: TextStyle(
              fontWeight: FontWeight.w800, color: S.text, fontSize: 17)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('السائق تقبل ويقدر يخدم، بصح ملفو ما زال ناقص:',
              style: TextStyle(color: S.softText, fontSize: 14.5)),
          const SizedBox(height: 8),
          for (final m in missing)
            Text('• $m',
                style: TextStyle(color: S.text, fontSize: 14, height: 1.5)),
        ],
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          style: ElevatedButton.styleFrom(
            backgroundColor: T.gold,
            foregroundColor: T.ink,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
          ),
          child:
              const Text('فهمت', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
}

/// The one snack helper for the whole console.
void snack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(message),
    backgroundColor: error ? T.danger : null,
    behavior: SnackBarBehavior.floating,
  ));
}

Widget goldButton(String label, VoidCallback? onTap,
    {bool busy = false, IconData? icon}) {
  final child = busy
      ? const SizedBox(
          height: 16,
          width: 16,
          child: CircularProgressIndicator(color: T.ink, strokeWidth: 2.2))
      : Text(label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800));
  final style = ElevatedButton.styleFrom(
    backgroundColor: T.gold,
    foregroundColor: T.ink,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
  );
  if (icon != null && !busy) {
    return ElevatedButton.icon(
      onPressed: onTap,
      style: style,
      icon: Icon(icon, size: 18),
      label: child,
    );
  }
  return ElevatedButton(
    onPressed: busy ? null : onTap,
    style: style,
    child: child,
  );
}

Widget ghostButton(String label, VoidCallback? onTap, {IconData? icon}) {
  final style = OutlinedButton.styleFrom(
    foregroundColor: T.goldDeep,
    side: const BorderSide(color: T.goldDeep),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
  );
  if (icon != null) {
    return OutlinedButton.icon(
      onPressed: onTap,
      style: style,
      icon: Icon(icon, size: 18),
      label: Text(label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
    );
  }
  return OutlinedButton(
    onPressed: onTap,
    style: style,
    child: Text(label,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
  );
}

Widget cardBox({required Widget child, EdgeInsets? padding}) {
  return Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: padding ?? const EdgeInsets.fromLTRB(15, 13, 15, 13),
    decoration: BoxDecoration(
      color: S.card,
      borderRadius: BorderRadius.circular(16),
      boxShadow: S.shadow,
    ),
    child: child,
  );
}

InputDecoration fieldDeco(String hint) {
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: S.muted, fontSize: 14),
    filled: true,
    fillColor: S.field,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
  );
}
