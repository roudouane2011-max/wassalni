import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/booking_api.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/ride_api.dart';

/// Driver subscription offers (owner, 2026-11-20): the DRIVER sets
/// his own subscription price; the admin only approves or rejects;
/// customers then choose among approved offers. This screen is the
/// driver's side: create an offer, watch its review state, delete.
class DriverOffersScreen extends StatefulWidget {
  const DriverOffersScreen({super.key});

  @override
  State<DriverOffersScreen> createState() => _DriverOffersScreenState();
}

class _DriverOffersScreenState extends State<DriverOffersScreen> {
  List<dynamic> _offers = [];
  List<dynamic> _subs = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final _nameCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _ridesCtrl = TextEditingController(text: '40');
  final _daysCtrl = TextEditingController(text: '30');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _ridesCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final o = await getMyOffers();
      var subs = _subs;
      try {
        subs = await getDriverSubscribers();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _offers = o;
          _subs = subs;
          _loading = false;
          _error = null;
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
    final name = _nameCtrl.text.trim();
    final priceDzd = int.tryParse(_priceCtrl.text.trim()) ?? 0;
    final rides = int.tryParse(_ridesCtrl.text.trim()) ?? 0;
    final days = int.tryParse(_daysCtrl.text.trim()) ?? 0;
    if (name.length < 3 || priceDzd <= 0 || rides <= 0 || days <= 0) {
      setState(() => _error = 'عمّر الخانات مليح: اسم العرض، السعر بالدينار، عدد الرحلات، والمدة بالأيام');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await createOffer(
        name: name,
        priceCentimes: priceDzd * 100,
        ridesIncluded: rides,
        validityDays: days,
      );
      _nameCtrl.clear();
      _priceCtrl.clear();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تبعث العرض — يستنى موافقة الإدارة')),
        );
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(int id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف العرض؟'),
        content: const Text('العرض يختفي عند الزبائن. الاشتراكات اللي تباعت تبقى شغالة.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('لا'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('حذف', style: TextStyle(color: T.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await deleteOffer(id);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'pending':
        return 'قيد المراجعة';
      case 'approved':
        return 'مقبول — ظاهر للزبائن';
      case 'rejected':
        return 'مرفوض';
      default:
        return s;
    }
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'approved':
        return T.emeraldDeep;
      case 'rejected':
        return T.danger;
      default:
        return T.goldDeep;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'عروض الاشتراكات'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_error!,
                        style: const TextStyle(color: T.danger, fontSize: 13.5)),
                  ),
                Text('السعر تحدده انت — الإدارة توافق برك، والزبون يختار',
                    style: TextStyle(color: S.muted, fontSize: 13)),
                const SizedBox(height: 14),
                _formCard(),
                const SizedBox(height: 20),
                Text('عروضي',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                const SizedBox(height: 10),
                if (_offers.isEmpty)
                  Text('ما عندك حتى عرض بعد',
                      style: TextStyle(color: S.muted, fontSize: 13.5))
                else
                  ..._offers.map(_offerTile),
                const SizedBox(height: 22),
                Text('مشتركو عروضي',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                const SizedBox(height: 10),
                if (_subs.isEmpty)
                  Text('ما كاش مشتركين بعد',
                      style: TextStyle(color: S.muted, fontSize: 13.5))
                else
                  ..._subs.map(_subTile),
              ],
            ),
    );
  }

  String _fmtDate(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  Future<void> _call(String phone) async {
    try {
      await launchUrl(Uri.parse('tel:$phone'),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Widget _subTile(dynamic raw) {
    final s = (raw as Map).cast<String, dynamic>();
    final cust = (s['customer'] as Map?)?.cast<String, dynamic>() ?? {};
    final phone = cust['phone']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: glassCardDeco(radius: 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(cust['name']?.toString() ?? '',
                    style: TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w800, color: S.text)),
                const SizedBox(height: 2),
                Text(
                  '${s['planName'] ?? ''} • رحلات متبقية: ${s['ridesLeft']}'
                  '${phone.isNotEmpty ? ' • $phone' : ''}',
                  style: TextStyle(fontSize: 12.5, color: S.muted),
                ),
                if (s['ridesIncluded'] != null || s['endsOn'] != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${s['ridesIncluded'] != null ? 'استُعملت ${(s['ridesIncluded'] as num).toInt() - (s['ridesLeft'] as num).toInt()} من ${s['ridesIncluded']} رحلة' : ''}'
                    '${s['endsOn'] != null ? ' • ينتهي في ${_fmtDate(s['endsOn']?.toString())}' : ''}',
                    style: TextStyle(fontSize: 12.5, color: S.muted),
                  ),
                ],
              ],
            ),
          ),
          if (phone.isNotEmpty)
            IconButton(
              onPressed: () => _call(phone),
              icon: const Icon(Icons.call, color: T.emeraldDeep),
              tooltip: 'اتصال بالزبون',
            ),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl,
      {bool number = false, String? hint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(fontSize: 13, color: S.muted, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          keyboardType: number ? TextInputType.number : TextInputType.text,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 14),
            filled: true,
            fillColor: S.field,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
      ],
    );
  }

  Widget _formCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: glassCardDeco(radius: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field('اسم العرض', _nameCtrl, hint: 'مثال: اشتراك المدرسة الشهري'),
          const SizedBox(height: 12),
          _field('السعر (دج)', _priceCtrl, number: true, hint: '4000'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _field('عدد الرحلات', _ridesCtrl, number: true)),
              const SizedBox(width: 12),
              Expanded(child: _field('المدة (يوم)', _daysCtrl, number: true)),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              gradient: T.goldGradient,
              borderRadius: BorderRadius.circular(16),
            ),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: _busy ? null : _create,
              child: Text('ابعث العرض للمراجعة',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800, color: T.ink)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _offerTile(dynamic raw) {
    final o = (raw as Map).cast<String, dynamic>();
    final status = o['status']?.toString() ?? 'pending';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: glassCardDeco(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(o['name']?.toString() ?? '',
                    style: TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w800, color: S.text)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _statusColor(status).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(_statusLabel(status),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _statusColor(status))),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${formatDzd((o['priceCentimes'] as num?)?.toInt() ?? 0)} • ${o['ridesIncluded']} رحلة • ${o['validityDays']} يوم',
            style: TextStyle(fontSize: 13.5, color: S.muted),
          ),
          // Detail pack (owner, 2026-11-30): does this offer sell?
          if (o['sales'] != null) ...[
            const SizedBox(height: 3),
            Builder(builder: (context) {
              final sales = (o['sales'] as Map).cast<String, dynamic>();
              final buyers = (sales['buyers'] as num?)?.toInt() ?? 0;
              return Text(
                buyers > 0
                    ? 'مشترون: $buyers (نشط ${(sales['activeBuyers'] as num?)?.toInt() ?? 0}) • مبيعات: ${formatDzd((sales['salesCentimes'] as num?)?.toInt() ?? 0)}'
                    : 'ما تباع حتى اشتراك من هاد العرض بعد',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700, color: T.goldDeep),
              );
            }),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _busy ? null : () => _delete(o['id'] as int),
              icon: const Icon(Icons.delete_outline, size: 16, color: T.danger),
              label: const Text('حذف العرض',
                  style: TextStyle(color: T.danger, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}
