import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import '../core/api_client.dart';
import '../core/ride_api.dart';

/// رحلاتي - the passenger's ride history (menu item, owner 2026-11-18).
/// Trip History rework (owner-approved plan, 2026-11-20): filter chips,
/// a fare RECEIPT («الوصل») for completed rides, and RE-BOOK
/// («إعادة الحجز») which pops a {pickup, dropoff} pair back to the
/// passenger home, which applies it and loads a fresh quote.
class MyRidesScreen extends StatefulWidget {
  const MyRidesScreen({super.key});

  @override
  State<MyRidesScreen> createState() => _MyRidesScreenState();
}

class _MyRidesScreenState extends State<MyRidesScreen> {
  List<dynamic> _rides = [];
  bool _loading = true;
  String? _error;
  String _filter = 'all'; // all | completed | closed

  static const _statusAr = {
    'requested': 'قيد البحث عن سائق',
    'accepted': 'مقبولة',
    'arriving': 'السائق في الطريق',
    'arrived': 'وصل السائق',
    'started': 'جارية',
    'completed': 'مكتملة',
    'cancelled': 'ملغاة',
    'expired': 'انتهت بلا سائق',
  };

  static const _payAr = {
    'cash': 'نقداً',
    'wallet': 'من المحفظة',
    'subscription': 'بالاشتراك',
  };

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
      final rides = await myRides();
      if (!mounted) return;
      setState(() {
        _rides = rides;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _loading = false;
      });
    }
  }

  String _when(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} · ${two(d.hour)}:${two(d.minute)}';
  }

  bool _inFilter(Map<String, dynamic> r) {
    final s = '${r['status']}';
    if (_filter == 'completed') return s == 'completed';
    if (_filter == 'closed') return s == 'cancelled' || s == 'expired';
    return true;
  }

  void _receipt(Map<String, dynamic> r) {
    final price = (r['price'] as Map?)?.cast<String, dynamic>() ?? {};
    final driver = (r['driver'] as Map?)?.cast<String, dynamic>();
    final vehicle = (driver?['vehicle'] as Map?)?.cast<String, dynamic>();
    int c(String k) => (price[k] as num?)?.toInt() ?? 0;
    final distM = (r['distanceM'] as num?)?.toInt() ?? 0;
    final durS = (r['durationS'] as num?)?.toInt() ?? 0;

    Widget row(String label, String value, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 14,
                      color: bold ? S.text : S.muted,
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
              const Spacer(),
              Text(value,
                  style: TextStyle(
                      fontSize: 14,
                      color: S.text,
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w700)),
            ],
          ),
        );

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: S.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('وصل الرحلة',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              '${r['pickup']?['label'] ?? ''} ← ${r['dropoff']?['label'] ?? ''}',
              textAlign: TextAlign.center,
              style: TextStyle(color: S.muted, fontSize: 13.5),
            ),
            Text(
              _when(r['completedAt'] ?? r['requestedAt']),
              textAlign: TextAlign.center,
              style: TextStyle(color: S.muted, fontSize: 12.5),
            ),
            const Divider(height: 22),
            if (driver != null)
              row('السائق',
                  '${driver['fullName'] ?? ''}'
                  '${vehicle != null ? ' · ${vehicle['make'] ?? ''} ${vehicle['model'] ?? ''} · ${vehicle['plate'] ?? ''}' : ''}'),
            if (distM > 0)
              row('المسافة', '${(distM / 1000).toStringAsFixed(1)} كم'),
            if (durS > 0) row('المدة', '${(durS / 60).ceil()} دقيقة'),
            const Divider(height: 22),
            // Fare-component rows hidden (owner, 2026-11-23):
            // distance + total + paid only, like the completion sheet.
            if (c('discount') > 0)
              row('خصم', '-${formatDzd(c('discount'))}'),
            if (c('pointsDiscount') > 0)
              row('دفعت بالنقاط', '-${formatDzd(c('pointsDiscount'))}'),
            if (c('waiting') > 0)
              row('رسم انتظار', '+${formatDzd(c('waiting'))}'),
            row('الإجمالي', formatDzd(c('total'))),
            row('المدفوع (${_payAr['${r['paymentMethod']}'] ?? ''})',
                formatDzd(c('charged')),
                bold: true),
          ],
        ),
      ),
    );
  }

  void _rebook(Map<String, dynamic> r) {
    // Hand the pair back to the passenger home, which applies it and
    // loads a fresh quote; the passenger confirms with the normal
    // request button (no ride is created here).
    Navigator.of(context).pop(<String, dynamic>{
      'pickup': (r['pickup'] as Map?)?.cast<String, dynamic>(),
      'dropoff': (r['dropoff'] as Map?)?.cast<String, dynamic>(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        _rides.where((e) => _inFilter((e as Map).cast<String, dynamic>())).toList();
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'رحلاتي'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!,
                          style: const TextStyle(color: T.danger, fontSize: 15)),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _load,
                        child: const Text('عاود المحاولة'),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                      child: Row(
                        children: [
                          for (final (key, label) in [
                            ('all', 'الكل'),
                            ('completed', 'مكتملة'),
                            ('closed', 'ملغاة'),
                          ]) ...[
                            ChoiceChip(
                              label: Text(label),
                              selected: _filter == key,
                              onSelected: (_) => setState(() => _filter = key),
                              selectedColor: T.gold,
                              labelStyle: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _filter == key ? T.ink : S.text,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                    Expanded(
                      child: visible.isEmpty
                          ? Center(
                              child: EmptyState(
                                image: 'assets/images/empty-rides.png',
                                title: _rides.isEmpty
                                    ? 'ما عندك حتى رحلة بعد'
                                    : 'ما كاش رحلات في هذا التصنيف',
                                subtitle: _rides.isEmpty
                                    ? 'أول رحلة تطلبها تظهر هنا'
                                    : null,
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: visible.length,
                              itemBuilder: (context, i) {
                                final r = (visible[i] as Map)
                                    .cast<String, dynamic>();
                                final price = (r['price'] as Map?)
                                    ?.cast<String, dynamic>();
                                final charged =
                                    (price?['charged'] as num?)?.toInt() ?? 0;
                                final driver = (r['driver'] as Map?)
                                    ?.cast<String, dynamic>();
                                final done = r['status'] == 'completed';
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.all(16),
                                  decoration: glassCardDeco(radius: 18),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(Icons.place,
                                              size: 17, color: T.goldDeep),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Text(
                                              '${r['pickup']?['label'] ?? ''} ← ${r['dropoff']?['label'] ?? ''}',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14.5,
                                                  color: S.text),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Text(_when(r['requestedAt']),
                                              style: TextStyle(
                                                  color: S.muted,
                                                  fontSize: 12.5)),
                                          const SizedBox(width: 10),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 9, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: done
                                                  ? const Color(0xFFE3F6EC)
                                                  : const Color(0xFFF1F1F4),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              _statusAr['${r['status']}'] ??
                                                  '${r['status']}',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: done
                                                      ? T.emeraldDeep
                                                      : S.muted),
                                            ),
                                          ),
                                          const Spacer(),
                                          Text(formatDzd(charged),
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 15,
                                                  color: S.text)),
                                        ],
                                      ),
                                      if (driver != null) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          'السائق: ${driver['fullName'] ?? ''}',
                                          style: TextStyle(
                                              color: S.muted, fontSize: 12.5),
                                        ),
                                      ],
                                      if (done) ...[
                                        const SizedBox(height: 12),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: OutlinedButton.icon(
                                                onPressed: () => _receipt(r),
                                                icon: const Icon(
                                                    Icons.receipt_long,
                                                    size: 18),
                                                label: const Text('الوصل'),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: ElevatedButton.icon(
                                                onPressed: () => _rebook(r),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: T.gold,
                                                  foregroundColor: T.ink,
                                                ),
                                                icon: const Icon(Icons.replay,
                                                    size: 18),
                                                label:
                                                    const Text('إعادة الحجز'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
    );
  }
}
