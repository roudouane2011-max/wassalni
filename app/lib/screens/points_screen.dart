import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import '../core/api_client.dart';
import '../core/points_api.dart';

/// «نقاطي» - the passenger points screen: balance, progress to
/// the next 50-point discount, the rules, and the earn/spend
/// history. All values come from GET /points - nothing is
/// computed or faked on the client.
class PointsScreen extends StatefulWidget {
  const PointsScreen({super.key});

  @override
  State<PointsScreen> createState() => _PointsScreenState();
}

class _PointsScreenState extends State<PointsScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await getPoints();
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'تعذر الاتصال بالخادم';
          _loading = false;
        });
      }
    }
  }

  String _when(String? iso) {
    if (iso == null) return '';
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'نقاطي'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, style: TextStyle(color: S.muted)),
                      const SizedBox(height: 10),
                      OutlinedButton(
                          onPressed: () {
                            setState(() {
                              _loading = true;
                              _error = null;
                            });
                            _load();
                          },
                          child: const Text('أعد المحاولة')),
                    ],
                  ),
                )
              : _body(),
    );
  }

  Widget _body() {
    final d = _data!;
    final balance = (d['balance'] as num?)?.toInt() ?? 0;
    final reserved = (d['reserved'] as num?)?.toInt() ?? 0;
    final available = (d['available'] as num?)?.toInt() ?? 0;
    final progress = (d['progress'] as Map?)?.cast<String, dynamic>() ?? {};
    final toNext = (progress['toNext'] as num?)?.toInt() ?? 0;
    final spendReady = toNext <= 0 && available > 0;
    final cycle = (d['cycle'] as Map?)?.cast<String, dynamic>();
    final daysLeft =
        cycle == null ? null : (cycle['daysLeft'] as num?)?.toInt();
    final history = (d['history'] as List?) ?? const [];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 18),
          decoration: BoxDecoration(
            gradient: T.goldGradient,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            children: [
              const Icon(Icons.stars, color: Colors.white, size: 30),
              const SizedBox(height: 6),
              Text('$balance',
                  style: const TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w800,
                      color: Colors.white)),
              const Text('نقطة',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
              const SizedBox(height: 4),
              Text('تساوي $balance دج في رحلاتك',
                  style: const TextStyle(fontSize: 13, color: Colors.white70)),
              if (reserved > 0) ...[
                const SizedBox(height: 4),
                Text('منها $reserved محجوزة لرحلة مفتوحة',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.white70)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: glassCardDeco(radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                      spendReady
                          ? Icons.local_offer
                          : Icons.local_offer_outlined,
                      size: 19,
                      color: spendReady ? T.emeraldDeep : T.goldDeep),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        spendReady
                            ? 'خصمك جاهز: عندك $available نقطة متاحة'
                            : 'باقي لك $toNext نقطة ويجهز خصمك',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: (available / 50).clamp(0.0, 1.0).toDouble(),
                  minHeight: 8,
                  backgroundColor: S.field,
                  color: T.emerald,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                spendReady
                    ? 'فعّل مفتاح النقاط عند حجز رحلتك الجاية واستعملها خصماً (النقطة = 1 دج).'
                    : 'كل رحلة نقدية تكمّلها تزيد نقاطك — النقطة = 1 دج، والاستعمال يبدا من 50 نقطة.',
                style: TextStyle(fontSize: 13, color: S.muted, height: 1.5),
              ),
              if (daysLeft != null) ...[
                const SizedBox(height: 6),
                Text(
                  'دورتك تنتهي بعد $daysLeft ${daysLeft == 1 ? 'يوم' : 'أيام'} — النقاط المتبقية تُصفّر عندها.',
                  style:
                      TextStyle(fontSize: 12.5, color: S.muted, height: 1.5),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: glassCardDeco(radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('كيف تخدم النقاط؟',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              _rule('الرحلة أقل من 250 دج = نقطتان.'),
              _rule('الرحلة من 250 دج وطالع = نقطة على كل 50 دج، حتى 20 نقطة في الرحلة الواحدة.'),
              _rule('النقطة = 1 دج، والاستعمال من 50 نقطة في الرحلة.'),
              _rule('النقاط تغطي حتى نصف الأجرة، والباقي تدفعو نقداً.'),
              _rule('النقاط تعيش 7 أيام من أول رحلة في الدورة، واللي ما يتصرفش يتصفّر.'),
              _rule('رحلات الاشتراك وأكواد الخصم ما تدخلش في حساب النقاط.'),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text('السجل',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (history.isEmpty)
          const EmptyState(
            image: 'assets/images/empty-points.png',
            title: 'ما عندك حتى حركة نقاط بعد',
            compact: true,
          )
        else
          ...history.map((h) {
            final m = (h as Map).cast<String, dynamic>();
            final earn = m['type'] == 'earn';
            final expire = m['type'] == 'expire';
            final pts = (m['points'] as num?)?.toInt() ?? 0;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: glassCardDeco(radius: 12),
              child: Row(
                children: [
                  Icon(
                      earn
                          ? Icons.add_circle
                          : expire
                              ? Icons.timer_off_outlined
                              : Icons.remove_circle,
                      size: 20,
                      color: earn
                          ? T.emeraldDeep
                          : expire
                              ? S.muted
                              : T.goldDeep),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        earn
                            ? 'ربح نقاط من رحلة'
                            : expire
                                ? 'نقاط انتهت صلاحيتها'
                                : 'استعمال نقاط في رحلة',
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w700)),
                  ),
                  Text(_when(m['at'] as String?),
                      style: TextStyle(fontSize: 12, color: S.muted)),
                  const SizedBox(width: 10),
                  Text('${earn ? '+' : '−'}$pts',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: earn
                              ? T.emeraldDeep
                              : expire
                                  ? S.muted
                                  : T.goldDeep)),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _rule(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('•  ',
                style: TextStyle(color: T.goldDeep, fontWeight: FontWeight.w800)),
            Expanded(
              child: Text(text,
                  style: TextStyle(fontSize: 13, color: S.muted, height: 1.5)),
            ),
          ],
        ),
      );
}
