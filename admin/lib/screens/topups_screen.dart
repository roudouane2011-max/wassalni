import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';
import 'driver_detail_screen.dart';
import 'customer_detail_screen.dart';

/// Pending wallet topups (cash / BaridiMob): confirm credits the
/// driver's wallet through the append-only ledger, server-side.
class TopupsScreen extends StatefulWidget {
  const TopupsScreen({super.key});

  @override
  State<TopupsScreen> createState() => _TopupsScreenState();
}

class _TopupsScreenState extends State<TopupsScreen> {
  List<dynamic> _items = [];
  bool _loading = true;
  String? _error;
  final Set<int> _busy = {};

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
      final j = await api.request('GET', '/admin/topups/pending');
      if (mounted) {
        setState(() {
          _items = (j['topups'] as List?) ?? [];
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

  Future<void> _act(Map<String, dynamic> t, bool confirm) async {
    final id = (t['id'] as num).toInt();
    final amount = formatDzd((t['amount_centimes'] as num).toInt());
    final who = (t['full_name'] ?? t['phone'] ?? '').toString();
    final ok = await confirmDialog(context,
        title: confirm ? 'تأكيد الشحن' : 'رفض الشحن',
        body: confirm
            ? 'تأكد شحن $amount لـ$who؟ المبلغ يدخل محفظتو فوراً.'
            : 'ترفض شحن $amount لـ$who؟',
        confirmLabel: confirm ? 'تأكيد' : 'رفض',
        danger: !confirm);
    if (!ok) return;
    setState(() => _busy.add(id));
    try {
      await api.request(
          'POST', '/admin/topups/$id/${confirm ? 'confirm' : 'reject'}');
      if (mounted) {
        setState(() => _items
            .removeWhere((x) => ((x as Map)['id'] as num).toInt() == id));
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(confirm ? 'تأكد الشحن ✓' : 'ترفض الشحن')));
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('شحنات المحافظ', actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
      ]),
      body: stateView(
        loading: _loading,
        error: _error,
        empty: _items.isEmpty,
        emptyText: 'لا شحنات معلقة ✓',
        onRetry: _load,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          itemCount: _items.length,
          itemBuilder: (ctx, i) {
            final t = (_items[i] as Map).cast<String, dynamic>();
            final id = (t['id'] as num).toInt();
            final method = t['method'] == 'baridimob' ? 'بريدي موب' : 'نقداً';
            return cardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                            formatDzd((t['amount_centimes'] as num).toInt()),
                            style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: T.goldDeep)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: S.field,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: S.border),
                        ),
                        child: Text(method,
                            style:
                                TextStyle(fontSize: 12, color: S.softText)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                      '${t['full_name'] ?? '—'} · ${t['phone'] ?? ''}',
                      style: TextStyle(fontSize: 13.5, color: S.muted)),
                  if (t['external_ref'] != null &&
                      '${t['external_ref']}'.isNotEmpty)
                    Text('مرجع: ${t['external_ref']}',
                        style: TextStyle(fontSize: 12.5, color: S.muted)),
                  Text(formatWhen(t['created_at']),
                      style: TextStyle(fontSize: 12, color: S.muted)),
                  const SizedBox(height: 11),
                  Row(
                    children: [
                      goldButton('تأكيد', () => _act(t, true),
                          busy: _busy.contains(id)),
                      const SizedBox(width: 9),
                      ghostButton('رفض',
                          _busy.contains(id) ? null : () => _act(t, false)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () async {
                          final uid = (t['user_id'] as num).toInt();
                          final isDriver =
                              t['role'] == 'driver' || t['role'] == 'both';
                          await Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => isDriver
                                ? DriverDetailScreen(driverId: uid)
                                : CustomerDetailScreen(customerId: uid),
                          ));
                          _load();
                        },
                        icon: const Icon(Icons.folder_open, size: 18),
                        label: const Text('الملف'),
                        style: TextButton.styleFrom(
                            foregroundColor: T.goldDeep),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
