import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';

/// Full ride file (owner, 2026-12-05): parties, vehicle, route,
/// timeline, money, rating, offers and events - everything the
/// platform knows about one ride, from GET /admin/rides/:id.
class AdminRideDetailScreen extends StatefulWidget {
  final int rideId;
  const AdminRideDetailScreen({super.key, required this.rideId});

  @override
  State<AdminRideDetailScreen> createState() => _AdminRideDetailScreenState();
}

class _AdminRideDetailScreenState extends State<AdminRideDetailScreen> {
  Map<String, dynamic>? _ride;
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
      final j = await api.request('GET', '/admin/rides/${widget.rideId}');
      if (mounted) {
        setState(() {
          _ride = (j['ride'] as Map?)?.cast<String, dynamic>();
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

  Widget _section(String title, List<Widget> rows) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
      decoration: adminGlassDeco(radius: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: T.goldDeep)),
          const SizedBox(height: 9),
          ...rows,
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool ltr = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(label,
                style: TextStyle(fontSize: 13, color: S.muted)),
          ),
          Expanded(
            child: Text(value,
                textDirection: ltr ? TextDirection.ltr : null,
                textAlign: ltr ? TextAlign.right : null,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: S.text)),
          ),
        ],
      ),
    );
  }

  String _statusAr(String s) {
    switch (s) {
      case 'completed':
        return 'مكتملة';
      case 'cancelled':
        return 'ملغاة';
      case 'expired':
        return 'منتهية بلا سائق';
      case 'started':
        return 'جارية';
      case 'accepted':
        return 'مقبولة';
      case 'arriving':
        return 'السائق في الطريق';
      case 'arrived':
        return 'السائق وصل';
      case 'requested':
        return 'قيد البحث';
      default:
        return s;
    }
  }

  String _payAr(String s) {
    switch (s) {
      case 'cash':
        return 'نقدًا';
      case 'subscription':
        return 'اشتراك';
      case 'wallet':
        return 'المحفظة';
      default:
        return s;
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _ride;
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('تفاصيل الرحلة #${widget.rideId}', actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
      ]),
      body: stateView(
        loading: _loading,
        error: _error,
        empty: r == null,
        emptyText: 'لا بيانات',
        onRetry: _load,
        child: r == null
            ? const SizedBox.shrink()
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 26),
                children: [
                  _section('الرحلة', [
                    _row('الحالة', _statusAr('${r['status'] ?? ''}')),
                    if (r['booking_id'] != null)
                      _row('المصدر', 'حجز مسبق #${r['booking_id']}'),
                    if (r['cancel_by'] != null)
                      _row('ألغاها', '${r['cancel_by']}'),
                    if (r['cancel_reason'] != null &&
                        '${r['cancel_reason']}'.isNotEmpty)
                      _row('سبب الإلغاء', '${r['cancel_reason']}'),
                  ]),
                  _section('الزبون', [
                    _row('الاسم',
                        '${(r['passenger'] as Map?)?['name'] ?? ''}'),
                    _row('الهاتف',
                        '${(r['passenger'] as Map?)?['phone'] ?? ''}',
                        ltr: true),
                  ]),
                  if (r['driver'] != null)
                    _section('السائق', [
                      _row('الاسم',
                          '${(r['driver'] as Map?)?['name'] ?? ''}'),
                      _row('الهاتف',
                          '${(r['driver'] as Map?)?['phone'] ?? ''}',
                          ltr: true),
                      if ((r['driver'] as Map?)?['vehicle'] != null)
                        _row('السيارة', () {
                          final v = ((r['driver'] as Map)['vehicle'] as Map)
                              .cast<String, dynamic>();
                          return '${v['make'] ?? ''} ${v['model'] ?? ''} · ${v['color'] ?? ''} · ${v['year'] ?? ''}';
                        }()),
                      if ((r['driver'] as Map?)?['vehicle'] != null)
                        _row('اللوحة',
                            '${((r['driver'] as Map)['vehicle'] as Map)['plate'] ?? ''}',
                            ltr: true),
                    ]),
                  _section('المسار', [
                    _row('الانطلاق',
                        '${(r['pickup'] as Map?)?['label'] ?? ''}'),
                    _row('الوصول',
                        '${(r['dropoff'] as Map?)?['label'] ?? ''}'),
                    _row('المسافة', () {
                      final m = (r['distance_m'] as num?)?.toDouble();
                      return m == null
                          ? '—'
                          : '${(m / 1000).toStringAsFixed(2)} كم';
                    }()),
                    _row('المدة', () {
                      final s = (r['duration_s'] as num?)?.toInt();
                      return s == null ? '—' : '${(s / 60).round()} دقيقة';
                    }()),
                  ]),
                  _section('الخط الزمني', [
                    for (final e in [
                      ('طُلبت', 'requested_at'),
                      ('قُبلت', 'accepted_at'),
                      ('وصل السائق', 'arrived_at'),
                      ('انطلقت', 'started_at'),
                      ('اكتملت', 'completed_at'),
                    ])
                      if ((r['timeline'] as Map?)?[e.$2] != null)
                        _row(e.$1, formatWhen((r['timeline'] as Map)[e.$2])),
                  ]),
                  _section('المال', [
                    _row('المبلغ الكلي',
                        formatDzd(((r['price'] as Map?)?['total_centimes'] as num?)?.toInt() ?? 0)),
                    _row('منه الانطلاق',
                        formatDzd(((r['price'] as Map?)?['base_centimes'] as num?)?.toInt() ?? 0)),
                    _row('منه المسافة',
                        formatDzd(((r['price'] as Map?)?['distance_centimes'] as num?)?.toInt() ?? 0)),
                    if ((((r['price'] as Map?)?['pickup_centimes'] as num?)?.toInt() ?? 0) > 0)
                      _row('منه الاقتراب',
                          formatDzd(((r['price'] as Map)['pickup_centimes'] as num).toInt())),
                    if ((((r['price'] as Map?)?['surge_centimes'] as num?)?.toInt() ?? 0) > 0)
                      _row('منه الزيادة',
                          formatDzd(((r['price'] as Map)['surge_centimes'] as num).toInt())),
                    if ((((r['price'] as Map?)?['discount_centimes'] as num?)?.toInt() ?? 0) > 0)
                      _row('الخصم',
                          formatDzd(((r['price'] as Map)['discount_centimes'] as num).toInt())),
                    _row('عمولة المنصة',
                        formatDzd(((r['price'] as Map?)?['commission_centimes'] as num?)?.toInt() ?? 0)),
                    _row('صافي السائق',
                        formatDzd(((r['price'] as Map?)?['driver_net_centimes'] as num?)?.toInt() ?? 0)),
                    _row('الدفع', _payAr('${r['payment_method'] ?? ''}')),
                    if (r['promo_code'] != null)
                      _row('كود الخصم', '${r['promo_code']}'),
                  ]),
                  if (r['rating'] != null)
                    _section('تقييم الزبون', [
                      _row('النجوم',
                          '${'★' * ((r['rating'] as Map)['stars'] as num).toInt()} (${((r['rating'] as Map)['stars'] as num).toInt()}/5)'),
                      if ((r['rating'] as Map)['comment'] != null &&
                          '${(r['rating'] as Map)['comment']}'.isNotEmpty)
                        _row('تعليق', '${(r['rating'] as Map)['comment']}'),
                    ]),
                  _section('العروض والأحداث', [
                    _row('عروض أُرسلت',
                        '${(r['offers'] as Map?)?['offered'] ?? 0}'),
                    _row('قبولات',
                        '${(r['offers'] as Map?)?['accepted'] ?? 0}'),
                    _row('رفوضات',
                        '${(r['offers'] as Map?)?['rejected'] ?? 0}'),
                    const SizedBox(height: 4),
                    for (final ev in ((r['events'] as List?) ?? []))
                      _row(
                          _statusAr('${(ev as Map)['to_status'] ?? ''}'),
                          formatWhen(ev['created_at'])),
                  ]),
                ],
              ),
      ),
    );
  }
}
