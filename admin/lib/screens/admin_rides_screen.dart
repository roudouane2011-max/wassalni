import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';
import 'admin_ride_detail_screen.dart';

/// Admin rides browser (owner, 2026-12-05): the statistics screen
/// drills into rides - who asked, who drove, from where to where,
/// when, and for how much. Data comes live from GET /admin/rides;
/// each card carries a «التفاصيل» button opening the full ride file.
class AdminRidesScreen extends StatefulWidget {
  const AdminRidesScreen({super.key});

  @override
  State<AdminRidesScreen> createState() => _AdminRidesScreenState();
}

class _AdminRidesScreenState extends State<AdminRidesScreen> {
  List<dynamic> _rides = [];
  Map<String, dynamic> _totals = {};
  bool _loading = true;
  String? _error;
  String _period = 'all';
  String _status = 'completed';
  final _search = TextEditingController();

  static const _periods = [
    ('all', 'الكل'),
    ('today', 'اليوم'),
    ('week', 'الأسبوع'),
    ('month', 'الشهر'),
  ];
  static const _statuses = [
    ('completed', 'مكتملة'),
    ('all', 'كل الحالات'),
    ('cancelled', 'ملغاة'),
    ('expired', 'منتهية بلا سائق'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = Uri(queryParameters: {
        'status': _status,
        'period': _period,
        if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
        'limit': '100',
      }).query;
      final j = await api.request('GET', '/admin/rides?$q');
      if (mounted) {
        setState(() {
          _rides = (j['rides'] as List?) ?? [];
          _totals = (j['totals'] as Map?)?.cast<String, dynamic>() ?? {};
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

  Widget _chips(List<(String, String)> items, String current,
      void Function(String) onPick) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final it in items)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: ChoiceChip(
                label: Text(it.$2),
                selected: current == it.$1,
                onSelected: (_) {
                  setState(() => onPick(it.$1));
                  _load();
                },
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
      appBar: adminAppBar('الرحلات', actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
      ]),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _chips(_periods, _period, (v) => _period = v),
                const SizedBox(height: 6),
                _chips(_statuses, _status, (v) => _status = v),
                const SizedBox(height: 10),
                TextField(
                  controller: _search,
                  onSubmitted: (_) => _load(),
                  style: TextStyle(fontSize: 15, color: S.text),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: S.field,
                    hintText: 'بحث باسم الزبون أو السائق أو هاتفهما…',
                    hintStyle: TextStyle(fontSize: 13.5, color: S.muted),
                    prefixIcon: Icon(Icons.search, color: S.muted),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 11),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${(_totals['count'] as num?)?.toInt() ?? 0} رحلة · المداخيل ${formatDzd((_totals['total_centimes'] as num?)?.toInt() ?? 0)} · العمولات ${formatDzd((_totals['commission_centimes'] as num?)?.toInt() ?? 0)}',
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: S.muted),
                ),
              ],
            ),
          ),
          Expanded(
            child: stateView(
              loading: _loading,
              error: _error,
              empty: _rides.isEmpty,
              emptyText: 'لا رحلات في هذا الاختيار',
              onRetry: _load,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 26),
                itemCount: _rides.length,
                itemBuilder: (_, i) => RideCard(
                  ride: (_rides[i] as Map).cast<String, dynamic>(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One ride summary card with the details button (shared by the
/// rides list and the statistics screen's recent-rides section).
class RideCard extends StatelessWidget {
  final Map<String, dynamic> ride;
  const RideCard({super.key, required this.ride});

  String _km(dynamic m) {
    final v = (m as num?)?.toDouble();
    if (v == null) return '';
    return ' · ${(v / 1000).toStringAsFixed(1)} كم';
  }

  @override
  Widget build(BuildContext context) {
    final pax = (ride['passenger'] as Map?)?.cast<String, dynamic>() ?? {};
    final drv = (ride['driver'] as Map?)?.cast<String, dynamic>();
    final status = '${ride['status'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: adminGlassDeco(radius: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.radio_button_checked,
                  size: 13, color: T.goldDeep),
              const SizedBox(width: 6),
              Expanded(
                child: Text('${ride['pickup_label'] ?? ''}',
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: S.text)),
              ),
              Text(formatDzd((ride['total_centimes'] as num?)?.toInt() ?? 0),
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: T.goldDeep)),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              const Icon(Icons.place, size: 13, color: T.goldDeep),
              const SizedBox(width: 6),
              Expanded(
                child: Text('${ride['dropoff_label'] ?? ''}',
                    style: TextStyle(fontSize: 14.5, color: S.text)),
              ),
              if (status != 'completed')
                Text(
                    status == 'cancelled'
                        ? 'ملغاة'
                        : status == 'expired'
                            ? 'منتهية'
                            : status,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: S.error)),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '${formatWhen(ride['requested_at'])}${_km(ride['distance_m'])} · الزبون: ${pax['name'] ?? ''}${drv != null ? ' · السائق: ${drv['name'] ?? ''}' : ''}',
            style: TextStyle(fontSize: 12.5, color: S.muted),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) =>
                      AdminRideDetailScreen(rideId: (ride['id'] as num).toInt()),
                ));
              },
              icon: const Icon(Icons.info_outline, size: 18),
              label: const Text('التفاصيل',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
