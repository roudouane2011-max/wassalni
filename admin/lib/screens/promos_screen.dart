import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';

/// Promo codes: list (newest first, usage counts) + create. The
/// platform funds the discount - the API enforces the rules
/// (percent <= 90, unique code).
class PromosScreen extends StatefulWidget {
  const PromosScreen({super.key});

  @override
  State<PromosScreen> createState() => _PromosScreenState();
}

class _PromosScreenState extends State<PromosScreen> {
  List<dynamic> _items = [];
  bool _loading = true;
  String? _error;

  final _code = TextEditingController();
  final _value = TextEditingController();
  final _maxDzd = TextEditingController();
  final _limit = TextEditingController();
  bool _percent = true;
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
    for (final c in [_code, _value, _maxDzd, _limit]) {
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
      final j = await api.request('GET', '/admin/promos');
      if (mounted) {
        setState(() {
          _items = (j['promos'] as List?) ?? [];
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

  Future<void> _create() async {
    final code = _code.text.trim().toUpperCase();
    final value = int.tryParse(_value.text.trim());
    if (code.isEmpty || value == null || value <= 0) {
      setState(() {
        _formMsg = 'عمّر الكود وقيمة الخصم';
        _formOk = false;
      });
      return;
    }
    setState(() {
      _creating = true;
      _formMsg = null;
    });
    try {
      await api.request('POST', '/admin/promos', body: {
        'code': code,
        'discount_type': _percent ? 'percent' : 'fixed',
        'discount_value': _percent ? value : value * 100,
        if (_percent && _maxDzd.text.trim().isNotEmpty)
          'max_discount_centimes': (int.tryParse(_maxDzd.text.trim()) ?? 0) * 100,
        if (_limit.text.trim().isNotEmpty)
          'usage_limit': int.tryParse(_limit.text.trim()),
      });
      if (mounted) {
        setState(() {
          _formMsg = 'تنشأ الكود $code ✓';
          _formOk = true;
          _code.clear();
          _value.clear();
          _maxDzd.clear();
          _limit.clear();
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

  Widget _form() {
    return cardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('كود جديد',
              style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: T.goldDeep)),
          const SizedBox(height: 10),
          TextField(
            controller: _code,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.left,
            textCapitalization: TextCapitalization.characters,
            style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: S.text),
            decoration: fieldDeco('CODE — مثال: WELCOME10'),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              ChoiceChip(
                label: const Text('نسبة %'),
                selected: _percent,
                onSelected: (_) => setState(() => _percent = true),
                selectedColor: T.gold,
                labelStyle: TextStyle(
                    color: _percent ? T.ink : S.text,
                    fontWeight: FontWeight.w700),
                backgroundColor: S.field,
                side: BorderSide(color: S.border),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('مبلغ ثابت (دج)'),
                selected: !_percent,
                onSelected: (_) => setState(() => _percent = false),
                selectedColor: T.gold,
                labelStyle: TextStyle(
                    color: !_percent ? T.ink : S.text,
                    fontWeight: FontWeight.w700),
                backgroundColor: S.field,
                side: BorderSide(color: S.border),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _value,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 15, color: S.text),
                  decoration: fieldDeco(_percent ? 'النسبة %' : 'المبلغ (دج)'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: TextField(
                  controller: _limit,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 15, color: S.text),
                  decoration: fieldDeco('حد الاستعمال (اختياري)'),
                ),
              ),
            ],
          ),
          if (_percent) ...[
            const SizedBox(height: 9),
            TextField(
              controller: _maxDzd,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 15, color: S.text),
              decoration: fieldDeco('أقصى خصم (دج، اختياري)'),
            ),
          ],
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
                : const Text('إنشاء الكود',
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
      appBar: adminAppBar('أكواد الخصم', actions: [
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
            const SizedBox(height: 4),
            if (_items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text('لا أكواد بعد',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: S.muted, fontSize: 14.5)),
              ),
            for (final raw in _items)
              Builder(builder: (ctx) {
                final p = (raw as Map).cast<String, dynamic>();
                final isPct = p['discountType'] == 'percent';
                final val = (p['discountValue'] as num?)?.toInt() ?? 0;
                final used = (p['usedCount'] as num?)?.toInt() ?? 0;
                final limit = (p['usageLimit'] as num?)?.toInt();
                return cardBox(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p['code'].toString(),
                                textDirection: TextDirection.ltr,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: S.text)),
                            Text(
                                isPct
                                    ? 'خصم $val%'
                                    : 'خصم ${formatDzd(val)}',
                                style: TextStyle(
                                    fontSize: 13, color: S.muted)),
                          ],
                        ),
                      ),
                      Text(limit != null ? '$used / $limit' : '$used',
                          style: TextStyle(fontSize: 13, color: S.muted)),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: p['active'] == true
                              ? T.success.withValues(alpha: 0.16)
                              : S.field,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(p['active'] == true ? 'مفعّل' : 'موقف',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p['active'] == true
                                    ? T.success
                                    : S.muted)),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
