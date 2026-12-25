import 'package:flutter/material.dart';
import '../core/ui.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';

/// City events editor (engagement plan idea 4, 2026-11-26): market
/// days, school start, wedding season. The app banner shows the
/// nearest event within 3 days; with «إشعار» on, ONE push goes out
/// the day before - the server hard-caps notified events at one per
/// 7 days, so entering several close events never spams anyone.
class AdminEventsScreen extends StatefulWidget {
  const AdminEventsScreen({super.key});

  @override
  State<AdminEventsScreen> createState() => _AdminEventsScreenState();
}

class _AdminEventsScreenState extends State<AdminEventsScreen> {
  List<dynamic> _events = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final _title = TextEditingController();
  DateTime? _date;
  bool _notify = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await api.request('GET', '/admin/events');
      if (mounted) {
        setState(() {
          _events = (j['events'] as List?) ?? [];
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

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _add() async {
    if (_title.text.trim().isEmpty || _date == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('العنوان والتاريخ لازمان')));
      return;
    }
    setState(() => _busy = true);
    try {
      await api.request('POST', '/admin/events', body: {
        'titleAr': _title.text.trim(),
        'date': _fmt(_date!),
        'notify': _notify,
      });
      _title.clear();
      if (mounted) setState(() => _date = null);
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

  Future<void> _delete(int id) async {
    setState(() => _busy = true);
    try {
      await api.request('DELETE', '/admin/events/$id');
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('مناسبات المدينة'),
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
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: adminGlassDeco(radius: 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('زيد مناسبة',
                              style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: S.text)),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _title,
                            decoration: InputDecoration(
                              labelText: 'العنوان (مثال: السوق الأسبوعي الكبير)',
                              filled: true,
                              fillColor: S.field,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final now = DateTime.now();
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: now.add(const Duration(days: 1)),
                                firstDate: now,
                                lastDate:
                                    now.add(const Duration(days: 365)),
                              );
                              if (picked != null && mounted) {
                                setState(() => _date = picked);
                              }
                            },
                            icon: const Icon(Icons.calendar_month, size: 19),
                            label: Text(
                                _date == null
                                    ? 'اختر التاريخ'
                                    : _fmt(_date!),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
                          ),
                          SwitchListTile(
                            title: Text('إشعار قبلها بيوم',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: S.text)),
                            subtitle: Text(
                                'دفعة وحدة لكل المستعملين — والسيرفر يحدّها لمناسبة وحدة في الأسبوع',
                                style: TextStyle(
                                    fontSize: 12, color: S.muted)),
                            value: _notify,
                            activeThumbColor: T.goldDeep,
                            onChanged: (v) => setState(() => _notify = v),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            decoration: BoxDecoration(
                                gradient: T.goldGradient,
                                borderRadius: BorderRadius.circular(12)),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                minimumSize: const Size.fromHeight(46),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: _busy ? null : _add,
                              child: Text('حفظ المناسبة',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: S.text)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_events.isEmpty)
                      Text('لا مناسبات مسجّلة',
                          style: TextStyle(fontSize: 14, color: S.muted))
                    else
                      for (final raw in _events)
                        Builder(builder: (_) {
                          final e = (raw as Map).cast<String, dynamic>();
                          return Container(
                            margin: const EdgeInsets.only(bottom: 9),
                            decoration: adminGlassDeco(radius: 16),
                            child: ListTile(
                              leading: const Icon(Icons.celebration,
                                  color: T.goldDeep),
                              title: Text(e['titleAr']?.toString() ?? '',
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: S.text)),
                              subtitle: Text(
                                  '${e['date']} • ${e['notify'] == true ? 'بإشعار' : 'بلا إشعار'}${e['notifiedAt'] != null ? ' • تبعث الإشعار' : ''}',
                                  style: TextStyle(
                                      fontSize: 12, color: S.muted)),
                              trailing: IconButton(
                                onPressed: _busy
                                    ? null
                                    : () => _delete(e['id'] as int),
                                icon: const Icon(Icons.delete_outline,
                                    color: T.danger, size: 21),
                              ),
                            ),
                          );
                        }),
                  ],
                ),
    );
  }
}
