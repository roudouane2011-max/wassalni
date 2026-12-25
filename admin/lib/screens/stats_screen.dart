import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';
import 'admin_rides_screen.dart';

/// Platform statistics (owner order 2026-11-20: «كل شيء في التطبيق
/// تقوم باحصائه») - every figure comes live from GET /admin/stats.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  Map<String, dynamic>? _stats;
  // Recent completed rides with per-ride details (owner, 2026-12-05).
  List<dynamic> _recentRides = [];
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
      final j = await api.request('GET', '/admin/stats');
      if (mounted) {
        setState(() {
          _stats = (j['stats'] as Map?)?.cast<String, dynamic>();
          _loading = false;
        });
      }
      // Recent completed rides ride along, but their failure must
      // never take the whole statistics screen down.
      try {
        final rj = await api.request('GET', '/admin/rides?limit=10');
        if (mounted) {
          setState(() {
            _recentRides = (rj['rides'] as List?) ?? [];
          });
        }
      } catch (_) {
        // counters stay authoritative; the list is a drill-down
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

  Map<String, dynamic> _sec(String key) =>
      (_stats?[key] as Map?)?.cast<String, dynamic>() ?? {};
  int _n(Map<String, dynamic> m, String k) => (m[k] as num?)?.toInt() ?? 0;

  Widget _head(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 12, 2, 8),
        child: Text(text,
            style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: T.goldDeep)),
      );

  Widget _grid(List<(String, String)> cells) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.9,
      children: cells.map((c) {
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: adminGlassDeco(radius: 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(c.$2,
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: S.text)),
              const SizedBox(height: 2),
              Text(c.$1, style: TextStyle(fontSize: 12.5, color: S.muted)),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _topList(String title, List<dynamic> rows, String Function(Map) line) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(title),
        cardBox(
          child: Column(
            children: rows.map((raw) {
              final m = (raw as Map).cast<String, dynamic>();
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text((m['full_name'] ?? m['phone'] ?? '—').toString(),
                          style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: S.text)),
                    ),
                    Text(line(m),
                        style: TextStyle(fontSize: 13, color: S.muted)),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final users = _sec('users');
    final drivers = _sec('drivers');
    final rides = _sec('rides');
    final money = _sec('money');
    final topups = _sec('topups');
    final misc = _sec('misc');
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('الإحصائيات', actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
      ]),
      body: stateView(
        loading: _loading,
        error: _error,
        empty: _stats == null,
        emptyText: 'لا بيانات',
        onRetry: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 26),
          children: [
            _head('المستخدمون والسائقون'),
            _grid([
              ('مستخدمون (المجموع)', '${_n(users, 'total')}'),
              ('جدد اليوم', '${_n(users, 'new_today')}'),
              ('زبائن', '${_n(users, 'passengers') + _n(users, 'both')}'),
              ('سائقون موافقون', '${_n(drivers, 'approved')}'),
              ('سائقون معلّقون', '${_n(drivers, 'pending')}'),
              ('متصلون دركا', '${_n(drivers, 'online_now')}'),
            ]),
            _head('الرحلات'),
            _grid([
              ('رحلات (المجموع)', '${_n(rides, 'total')}'),
              ('رحلات اليوم', '${_n(rides, 'today')}'),
              ('مكتملة', '${_n(rides, 'completed')}'),
              ('جارية دركا', '${_n(rides, 'in_progress')}'),
              ('ملغاة', '${_n(rides, 'cancelled')}'),
              ('منتهية بلا سائق', '${_n(rides, 'expired')}'),
            ]),
            _head('الرحلات المكتملة — الأخيرة'),
            if (_recentRides.isEmpty)
              Text('لا رحلات مكتملة بعد',
                  style: TextStyle(fontSize: 13.5, color: S.muted)),
            for (final r in _recentRides)
              RideCard(ride: (r as Map).cast<String, dynamic>()),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const AdminRidesScreen(),
                  ));
                },
                icon: const Icon(Icons.list_alt, size: 18),
                label: const Text('عرض كل الرحلات',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            _head('الأموال'),
            _grid([
              ('مداخيل اليوم', formatDzd(_n(money, 'revenue_today'))),
              ('مداخيل الشهر', formatDzd(_n(money, 'revenue_month'))),
              ('المداخيل (المجموع)', formatDzd(_n(money, 'revenue_total'))),
              ('عمولات اليوم', formatDzd(_n(money, 'commission_today'))),
              ('العمولات (المجموع)', formatDzd(_n(money, 'commission_total'))),
              ('شحنات مؤكدة', formatDzd(_n(topups, 'confirmed_centimes'))),
            ]),
            _head('أخرى'),
            _grid([
              ('اشتراكات نشطة', '${_n(misc, 'subscriptions_active')}'),
              ('شكاوى مفتوحة', '${_n(misc, 'tickets_open')}'),
              ('أكواد خصم نشطة', '${_n(misc, 'promos_active')}'),
              ('استعمالات الأكواد', '${_n(misc, 'promos_used')}'),
              ('شحنات معلّقة', '${_n(topups, 'pending_count')}'),
              ('سائقون مرفوضون', '${_n(drivers, 'rejected')}'),
            ]),
            _topList('أفضل السائقين (رحلات مكتملة)',
                (_stats?['topDrivers'] as List?) ?? [],
                (m) => '${(m['rides'] as num?)?.toInt() ?? 0} رحلة'),
            _topList('أفضل الزبائن',
                (_stats?['topCustomers'] as List?) ?? [],
                (m) =>
                    '${(m['rides'] as num?)?.toInt() ?? 0} رحلة · ${formatDzd((m['spent_centimes'] as num?)?.toInt() ?? 0)}'),
          ],
        ),
      ),
    );
  }
}
