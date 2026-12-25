import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/driver_api.dart';
import '../core/ride_api.dart';

/// Open-rides board (owner, 2026-11-30, 551): the pull twin of
/// the push offers, modelled on the approved board design. Every
/// ride still open that this driver may claim is listed with its
/// real age and its real viewers count (ride_offers rows, from
/// the server - never invented). The first claim wins; the loser
/// sees his card grey out with «سبقك إليها سائق آخر». A ride he
/// rejected himself stays listed, flagged, so an inattentive
/// reject is recoverable from here too.
class OpenRidesScreen extends StatefulWidget {
  const OpenRidesScreen({super.key});

  @override
  State<OpenRidesScreen> createState() => _OpenRidesScreenState();
}

class _OpenRidesScreenState extends State<OpenRidesScreen> {
  List<dynamic> _rides = [];
  bool _loading = true;
  int? _busyId;
  String? _error;
  final Set<int> _taken = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rides = await listOpenRides();
      if (mounted) {
        setState(() {
          _rides = rides;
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
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _claim(int rideId) async {
    setState(() => _busyId = rideId);
    try {
      await claimOpenRide(rideId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ولّات الرحلة ليك — راك رايح للزبون')),
      );
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'RIDE_TAKEN') {
        // Lost race: grey the card like the approved model, then
        // let the next refresh drop it from the board.
        setState(() => _taken.add(rideId));
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.messageAr)),
      );
      await _load();
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  String _ageLabel(Map<String, dynamic> r) {
    var secs = (r['ageSeconds'] as num?)?.toInt();
    final req = DateTime.tryParse(r['requestedAt']?.toString() ?? '');
    if (req != null) {
      secs = DateTime.now().difference(req.toLocal()).inSeconds;
    }
    if (secs == null || secs < 0) return '';
    if (secs < 60) return 'عندو $secs ث';
    if (secs < 3600) return 'عندو ${secs ~/ 60} د';
    return 'عندو ${secs ~/ 3600} سا ${((secs % 3600) ~/ 60)} د';
  }

  String _distLabel(num? m) {
    if (m == null) return '';
    final v = m.toInt();
    if (v < 1000) return 'الزبون يبعد $v م';
    return 'الزبون يبعد ${(v / 1000).toStringAsFixed(1)} كم';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'الرحلات المفتوحة', actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          color: S.text,
          onPressed: _load,
        ),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : RefreshIndicator(
              color: T.goldDeep,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
                children: [
                  Row(
                    children: [
                      const Icon(Icons.circle, size: 9, color: T.emerald),
                      const SizedBox(width: 6),
                      Text('تحديث مباشر',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: T.emeraldDeep)),
                    ],
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(_error!,
                          style: const TextStyle(
                              color: T.danger, fontSize: 13.5)),
                    ),
                  const SizedBox(height: 12),
                  if (_rides.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 30),
                      child: Column(
                        children: [
                          Icon(Icons.search_off,
                              size: 44, color: S.muted),
                          const SizedBox(height: 12),
                          Text('لا رحلات مفتوحة دركا',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: S.text)),
                          const SizedBox(height: 6),
                          Text(
                              'كي توصل رحلة جديدة وانت متصل ومتاح، تبان هنا',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: S.muted, fontSize: 13)),
                        ],
                      ),
                    )
                  else
                    ..._rides.map(_card),
                ],
              ),
            ),
    );
  }

  Widget _card(dynamic raw) {
    final r = (raw as Map).cast<String, dynamic>();
    final id = (r['id'] as num).toInt();
    final taken = _taken.contains(id);
    final rejected = r['rejectedByMe'] == true;
    final price = (r['price'] as Map?)?.cast<String, dynamic>();
    final total = (price?['total'] as num?)?.toInt() ?? 0;
    final pickup = (r['pickup'] as Map?)?.cast<String, dynamic>();
    final dropoff = (r['dropoff'] as Map?)?.cast<String, dynamic>();
    final viewers = (r['viewers'] as num?)?.toInt() ?? 0;
    final dist = _distLabel(r['distanceToPickupM'] as num?);
    return Opacity(
      opacity: taken ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: glassCardDeco(radius: 20).copyWith(
          border: Border.all(
              color: rejected && !taken ? T.danger : S.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(formatDzd(total),
                    style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: T.goldDeep)),
                const Spacer(),
                if (_ageLabel(r).isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: T.danger.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('⏱ ${_ageLabel(r)}',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: T.danger)),
                  ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: S.field,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                      viewers <= 1
                          ? '👁 سائق واحد يشوف'
                          : '👁 $viewers سائقين يشوفو',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: S.muted)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('${pickup?['label'] ?? ''} ← ${dropoff?['label'] ?? ''}',
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: S.text)),
            if (dist.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(dist, style: TextStyle(fontSize: 12.5, color: S.muted)),
            ],
            if (rejected && !taken) ...[
              const SizedBox(height: 8),
              const Text('رفضتها قبل شوية — مازالت مفتوحة، تقدر تديها',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: T.danger)),
            ],
            const SizedBox(height: 12),
            if (taken)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  color: S.field,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text('سبقك إليها سائق آخر',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: S.muted)),
              )
            else
              Container(
                decoration: BoxDecoration(
                  gradient: T.goldGradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed:
                      _busyId == null ? () => _claim(id) : null,
                  child: Text(
                    _busyId == id ? '...' : 'قبول الرحلة',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: T.ink),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
