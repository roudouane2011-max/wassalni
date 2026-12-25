import 'package:flutter/material.dart';
import '../core/ui.dart';
import 'package:flutter/services.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';

/// Driver of the week (engagement plan idea 5, 2026-11-26): last
/// week's standings computed by the server (completed rides ≥ 500 m,
/// then rating, then acceptance). Nothing is public until the owner
/// confirms a champion here with one tap; the announcement text is
/// then composed for copying - publishing stays a manual per-post
/// decision, as always. No prices, no commission in the text.
class AdminChampionScreen extends StatefulWidget {
  const AdminChampionScreen({super.key});

  @override
  State<AdminChampionScreen> createState() => _AdminChampionScreenState();
}

class _AdminChampionScreenState extends State<AdminChampionScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await api.request('GET', '/admin/champion');
      if (mounted) {
        setState(() {
          _data = d;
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

  Future<void> _confirm(Map<String, dynamic> s) async {
    setState(() => _busy = true);
    try {
      await api.request('POST', '/admin/champion/confirm',
          body: {'driverId': s['driverId']});
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('تأكّد البطل: ${s['name']} — ولّى يبان في التطبيق')));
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

  void _copyAnnouncement(Map<String, dynamic> s) {
    final rating = (s['avgRating'] as num?)?.toDouble();
    final text = '⭐ سائق الأسبوع — وصلني 58 المنيعة ⭐\n'
        'ألف مبروك لـ${s['name']}، أكثر سائق خدّم الأسبوع اللي فات '
        'بـ${s['ridesCount']} رحلة مكتملة'
        '${rating != null ? ' وتقييم ${rating.toStringAsFixed(1)} من زبائننا' : ''} 👏\n'
        'يعطيك الصحة، ومرحبا بكل سائقي المنيعة في المنصة 🚕';
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تنسخ نص الإعلان — الصقو في فيسبوك')));
  }

  @override
  Widget build(BuildContext context) {
    final standings =
        ((_data?['standings'] as List?) ?? []).cast<dynamic>();
    final confirmedId = _data?['confirmedDriverId'];
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('سائق الأسبوع'),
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
                        'أسبوع ${_data?['weekStart'] ?? ''} — الترتيب من الرحلات المكتملة (500 م على الأقل)، ثم التقييم، ثم نسبة القبول. ما يبان والو للزبائن حتى تأكّد البطل بنفسك.',
                        style: TextStyle(fontSize: 13, color: S.muted)),
                    const SizedBox(height: 12),
                    if (standings.isEmpty)
                      Text('لا رحلات مؤهلة في هادا الأسبوع',
                          style: TextStyle(fontSize: 14, color: S.muted))
                    else
                      for (final raw in standings)
                        Builder(builder: (_) {
                          final s = (raw as Map).cast<String, dynamic>();
                          final isConfirmed = s['driverId'] == confirmedId;
                          final rating =
                              (s['avgRating'] as num?)?.toDouble();
                          final acc = (s['acceptancePct'] as num?)?.toInt();
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: adminGlassDeco(radius: 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Text('#${s['rank']}',
                                        style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                            color: T.goldDeep)),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(s['name']?.toString() ?? '',
                                          style: TextStyle(
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                              color: S.text)),
                                    ),
                                    if (isConfirmed)
                                      const Icon(Icons.emoji_events,
                                          color: T.goldDeep, size: 22),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                    '${s['ridesCount']} رحلة${rating != null ? ' • تقييم ${rating.toStringAsFixed(1)}' : ''}${acc != null ? ' • قبول $acc%' : ''}',
                                    style: TextStyle(
                                        fontSize: 13, color: S.muted)),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              isConfirmed ? S.field : T.gold,
                                          foregroundColor: S.text,
                                          elevation: 0,
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                        ),
                                        onPressed: _busy
                                            ? null
                                            : () => _confirm(s),
                                        child: Text(
                                            isConfirmed
                                                ? 'مؤكَّد — بدّل بيه؟'
                                                : 'تأكيد كبطل الأسبوع',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800)),
                                      ),
                                    ),
                                    if (isConfirmed) ...[
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: S.text,
                                            side:
                                                BorderSide(color: S.border),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                        12)),
                                          ),
                                          onPressed: () =>
                                              _copyAnnouncement(s),
                                          child: const Text('نسخ نص الإعلان',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w800)),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          );
                        }),
                  ],
                ),
    );
  }
}
