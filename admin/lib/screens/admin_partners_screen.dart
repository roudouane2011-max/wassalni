import 'package:flutter/material.dart';
import '../core/ui.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';

/// Partner offers editor (engagement plan idea 6, 2026-11-26): local
/// shops with a negotiated driver discount. Drivers see active,
/// unexpired offers with their membership card. Start small - a few
/// trusted shops - and grow by experience: a shop that refuses the
/// deal at the till costs more trust than the discount is worth.
class AdminPartnersScreen extends StatefulWidget {
  const AdminPartnersScreen({super.key});

  @override
  State<AdminPartnersScreen> createState() => _AdminPartnersScreenState();
}

class _AdminPartnersScreenState extends State<AdminPartnersScreen> {
  List<dynamic> _partners = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final _name = TextEditingController();
  final _offer = TextEditingController();
  final _category = TextEditingController();
  DateTime? _expires;
  bool _expiresSet = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _offer.dispose();
    _category.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await api.request('GET', '/admin/partners');
      if (mounted) {
        setState(() {
          _partners = (j['partners'] as List?) ?? [];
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
    if (_name.text.trim().isEmpty || _offer.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اسم المحل والعرض لازمان')));
      return;
    }
    setState(() => _busy = true);
    try {
      await api.request('POST', '/admin/partners', body: {
        'nameAr': _name.text.trim(),
        'offerAr': _offer.text.trim(),
        'category': _category.text.trim().isEmpty
            ? 'أخرى'
            : _category.text.trim(),
        'expiresOn': _expiresSet && _expires != null ? _fmt(_expires!) : null,
      });
      _name.clear();
      _offer.clear();
      _category.clear();
      if (mounted) {
        setState(() {
          _expires = null;
          _expiresSet = false;
        });
      }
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

  Future<void> _toggle(Map<String, dynamic> p, bool active) async {
    setState(() => _busy = true);
    try {
      await api.request('PUT', '/admin/partners/${p['id']}', body: {
        'nameAr': p['nameAr'],
        'offerAr': p['offerAr'],
        'category': p['category'],
        'expiresOn': p['expiresOn'],
        'active': active,
      });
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
      await api.request('DELETE', '/admin/partners/$id');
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

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: S.field,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('عروض الشركاء'),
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
                          Text('زيد شريك',
                              style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: S.text)),
                          const SizedBox(height: 10),
                          TextField(
                              controller: _name,
                              decoration: _dec('اسم المحل')),
                          const SizedBox(height: 10),
                          TextField(
                              controller: _offer,
                              decoration:
                                  _dec('العرض (مثال: خصم 15% على الغسيل)')),
                          const SizedBox(height: 10),
                          TextField(
                              controller: _category,
                              decoration:
                                  _dec('الفئة (غسيل، ميكانيك، عجلات، وقود…)')),
                          SwitchListTile(
                            title: Text('عندو تاريخ انتهاء',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: S.text)),
                            value: _expiresSet,
                            activeThumbColor: T.goldDeep,
                            onChanged: (v) =>
                                setState(() => _expiresSet = v),
                          ),
                          if (_expiresSet)
                            OutlinedButton.icon(
                              onPressed: () async {
                                final now = DateTime.now();
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate:
                                      now.add(const Duration(days: 30)),
                                  firstDate: now,
                                  lastDate:
                                      now.add(const Duration(days: 730)),
                                );
                                if (picked != null && mounted) {
                                  setState(() => _expires = picked);
                                }
                              },
                              icon: const Icon(Icons.calendar_month,
                                  size: 19),
                              label: Text(
                                  _expires == null
                                      ? 'اختر تاريخ الانتهاء'
                                      : _fmt(_expires!),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                            ),
                          const SizedBox(height: 8),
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
                              child: Text('حفظ الشريك',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: S.text)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_partners.isEmpty)
                      Text('لا شركاء بعد',
                          style: TextStyle(fontSize: 14, color: S.muted))
                    else
                      for (final raw in _partners)
                        Builder(builder: (_) {
                          final p = (raw as Map).cast<String, dynamic>();
                          return Container(
                            margin: const EdgeInsets.only(bottom: 9),
                            decoration: adminGlassDeco(radius: 16),
                            child: ListTile(
                              title: Text(p['nameAr']?.toString() ?? '',
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: S.text)),
                              subtitle: Text(
                                  '${p['offerAr']} • ${p['category']}${p['expiresOn'] != null ? ' • حتى ${p['expiresOn']}' : ''}',
                                  style: TextStyle(
                                      fontSize: 12, color: S.muted)),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Switch(
                                    value: p['active'] == true,
                                    activeThumbColor: T.goldDeep,
                                    onChanged: _busy
                                        ? null
                                        : (v) => _toggle(p, v),
                                  ),
                                  IconButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _delete(p['id'] as int),
                                    icon: const Icon(Icons.delete_outline,
                                        color: T.danger, size: 21),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                  ],
                ),
    );
  }
}
