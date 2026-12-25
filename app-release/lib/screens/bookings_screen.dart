import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/glass.dart';
import 'package:latlong2/latlong.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/landmarks.dart';
import '../core/gazetteer.dart';
import '../core/ride_api.dart';
import '../core/booking_api.dart';
import '../core/route_math.dart';
import 'map_pick_screen.dart';

/// Human name for an arbitrary map point: the nearest verified
/// gazetteer place (the place itself when very close, «بجانب X»
/// otherwise); the server re-resolves generic labels at creation.
String nameForPoint(LatLng pt) {
  Landmark? best;
  var bestD = 150.0;
  for (final g in Gazetteer.places) {
    final dist = haversineM(pt, g.point);
    if (dist < bestD) {
      bestD = dist;
      best = g;
    }
  }
  if (best == null) return 'نقطة على الخريطة';
  return bestD <= 40 ? best.name : 'بجانب ${best.name}';
}

/// Scheduled bookings: pick route + date/time, list mine, cancel.
class BookingsScreen extends StatefulWidget {
  const BookingsScreen({super.key});

  @override
  State<BookingsScreen> createState() => _BookingsScreenState();
}

class _BookingsScreenState extends State<BookingsScreen> {
  // Two fields only (owner, 2026-11-20): من / إلى, each picked by
  // search or by dropping a pin on the map.
  Landmark? _pickup;
  Landmark? _dropoff;
  DateTime _when = DateTime.now().add(const Duration(hours: 2));
  List<dynamic> _bookings = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;
  int? _estimateCentimes;

  @override
  void initState() {
    super.initState();
    Gazetteer.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    _load();
    _estimate();
  }

  Future<void> _load() async {
    try {
      final b = await getBookings();
      if (mounted) {
        setState(() {
          _bookings = b;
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

  Future<void> _estimate() async {
    final p = _pickup, d = _dropoff;
    if (p == null || d == null) {
      if (mounted) setState(() => _estimateCentimes = null);
      return;
    }
    final route = await fetchRoute(p.point, d.point);
    if (mounted) setState(() => _estimateCentimes = quoteCentimes(route.distanceM));
  }

  Future<void> _pickPlace(bool isPickup) async {
    final current = isPickup ? _pickup : _dropoff;
    final picked = await showModalBottomSheet<Landmark>(
      context: context,
      isScrollControlled: true,
      backgroundColor: S.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _PlacePickerSheet(
        title: isPickup ? 'نقطة الانطلاق' : 'الوجهة',
        initial: current?.point ?? kElMeniaCenter,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isPickup) {
        _pickup = picked;
      } else {
        _dropoff = picked;
      }
    });
    _estimate();
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _when,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 60)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (time == null) return;
    setState(() {
      _when = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _create() async {
    if (_pickup == null || _dropoff == null) {
      setState(() => _error = 'اختر نقطة الانطلاق والوجهة أولاً');
      return;
    }
    if (_when.isBefore(DateTime.now())) {
      setState(() => _error = 'الوقت هذا فات — اختر وقت في المستقبل');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await createBooking(
        pickupLabel: _pickup!.name,
        pickupLat: _pickup!.point.latitude,
        pickupLng: _pickup!.point.longitude,
        dropoffLabel: _dropoff!.name,
        dropoffLat: _dropoff!.point.latitude,
        dropoffLng: _dropoff!.point.longitude,
        scheduledFor: _when,
      );
      if (!mounted) return;
      setState(() => _notice = 'تحجز — حجزك ظاهر لكل السائقين، وأول سائق يقبلو يولي سائقك');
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
      await cancelBooking(id);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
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

  /// Relative phrasing: «بعد ساعتين و20 دقيقة» - empty when past.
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

  Future<void> _call(String phone) async {
    try {
      await launchUrl(Uri.parse('tel:$phone'),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'confirmed':
        return 'ينتظر سائق';
      case 'claimed':
        return 'قبلها سائق';
      case 'assigned':
        return 'تبعث لسائق';
      case 'completed':
        return 'اكتمل';
      case 'cancelled':
        return 'ملغي';
      default:
        return s;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'الحجز المسبق'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        children: [
          if (_error != null) _banner(_error!, T.danger),
          if (_notice != null) _banner(_notice!, T.emeraldDeep),
          _formCard(),
          const SizedBox(height: 18),
           Text('حجوزاتي',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: S.text)),
          const SizedBox(height: 10),
          if (_loading)
            const Center(child: CircularProgressIndicator(color: T.goldDeep))
          else if (_bookings.isEmpty)
             Text('لا حجوزات بعد', style: TextStyle(color: S.muted, fontSize: 14))
          else
            ..._bookings.map(_bookingTile),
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

  Widget _placeField({
    required String tag,
    required String hint,
    required IconData icon,
    required Landmark? value,
    required VoidCallback onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tag,
            style: TextStyle(fontSize: 13, color: S.muted, fontWeight: FontWeight.w700)),
        const SizedBox(height: 7),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: S.field,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(icon, size: 20, color: T.goldDeep),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    value?.name ?? hint,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: value == null ? FontWeight.w500 : FontWeight.w700,
                      color: value == null ? S.muted : S.text,
                    ),
                  ),
                ),
                Icon(Icons.keyboard_arrow_down, size: 20, color: S.muted),
              ],
            ),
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
          _placeField(
            tag: 'من',
            hint: 'اختر نقطة الانطلاق…',
            icon: Icons.trip_origin,
            value: _pickup,
            onTap: () => _pickPlace(true),
          ),
          const SizedBox(height: 14),
          _placeField(
            tag: 'إلى',
            hint: 'اختر الوجهة…',
            icon: Icons.place,
            value: _dropoff,
            onTap: () => _pickPlace(false),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: T.goldDeep,
              side: const BorderSide(color: T.goldDeep),
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _pickDateTime,
            icon: const Icon(Icons.schedule, color: T.goldDeep, size: 20),
            label: Text(_fmtWhen(_when.toIso8601String()),
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
          ),
          if (_estimateCentimes != null) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                 Text('السعر التقديري', style: TextStyle(fontSize: 13.5, color: S.muted)),
                Text(formatDzd(_estimateCentimes!),
                    style:  TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: S.text)),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(16)),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: _busy ? null : _create,
              child:  Text('أكد الحجز',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bookingTile(dynamic raw) {
    final b = (raw as Map).cast<String, dynamic>();
    final status = b['status']?.toString() ?? '';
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
                  style:  TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: S.text)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: status == 'cancelled' ? T.danger.withValues(alpha: 0.12) : T.gold.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(_statusLabel(status),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: status == 'cancelled' ? T.danger : T.goldDeep)),
              ),
            ],
          ),
          if ((status == 'confirmed' || status == 'claimed') &&
              _relWhen(b['scheduledFor']?.toString()).isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(_relWhen(b['scheduledFor']?.toString()),
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w700, color: T.goldDeep)),
          ],
          const SizedBox(height: 8),
          Text('من: ${b['pickup']['label']}', style:  TextStyle(fontSize: 13.5, color: S.text)),
          const SizedBox(height: 3),
          Text('إلى: ${b['dropoff']['label']}', style:  TextStyle(fontSize: 13.5, color: S.text)),
          // Detail pack (owner, 2026-11-30): the full driver card once
          // the booking is claimed - car, plate, rating, call button.
          if (status == 'claimed' && b['claimedDriver'] != null) ...[
            const SizedBox(height: 6),
            Builder(builder: (context) {
              final drv = (b['claimedDriver'] as Map).cast<String, dynamic>();
              final rating = (drv['rating'] as Map?)?.cast<String, dynamic>();
              final carBits = [
                if ((drv['car']?.toString() ?? '').isNotEmpty) drv['car'].toString(),
                if ((drv['color']?.toString() ?? '').isNotEmpty) drv['color'].toString(),
              ].join(' — ');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('السائق: ${drv['name'] ?? ''}',
                            style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: T.goldDeep)),
                      ),
                      if (rating != null)
                        Text('★ ${(rating['average'] as num).toStringAsFixed(1)} (${rating['count']})',
                            style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: T.goldDeep)),
                    ],
                  ),
                  if (carBits.isNotEmpty ||
                      (drv['plate']?.toString() ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                        'السيارة: $carBits'
                        '${(drv['plate']?.toString() ?? '').isNotEmpty ? ' • ${drv['plate']}' : ''}',
                        style: TextStyle(fontSize: 13, color: S.muted)),
                  ],
                  if ((drv['phone']?.toString() ?? '').isNotEmpty)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () => _call(drv['phone'].toString()),
                        icon: const Icon(Icons.call, size: 16, color: T.emeraldDeep),
                        label: Text('اتصال بالسائق: ${drv['phone']}',
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: T.emeraldDeep)),
                      ),
                    ),
                ],
              );
            }),
          ] else if (status == 'claimed' && b['claimedDriverName'] != null) ...[
            const SizedBox(height: 3),
            Text('السائق: ${b['claimedDriverName']}',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T.goldDeep)),
          ],
          if (b['priceCentimes'] != null) ...[
            const SizedBox(height: 3),
            Text('السعر: ${formatDzd((b['priceCentimes'] as num).toInt())}',
                style: TextStyle(fontSize: 13.5, color: S.muted)),
          ],
          if (status == 'confirmed' || status == 'claimed') ...[
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _busy ? null : () => _cancel(b['id'] as int),
                icon: const Icon(Icons.close, size: 16, color: T.danger),
                label: const Text('إلغاء الحجز',
                    style: TextStyle(color: T.danger, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Place picker for one booking field: search the verified places,
/// or drop a pin on the map (owner, 2026-11-20).
class _PlacePickerSheet extends StatefulWidget {
  final String title;
  final LatLng initial;
  const _PlacePickerSheet({required this.title, required this.initial});

  @override
  State<_PlacePickerSheet> createState() => _PlacePickerSheetState();
}

class _PlacePickerSheetState extends State<_PlacePickerSheet> {
  String _q = '';

  Future<void> _pickOnMap() async {
    final pt = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => MapPickScreen(initial: widget.initial, title: widget.title),
      ),
    );
    if (pt == null || !mounted) return;
    Navigator.of(context).pop(Landmark(nameForPoint(pt), pt));
  }

  @override
  Widget build(BuildContext context) {
    final pool = Gazetteer.places
        .where((lm) => _q.isEmpty || placeMatches(lm.name, _q))
        .toList();
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 18,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: S.text)),
          const SizedBox(height: 12),
          TextField(
            autofocus: true,
            onChanged: (v) => setState(() => _q = v.trim()),
            decoration: InputDecoration(
              hintText: 'ابحث عن مكان…',
              hintStyle: const TextStyle(fontSize: 14.5),
              prefixIcon: const Icon(Icons.search, color: T.goldDeep),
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
          const SizedBox(height: 6),
          ListTile(
            leading: const Icon(Icons.map, color: T.goldDeep),
            title: const Text('اختر على الخريطة',
                style: TextStyle(fontWeight: FontWeight.w700)),
            onTap: _pickOnMap,
          ),
          const Divider(height: 1),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.38,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final lm in pool)
                  ListTile(
                    leading: const Icon(Icons.place, color: T.goldDeep),
                    title: Text(lm.name,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    onTap: () => Navigator.of(context).pop(lm),
                  ),
                if (pool.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text('ما لقينا حتى مكان بهذا الاسم',
                        style: TextStyle(color: T.danger, fontSize: 13.5)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
