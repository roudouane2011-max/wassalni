import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/booking_api.dart';
import '../core/ride_api.dart';
import '../core/route_math.dart';

/// Driver booking board (owner rework, 2026-11-20): every open
/// advance booking is visible to all drivers, online or not; the
/// first to accept claims it and it leaves the board - the
/// instant-ride pattern. Below: the bookings I already claimed.
class DriverBookingsScreen extends StatefulWidget {
  const DriverBookingsScreen({super.key});

  @override
  State<DriverBookingsScreen> createState() => _DriverBookingsScreenState();
}

class _DriverBookingsScreenState extends State<DriverBookingsScreen> {
  List<dynamic> _board = [];
  List<dynamic> _mine = [];
  bool _loading = true;
  int? _busyId;
  String? _error;
  LatLng? _myPos;

  @override
  void initState() {
    super.initState();
    _load();
    _fetchPos();
  }

  /// Best-effort current position for the "pickup is X km from you"
  /// line (detail pack, owner 2026-11-30). Only when the permission
  /// is already granted - this screen never prompts for it.
  Future<void> _fetchPos() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) return;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (mounted) setState(() => _myPos = LatLng(p.latitude, p.longitude));
    } catch (_) {}
  }

  Future<void> _call(String phone) async {
    try {
      await launchUrl(Uri.parse('tel:$phone'),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _load() async {
    try {
      final board = await getDriverBookings();
      final mine = await getMyClaimedBookings();
      if (mounted) {
        setState(() {
          _board = board;
          _mine = mine;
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

  Future<void> _accept(int id) async {
    setState(() => _busyId = id);
    try {
      await acceptBooking(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ولّى الحجز ليك — يوصلك تنبيه كي يقرب وقتو')),
      );
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.messageAr)),
        );
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  String _fmtWhen(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    final now = DateTime.now();
    final dd = DateTime(d.year, d.month, d.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    final dayPart =
        dd == 0 ? 'اليوم' : (dd == 1 ? 'غداً' : '${two(d.day)}/${two(d.month)}');
    return '$dayPart — ${two(d.hour)}:${two(d.minute)}';
  }

  /// Relative phrasing: «بعد ساعتين و20 دقيقة» - empty when the time
  /// is well past.
  String _relWhen(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '';
    final diff = d.difference(DateTime.now());
    if (diff.inMinutes <= -15) return '';
    if (diff.inMinutes < 15) return 'حان وقتو تقريباً';
    final days = diff.inDays;
    final h = diff.inHours % 24;
    final m = diff.inMinutes % 60;
    final parts = <String>[];
    if (days > 0) parts.add(days == 1 ? 'يوم' : (days == 2 ? 'يومين' : '$days أيام'));
    if (h > 0) parts.add(h == 1 ? 'ساعة' : (h == 2 ? 'ساعتين' : '$h ساعة'));
    if (days == 0 && h == 0) {
      parts.add('$m دقيقة');
    } else if (days == 0 && m >= 15) {
      parts.add('$m دقيقة');
    }
    return 'بعد ${parts.join(' و')}';
  }

  String _fmtKm(double km) =>
      km < 10 ? km.toStringAsFixed(1) : km.round().toString();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'الحجوزات المسبقة', actions: [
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
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(_error!,
                          style: const TextStyle(color: T.danger, fontSize: 13.5)),
                    ),
                  Text('حجوزاتي المقبولة',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                  const SizedBox(height: 8),
                  if (_mine.isEmpty)
                    Text('ما قبلت حتى حجز بعد',
                        style: TextStyle(color: S.muted, fontSize: 13.5))
                  else
                    ..._mine.map((b) => _tile(b, mine: true)),
                  const SizedBox(height: 20),
                  Text('لوحة الحجوزات',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                  const SizedBox(height: 4),
                  Text('أول سائق يقبل الحجز ياخذو — ويختفي عند الباقي',
                      style: TextStyle(color: S.muted, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  if (_board.isEmpty)
                    Text('لا حجوزات مفتوحة دركا',
                        style: TextStyle(color: S.muted, fontSize: 13.5))
                  else
                    ..._board.map((b) => _tile(b, mine: false)),
                ],
              ),
            ),
    );
  }

  Widget _tile(dynamic raw, {required bool mine}) {
    final b = (raw as Map).cast<String, dynamic>();
    final id = b['id'] as int;
    // Detail pack (owner, 2026-11-30): trip estimate from the booking
    // coordinates (straight line x 1.25, ~30 km/h - the same fallback
    // math the fare quote uses), plus how far the pickup is from the
    // driver's current position on the open board.
    final pu = (b['pickup'] as Map?)?.cast<String, dynamic>();
    final dp = (b['dropoff'] as Map?)?.cast<String, dynamic>();
    String? tripLine;
    String? pickupLine;
    if (pu != null && dp != null) {
      final pPt = LatLng((pu['lat'] as num).toDouble(), (pu['lng'] as num).toDouble());
      final dPt = LatLng((dp['lat'] as num).toDouble(), (dp['lng'] as num).toDouble());
      final tripM = haversineM(pPt, dPt) * 1.25;
      tripLine = 'الرحلة ≈ ${_fmtKm(tripM / 1000)} كم • ≈ ${(tripM / 500).round()} دقيقة';
      if (!mine && _myPos != null) {
        final awayM = haversineM(_myPos!, pPt) * 1.25;
        pickupLine = 'الانطلاق على بعد ≈ ${_fmtKm(awayM / 1000)} كم منك';
      }
    }
    final rel = _relWhen(b['scheduledFor']?.toString());
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: glassCardDeco(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.event, size: 18, color: T.goldDeep),
              const SizedBox(width: 7),
              Text(_fmtWhen(b['scheduledFor']?.toString()),
                  style: TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w800, color: S.text)),
              const Spacer(),
              if (b['priceCentimes'] != null)
                Text(formatDzd((b['priceCentimes'] as num).toInt()),
                    style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: T.goldDeep)),
            ],
          ),
          if (rel.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(rel,
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w700, color: T.goldDeep)),
          ],
          const SizedBox(height: 8),
          Text('من: ${b['pickup']['label']}', style: TextStyle(fontSize: 13.5, color: S.text)),
          const SizedBox(height: 3),
          Text('إلى: ${b['dropoff']['label']}', style: TextStyle(fontSize: 13.5, color: S.text)),
          if (tripLine != null) ...[
            const SizedBox(height: 3),
            Text(tripLine, style: TextStyle(fontSize: 13, color: S.muted)),
          ],
          if (pickupLine != null) ...[
            const SizedBox(height: 3),
            Text(pickupLine,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700, color: T.goldDeep)),
          ],
          if (b['passengerName'] != null) ...[
            const SizedBox(height: 3),
            Text('الزبون: ${b['passengerName']}',
                style: TextStyle(fontSize: 13, color: S.muted)),
          ],
          if (mine && (b['passengerPhone']?.toString() ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text('هاتف الزبون: ${b['passengerPhone']}',
                      style: TextStyle(fontSize: 13, color: S.muted)),
                ),
                IconButton(
                  onPressed: () => _call(b['passengerPhone'].toString()),
                  icon: const Icon(Icons.call, color: T.emeraldDeep),
                  tooltip: 'اتصال بالزبون',
                ),
              ],
            ),
          ],
          if (!mine) ...[
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                gradient: T.goldGradient,
                borderRadius: BorderRadius.circular(14),
              ),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _busyId == null ? () => _accept(id) : null,
                child: Text(
                  _busyId == id ? '...' : 'قبول الحجز',
                  style: TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w800, color: T.ink),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
