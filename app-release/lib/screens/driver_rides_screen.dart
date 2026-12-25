import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import '../core/api_client.dart';
import '../core/driver_api.dart';
import '../core/ride_api.dart' show formatDzd;

/// The driver's rides (رحلاتي on the driver surface): every ride
/// assigned to him, newest first, from GET /driver/rides.
class DriverRidesScreen extends StatefulWidget {
  const DriverRidesScreen({super.key});

  @override
  State<DriverRidesScreen> createState() => _DriverRidesScreenState();
}

class _DriverRidesScreenState extends State<DriverRidesScreen> {
  List<dynamic> _rides = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await getDriverRides();
      if (mounted) setState(() => _rides = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _statusLabel(String s) => switch (s) {
        'completed' => 'مكتملة',
        'cancelled' => 'ملغاة',
        'started' => 'جارية',
        'arrived' => 'وصل',
        'arriving' => 'في الطريق',
        'accepted' => 'مقبولة',
        _ => s,
      };

  String _fmtDate(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'رحلاتي'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _error != null
              ? Center(
                  child: Text(_error!,
                      style: const TextStyle(
                          color: T.danger, fontWeight: FontWeight.w700)))
              : _rides.isEmpty
                  ? const Center(
                      child: EmptyState(
                        image: 'assets/images/empty-rides.png',
                        title: 'ما عندك حتى رحلة بعد',
                        subtitle: 'الرحلات اللي تكملها تظهر هنا',
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
                      children: [
                        for (final r in _rides) ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: glassCardDeco(radius: 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Text('رحلة #${r['id']}',
                                        style:  TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: S.text)),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 9, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: r['status'] == 'completed'
                                            ? T.emerald.withValues(alpha: 0.16)
                                            : r['status'] == 'cancelled'
                                                ? T.danger
                                                    .withValues(alpha: 0.14)
                                                : T.gold
                                                    .withValues(alpha: 0.18),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                          _statusLabel(
                                              r['status']?.toString() ?? ''),
                                          style:  TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: S.text)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                    'من: ${(r['pickup'] as Map?)?['label'] ?? ''}',
                                    style:  TextStyle(
                                        fontSize: 13, color: S.text)),
                                Text(
                                    'إلى: ${(r['dropoff'] as Map?)?['label'] ?? ''}',
                                    style:  TextStyle(
                                        fontSize: 13, color: S.text)),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Text(
                                        formatDzd(((r['price'] as Map?)?['total']
                                                as num?)
                                                ?.toInt() ??
                                            0),
                                        style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: T.goldDeep)),
                                    const Spacer(),
                                    Text(
                                        _fmtDate(r['requestedAt']?.toString()),
                                        style:  TextStyle(
                                            fontSize: 11.5,
                                            color: S.muted)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
    );
  }
}
