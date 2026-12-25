import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ride_api.dart';
import '../core/booking_api.dart';
import 'package:url_launcher/url_launcher.dart';

/// Subscription plans + my subscription.
class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  List<dynamic> _plans = [];
  List<dynamic> _mine = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final plans = await getPlans();
      final mine = await getMySubscriptions();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _mine = mine;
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

  Map<String, dynamic>? get _active {
    for (final s in _mine) {
      final m = (s as Map).cast<String, dynamic>();
      if (m['status'] == 'active') return m;
    }
    return null;
  }

  Future<void> _subscribe(int planId) async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await subscribe(planId);
      if (!mounted) return;
      setState(() => _notice = 'اشتراكك تفعّل — بالصحة!');
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(int id) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await cancelSubscription(id);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmtDate(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return iso ?? '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'الاشتراكات'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
              children: [
                if (_error != null) _banner(_error!, T.danger),
                if (_notice != null) _banner(_notice!, T.emeraldDeep),
                if (_active != null) _activeCard(_active!),
                 Text('الباقات',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: S.text)),
                const SizedBox(height: 10),
                ..._plans.map(_planCard),
                if (_mine.isNotEmpty) ...[
                  const SizedBox(height: 16),
                   Text('سجل اشتراكاتي',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: S.text)),
                  const SizedBox(height: 8),
                  ..._mine.map(_historyTile),
                ],
              ],
            ),
    );
  }

  Widget _banner(String text, Color color) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 13.5, fontWeight: FontWeight.w700)),
    );
  }

  Widget _activeCard(Map<String, dynamic> s) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(18),
      decoration: glassHeroDeco(radius: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Image.asset('assets/images/icon-gift.png', width: 34, height: 34),
              const SizedBox(width: 10),
              Text(s['planName']?.toString() ?? '',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(999)),
                child:  Text('نشط',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: S.text)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Detail pack (owner, 2026-11-30): progress, not just a raw
          // count - «باقي X من Y» with a bar, and days left in words.
          Builder(builder: (context) {
            final total = (s['ridesIncluded'] as num?)?.toInt();
            final left = (s['ridesLeft'] as num?)?.toInt() ?? 0;
            final end = DateTime.tryParse(s['endsOn']?.toString() ?? '')?.toLocal();
            final now = DateTime.now();
            final daysLeft = end == null
                ? null
                : DateTime(end.year, end.month, end.day)
                    .difference(DateTime(now.year, now.month, now.day))
                    .inDays;
            final low = left <= 3 || (daysLeft != null && daysLeft <= 3);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    total != null
                        ? 'رحلات متبقية: $left من $total'
                        : 'رحلات متبقية: $left',
                    style: const TextStyle(
                        fontSize: 15, color: T.gold, fontWeight: FontWeight.w800)),
                if (total != null && total > 0) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: (left / total).clamp(0.0, 1.0),
                      minHeight: 7,
                      backgroundColor: Colors.white24,
                      color: T.gold,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                    'صالح حتى ${_fmtDate(s['endsOn']?.toString())}'
                    '${daysLeft != null && daysLeft >= 0 ? ' — باقي $daysLeft يوم' : ''}',
                    style: const TextStyle(fontSize: 13, color: Colors.white70)),
                if (low) ...[
                  const SizedBox(height: 6),
                  const Text('اشتراكك قريب يخلص — كي يخلص تقدر تجدّد من الباقات تحت',
                      style: TextStyle(
                          fontSize: 12.5,
                          color: T.goldLight,
                          fontWeight: FontWeight.w700)),
                ],
              ],
            );
          }),
          if (s['driver'] != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'السائق: ${s['driver']['name']}'
                    '${(s['driver']['phone']?.toString() ?? '').isNotEmpty ? ' • ${s['driver']['phone']}' : ''}',
                    style: const TextStyle(
                        fontSize: 13.5, color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ),
                if ((s['driver']['phone']?.toString() ?? '').isNotEmpty)
                  IconButton(
                    onPressed: () => _call(s['driver']['phone'].toString()),
                    icon: const Icon(Icons.call, color: T.gold),
                    tooltip: 'اتصال بالسائق',
                  ),
              ],
            ),
            if ((s['driver']['car']?.toString() ?? '').isNotEmpty ||
                (s['driver']['plate']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                'السيارة: ${s['driver']['car'] ?? ''}'
                '${(s['driver']['plate']?.toString() ?? '').isNotEmpty ? ' • اللوحة ${s['driver']['plate']}' : ''}',
                style: const TextStyle(fontSize: 12.5, color: Colors.white70),
              ),
            ],
          ],
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _busy ? null : () => _cancel(s['id'] as int),
              icon: const Icon(Icons.close, size: 16, color: Colors.redAccent),
              label: const Text('إلغاء الاشتراك',
                  style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _call(String phone) async {
    try {
      await launchUrl(Uri.parse('tel:$phone'),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Widget _planCard(dynamic raw) {
    final p = (raw as Map).cast<String, dynamic>();
    final isActive = _active?['planId'] == p['id'];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: glassCardDeco(radius: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(p['name']?.toString() ?? '',
                  style:  TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: S.text)),
              const Spacer(),
              Text(formatDzd((p['priceCentimes'] as num?)?.toInt() ?? 0),
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: T.goldDeep)),
            ],
          ),
          const SizedBox(height: 8),
          Text('${p['ridesIncluded']} رحلة • صالحة ${p['validityDays']} يوم',
              style:  TextStyle(fontSize: 13.5, color: S.muted)),
          // Detail pack (owner, 2026-11-30): the unit value of a ride
          // inside the plan - the plan's own selling language.
          if (((p['ridesIncluded'] as num?)?.toInt() ?? 0) > 0) ...[
            const SizedBox(height: 3),
            Text(
              'الرحلة بـ ${formatDzd((((p['priceCentimes'] as num?)?.toInt() ?? 0) / (p['ridesIncluded'] as num).toInt()).round())} ضمن الباقة',
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: T.goldDeep),
            ),
          ],
          if (p['driver'] != null) ...[
            const SizedBox(height: 4),
            Builder(builder: (context) {
              final rating =
                  (p['driver']['rating'] as Map?)?.cast<String, dynamic>();
              return Text(
                'السائق: ${p['driver']['name']}'
                '${(p['driver']['car']?.toString() ?? '').isNotEmpty ? ' — ${p['driver']['car']}' : ''}'
                '${rating != null ? ' • ★ ${(rating['average'] as num).toStringAsFixed(1)} (${rating['count']})' : ''}',
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w700, color: T.goldDeep),
              );
            }),
            if ((p['driver']['phone']?.toString() ?? '').isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => _call(p['driver']['phone'].toString()),
                  icon: const Icon(Icons.call, size: 16, color: T.emeraldDeep),
                  label: Text('اتصال بالسائق: ${p['driver']['phone']}',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700, color: T.emeraldDeep)),
                ),
              ),
          ],
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              gradient: isActive ? null : T.goldGradient,
              color: isActive ? S.bg : null,
              borderRadius: BorderRadius.circular(14),
            ),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: (_busy || isActive || _active != null) ? null : () => _subscribe(p['id'] as int),
              child: Text(
                isActive ? 'هذه باقتك الحالية' : (_active != null ? 'عندك اشتراك نشط' : 'اشترك'),
                style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: isActive || _active != null ? S.muted : T.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyTile(dynamic raw) {
    final s = (raw as Map).cast<String, dynamic>();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${s['planName']} — من ${_fmtDate(s['startsOn']?.toString())} إلى ${_fmtDate(s['endsOn']?.toString())}',
              style:  TextStyle(fontSize: 13, color: S.text),
            ),
          ),
          Text(s['status']?.toString() ?? '',
              style:  TextStyle(fontSize: 12.5, color: S.muted, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
