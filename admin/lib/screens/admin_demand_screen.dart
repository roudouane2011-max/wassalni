import 'package:flutter/material.dart';
import '../core/ui.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';

/// Demand bulletin editor (engagement plan idea 7, 2026-11-26): the
/// city's usual peak windows. Drivers see the active/next window in
/// their menu («الطلب يزيد عادة…»). Rule-based on purpose - encode
/// the city's real rhythm (market day, Friday prayers, evenings);
/// nothing here pretends to be a learned prediction.
class AdminDemandScreen extends StatefulWidget {
  const AdminDemandScreen({super.key});

  @override
  State<AdminDemandScreen> createState() => _AdminDemandScreenState();
}

const _dayNames = [
  'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'
]; // index 0 = ISO day 1

class _Win {
  final TextEditingController name;
  final Set<int> days;
  String from;
  String to;
  _Win(String n, Set<int> d, this.from, this.to)
      : name = TextEditingController(text: n),
        days = {...d};
}

class _AdminDemandScreenState extends State<AdminDemandScreen> {
  final List<_Win> _wins = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final w in _wins) {
      w.name.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await api.request('GET', '/admin/settings');
      final settings = (j['settings'] as Map?) ?? {};
      final demand = (settings['demand'] as Map?)?['value'] as Map?;
      final windows = (demand?['windows'] as List?) ?? [];
      if (mounted) {
        setState(() {
          _wins
            ..clear()
            ..addAll(windows.map((raw) {
              final w = (raw as Map).cast<String, dynamic>();
              return _Win(
                w['name_ar']?.toString() ?? '',
                ((w['days'] as List?) ?? [])
                    .map((d) => (d as num).toInt())
                    .toSet(),
                w['from']?.toString() ?? '17:00',
                w['to']?.toString() ?? '20:00',
              );
            }));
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

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await api.request('PUT', '/admin/settings/demand', body: {
        'windows': _wins
            .map((w) => {
                  'name_ar': w.name.text.trim(),
                  'days': w.days.toList()..sort(),
                  'from': w.from,
                  'to': w.to,
                })
            .toList(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تحفظت نوافذ الطلب')));
        _load();
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime(_Win w, bool isFrom) async {
    final cur = (isFrom ? w.from : w.to).split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: int.tryParse(cur[0]) ?? 17,
          minute: int.tryParse(cur[1]) ?? 0),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        final v =
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
        if (isFrom) {
          w.from = v;
        } else {
          w.to = v;
        }
      });
    }
  }

  Widget _winCard(int i) {
    final w = _wins[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: adminGlassDeco(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: w.name,
                  decoration: InputDecoration(
                    labelText: 'اسم النافذة (مثال: السوق الأسبوعي)',
                    filled: true,
                    fillColor: S.field,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: () => setState(() => _wins.removeAt(i)),
                icon: const Icon(Icons.delete_outline, color: T.danger),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(_dayNames[d - 1]),
                  selected: w.days.contains(d),
                  selectedColor: T.gold,
                  onSelected: (sel) => setState(() {
                    if (sel) {
                      w.days.add(d);
                    } else {
                      w.days.remove(d);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickTime(w, true),
                  child: Text('من ${w.from}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickTime(w, false),
                  child: Text('إلى ${w.to}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('نشرة الطلب'),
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
                        'نوافذ الذروة المعتادة في المنيعة — السائق يشوف النافذة الناشطة والجاية في قائمته. حتى 6 نوافذ.',
                        style: TextStyle(fontSize: 13, color: S.muted)),
                    const SizedBox(height: 12),
                    for (var i = 0; i < _wins.length; i++) _winCard(i),
                    if (_wins.length < 6)
                      OutlinedButton.icon(
                        onPressed: () => setState(() =>
                            _wins.add(_Win('', {4}, '17:00', '20:00'))),
                        icon: const Icon(Icons.add),
                        label: const Text('زيد نافذة',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    const SizedBox(height: 14),
                    Container(
                      decoration: BoxDecoration(
                          gradient: T.goldGradient,
                          borderRadius: BorderRadius.circular(14)),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _busy ? null : _save,
                        child: Text('حفظ النوافذ',
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: S.text)),
                      ),
                    ),
                  ],
                ),
    );
  }
}
