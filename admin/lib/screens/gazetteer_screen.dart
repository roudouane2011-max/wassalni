import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';

/// The El Menia gazetteer behind destination search: list, add a
/// place (name + coordinates), soft-delete. The passenger app reads
/// the same list live through /gazetteer - edits apply at once.
/// NOTE: coordinates decide where cars are sent - the verified set
/// was audited with the owner on 2026-11-19; add carefully.
class GazetteerScreen extends StatefulWidget {
  const GazetteerScreen({super.key});

  @override
  State<GazetteerScreen> createState() => _GazetteerScreenState();
}

class _GazetteerScreenState extends State<GazetteerScreen> {
  List<dynamic> _items = [];
  List<dynamic> _candidates = [];
  bool _loading = true;
  String? _error;

  final _nameAr = TextEditingController();
  final _nameFr = TextEditingController();
  final _category = TextEditingController();
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  bool _creating = false;
  String? _formMsg;
  bool _formOk = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_nameAr, _nameFr, _category, _lat, _lng]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final j = await api.request('GET', '/gazetteer');
      if (mounted) {
        setState(() {
          _items = (j['places'] as List?) ?? [];
          _loading = false;
        });
      }
      // Ride-harvested candidates are a bonus section: any failure
      // here must never break the gazetteer list itself.
      try {
        final cj = await api.request('GET', '/admin/place-candidates');
        if (mounted) {
          setState(() => _candidates = (cj['candidates'] as List?) ?? []);
        }
      } catch (_) {}
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _loading = false;
        });
      }
    }
  }

  Future<void> _create() async {
    final lat = double.tryParse(_lat.text.trim());
    final lng = double.tryParse(_lng.text.trim());
    if (_nameAr.text.trim().isEmpty || lat == null || lng == null) {
      setState(() {
        _formMsg = 'الاسم العربي والإحداثيات لازمة (أرقام صحيحة)';
        _formOk = false;
      });
      return;
    }
    setState(() {
      _creating = true;
      _formMsg = null;
    });
    try {
      await api.request('POST', '/admin/gazetteer', body: {
        'nameAr': _nameAr.text.trim(),
        if (_nameFr.text.trim().isNotEmpty) 'nameFr': _nameFr.text.trim(),
        'category': _category.text.trim().isEmpty ? 'حي' : _category.text.trim(),
        'lat': lat,
        'lng': lng,
      });
      if (mounted) {
        setState(() {
          _formMsg = 'تزاد المكان ✓ ويظهر في بحث الوجهات فوراً';
          _formOk = true;
          _nameAr.clear();
          _nameFr.clear();
          _lat.clear();
          _lng.clear();
        });
        _load();
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _formMsg = e.messageAr;
          _formOk = false;
        });
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    final ok = await confirmDialog(context,
        title: 'حذف مكان',
        body: 'تحذف «${p['nameAr']}» من سجل الأماكن؟ يختفي من بحث الوجهات.',
        confirmLabel: 'حذف',
        danger: true);
    if (!ok) return;
    try {
      await api.request('DELETE', '/admin/gazetteer/${p['id']}');
      if (mounted) {
        setState(() => _items.removeWhere((x) => (x as Map)['id'] == p['id']));
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    }
  }

  Future<void> _promote(Map<String, dynamic> c) async {
    final nameCtrl = TextEditingController(text: c['label'].toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: S.card,
        title: Text('إضافة مكان من الرحلات',
            style: TextStyle(color: S.text, fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('تكرر في ${c['ridesCount']} رحلة · ${c['lat']}, ${c['lng']}',
                style: TextStyle(fontSize: 12.5, color: S.muted)),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              style: TextStyle(fontSize: 15, color: S.text),
              decoration: fieldDeco('اسم المكان'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('إلغاء', style: TextStyle(color: S.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('إضافة للسجل',
                style: TextStyle(
                    color: T.goldDeep, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    try {
      await api.request('POST', '/admin/place-candidates/promote',
          body: {'nameAr': name, 'lat': c['lat'], 'lng': c['lng']});
      if (mounted) {
        setState(() => _candidates.removeWhere((x) {
              final m = (x as Map).cast<String, dynamic>();
              return m['label'] == c['label'] &&
                  m['lat'] == c['lat'] &&
                  m['lng'] == c['lng'];
            }));
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('أُضيف «$name» إلى سجل الأماكن')));
        _load();
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    }
  }

  Widget _form() {
    return cardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('مكان جديد',
              style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: T.goldDeep)),
          const SizedBox(height: 10),
          TextField(
            controller: _nameAr,
            style: TextStyle(fontSize: 15, color: S.text),
            decoration: fieldDeco('الاسم بالعربية — مثال: حي النصر'),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nameFr,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 15, color: S.text),
                  decoration: fieldDeco('Nom (latin, optionnel)'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: TextField(
                  controller: _category,
                  style: TextStyle(fontSize: 15, color: S.text),
                  decoration: fieldDeco('الصنف: حي / مرفق…'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _lat,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 15, color: S.text),
                  decoration: fieldDeco('Latitude — 30.57…'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: TextField(
                  controller: _lng,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 15, color: S.text),
                  decoration: fieldDeco('Longitude — 2.88…'),
                ),
              ),
            ],
          ),
          if (_formMsg != null) ...[
            const SizedBox(height: 9),
            Text(_formMsg!,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _formOk ? T.success : S.error)),
          ],
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: _creating ? null : _create,
            style: ElevatedButton.styleFrom(
              backgroundColor: T.gold,
              foregroundColor: T.ink,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: _creating
                ? const SizedBox(
                    height: 17,
                    width: 17,
                    child: CircularProgressIndicator(
                        color: T.ink, strokeWidth: 2.4))
                : const Text('إضافة المكان',
                    style:
                        TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('سجل الأماكن', actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
      ]),
      body: stateView(
        loading: _loading,
        error: _error,
        empty: false,
        emptyText: '',
        onRetry: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            _form(),
            if (_candidates.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('مقترحة من الرحلات الحقيقية',
                  style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: T.goldDeep)),
              const SizedBox(height: 4),
              Text(
                  'أماكن تكررت في رحلات مكتملة (3 فأكثر) وماهيش في السجل — راجع الاسم وأضفها بضغطة وحدة',
                  style: TextStyle(fontSize: 12.5, color: S.muted)),
              const SizedBox(height: 8),
              for (final raw in _candidates)
                Builder(builder: (ctx) {
                  final c = (raw as Map).cast<String, dynamic>();
                  return cardBox(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: ListTile(
                      title: Text(c['label'].toString(),
                          style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: S.text)),
                      subtitle: Text(
                          'من ${c['ridesCount']} رحلة · ${c['lat']}, ${c['lng']}',
                          style: TextStyle(fontSize: 12, color: S.muted)),
                      trailing: IconButton(
                        icon: const Icon(Icons.add_location_alt,
                            color: T.goldDeep),
                        onPressed: () => _promote(c),
                      ),
                    ),
                  );
                }),
            ],
            const SizedBox(height: 4),
            Text('${_items.length} مكان نشط',
                style: TextStyle(fontSize: 13, color: S.muted)),
            const SizedBox(height: 8),
            for (final raw in _items)
              Builder(builder: (ctx) {
                final p = (raw as Map).cast<String, dynamic>();
                return cardBox(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: ListTile(
                    title: Text(p['nameAr'].toString(),
                        style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: S.text)),
                    subtitle: Text(
                        '${p['category'] ?? ''} · ${p['lat']}, ${p['lng']}'
                        '${p['verified'] == true ? ' · موثّق ✓' : ''}',
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 12, color: S.muted)),
                    trailing: IconButton(
                      icon: Icon(Icons.delete_outline, color: S.error),
                      onPressed: () => _delete(p),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
