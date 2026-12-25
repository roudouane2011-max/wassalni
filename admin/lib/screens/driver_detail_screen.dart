import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';
import '../core/person_actions.dart';

/// One driver's full file (owner, 2026-11-20): profile, vehicle,
/// documents, wallet and ride stats - with the management actions
/// (approve, activate, suspend, edit, soft-delete).
class DriverDetailScreen extends StatefulWidget {
  final int driverId;
  const DriverDetailScreen({super.key, required this.driverId});

  @override
  State<DriverDetailScreen> createState() => _DriverDetailScreenState();
}

class _DriverDetailScreenState extends State<DriverDetailScreen> {
  Map<String, dynamic>? _driver;
  List<dynamic> _docs = [];
  Map<String, dynamic> _stats = {};
  bool _loading = true;
  String? _error;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final j = await api.request('GET', '/admin/drivers/${widget.driverId}');
      if (mounted) {
        setState(() {
          _driver = (j['driver'] as Map?)?.cast<String, dynamic>();
          _docs = (j['documents'] as List?) ?? [];
          _stats = (j['stats'] as Map?)?.cast<String, dynamic>() ?? {};
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _loading = false;
        });
      }
    }
  }

  static const _docAr = {
    'license': 'رخصة السياقة',
    'grey_card': 'البطاقة الرمادية',
    'insurance': 'التأمين',
    'car_photo': 'صورة السيارة',
  };

  /// Full-screen view of an uploaded document photo (admin eyes
  /// only - the route is admin-gated server-side).
  void _showDocPhoto(int docId) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: InteractiveViewer(
          child: Image.network(
            '$kApiBase/admin/documents/$docId/photo',
            headers: {
              if (api.accessToken != null)
                'Authorization': 'Bearer ${api.accessToken}',
            },
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Padding(
              padding: EdgeInsets.all(24),
              child: Text('تعذّر تحميل الصورة'),
            ),
          ),
        ),
      ),
    );
  }
  static const _reviewAr = {
    'pending': 'قيد المراجعة',
    'approved': 'مقبولة',
    'rejected': 'مرفوضة',
  };

  Widget _head(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
        child: Text(text,
            style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: T.goldDeep)),
      );

  Future<void> _reviewDoc(Map<String, dynamic> doc, String status) async {
    final ok = await confirmDialog(context,
        title: status == 'approved' ? 'قبول الوثيقة' : 'رفض الوثيقة',
        body: _docAr[doc['doc_type']] ?? doc['doc_type'].toString(),
        confirmLabel: status == 'approved' ? 'قبول' : 'رفض');
    if (ok != true) return;
    try {
      await api.request(
          'POST', '/admin/documents/${doc['id']}/review',
          body: {'status': status});
      if (mounted) {
        snack(context,
            status == 'approved' ? 'قبلت الوثيقة' : 'رفضت الوثيقة');
        _changed = true;
        _load();
      }
    } on ApiException catch (e) {
      if (mounted) snack(context, e.messageAr, error: true);
    }
  }

  Future<void> _approve() async {
    final ok = await confirmDialog(context,
        title: 'موافقة على السائق',
        body: 'يُفعَّل حساب السائق ويقدر يبدا يخدم.',
        confirmLabel: 'موافقة');
    if (ok != true) return;
    try {
      final res = await api.request(
          'POST', '/admin/drivers/${widget.driverId}/approve');
      if (mounted) {
        snack(context, 'تمت الموافقة');
        _changed = true;
        _load();
        final missing = res['missing'] as List?;
        if (missing != null && missing.isNotEmpty) {
          await showMissingWarning(context, missing);
        }
      }
    } on ApiException catch (e) {
      if (mounted) snack(context, e.messageAr, error: true);
    }
  }

  Future<void> _status(String action, String label, String confirm) async {
    final done = await personStatusAction(context,
        userId: widget.driverId,
        action: action,
        label: label,
        confirmText: confirm);
    if (done && mounted) {
      _changed = true;
      if (action == 'delete') {
        Navigator.of(context).pop(true);
      } else {
        _load();
      }
    }
  }

  Future<void> _topup() async {
    final amountC = TextEditingController();
    var method = 'cash';
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: S.card,
          title: Text('دفع شحنة للسائق',
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: S.text)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountC,
                keyboardType: TextInputType.number,
                style: TextStyle(color: S.text),
                decoration: fieldDeco('المبلغ (دج)'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('نقداً'),
                    selected: method == 'cash',
                    onSelected: (_) => setLocal(() => method = 'cash'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('بريدي موب'),
                    selected: method == 'baridimob',
                    onSelected: (_) => setLocal(() => method = 'baridimob'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text('تتسجل الشحنة مؤكدة في الحين وتزيد في محفظة السائق.',
                  style: TextStyle(fontSize: 12, color: S.muted)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('إلغاء', style: TextStyle(color: S.muted)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('ادفع',
                  style: TextStyle(
                      color: T.goldDeep, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    final dzd = int.tryParse(amountC.text.trim()) ?? 0;
    if (dzd <= 0) {
      snack(context, 'المبلغ غير صحيح', error: true);
      return;
    }
    try {
      final j = await api.request('POST', '/admin/topups/manual', body: {
        'user_id': widget.driverId,
        'amount_centimes': dzd * 100,
        'method': method,
      });
      if (mounted) {
        snack(context,
            'تمت الشحنة — الرصيد الجديد ${formatDzd((j['balanceCentimes'] as num?)?.toInt() ?? 0)}');
        _changed = true;
        _load();
      }
    } on ApiException catch (e) {
      if (mounted) snack(context, e.messageAr, error: true);
    }
  }

  Future<void> _edit() async {
    final d = _driver!;
    final body = await editPersonDialog(context,
        name: (d['full_name'] ?? '').toString(),
        vehicle: {
          'make': d['make'],
          'model': d['model'],
          'color': d['color'],
          'plate': d['plate'],
          'year': d['year'],
        });
    if (body == null) return;
    final saved = await savePersonEdit(context,
        userId: widget.driverId, body: body);
    if (saved && mounted) {
      _changed = true;
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _driver;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        backgroundColor: S.bg,
        appBar: adminAppBar(d?['full_name']?.toString() ?? 'ملف السائق'),
        body: stateView(
          loading: _loading,
          error: _error,
          empty: d == null,
          emptyText: 'لا بيانات',
          onRetry: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
            children: [
              cardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text((d!['full_name'] ?? '—').toString(),
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: S.text)),
                        ),
                        _statusChip(d),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text((d['phone'] ?? '').toString(),
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 14, color: S.muted)),
                    const SizedBox(height: 3),
                    Text(
                        'تسجيل السائق: ${_approvalAr(d['approval_status'])}'
                        '${d['is_online'] == true ? ' · متصل دركا' : ''}'
                        ' · عضو منذ ${formatWhen(d['created_at'])}',
                        style: TextStyle(fontSize: 12.5, color: S.muted)),
                    if (d['approval_reason'] != null)
                      Text('سبب الرفض: ${d['approval_reason']}',
                          style: const TextStyle(
                              fontSize: 12.5, color: T.danger)),
                  ],
                ),
              ),
              _head('السيارة'),
              cardBox(
                child: Text(
                    [d['make'], d['model'], d['color'], d['plate'], d['year']]
                        .where((v) => v != null && '$v'.isNotEmpty)
                        .join(' · '),
                    style: TextStyle(fontSize: 15, color: S.text)),
              ),
              _head('الأرقام'),
              cardBox(
                child: Text(
                    'المحفظة: ${formatDzd((d['wallet_centimes'] as num?)?.toInt() ?? 0)}'
                    ' · رحلات مكتملة: ${_stats['completed'] ?? 0}'
                    ' · مداخيل: ${formatDzd((_stats['earnings_centimes'] as num?)?.toInt() ?? 0)}'
                    '${(d['rating_count'] as num?)?.toInt() != null && (d['rating_count'] as num).toInt() > 0 ? ' · ★ ${(d['rating_avg'] as num).toStringAsFixed(1)} (${d['rating_count']})' : ''}',
                    style: TextStyle(fontSize: 14.5, color: S.text)),
              ),
              _head('الملفات'),
              if (_docs.isEmpty)
                Text('لا ملفات مسجلة',
                    style: TextStyle(color: S.muted, fontSize: 13.5))
              else
                ..._docs.map((raw) {
                  final doc = (raw as Map).cast<String, dynamic>();
                  final st = doc['review_status']?.toString() ?? '';
                  return cardBox(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                  _docAr[doc['doc_type']] ??
                                      doc['doc_type'].toString(),
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: S.text)),
                            ),
                        Text(
                            '${_reviewAr[st] ?? st}'
                            '${doc['expires_on'] != null ? ' · تنتهي ${doc['expires_on']}' : ''}',
                            style: TextStyle(
                                fontSize: 12.5,
                                color: st == 'approved'
                                    ? T.success
                                    : st == 'rejected'
                                        ? T.danger
                                        : S.muted)),
                        if (st == 'pending') ...[
                          IconButton(
                            icon: const Icon(Icons.check_circle,
                                color: T.success, size: 22),
                            tooltip: 'قبول',
                            onPressed: () => _reviewDoc(doc, 'approved'),
                          ),
                          IconButton(
                            icon: const Icon(Icons.cancel,
                                color: T.danger, size: 22),
                            tooltip: 'رفض',
                            onPressed: () => _reviewDoc(doc, 'rejected'),
                          ),
                        ],
                          ],
                        ),
                        if (doc['has_photo'] == true) ...[
                          const SizedBox(height: 10),
                          GestureDetector(
                            onTap: () =>
                                _showDocPhoto((doc['id'] as num).toInt()),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                '$kApiBase/admin/documents/${doc['id']}/photo',
                                height: 150,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                headers: {
                                  if (api.accessToken != null)
                                    'Authorization':
                                        'Bearer ${api.accessToken}',
                                },
                                errorBuilder: (_, __, ___) => Text(
                                    'تعذّر تحميل الصورة',
                                    style: TextStyle(
                                        fontSize: 12.5, color: S.muted)),
                              ),
                            ),
                          ),
                        ] else
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('بلا صورة — إدخال نصي فقط',
                                style: TextStyle(
                                    fontSize: 12, color: S.muted)),
                          ),
                      ],
                    ),
                  );
                }),
              const SizedBox(height: 20),
              _actions(d),
            ],
          ),
        ),
      ),
    );
  }

  String _approvalAr(Object? s) => switch (s) {
        'approved' => 'موافق',
        'rejected' => 'مرفوض',
        _ => 'معلّق',
      };

  Widget _statusChip(Map<String, dynamic> d) {
    final status = d['status']?.toString() ?? 'active';
    final (label, color) = switch (status) {
      'suspended' => ('محظور', T.danger),
      'deleted' => ('محذوف', T.danger),
      _ => ('مفعّل', T.success),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label,
          style: TextStyle(
              fontSize: 12.5, fontWeight: FontWeight.w800, color: color)),
    );
  }

  Widget _actions(Map<String, dynamic> d) {
    final status = d['status']?.toString() ?? 'active';
    return Wrap(
      spacing: 9,
      runSpacing: 9,
      children: [
        goldButton('دفع شحنة', _topup, icon: Icons.payments),
        if (d['approval_status'] == 'pending')
          goldButton('موافقة', _approve, icon: Icons.how_to_reg),
        if (status != 'active')
          goldButton(
              'تفعيل',
              () => _status('activate', 'تفعيل الحساب',
                  'يرجع الحساب يخدم ويدخل عادي.'),
              icon: Icons.lock_open),
        if (status == 'active')
          ghostButton(
              'حظر',
              () => _status('suspend', 'حظر الحساب',
                  'الحظر يمنع الدخول في الحين ويطفي حالة الاتصال.'),
              icon: Icons.block),
        ghostButton('تعديل', _edit, icon: Icons.edit),
        if (status != 'deleted')
          ghostButton(
              'حذف',
              () => _status('delete', 'حذف الحساب',
                  'حذف ناعم: الحساب يتعطل نهائياً للدخول، والتاريخ يبقى محفوظاً.'),
              icon: Icons.delete_outline),
      ],
    );
  }
}
