import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/extras_api.dart';
import '../core/landmarks.dart';
import '../core/prayer_times.dart';
import '../core/ambience.dart';

/// «مدينتي اليوم» (engagement plan idea 1, 2026-11-26): tonight's duty
/// pharmacy, today's prayer times (computed on the phone), the weather
/// and the emergency numbers - a daily reason to open the app with no
/// ride needed. In pick mode (passenger menu) the pharmacy card offers
/// «روّحني لهنا», popping its Landmark back as a ride destination.
class CityScreen extends StatefulWidget {
  final bool pickMode;
  const CityScreen({super.key, this.pickMode = false});

  @override
  State<CityScreen> createState() => _CityScreenState();
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class _CityScreenState extends State<CityScreen> {
  Map<String, dynamic>? _city;
  WeatherNow? _weather;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    fetchWeather().then((w) {
      if (mounted) setState(() => _weather = w);
    });
  }

  Future<void> _load() async {
    try {
      final c = await getCityToday();
      if (mounted) {
        setState(() {
          _city = c;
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

  Future<void> _call(String number) async {
    final uri = Uri.parse('tel:$number');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // No dialer - the number stays visible on screen.
    }
  }

  Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(18),
        decoration: glassCardDeco(radius: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _cardTitle(IconData icon, String title) => Row(
        children: [
          Icon(icon, color: T.goldDeep, size: 21),
          const SizedBox(width: 8),
          Text(title,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
        ],
      );

  Widget _dutyCard() {
    final duty = (_city?['dutyPharmacy'] as Map?)?.cast<String, dynamic>();
    return _card([
      _cardTitle(Icons.nightlight_round, 'صيدلية المناوبة — الليلة'),
      const SizedBox(height: 12),
      if (_loading)
        const Center(child: CircularProgressIndicator(color: T.goldDeep))
      else if (_error != null)
        Text(_error!,
            style: const TextStyle(
                color: T.danger, fontSize: 13.5, fontWeight: FontWeight.w700))
      else if (duty == null)
        Text('ما تسجّلتش صيدلية مناوبة لليلة هذي في التطبيق بعد',
            style: TextStyle(fontSize: 14, color: S.muted))
      else ...[
        Text(duty['nameAr']?.toString() ?? '',
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w800, color: S.text)),
        if (duty['rosterUpdatedAt'] != null) ...[
          const SizedBox(height: 4),
          Text(
              'آخر تحديث: ${duty['rosterUpdatedAt'].toString().replaceFirst('T', ' ').substring(0, 16)}',
              style: TextStyle(fontSize: 12, color: S.muted)),
        ],
        if (widget.pickMode) ...[
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
                gradient: T.goldGradient,
                borderRadius: BorderRadius.circular(14)),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.of(context).pop(Landmark(
                duty['nameAr']?.toString() ?? 'صيدلية المناوبة',
                LatLng((duty['lat'] as num).toDouble(),
                    (duty['lng'] as num).toDouble()),
                'صيدلية',
              )),
              child: Text('روّحني لهنا',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: S.text)),
            ),
          ),
        ],
      ],
    ]);
  }

  Widget _prayerCard() {
    final now = DateTime.now();
    final times = prayerTimesFor(now);
    final next = nextPrayer(now);
    return _card([
      _cardTitle(Icons.access_time, 'مواقيت الصلاة — المنيعة'),
      const SizedBox(height: 10),
      for (final p in times)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: p.nameAr == next.nameAr && p.at == next.at
                ? T.gold.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(p.nameAr,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: S.text)),
              ),
              if (p.nameAr == next.nameAr && p.at == next.at)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: T.gold,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('التالي',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                ),
              const SizedBox(width: 8),
              Text(_hhmm(p.at),
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: S.text)),
            ],
          ),
        ),
      const SizedBox(height: 6),
      Text('مواقيت محسوبة في هاتفك — تقريبية بدقيقة أو زوج على التقويم الرسمي',
          style: TextStyle(fontSize: 11.5, color: S.muted)),
    ]);
  }

  Widget _emergencyCard() {
    final em = (_city?['emergency'] as Map?)?.cast<String, dynamic>() ??
        const {'police': '1548', 'gendarmerie': '1055', 'civil': '1021'};
    final rows = <(String, String)>[
      ('الشرطة', '${em['police'] ?? ''}'),
      ('الدرك الوطني', '${em['gendarmerie'] ?? ''}'),
      ('الحماية المدنية', '${em['civil'] ?? ''}'),
      if ((em['hospital'] ?? '').toString().isNotEmpty)
        ('المستشفى', '${em['hospital']}'),
    ];
    return _card([
      _cardTitle(Icons.emergency, 'أرقام الطوارئ'),
      const SizedBox(height: 8),
      for (final r in rows)
        Row(
          children: [
            Expanded(
              child: Text(r.$1,
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: S.text)),
            ),
            Text(r.$2,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: S.text)),
            const SizedBox(width: 10),
            IconButton(
              onPressed: () => _call(r.$2),
              icon: const Icon(Icons.call, color: T.emeraldDeep, size: 21),
            ),
          ],
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final w = _weather;
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'مدينتي اليوم'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        children: [
          if (w != null)
            _card([
              Row(
                children: [
                  Icon(weatherIcon(w.kind), color: T.goldDeep, size: 24),
                  const SizedBox(width: 10),
                  Text('${weatherLabelAr(w.kind)} — المنيعة',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                  const Spacer(),
                  Text('${w.tempC.round()}°',
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                  'الإحساس ${w.feelsC.round()}° • الرياح ${w.windKmh.round()} كم/سا • الرطوبة ${w.humidity}%',
                  style: TextStyle(fontSize: 12.5, color: S.muted)),
            ]),
          _dutyCard(),
          _prayerCard(),
          _emergencyCard(),
        ],
      ),
    );
  }
}
