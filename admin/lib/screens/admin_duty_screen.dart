import 'package:flutter/material.dart';
import '../core/ui.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';

/// Duty-pharmacy roster editor (engagement plan idea 1, 2026-11-26):
/// the coming 14 nights; tap a night, pick the pharmacy from the
/// gazetteer's pharmacies, or clear it. The user app reads tonight's
/// row through /city/today - a wrong entry publishes wrong duty
/// information to the whole city, so changes apply one night at a
/// time with an immediate reload.
class AdminDutyScreen extends StatefulWidget {
  const AdminDutyScreen({super.key});

  @override
  State<AdminDutyScreen> createState() => _AdminDutyScreenState();
}

const _weekdays = [
  'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'
];

class _AdminDutyScreenState extends State<AdminDutyScreen> {
  List<dynamic> _days = [];
  List<dynamic> _pharmacies = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final duty = await api.request('GET', '/admin/duty');
      final gaz = await api.request('GET', '/gazetteer');
      final places = (gaz['places'] as List?) ?? [];
      if (mounted) {
        setState(() {
          _days = (duty['days'] as List?) ?? [];
          _pharmacies = places
              .where((p) => (p as Map)['category'] == 'صيدلية')
              .toList();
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

  Future<void> _set(String date, int? placeId) async {
    setState(() => _busy = true);
    try {
      await api.request('PUT', '/admin/duty',
          body: {'date': date, 'placeId': placeId});
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _pick(Map<String, dynamic> day) {
    final date = day['date'].toString();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: S.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('مناوبة $date',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: S.text)),
            ),
            if (day['placeId'] != null)
              ListTile(
                leading: const Icon(Icons.clear, color: T.danger),
                title: const Text('مسح المناوبة',
                    style: TextStyle(
                        color: T.danger, fontWeight: FontWeight.w700)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _set(date, null);
                },
              ),
            for (final raw in _pharmacies)
              ListTile(
                leading: Icon(Icons.local_pharmacy,
                    color: (raw as Map)['id'] == day['placeId']
                        ? T.goldDeep
                        : S.muted),
                title: Text(raw['nameAr']?.toString() ?? '',
                    style: TextStyle(
                        fontWeight: FontWeight.w700, color: S.text)),
                trailing: raw['id'] == day['placeId']
                    ? const Icon(Icons.check, color: T.goldDeep)
                    : null,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _set(date, raw['id'] as int);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('مناوبة الصيدليات'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _error != null
              ? Center(
                  child: Text(_error!,
                      style: const TextStyle(
                          color: T.danger, fontWeight: FontWeight.w700)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
                  children: [
                    Text(
                        'الأيام الـ14 الجاية — اضغط على ليلة واختر صيدلية المناوبة. التطبيق يبيّن ليلة اليوم للزبائن والسائقين.',
                        style: TextStyle(fontSize: 13, color: S.muted)),
                    const SizedBox(height: 12),
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: LinearProgressIndicator(color: T.goldDeep),
                      ),
                    for (final raw in _days)
                      Builder(builder: (_) {
                        final day = (raw as Map).cast<String, dynamic>();
                        final date = day['date'].toString();
                        final dt = DateTime.tryParse(date);
                        final wd = dt == null
                            ? ''
                            : _weekdays[(dt.weekday - 1).clamp(0, 6)];
                        final isToday = _days.isNotEmpty &&
                            date ==
                                ((_days.first as Map)['date']?.toString() ??
                                    '');
                        return Container(
                          margin: const EdgeInsets.only(bottom: 9),
                          decoration: adminGlassDeco(radius: 16),
                          child: ListTile(
                            title: Text('$wd $date${isToday ? ' — الليلة' : ''}',
                                style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: S.text)),
                            subtitle: Text(
                                day['nameAr']?.toString() ?? 'غير مسجّلة',
                                style: TextStyle(
                                    fontSize: 13,
                                    color: day['nameAr'] == null
                                        ? T.danger
                                        : S.muted,
                                    fontWeight: FontWeight.w700)),
                            trailing: const Icon(Icons.edit_outlined,
                                color: T.goldDeep, size: 20),
                            onTap: _busy ? null : () => _pick(day),
                          ),
                        );
                      }),
                  ],
                ),
    );
  }
}
