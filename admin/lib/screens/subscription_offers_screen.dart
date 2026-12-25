import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';

/// Subscription offers review (owner, 2026-11-20): drivers set
/// their own subscription prices; the admin ONLY approves or
/// rejects - prices are never set here. Approved offers appear in
/// the customer app with the driver's name and car.
class SubscriptionOffersScreen extends StatefulWidget {
  const SubscriptionOffersScreen({super.key});

  @override
  State<SubscriptionOffersScreen> createState() =>
      _SubscriptionOffersScreenState();
}

class _SubscriptionOffersScreenState extends State<SubscriptionOffersScreen> {
  List<dynamic> _pending = [];
  List<dynamic> _approved = [];
  List<dynamic> _rejected = [];
  bool _loading = true;
  String? _error;
  int? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await api.request('GET', '/admin/subscription-offers?status=pending');
      final a = await api.request('GET', '/admin/subscription-offers?status=approved');
      final r = await api.request('GET', '/admin/subscription-offers?status=rejected');
      if (mounted) {
        setState(() {
          _pending = (p['offers'] as List?) ?? [];
          _approved = (a['offers'] as List?) ?? [];
          _rejected = (r['offers'] as List?) ?? [];
          _loading = false;
          _error = null;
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

  Future<void> _review(int id, bool approve) async {
    if (!approve) {
      final ok = await confirmDialog(context,
          title: 'رفض العرض',
          body: 'السائق يوصلو تنبيه بالرفض. تكمل؟',
          confirmLabel: 'رفض');
      if (!ok) return;
    }
    setState(() => _busyId = id);
    try {
      await api.request(
          'POST', '/admin/subscription-offers/$id/${approve ? 'approve' : 'reject'}');
      if (mounted) {
        snack(context, approve ? 'توافق على العرض — ولى ظاهر للزبائن' : 'ترفض العرض');
        await _load();
      }
    } on ApiException catch (e) {
      if (mounted) snack(context, e.messageAr, error: true);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('عروض الاشتراكات'),
      body: stateView(
        loading: _loading,
        error: _error,
        empty: _pending.isEmpty && _approved.isEmpty && _rejected.isEmpty,
        emptyText: 'لا عروض اشتراك بعد',
        onRetry: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 26),
          children: [
            Text('الأسعار يحددها السائقون — دورك الموافقة ولا الرفض برك',
                style: TextStyle(fontSize: 13, color: S.muted)),
            const SizedBox(height: 14),
            _section('تنتظر المراجعة', _pending, reviewable: true),
            _section('مقبولة', _approved, reviewable: false),
            _section('مرفوضة', _rejected, reviewable: false),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<dynamic> items, {required bool reviewable}) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
        const SizedBox(height: 10),
        ...items.map((o) => _tile(o, reviewable: reviewable)),
        const SizedBox(height: 18),
      ],
    );
  }

  Widget _tile(dynamic raw, {required bool reviewable}) {
    final o = (raw as Map).cast<String, dynamic>();
    final driver = (o['driver'] as Map?)?.cast<String, dynamic>();
    final id = o['id'] as int;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: cardBox(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(o['name']?.toString() ?? '',
                      style: TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w800, color: S.text)),
                ),
                Text(formatDzd((o['priceCentimes'] as num?)?.toInt() ?? 0),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800, color: T.goldDeep)),
              ],
            ),
            const SizedBox(height: 5),
            Text('${o['ridesIncluded']} رحلة • صالحة ${o['validityDays']} يوم',
                style: TextStyle(fontSize: 13.5, color: S.muted)),
            if (driver != null) ...[
              const SizedBox(height: 3),
              Text(
                'السائق: ${driver['name']}'
                '${(driver['car']?.toString() ?? '').isNotEmpty ? ' — ${driver['car']}' : ''}'
                '${(driver['plate']?.toString() ?? '').isNotEmpty ? ' (${driver['plate']})' : ''}',
                style: TextStyle(fontSize: 13.5, color: S.text),
              ),
            ],
            if (reviewable) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: goldButton(
                      'موافقة',
                      _busyId == null ? () => _review(id, true) : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ghostButton(
                      'رفض',
                      _busyId == null ? () => _review(id, false) : null,
                      icon: Icons.close,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
