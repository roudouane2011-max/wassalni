import 'package:flutter/material.dart';
import '../core/ui.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';

/// Admin settings panel (owner, 2026-11-20): pricing, feature flags
/// and driver daily goals, read and written through /admin/settings -
/// the same API the web panel uses, the settings table in the DB is
/// the single store, and the server reads it live (a save here applies
/// to the next quote with no restart). Reachable only from the menus
/// when the signed-in user has role 'admin'; the API enforces it too.
class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({super.key});

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen> {
  bool _loading = true;
  String? _error;
  final _minFare = TextEditingController();
  final _opening = TextEditingController();
  final _perKm = TextEditingController();
  // Surge windows (2026-11-23): one row of controllers per window.
  final List<Map<String, TextEditingController>> _surgeRows = [];
  // Radio stations (2026-11-29): name/url controllers + a world flag.
  final List<Map<String, dynamic>> _radioRows = [];
  // MP3 library (2026-11-29): title/url controllers.
  final List<Map<String, dynamic>> _mp3Rows = [];
  final _pickup = TextEditingController();
  final _approach = TextEditingController();
  // Per-minute fare + real minimum fare (phase 3, 2026-11-29):
  // 0 = off; the owner tunes them himself with the market.
  final _perMinute = TextEditingController();
  final _minTotal = TextEditingController();
  // Cancellation + waiting fees (owner-adopted 2026-11-29).
  final _cancelFreeSec = TextEditingController();
  final _cancelFee = TextEditingController();
  final _cancelShare = TextEditingController();
  final _waitFreeMin = TextEditingController();
  final _waitPerMin = TextEditingController();
  final _commission = TextEditingController();
  final _ttl = TextEditingController();
  final _goalTarget = TextEditingController();
  final _goalBonus = TextEditingController();
  final _cPhone = TextEditingController();
  final _cWhatsapp = TextEditingController();
  final _cFacebook = TextEditingController();
  final _pRip = TextEditingController();
  final _pEmail = TextEditingController();
  final _vMin = TextEditingController();
  final _vLatest = TextEditingController();
  final _vUrl = TextEditingController();
  // Terms/policy sections (2026-12-03): header + body controllers
  // per section, edited here so a wording change never needs an
  // app release; the client renders the server text when present.
  final _policyDate = TextEditingController();
  final List<Map<String, TextEditingController>> _policyRows = [];
  bool _intercity = false;
  bool _driversCount = true;
  bool _driveGame = true;
  final Map<String, bool> _busy = {};
  final Map<String, String> _msg = {};
  final Map<String, bool> _msgOk = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_minFare, _opening, _perKm, _pickup, _approach, _perMinute, _minTotal, _cancelFreeSec, _cancelFee, _cancelShare, _waitFreeMin, _waitPerMin, _commission, _ttl, _goalTarget, _goalBonus, _cPhone, _cWhatsapp, _cFacebook, _pRip, _pEmail, _vMin, _vLatest, _vUrl]) {
      c.dispose();
    }
    for (final r in _surgeRows) {
      for (final c in r.values) {
        c.dispose();
      }
    }
    for (final r in _radioRows) {
      (r['name'] as TextEditingController).dispose();
      (r['url'] as TextEditingController).dispose();
    }
    for (final r in _mp3Rows) {
      (r['title'] as TextEditingController).dispose();
      (r['url'] as TextEditingController).dispose();
    }
    _policyDate.dispose();
    for (final r in _policyRows) {
      for (final c in r.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final j = await api.request('GET', '/admin/settings');
      final s = (j['settings'] as Map).cast<String, dynamic>();
      final pricing = (s['pricing']?['value'] as Map?) ?? {};
      final features = (s['features']?['value'] as Map?) ?? {};
      final goals = (s['driver_goals']?['value'] as Map?) ?? {};
      final contact = (s['contact']?['value'] as Map?) ?? {};
      final payment = (s['payment']?['value'] as Map?) ?? {};
      final appv = (s['app_version']?['value'] as Map?) ?? {};
      final surge = (s['surge']?['value'] as Map?) ?? {};
      final radio = (s['radio']?['value'] as Map?) ?? {};
      final mp3 = (s['mp3']?['value'] as Map?) ?? {};
      final policy = (s['policy']?['value'] as Map?) ?? {};
      if (!mounted) return;
      setState(() {
        _opening.text = (((pricing['opening_centimes'] ?? pricing['min_fare_centimes'] ?? 0) as num) / 100).round().toString();
        _minFare.text = (((pricing['min_fare_centimes'] ?? 0) as num) / 100).round().toString();
        _surgeRows.clear();
        for (final w in (surge['windows'] as List? ?? [])) {
          final m = (w as Map).cast<String, dynamic>();
          _surgeRows.add({
            'name': TextEditingController(text: '${m['name_ar'] ?? ''}'),
            'from': TextEditingController(text: '${m['from'] ?? ''}'),
            'to': TextEditingController(text: '${m['to'] ?? ''}'),
            'percent': TextEditingController(text: '${m['percent'] ?? ''}'),
          });
        }
        _radioRows.clear();
        for (final st in (radio['stations'] as List? ?? [])) {
          final m = (st as Map).cast<String, dynamic>();
          _radioRows.add({
            'name': TextEditingController(text: '${m['name_ar'] ?? ''}'),
            'url': TextEditingController(text: '${m['url'] ?? ''}'),
            'world': m['group'] == 'world',
          });
        }
        _mp3Rows.clear();
        for (final tr in (mp3['tracks'] as List? ?? [])) {
          final m = (tr as Map).cast<String, dynamic>();
          _mp3Rows.add({
            'title': TextEditingController(text: '${m['title_ar'] ?? ''}'),
            'url': TextEditingController(text: '${m['url'] ?? ''}'),
          });
        }
        _perKm.text = (((pricing['per_km_centimes'] ?? 0) as num) / 100).round().toString();
        _pickup.text = (((pricing['pickup_per_km_centimes'] ?? 0) as num) / 100).round().toString();
        _approach.text = (((pricing['approach_fee_centimes'] ?? 5000) as num) / 100).round().toString();
        _perMinute.text = (((pricing['per_minute_centimes'] ?? 0) as num) / 100).round().toString();
        _minTotal.text = (((pricing['minimum_fare_centimes'] ?? 0) as num) / 100).round().toString();
        _cancelFreeSec.text = '${pricing['cancel_free_seconds'] ?? 120}';
        _cancelFee.text = (((pricing['cancel_fee_centimes'] ?? 10000) as num) / 100).round().toString();
        _cancelShare.text = '${pricing['cancel_driver_share_percent'] ?? 80}';
        _waitFreeMin.text = '${pricing['wait_free_minutes'] ?? 5}';
        _waitPerMin.text = (((pricing['wait_per_minute_centimes'] ?? 1000) as num) / 100).round().toString();
        _commission.text = '${pricing['commission_percent'] ?? ''}';
        _ttl.text = '${pricing['request_ttl_seconds'] ?? ''}';
        _intercity = features['intercity'] == true;
        _driversCount = features['drivers_count'] != false;
        _driveGame = features['drive_game'] != false;
        _goalTarget.text = '${goals['daily_rides_target'] ?? ''}';
        _goalBonus.text = (((goals['bonus_centimes'] ?? 0) as num) / 100).round().toString();
        _cPhone.text = '${contact['phone'] ?? ''}';
        _cWhatsapp.text = '${contact['whatsapp'] ?? ''}';
        _cFacebook.text = '${contact['facebook_url'] ?? ''}';
        _pRip.text = '${payment['baridimob_rip'] ?? ''}';
        _pEmail.text = '${payment['baridimob_email'] ?? ''}';
        _policyDate.text = '${policy['date_label'] ?? ''}';
        _policyRows.clear();
        for (final sec in (policy['sections'] as List? ?? [])) {
          final m = (sec as Map).cast<String, dynamic>();
          _policyRows.add({
            'h': TextEditingController(text: '${m['h'] ?? ''}'),
            'b': TextEditingController(text: '${m['b'] ?? ''}'),
          });
        }
        _vMin.text = '${appv['min_code'] ?? 0}';
        _vLatest.text = '${appv['latest_code'] ?? 0}';
        _vUrl.text = '${appv['update_url'] ?? ''}';
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _loading = false;
        });
      }
    }
  }

  int _num(TextEditingController c, String label) {
    final v = int.tryParse(c.text.trim());
    if (v == null) throw '$label: قيمة رقمية ناقصة';
    return v;
  }

  Future<void> _save(String key, Map<String, dynamic> Function() build) async {
    setState(() {
      _busy[key] = true;
      _msg.remove(key);
    });
    try {
      await api.request('PUT', '/admin/settings/$key', body: build());
      if (mounted) {
        setState(() {
          _msg[key] = 'تحفظ ✓ ويسري فوراً';
          _msgOk[key] = true;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _msg[key] = e.messageAr;
          _msgOk[key] = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _msg[key] = e.toString();
          _msgOk[key] = false;
        });
      }
    } finally {
      if (mounted) setState(() => _busy[key] = false);
    }
  }

  Widget _field(String label, TextEditingController c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: S.muted)),
          const SizedBox(height: 5),
          TextField(
            controller: c,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.left,
            style: TextStyle(fontSize: 15.5, color: S.text),
            decoration: InputDecoration(
              filled: true,
              fillColor: S.field,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _textField(String label, TextEditingController c,
      {TextInputType keyboard = TextInputType.text, String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: S.muted)),
          const SizedBox(height: 5),
          TextField(
            controller: c,
            keyboardType: keyboard,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.left,
            style: TextStyle(fontSize: 15.5, color: S.text),
            decoration: InputDecoration(
              filled: true,
              fillColor: S.field,
              hintText: hint,
              hintStyle: TextStyle(fontSize: 13, color: S.muted),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String key, String title, List<Widget> children,
      Map<String, dynamic> Function() build) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: adminGlassDeco(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: T.goldDeep)),
          const SizedBox(height: 12),
          ...children,
          ElevatedButton(
            onPressed: _busy[key] == true ? null : () => _save(key, build),
            style: ElevatedButton.styleFrom(
              backgroundColor: T.gold,
              foregroundColor: T.ink,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13)),
            ),
            child: _busy[key] == true
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                        color: T.ink, strokeWidth: 2.5))
                : const Text('حفظ',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          ),
          if (_msg[key] != null)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(_msg[key]!,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _msgOk[key] == true ? T.success : S.error)),
            ),
        ],
      ),
    );
  }

  Widget _surgeRow(int i) {
    final r = _surgeRows[i];
    Widget mini(String label, TextEditingController c,
        {bool ltr = true, String? hint}) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: S.muted)),
            const SizedBox(height: 4),
            TextField(
              controller: c,
              textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
              textAlign: ltr ? TextAlign.left : TextAlign.right,
              style: TextStyle(fontSize: 14.5, color: S.text),
              decoration: InputDecoration(
                filled: true,
                fillColor: S.field,
                hintText: hint,
                hintStyle: TextStyle(fontSize: 12.5, color: S.muted),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: S.field,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              mini('اسم الفترة', r['name']!, ltr: false, hint: 'الليل'),
              const SizedBox(width: 8),
              mini('النسبة %', r['percent']!, hint: '30'),
              IconButton(
                icon: Icon(Icons.delete_outline, color: S.error, size: 21),
                tooltip: 'حذف النافذة',
                onPressed: () => setState(() {
                  for (final c in r.values) {
                    c.dispose();
                  }
                  _surgeRows.removeAt(i);
                }),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              mini('من (ساعة:دقيقة)', r['from']!, hint: '22:00'),
              const SizedBox(width: 8),
              mini('إلى (ساعة:دقيقة)', r['to']!, hint: '06:00'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _radioRow(int i) {
    final r = _radioRows[i];
    final nameC = r['name'] as TextEditingController;
    final urlC = r['url'] as TextEditingController;
    Widget field(String label, TextEditingController c, {bool ltr = false}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: S.muted)),
          const SizedBox(height: 4),
          TextField(
            controller: c,
            textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
            textAlign: ltr ? TextAlign.left : TextAlign.right,
            style: TextStyle(fontSize: 14.5, color: S.text),
            decoration: InputDecoration(
              filled: true,
              fillColor: S.field,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
          ),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: S.field,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: field('اسم المحطة', nameC)),
              IconButton(
                icon: Icon(Icons.delete_outline, color: S.error, size: 21),
                tooltip: 'حذف المحطة',
                onPressed: () => setState(() {
                  nameC.dispose();
                  urlC.dispose();
                  _radioRows.removeAt(i);
                }),
              ),
            ],
          ),
          const SizedBox(height: 9),
          field('رابط البث (https)', urlC, ltr: true),
          const SizedBox(height: 9),
          Row(
            children: [
              ChoiceChip(
                label: const Text('محلية'),
                selected: r['world'] != true,
                onSelected: (_) => setState(() => r['world'] = false),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('عالمية'),
                selected: r['world'] == true,
                onSelected: (_) => setState(() => r['world'] = true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _radioBody() {
    final stations = <Map<String, dynamic>>[];
    for (final r in _radioRows) {
      final name = (r['name'] as TextEditingController).text.trim();
      final url = (r['url'] as TextEditingController).text.trim();
      if (name.isEmpty || !url.startsWith('https://')) {
        throw 'محطة غير كاملة: الاسم + رابط بث يبدأ بـ https';
      }
      stations.add({
        'name_ar': name,
        'group': r['world'] == true ? 'world' : 'local',
        'url': url,
      });
    }
    return {'stations': stations};
  }

  Widget _mp3Row(int i) {
    final r = _mp3Rows[i];
    final titleC = r['title'] as TextEditingController;
    final urlC = r['url'] as TextEditingController;
    Widget field(String label, TextEditingController c, {bool ltr = false}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: S.muted)),
          const SizedBox(height: 4),
          TextField(
            controller: c,
            textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
            textAlign: ltr ? TextAlign.left : TextAlign.right,
            style: TextStyle(fontSize: 14.5, color: S.text),
            decoration: InputDecoration(
              filled: true,
              fillColor: S.field,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
          ),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: S.field,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: field('عنوان المقطع', titleC)),
              IconButton(
                icon: Icon(Icons.delete_outline, color: S.error, size: 21),
                tooltip: 'حذف المقطع',
                onPressed: () => setState(() {
                  titleC.dispose();
                  urlC.dispose();
                  _mp3Rows.removeAt(i);
                }),
              ),
            ],
          ),
          const SizedBox(height: 9),
          field('رابط الـMP3 (https)', urlC, ltr: true),
        ],
      ),
    );
  }

  Map<String, dynamic> _mp3Body() {
    final tracks = <Map<String, dynamic>>[];
    for (final r in _mp3Rows) {
      final title = (r['title'] as TextEditingController).text.trim();
      final url = (r['url'] as TextEditingController).text.trim();
      if (title.isEmpty || !url.startsWith('https://')) {
        throw 'مقطع غير كامل: العنوان + رابط يبدأ بـ https';
      }
      tracks.add({'title_ar': title, 'url': url});
    }
    return {'tracks': tracks};
  }

  Widget _policyRow(int i) {
    final r = _policyRows[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: S.field,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('عنوان القسم', style: TextStyle(fontSize: 12, color: S.muted)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: r['h'],
                      style: TextStyle(fontSize: 14.5, color: S.text),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: S.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(Icons.delete_outline, color: S.error, size: 21),
                tooltip: 'حذف القسم',
                onPressed: () => setState(() {
                  for (final c in r.values) {
                    c.dispose();
                  }
                  _policyRows.removeAt(i);
                }),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text('نص القسم', style: TextStyle(fontSize: 12, color: S.muted)),
          const SizedBox(height: 4),
          TextField(
            controller: r['b'],
            maxLines: 7,
            style: TextStyle(fontSize: 14.5, height: 1.6, color: S.text),
            decoration: InputDecoration(
              filled: true,
              fillColor: S.bg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _policyBody() {
    final sections = <Map<String, dynamic>>[];
    for (final r in _policyRows) {
      final h = r['h']!.text.trim();
      final b = r['b']!.text.trim();
      if (h.isEmpty || b.isEmpty) {
        throw 'قسم غير كامل: العنوان + النص لكل قسم';
      }
      sections.add({'h': h, 'b': b});
    }
    if (sections.isEmpty) throw 'لازم قسم واحد على الأقل';
    return {'date_label': _policyDate.text.trim(), 'sections': sections};
  }

  Map<String, dynamic> _surgeBody() {
    final windows = <Map<String, dynamic>>[];
    for (final r in _surgeRows) {
      final name = r['name']!.text.trim();
      final from = r['from']!.text.trim();
      final to = r['to']!.text.trim();
      final pct = int.tryParse(r['percent']!.text.trim());
      final hhmm = RegExp(r'^\d{2}:\d{2}$');
      if (name.isEmpty || !hhmm.hasMatch(from) || !hhmm.hasMatch(to) ||
          pct == null || pct < 0 || pct > 200) {
        throw 'نافذة غير كاملة: الاسم + من/إلى بصيغة 22:00 + نسبة 0..200';
      }
      windows.add(
          {'name_ar': name, 'from': from, 'to': to, 'percent': pct});
    }
    return {'windows': windows};
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('إعدادات الإدارة'),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: T.goldDeep, strokeWidth: 2.5))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 15, color: S.error)),
                        const SizedBox(height: 14),
                        ElevatedButton(
                          onPressed: _load,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: T.gold,
                            foregroundColor: T.ink,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('أعد المحاولة',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  children: [
                    Text('التعديل يسري فوراً على الطلبات الجديدة',
                        style: TextStyle(fontSize: 13, color: S.muted)),
                    const SizedBox(height: 12),
                    _section('pricing', 'التسعير', [
                      _field('الافتتاح (دج)', _opening),
                      _field('السعر / كم (دج)', _perKm),
                      _field('رسم الوصول الثابت (دج)', _approach),
                      _field('الأجرة بالدقيقة (دج) — 0 = مطفأة', _perMinute),
                      _field('الحد الأدنى للأجرة (دج) — 0 = بلا حد', _minTotal),
                      _field('مهلة الإلغاء المجاني (ثانية)', _cancelFreeSec),
                      _field('رسم الإلغاء بعد القبول (دج)', _cancelFee),
                      _field('حصة السائق من رسم الإلغاء (%)', _cancelShare),
                      _field('انتظار مجاني بعد الوصول (دقيقة)', _waitFreeMin),
                      _field('رسم الانتظار (دج/دقيقة)', _waitPerMin),
                      _field('عمولة المنصة (%)', _commission),
                      _field('مهلة قبول الطلب (ثانية)', _ttl),
                      _field('أدنى سعر (دج) — لعرض النسخ القديمة', _minFare),
                      Text('الأجرة = الافتتاح + (السعر/كم × المسافة) + (أجرة الدقيقة × دقائق المسار التقديرية) + الزيادة الوقتية إن وجدت + رسم وصول ثابت، بحد أدنى للأجرة إن حُدد، وتتقرب للفوق لأقرب 10 دج. السعر اللي يشوفو الزبون عند الطلب هو النهائي — ما يتبدلش عند القبول.',
                          style: TextStyle(fontSize: 12.5, color: S.muted)),
                    ], () => {
                          'opening_centimes': _num(_opening, 'الافتتاح') * 100,
                          'min_fare_centimes': _num(_minFare, 'أدنى سعر') * 100,
                          'per_km_centimes': _num(_perKm, 'السعر / كم') * 100,
                          'pickup_per_km_centimes':
                              _num(_pickup, 'سعر الالتقاط') * 100,
                          'approach_fee_centimes':
                              _num(_approach, 'رسم الوصول') * 100,
                          'per_minute_centimes':
                              _num(_perMinute, 'أجرة الدقيقة') * 100,
                          'minimum_fare_centimes':
                              _num(_minTotal, 'الحد الأدنى للأجرة') * 100,
                          'cancel_free_seconds':
                              _num(_cancelFreeSec, 'مهلة الإلغاء المجاني'),
                          'cancel_fee_centimes':
                              _num(_cancelFee, 'رسم الإلغاء') * 100,
                          'cancel_driver_share_percent':
                              _num(_cancelShare, 'حصة السائق'),
                          'wait_free_minutes':
                              _num(_waitFreeMin, 'الانتظار المجاني'),
                          'wait_per_minute_centimes':
                              _num(_waitPerMin, 'رسم الانتظار') * 100,
                          'commission_percent': _num(_commission, 'العمولة'),
                          'request_ttl_seconds': _num(_ttl, 'المهلة'),
                        }),
                    _section('surge', 'الزيادة الوقتية', [
                      for (var i = 0; i < _surgeRows.length; i++) _surgeRow(i),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _surgeRows.length >= 6
                              ? null
                              : () => setState(() => _surgeRows.add({
                                    'name': TextEditingController(),
                                    'from': TextEditingController(),
                                    'to': TextEditingController(),
                                    'percent': TextEditingController(),
                                  })),
                          icon: const Icon(Icons.add, size: 19),
                          label: const Text('إضافة فترة',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      Text('النسبة تنزاد على (الافتتاح + حق المسافة) في طلبات وقت الفترة. «من» أكبر من «إلى» تعني أن الفترة تعبر منتصف الليل (22:00 ← 06:00). نسبة 0 أو حذف النافذة يطفيها.',
                          style: TextStyle(fontSize: 12.5, color: S.muted)),
                    ], _surgeBody),
                    _section('radio', 'محطات الراديو', [
                      for (var i = 0; i < _radioRows.length; i++) _radioRow(i),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _radioRows.length >= 30
                              ? null
                              : () => setState(() => _radioRows.add({
                                    'name': TextEditingController(),
                                    'url': TextEditingController(),
                                    'world': false,
                                  })),
                          icon: const Icon(Icons.add, size: 19),
                          label: const Text('إضافة محطة',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      Text('المحطات اللي تظهر في «راديو وصلني» عند الزبون والسائق. الروابط لازم تكون بث مباشر https — إذا ماتت محطة بدّل رابطها هنا بلا تحديث للتطبيق.',
                          style: TextStyle(fontSize: 12.5, color: S.muted)),
                    ], _radioBody),
                    _section('mp3', 'مكتبة MP3', [
                      for (var i = 0; i < _mp3Rows.length; i++) _mp3Row(i),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _mp3Rows.length >= 50
                              ? null
                              : () => setState(() => _mp3Rows.add({
                                    'title': TextEditingController(),
                                    'url': TextEditingController(),
                                  })),
                          icon: const Icon(Icons.add, size: 19),
                          label: const Text('إضافة مقطع',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      Text('المقاطع اللي تظهر في «مشغّل MP3 — من السيرفر» عند الزبون والسائق. الروابط لازم تكون ملفات MP3 بـ https.',
                          style: TextStyle(fontSize: 12.5, color: S.muted)),
                    ], _mp3Body),
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      decoration: adminGlassDeco(radius: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('الميزات',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: T.goldDeep)),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('النقل بين المدن',
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: S.text)),
                            value: _intercity,
                            activeTrackColor: T.goldDeep,
                            onChanged: _busy['features'] == true
                                ? null
                                : (v) {
                                    setState(() => _intercity = v);
                                    _save('features',
                                        () => {'intercity': v});
                                  },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('عداد السائقين المتصلين عند الزبون',
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: S.text)),
                            value: _driversCount,
                            activeTrackColor: T.goldDeep,
                            onChanged: _busy['features'] == true
                                ? null
                                : (v) {
                                    setState(() => _driversCount = v);
                                    _save('features',
                                        () => {'drivers_count': v});
                                  },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('لعبة السياقة الذهبية',
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: S.text)),
                            subtitle: Text(
                                'مفتاح إيقاف فوري للعبة من السيرفر',
                                style: TextStyle(
                                    fontSize: 12, color: S.muted)),
                            value: _driveGame,
                            activeTrackColor: T.goldDeep,
                            onChanged: _busy['features'] == true
                                ? null
                                : (v) {
                                    setState(() => _driveGame = v);
                                    _save('features',
                                        () => {'drive_game': v});
                                  },
                          ),
                          if (_msg['features'] != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(_msg['features']!,
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: _msgOk['features'] == true
                                          ? T.success
                                          : S.error)),
                            ),
                        ],
                      ),
                    ),
                    _section('driver_goals', 'أهداف السائق اليومية', [
                      _field('عدد الرحلات المستهدف', _goalTarget),
                      _field('المكافأة (دج)', _goalBonus),
                    ], () => {
                          'daily_rides_target': _num(_goalTarget, 'الهدف'),
                          'bonus_centimes': _num(_goalBonus, 'المكافأة') * 100,
                        }),
                    _section('contact', 'التواصل مع الإدارة', [
                      _textField('رقم هاتف الإدارة', _cPhone,
                          keyboard: TextInputType.phone, hint: '0660 00 00 00'),
                      _textField('رقم واتساب الإدارة', _cWhatsapp,
                          keyboard: TextInputType.phone, hint: '0660 00 00 00'),
                      _textField('رابط صفحة فيسبوك', _cFacebook,
                          keyboard: TextInputType.url,
                          hint: 'https://www.facebook.com/...'),
                      Text('تظهر هذه الوسائل في شاشة «الدعم» عند الزبائن والسائقين. رابط فيسبوك فارغ = الزر مخفي.',
                          style: TextStyle(fontSize: 12.5, color: S.muted)),
                    ], () => {
                          'phone': _cPhone.text.trim(),
                          'whatsapp': _cWhatsapp.text.trim(),
                          'facebook_url': _cFacebook.text.trim(),
                        }),
                    _section('payment', 'الدفع عبر بريدي موب', [
                      _textField('رقم الـ RIP', _pRip,
                          keyboard: TextInputType.number,
                          hint: '00213xxxxxxxxxxxxxxx'),
                      _textField('إيميل إثبات الدفع', _pEmail,
                          keyboard: TextInputType.emailAddress,
                          hint: 'name@example.com'),
                      Text('كي يختار الزبون ولا السائق «بريدي موب» في شحن المحفظة، تظهر له بطاقة فيها رقم الـ RIP والإيميل: يحوّل للرقم، ومن بعد يبعث إثبات الدفع للإيميل. إذا خليت الـ RIP فارغ البطاقة ما تظهرش.',
                          style: TextStyle(fontSize: 12.5, color: S.muted)),
                    ], () => {
                          'baridimob_rip': _pRip.text.trim(),
                          'baridimob_email': _pEmail.text.trim(),
                        }),
                    _section('app_version', 'إصدار التطبيق (التحديث الإجباري)', [
                      _field('الحد الأدنى المفروض (رقم البناء)', _vMin),
                      _field('أحدث بناء منشور', _vLatest),
                      _textField('رابط التحديث (Play)', _vUrl,
                          keyboard: TextInputType.url,
                          hint: 'https://play.google.com/store/apps/details?id=...'),
                      Text('الحد الأدنى 0 = البوابة مطفأة. أي بناء إنتاجي أقل من الحد يقف عند شاشة «تحديث إجباري». ارفع الحد غير بعد ما ينتشر البناء الجديد في Play.', style: TextStyle(fontSize: 12.5, color: S.muted)),
                    ], () => {
                          'min_code': _num(_vMin, 'الحد الأدنى'),
                          'latest_code': _num(_vLatest, 'أحدث بناء'),
                          'update_url': _vUrl.text.trim(),
                        }),
                    _section('policy', 'شروط الاستعمال والخصوصية', [
                      _textField('تاريخ آخر تحديث (يظهر في الشاشة)', _policyDate,
                          hint: '3 ديسمبر 2026'),
                      for (var i = 0; i < _policyRows.length; i++) _policyRow(i),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _policyRows.length >= 25
                              ? null
                              : () => setState(() => _policyRows.add({
                                    'h': TextEditingController(),
                                    'b': TextEditingController(),
                                  })),
                          icon: const Icon(Icons.add, size: 19),
                          label: const Text('إضافة قسم',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      Text('هذا هو النص اللي يقراه المستخدم من رابط الموافقة في بوابة إكمال الملف. التعديل هنا يغيّر النص في السيرفر مباشرة — ومن النسخة الجاية من التطبيق يظهر النص الجديد بلا إعادة نشر على المتجر. النسخة الحالية (552) تبقى بالنص المدمج فيها.',
                          style: TextStyle(fontSize: 12.5, color: S.muted)),
                    ], _policyBody),
                  ],
                ),
    );
  }
}
