import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ride_api.dart' show formatDzd;
import '../core/driverx_api.dart';

/// Detailed earnings (model set 5): last 7 days bars, commission as its
/// own line, goal ring for today.
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});

  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  int _daysWanted = 7;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await getEarnings(days: _daysWanted);
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.messageAr);
    }
  }

  void _setDays(int n) {
    if (n == _daysWanted) return;
    setState(() {
      _daysWanted = n;
      _data = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final days = ((_data?['days'] as List?) ?? []).cast<Map>();
    final totals = _data?['totals'] as Map?;
    final goal = _data?['goal'] as Map?;
    final maxNet = days.fold<int>(
        1, (m, d) => ((d['netCentimes'] as num?)?.toInt() ?? 0) > m
            ? (d['netCentimes'] as num).toInt()
            : m);
    final target = (goal?['target'] as num?)?.toInt() ?? 10;
    final today = (goal?['todayRides'] as num?)?.toInt() ?? 0;
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'مداخيلي'),
      body: _data == null && _error == null
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _error != null
              ? Center(
                  child: Text(_error!, style: const TextStyle(color: T.danger)))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: glassHeroDeco(radius: 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('صافي آخر $_daysWanted يوم',
                              style: const TextStyle(color: Colors.white70, fontSize: 13)),
                          const SizedBox(height: 4),
                          Text(
                            formatDzd(
                                (totals?['netCentimes'] as num?)?.toInt() ?? 0),
                            style: const TextStyle(
                                color: T.gold,
                                fontSize: 30,
                                fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'مداخيل: ${formatDzd((totals?['faresCentimes'] as num?)?.toInt() ?? 0)} · عمولة: ${formatDzd((totals?['commissionCentimes'] as num?)?.toInt() ?? 0)} · مكافآت: ${formatDzd((totals?['bonusCentimes'] as num?)?.toInt() ?? 0)}',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: glassCardDeco(radius: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                           Text('هدف اليوم',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, color: S.text)),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              SizedBox(
                                width: 74,
                                height: 74,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    CircularProgressIndicator(
                                      value: target == 0
                                          ? 0
                                          : (today / target).clamp(0, 1),
                                      strokeWidth: 8,
                                      backgroundColor: S.bg,
                                      color: T.gold,
                                    ),
                                    Text('$today/$target',
                                        style:  TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: S.text)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  today >= target
                                      ? 'وصلت للهدف — المكافأة دخلت محفظتك'
                                      : 'كمّل ${target - today} رحلات اليوم واربح ${formatDzd((goal?['bonusCentimes'] as num?)?.toInt() ?? 0)} مكافأة',
                                  style:  TextStyle(
                                      fontSize: 14.5, color: S.text),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text('الأيام',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, color: S.text)),
                        const Spacer(),
                        for (final n in [7, 14])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text('$n يوم'),
                              selected: _daysWanted == n,
                              onSelected: (_) => _setDays(n),
                              selectedColor: T.gold,
                              labelStyle: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _daysWanted == n ? T.ink : S.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 130,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: glassCardDeco(radius: 20),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final d in days)
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    '${(((d['netCentimes'] as num?)?.toInt() ?? 0) / 100).round()}',
                                    style:  TextStyle(
                                        fontSize: 10.5, color: S.muted),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    height: 8 +
                                        62 *
                                            (((d['netCentimes'] as num?)
                                                        ?.toInt() ??
                                                    0) /
                                                maxNet),
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 5),
                                    decoration: BoxDecoration(
                                      gradient: T.goldGradient,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${d['day']}'.substring(5),
                                    style:  TextStyle(
                                        fontSize: 10.5, color: S.muted),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                     Text('الأرقام بالدينار — الصافي بعد العمولة',
                        style: TextStyle(fontSize: 12, color: S.muted)),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: glassCardDeco(radius: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text('نسبة القبول',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: S.text)),
                              const Spacer(),
                              Text(
                                (totals?['acceptanceRate'] as num?) == null
                                    ? '—'
                                    : '${(totals!['acceptanceRate'] as num).toInt()}%',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 22,
                                    color: T.goldDeep),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${(totals?['offersAccepted'] as num?)?.toInt() ?? 0} مقبولة من ${(totals?['offersDecided'] as num?)?.toInt() ?? 0} عرض محسوم · ${(totals?['rides'] as num?)?.toInt() ?? 0} رحلة مكتملة في الفترة',
                            style: TextStyle(fontSize: 12.5, color: S.muted),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 96,
                            child: CustomPaint(
                              painter: _AcceptancePainter(
                                rates: [
                                  for (final d in days)
                                    (d['acceptanceRate'] as num?)?.toInt()
                                ],
                                rtl: Directionality.of(context) ==
                                    TextDirection.rtl,
                                line: T.goldDeep,
                                dot: T.gold,
                                grid: S.muted.withValues(alpha: 0.18),
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (final d in days)
                                Expanded(
                                  child: Text(
                                    '${d['day']}'.substring(5),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 10.5, color: S.muted),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'النسبة من العروض اللي جاوبت عليها برك (قبول/رفض) — أيام بلا عروض تبقى فارغة',
                            style: TextStyle(fontSize: 12, color: S.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}

/// Daily acceptance-rate line: one point per day (null = no
/// decided offers that day, the line breaks there). Drawn natively
/// in the screen's hand-chart style - no chart dependency.
class _AcceptancePainter extends CustomPainter {
  final List<int?> rates;
  final bool rtl;
  final Color line;
  final Color dot;
  final Color grid;
  const _AcceptancePainter({
    required this.rates,
    required this.rtl,
    required this.line,
    required this.dot,
    required this.grid,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = rates.length;
    if (n == 0) return;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in [0.0, 0.5, 1.0]) {
      final y = 8 + (1 - f) * (size.height - 16);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    final step = size.width / n;
    Offset point(int i, int rate) {
      final cx = (i + 0.5) * step;
      final x = rtl ? size.width - cx : cx;
      final y = 8 + (1 - rate / 100) * (size.height - 16);
      return Offset(x, y);
    }

    final linePaint = Paint()
      ..color = line
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final path = Path();
    var pen = false;
    for (var i = 0; i < n; i++) {
      final r = rates[i];
      if (r == null) {
        pen = false;
        continue;
      }
      final p = point(i, r);
      if (!pen) {
        path.moveTo(p.dx, p.dy);
        pen = true;
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(path, linePaint);
    final dotPaint = Paint()..color = dot;
    for (var i = 0; i < n; i++) {
      final r = rates[i];
      if (r == null) continue;
      canvas.drawCircle(point(i, r), 3.2, dotPaint);
    }
  }

  @override
  bool shouldRepaint(_AcceptancePainter old) =>
      old.rates != rates || old.rtl != rtl;
}
