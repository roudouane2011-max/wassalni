import 'dart:convert';
import '../widgets/glass.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/driverx_api.dart';

/// Driver documents page (moved out of the driver home into the ☰
/// menu, owner 2026-11-18): expiry dates with alerts + add dialog.
class DriverDocsScreen extends StatefulWidget {
  const DriverDocsScreen({super.key});

  @override
  State<DriverDocsScreen> createState() => _DriverDocsScreenState();
}

class _DriverDocsScreenState extends State<DriverDocsScreen> {
  List<dynamic> _documents = [];
  bool _loading = true;
  String? _error;

  static const _docLabels = {
    'license': 'رخصة السياقة',
    'grey_card': 'البطاقة الرمادية',
    'insurance': 'التأمين',
    'car_photo': 'صورة السيارة',
  };

  /// Types whose PHOTO is mandatory for approval (owner, 2026-11-28).
  static const _photoRequired = {'license', 'grey_card', 'car_photo'};

  bool? _hasPersonalPhoto;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final docs = await getDocuments();
      bool? personal;
      try {
        final pr = await getProfileRequest();
        final cur = (pr['current'] as Map?)?.cast<String, dynamic>();
        personal = cur?['photo_ref'] != null;
      } on ApiException {
        personal = null;
      }
      if (mounted) {
        setState(() {
          _documents = docs;
          _hasPersonalPhoto = personal;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic>? _latestOf(String type) {
    for (final d in _documents) {
      if (d['docType'] == type) return (d as Map).cast<String, dynamic>();
    }
    return null;
  }

  bool _docReady(String type, {required bool photo}) {
    final d = _latestOf(type);
    if (d == null || d['reviewStatus'] != 'approved') return false;
    if (photo && d['hasPhoto'] != true) return false;
    return true;
  }

  Future<void> _addDocument() async {
    var type = 'insurance';
    DateTime? expiry;
    Uint8List? photoBytes;
    String? photoError;
    final numberCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('أضف وثيقة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<String>(
                value: type,
                isExpanded: true,
                items: [
                  for (final e in _docLabels.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setLocal(() => type = v ?? type),
              ),
              TextField(
                controller: numberCtrl,
                decoration:
                    const InputDecoration(labelText: 'رقم الوثيقة (اختياري)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: DateTime.now().add(const Duration(days: 365)),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2040),
                  );
                  if (d != null) setLocal(() => expiry = d);
                },
                child: Text(expiry == null
                    ? 'اختر تاريخ الانتهاء'
                    : 'الانتهاء: ${expiry!.toIso8601String().substring(0, 10)}'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    final x = await ImagePicker().pickImage(
                        source: ImageSource.gallery,
                        maxWidth: 1024,
                        imageQuality: 75);
                    if (x == null) return;
                    final bytes = await x.readAsBytes();
                    if (bytes.length > 700 * 1024) {
                      setLocal(
                          () => photoError = 'الصورة كبيرة بزاف — اختر صورة أصغر');
                      return;
                    }
                    setLocal(() {
                      photoBytes = bytes;
                      photoError = null;
                    });
                  } catch (_) {
                    setLocal(() => photoError = 'تعذّر اختيار الصورة');
                  }
                },
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: Text(photoBytes == null
                    ? (_photoRequired.contains(type)
                        ? 'ارفع صورة الوثيقة (إجبارية)'
                        : 'ارفع صورة الوثيقة (اختيارية)')
                    : 'الصورة جاهزة — اضغط للتبديل'),
              ),
              if (photoBytes != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(photoBytes!,
                      height: 110,
                      width: double.infinity,
                      fit: BoxFit.cover),
                ),
              ],
              if (photoError != null) ...[
                const SizedBox(height: 6),
                Text(photoError!,
                    style: const TextStyle(color: T.danger, fontSize: 12.5)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () {
                if (_photoRequired.contains(type) && photoBytes == null) {
                  setLocal(() =>
                      photoError = 'الصورة إجبارية لهذه الوثيقة — الإدارة لازم تشوفها');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await addDocument(
        type,
        expiry?.toIso8601String().substring(0, 10),
        numberCtrl.text.trim(),
        photoBase64: photoBytes != null ? base64Encode(photoBytes!) : null,
      );
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  Widget _checklist() {
    final rows = <(String, bool)>[
      ('الصورة الشخصية', _hasPersonalPhoto == true),
      ('رخصة السياقة — صورة معتمدة', _docReady('license', photo: true)),
      ('البطاقة الرمادية — صورة معتمدة', _docReady('grey_card', photo: true)),
      ('صورة السيارة — معتمدة', _docReady('car_photo', photo: true)),
      ('التأمين — معتمد', _docReady('insurance', photo: false)),
    ];
    final done = rows.where((r) => r.$2).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: glassCardDeco(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ملف الاعتماد ($done/${rows.length})',
              style: TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: S.text)),
          const SizedBox(height: 4),
          Text('الإدارة ما تقبلش ملف ناقص — كمّل هاذ القائمة',
              style: TextStyle(fontSize: 12, color: S.muted)),
          const SizedBox(height: 8),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Icon(
                    r.$2
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: r.$2 ? T.emerald : S.muted,
                  ),
                  const SizedBox(width: 8),
                  Text(r.$1,
                      style: TextStyle(fontSize: 13, color: S.text)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'وثائقي', actions: [
          TextButton.icon(
            onPressed: _addDocument,
            icon: const Icon(Icons.add, size: 16),
            label: const Text('أضف وثيقة'),
          ),
        ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_error!,
                        style: const TextStyle(
                            color: T.danger, fontWeight: FontWeight.w700)),
                  ),
                _checklist(),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: glassCardDeco(radius: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_documents.isEmpty)
                         Text(
                            'ما سجلت حتى وثيقة — سجّل تواريخ الانتهاء باش ننبّهوك قبل ما توفى',
                            style:
                                TextStyle(fontSize: 13, color: S.muted)),
                      for (final d in _documents)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(
                            children: [
                              if (d['hasPhoto'] == true) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    '$kApiBase/driver/documents/${d['id']}/photo',
                                    width: 40,
                                    height: 40,
                                    fit: BoxFit.cover,
                                    headers: {
                                      if (api.accessToken != null)
                                        'Authorization':
                                            'Bearer ${api.accessToken}',
                                    },
                                    errorBuilder: (_, __, ___) => const Icon(
                                        Icons.image_outlined, size: 22),
                                  ),
                                ),
                                const SizedBox(width: 9),
                              ],
                              Icon(
                                (d['expired'] == true)
                                    ? Icons.error
                                    : (d['expiringSoon'] == true)
                                        ? Icons.warning_amber
                                        : Icons.check_circle,
                                size: 19,
                                color: (d['expired'] == true)
                                    ? T.danger
                                    : (d['expiringSoon'] == true)
                                        ? T.goldDeep
                                        : T.emerald,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  '${_docLabels[d['docType']] ?? d['docType']}${d['expiresOn'] != null ? ' — تنتهي ${d['expiresOn']}' : ''}',
                                  style:  TextStyle(
                                      fontSize: 13.5, color: S.text),
                                ),
                              ),
                              Text(
                                d['reviewStatus'] == 'approved'
                                    ? 'معتمدة'
                                    : d['reviewStatus'] == 'rejected'
                                        ? 'مرفوضة'
                                        : 'قيد المراجعة',
                                style:  TextStyle(
                                    fontSize: 12, color: S.muted),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
