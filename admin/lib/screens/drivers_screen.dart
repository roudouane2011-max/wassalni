import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';
import 'driver_detail_screen.dart';

/// Pending driver registrations: approve (creates the driver wallet
/// server-side) or reject with an optional reason.
class DriversScreen extends StatefulWidget {
  const DriversScreen({super.key});

  @override
  State<DriversScreen> createState() => _DriversScreenState();
}

class _DriversScreenState extends State<DriversScreen> {
  List<dynamic> _items = [];
  List<dynamic> _all = [];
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
      final j = await api.request('GET', '/admin/drivers/pending');
      final a = await api.request('GET', '/admin/drivers');
      if (mounted) {
        setState(() {
          _items = (j['drivers'] as List?) ?? [];
          _all = (a['drivers'] as List?) ?? [];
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

  Future<void> _act(Map<String, dynamic> d, bool approve) async {
    final id = (d['user_id'] as num).toInt();
    final name = (d['full_name'] ?? d['phone'] ?? '').toString();
    String? reason;
    if (!approve) {
      reason = await _reasonDialog(name);
      if (reason == null) return; // cancelled
    } else {
      final ok = await confirmDialog(context,
          title: 'قبول السائق',
          body: 'تقبل $name سائقاً؟ تنشأ له محفظة سائق فوراً.',
          confirmLabel: 'قبول');
      if (!ok) return;
    }
    setState(() => _busy.add(id));
    try {
      final res = await api.request(
        'POST',
        approve
            ? '/admin/drivers/$id/approve'
            : '/admin/drivers/$id/reject',
        body: approve ? null : {'reason': reason},
      );
      if (mounted) {
        setState(() => _items.removeWhere(
            (x) => ((x as Map)['user_id'] as num).toInt() == id));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(approve ? 'تقبل $name ✓' : 'ترفض $name'),
        ));
        final missing = res['missing'] as List?;
        if (approve && missing != null && missing.isNotEmpty) {
          await showMissingWarning(context, missing);
        }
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

  Future<String?> _reasonDialog(String name) async {
    final ctrl = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: S.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('رفض $name',
            style: TextStyle(
                fontWeight: FontWeight.w800, color: S.text, fontSize: 17)),
        content: TextField(
          controller: ctrl,
          style: TextStyle(color: S.text),
          decoration: fieldDeco('سبب الرفض (اختياري)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: Text('تراجع', style: TextStyle(color: S.muted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: T.danger,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('رفض',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    return r;
  }

  Widget _allRow(Map<String, dynamic> d) {
    final status = d['approval_status']?.toString() ?? '';
    final (label, color) = switch (status) {
      'approved' => ('موافق', T.success),
      'rejected' => ('مرفوض', T.danger),
      _ => ('معلّق', T.goldDeep),
    };
    final vehicle = [d['make'], d['model'], d['plate']]
        .where((v) => v != null && '$v'.isNotEmpty)
        .join(' · ');
    final rating = (d['rating_avg'] as num?)?.toDouble() ?? 0;
    final rides = (d['rides_completed'] as num?)?.toInt() ?? 0;
    final wallet = (d['wallet_centimes'] as num?)?.toInt() ?? 0;
    return cardBox(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: ListTile(
        leading: Stack(
          children: [
            const CircleAvatar(
              backgroundColor: T.gold,
              child: Icon(Icons.directions_car, color: T.ink, size: 20),
            ),
            if (d['is_online'] == true)
              Positioned(
                bottom: 0,
                left: 0,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: T.success,
                    shape: BoxShape.circle,
                    border: Border.all(color: S.card, width: 2),
                  ),
                ),
              ),
          ],
        ),
        title: Text((d['full_name'] ?? '—').toString(),
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.w800, color: S.text)),
        subtitle: Text(
            '${d['phone'] ?? ''}${vehicle.isNotEmpty ? '\n$vehicle' : ''}'
            '\n$rides رحلة · محفظة ${formatDzd(wallet)}'
            '${rating > 0 ? ' · ★ ${rating.toStringAsFixed(1)}' : ''}',
            style: TextStyle(fontSize: 12.5, color: S.muted)),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w800, color: color)),
        ),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => DriverDetailScreen(
                driverId: (d['user_id'] as num).toInt()),
          ));
          _load();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('السائقون', actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
      ]),
      body: stateView(
        loading: _loading,
        error: _error,
        empty: _items.isEmpty && _all.isEmpty,
        emptyText: 'لا سائقين',
        onRetry: _load,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          itemCount: _items.length + _all.length + 2,
          itemBuilder: (ctx, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
                child: Text(
                    _items.isEmpty
                        ? 'طلبات معلقة: لا شيء ✓'
                        : 'طلبات معلقة (${_items.length})',
                    style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: T.goldDeep)),
              );
            }
            if (i == _items.length + 1) {
              return const Padding(
                padding: EdgeInsets.fromLTRB(2, 10, 2, 8),
                child: Text('كل السائقين',
                    style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: T.goldDeep)),
              );
            }
            if (i > _items.length + 1) {
              final d = (_all[i - _items.length - 2] as Map)
                  .cast<String, dynamic>();
              return _allRow(d);
            }
            final d = (_items[i - 1] as Map).cast<String, dynamic>();
            final id = (d['user_id'] as num).toInt();
            final vehicle = [d['make'], d['model'], d['color'], d['year']]
                .where((v) => v != null && '$v'.isNotEmpty)
                .join(' · ');
            return cardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text((d['full_name'] ?? '—').toString(),
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: S.text)),
                      ),
                      Text(formatWhen(d['created_at']),
                          style: TextStyle(fontSize: 12, color: S.muted)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text((d['phone'] ?? '').toString(),
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 13.5, color: S.muted)),
                  if (vehicle.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(vehicle,
                        style: TextStyle(fontSize: 13.5, color: S.softText)),
                  ],
                  if (d['plate'] != null) ...[
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: S.border),
                      ),
                      child: Text(d['plate'].toString(),
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Colors.black)),
                    ),
                  ],
                  const SizedBox(height: 11),
                  Row(
                    children: [
                      goldButton('قبول', () => _act(d, true),
                          busy: _busy.contains(id)),
                      const SizedBox(width: 9),
                      ghostButton('رفض',
                          _busy.contains(id) ? null : () => _act(d, false)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) =>
                                DriverDetailScreen(driverId: id),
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
