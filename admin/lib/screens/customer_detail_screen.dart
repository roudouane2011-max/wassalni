import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';
import '../core/person_actions.dart';

/// One customer's file: profile, subscriptions, ride history and
/// complaints (support tickets) - read-only.
class CustomerDetailScreen extends StatefulWidget {
  final int customerId;
  const CustomerDetailScreen({super.key, required this.customerId});

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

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
      final j = await api.request('GET', '/admin/customers/${widget.customerId}');
      if (mounted) {
        setState(() {
          _data = j;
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

  static const _statusAr = {
    'requested': 'مطلوبة',
    'accepted': 'مقبولة',
    'arriving': 'في الطريق',
    'arrived': 'وصل',
    'started': 'جارية',
    'completed': 'مكتملة',
    'cancelled': 'ملغاة',
    'expired': 'منتهية',
    'open': 'مفتوحة',
    'answered': 'تم الرد',
    'closed': 'مغلقة',
    'active': 'نشط',
  };

  Widget _head(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
        child: Text(text,
            style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: T.goldDeep)),
      );

  @override
  Widget build(BuildContext context) {
    final user = (_data?['user'] as Map?)?.cast<String, dynamic>();
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar(user?['full_name']?.toString() ?? 'ملف الزبون'),
      body: stateView(
        loading: _loading,
        error: _error,
        empty: _data == null,
        emptyText: 'لا بيانات',
        onRetry: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
          children: [
            cardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text((user?['full_name'] ?? '—').toString(),
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                  const SizedBox(height: 3),
                  Text((user?['phone'] ?? '').toString(),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 14, color: S.muted)),
                  const SizedBox(height: 3),
                  Text(
                      'الدور: ${user?['role'] == 'both' ? 'راكب وسائق' : 'راكب'} · منذ ${formatWhen(user?['created_at'])}',
                      style: TextStyle(fontSize: 12.5, color: S.muted)),
                  if (user?['status'] == 'suspended')
                    const Text('الحساب محظور',
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: T.danger)),
                  if (user?['status'] == 'deleted')
                    const Text('الحساب محذوف',
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: T.danger)),
                ],
              ),
            ),
            _head('النقاط'),
            _pointsRow(),
            _head('الاشتراكات'),
            ..._subs(),
            _head('الرحلات'),
            ..._rides(),
            _head('الشكاوى'),
            ..._tickets(),
            const SizedBox(height: 20),
            if (user != null) _actions(user),
          ],
        ),
      ),
    );
  }

  Widget _actions(Map<String, dynamic> user) {
    final status = user['status']?.toString() ?? 'active';
    Future<void> run(String action, String label, String confirm) async {
      final done = await personStatusAction(context,
          userId: widget.customerId,
          action: action,
          label: label,
          confirmText: confirm);
      if (!done || !mounted) return;
      if (action == 'delete') {
        Navigator.of(context).pop();
      } else {
        _load();
      }
    }

    return Wrap(
      spacing: 9,
      runSpacing: 9,
      children: [
        if (status != 'active')
          goldButton(
              'تفعيل',
              () => run('activate', 'تفعيل الحساب',
                  'يرجع الحساب يخدم ويدخل عادي.'),
              icon: Icons.lock_open),
        if (status == 'active')
          ghostButton(
              'حظر',
              () => run('suspend', 'حظر الحساب',
                  'الحظر يمنع الدخول في الحين.'),
              icon: Icons.block),
        ghostButton('تعديل الاسم', () async {
          final body = await editPersonDialog(context,
              name: (user['full_name'] ?? '').toString());
          if (body == null) return;
          final saved = await savePersonEdit(context,
              userId: widget.customerId, body: body);
          if (saved && mounted) _load();
        }, icon: Icons.edit),
        if (status != 'deleted')
          ghostButton(
              'حذف',
              () => run('delete', 'حذف الحساب',
                  'حذف ناعم: الحساب يتعطل نهائياً للدخول، والتاريخ يبقى محفوظاً.'),
              icon: Icons.delete_outline),
      ],
    );
  }

  Widget _pointsRow() {
    final p = (_data?['points'] as Map?)?.cast<String, dynamic>();
    final balance = (p?['balance'] as num?)?.toInt() ?? 0;
    final earned = (p?['totalEarned'] as num?)?.toInt() ?? 0;
    return Row(
      children: [
        const Icon(Icons.stars, size: 19, color: T.goldDeep),
        const SizedBox(width: 8),
        Text('الرصيد: $balance نقطة',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(width: 12),
        Text('مجموع ما ربح: $earned',
            style: TextStyle(fontSize: 13, color: S.muted)),
      ],
    );
  }

  List<Widget> _subs() {
    final subs = (_data?['subscriptions'] as List?) ?? [];
    if (subs.isEmpty) {
      return [
        Text('لا اشتراكات', style: TextStyle(color: S.muted, fontSize: 13.5))
      ];
    }
    return subs.map((raw) {
      final s = (raw as Map).cast<String, dynamic>();
      return cardBox(
        child: Row(
          children: [
            Expanded(
              child: Text(
                  '${s['plan_name']} · باقي ${s['rides_left']} رحلة',
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: S.text)),
            ),
            Text('${_statusAr[s['status']] ?? s['status']} · حتى ${s['ends_on']}',
                style: TextStyle(fontSize: 12, color: S.muted)),
          ],
        ),
      );
    }).toList();
  }

  List<Widget> _rides() {
    final rides = (_data?['rides'] as List?) ?? [];
    if (rides.isEmpty) {
      return [
        Text('لا رحلات بعد', style: TextStyle(color: S.muted, fontSize: 13.5))
      ];
    }
    return rides.map((raw) {
      final r = (raw as Map).cast<String, dynamic>();
      final total = (r['price_total_centimes'] as num?)?.toInt() ?? 0;
      final disc = (r['price_discount_centimes'] as num?)?.toInt() ?? 0;
      return cardBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                      '${r['pickup_label'] ?? '—'} ← ${r['dropoff_label'] ?? '—'}',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: S.text)),
                ),
                Text(formatDzd(total - disc),
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: T.goldDeep)),
              ],
            ),
            const SizedBox(height: 3),
            Text(
                '${_statusAr[r['status']] ?? r['status']} · ${formatWhen(r['created_at'])}'
                '${r['driver_name'] != null ? ' · السائق: ${r['driver_name']}' : ''}',
                style: TextStyle(fontSize: 12.5, color: S.muted)),
          ],
        ),
      );
    }).toList();
  }

  List<Widget> _tickets() {
    final tickets = (_data?['tickets'] as List?) ?? [];
    if (tickets.isEmpty) {
      return [
        Text('لا شكاوى', style: TextStyle(color: S.muted, fontSize: 13.5))
      ];
    }
    return tickets.map((raw) {
      final t = (raw as Map).cast<String, dynamic>();
      return cardBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text((t['subject'] ?? '').toString(),
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: S.text)),
                ),
                Text(_statusAr[t['status']] ?? t['status'].toString(),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: t['status'] == 'closed'
                            ? S.muted
                            : T.danger)),
              ],
            ),
            if (t['last_message'] != null) ...[
              const SizedBox(height: 3),
              Text(t['last_message'].toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: S.softText)),
            ],
            const SizedBox(height: 3),
            Text('${t['message_count']} رسالة · ${formatWhen(t['updated_at'])}',
                style: TextStyle(fontSize: 12, color: S.muted)),
          ],
        ),
      );
    }).toList();
  }
}
