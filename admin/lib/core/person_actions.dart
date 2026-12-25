import 'package:flutter/material.dart';
import 'tokens.dart';
import 'theme_mode.dart';
import 'api_client.dart';
import 'ui.dart';

/// People management (owner, 2026-11-20): the shared admin actions on
/// a person - edit, suspend, activate, soft-delete - used by the
/// driver file and the customer file.

/// Runs one status action after a confirm dialog. Returns true when
/// the API accepted it.
Future<bool> personStatusAction(
  BuildContext context, {
  required int userId,
  required String action, // suspend | activate | delete
  required String label,
  required String confirmText,
  Color? color,
}) async {
  final ok = await confirmDialog(context,
      title: label, body: confirmText, confirmLabel: label, danger: action != 'activate');
  if (ok != true || !context.mounted) return false;
  try {
    if (action == 'delete') {
      await api.request('DELETE', '/admin/users/$userId');
    } else {
      await api.request('POST', '/admin/users/$userId/$action');
    }
    if (context.mounted) snack(context, 'تم: $label');
    return true;
  } on ApiException catch (e) {
    if (context.mounted) snack(context, e.messageAr, error: true);
    return false;
  }
}

/// Edit dialog: full name, plus vehicle fields when [vehicle] is
/// given (driver). Returns the PUT body, or null when cancelled.
Future<Map<String, dynamic>?> editPersonDialog(
  BuildContext context, {
  required String name,
  Map<String, dynamic>? vehicle,
}) async {
  final nameC = TextEditingController(text: name);
  final makeC = TextEditingController(text: vehicle?['make']?.toString() ?? '');
  final modelC =
      TextEditingController(text: vehicle?['model']?.toString() ?? '');
  final colorC =
      TextEditingController(text: vehicle?['color']?.toString() ?? '');
  final plateC =
      TextEditingController(text: vehicle?['plate']?.toString() ?? '');
  final yearC = TextEditingController(
      text: vehicle?['year']?.toString() ?? '');
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: S.card,
      title: Text('تعديل البيانات',
          style: TextStyle(
              fontSize: 17, fontWeight: FontWeight.w800, color: S.text)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: nameC,
                style: TextStyle(color: S.text),
                decoration: fieldDeco('الاسم الكامل')),
            if (vehicle != null) ...[
              const SizedBox(height: 10),
              TextField(
                  controller: makeC,
                  style: TextStyle(color: S.text),
                  decoration: fieldDeco('الصنع')),
              const SizedBox(height: 10),
              TextField(
                  controller: modelC,
                  style: TextStyle(color: S.text),
                  decoration: fieldDeco('الموديل')),
              const SizedBox(height: 10),
              TextField(
                  controller: colorC,
                  style: TextStyle(color: S.text),
                  decoration: fieldDeco('اللون')),
              const SizedBox(height: 10),
              TextField(
                  controller: plateC,
                  style: TextStyle(color: S.text),
                  decoration: fieldDeco('رقم اللوحة')),
              const SizedBox(height: 10),
              TextField(
                  controller: yearC,
                  keyboardType: TextInputType.number,
                  style: TextStyle(color: S.text),
                  decoration: fieldDeco('السنة')),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('إلغاء', style: TextStyle(color: S.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('حفظ',
              style:
                  TextStyle(color: T.goldDeep, fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
  if (saved != true) return null;
  final body = <String, dynamic>{'full_name': nameC.text.trim()};
  if (vehicle != null) {
    body['vehicle'] = {
      'make': makeC.text.trim(),
      'model': modelC.text.trim(),
      'color': colorC.text.trim(),
      'plate': plateC.text.trim(),
      if (int.tryParse(yearC.text.trim()) != null)
        'year': int.parse(yearC.text.trim()),
    };
  }
  return body;
}

/// PUTs the edit body; snacks the outcome. Returns true on success.
Future<bool> savePersonEdit(BuildContext context,
    {required int userId, required Map<String, dynamic> body}) async {
  try {
    await api.request('PUT', '/admin/users/$userId', body: body);
    if (context.mounted) snack(context, 'تم الحفظ');
    return true;
  } on ApiException catch (e) {
    if (context.mounted) snack(context, e.messageAr, error: true);
    return false;
  }
}
