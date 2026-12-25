import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ride_api.dart' show formatDzd;
import '../core/intercity_api.dart';

/// Intercity: pick a route, pick a trip, pick a seat, book it.
/// Plus "my bookings" with cancel. Prices come from the route (server).
class IntercityScreen extends StatefulWidget {
  const IntercityScreen({super.key});

  @override
  State<IntercityScreen> createState() => _IntercityScreenState();
}

class _IntercityScreenState extends State<IntercityScreen> {
  List<dynamic> _routes = [];
  List<dynamic> _myBookings = [];
  Map<String, dynamic>? _route;
  List<dynamic> _trips = [];
  Map<String, dynamic>? _trip;
  List<int> _taken = [];
  int? _seat;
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
      final routes = await getIntercityRoutes();
      final mine = await getMyIntercityBookings();
      if (!mounted) return;
      setState(() {
        _routes = routes;
        _myBookings = mine;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _loading = false;
      });
    }
  }

  Future<void> _pickRoute(Map<String, dynamic> route) async {
    setState(() {
      _route = route;
      _trip = null;
      _seat = null;
      _loading = true;
    });
    try {
      final trips = await getIntercityTrips(route['id'] as int);
      if (!mounted) return;
      setState(() {
        _trips = trips;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _loading = false;
      });
    }
  }

  Future<void> _pickTrip(Map<String, dynamic> trip) async {
    setState(() => _loading = true);
    try {
      final detail = await getIntercityTrip(trip['id'] as int);
      if (!mounted) return;
      setState(() {
        _trip = detail;
        _taken = ((detail['takenSeats'] as List?) ?? []).cast<int>();
        _seat = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _loading = false;
      });
    }
  }

  Future<void> _book() async {
    if (_trip == null || _seat == null) return;
    setState(() => _busy = true);
    try {
      await bookIntercitySeat(_trip!['id'] as int, _seat!);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تحجز المقعد $_seat — الدفع عند المكتب ولا بريدي موب')),
      );
      setState(() {
        _trip = null;
        _route = null;
        _seat = null;
      });
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.messageAr)));
      if (_trip != null) _pickTrip(_trip!);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelBooking(int id) async {
    try {
      await cancelIntercityBooking(id);
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.messageAr)));
    }
  }

  String _when(String? iso) {
    if (iso == null) return '';
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} · ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'بين المدن'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_error!,
                        style: const TextStyle(color: T.danger)),
                  ),
                if (_route == null) ...[
                   Text('اختر الخط',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                  const SizedBox(height: 10),
                  ..._routes.map((r) => Card(
                        color: S.cardGlass,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18)),
                        child: ListTile(
                          leading: Image.asset('assets/images/van-hero-gold.png',
                              width: 54, height: 40),
                          title: Text('${r['origin']} ← ${r['destination']}',
                              style:  TextStyle(
                                  fontWeight: FontWeight.w800, color: S.text)),
                          subtitle: Text(
                              'المقعد بـ${formatDzd((r['priceCentimes'] as num).toInt())}'),
                          onTap: () =>
                              _pickRoute(r as Map<String, dynamic>),
                        ),
                      )),
                  if (_myBookings.isNotEmpty) ...[
                    const SizedBox(height: 18),
                     Text('حجوزاتي',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                    const SizedBox(height: 8),
                    ..._myBookings.map((b) => Card(
                          color: S.cardGlass,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18)),
                          child: ListTile(
                            title: Text(
                                '${b['origin']} ← ${b['destination']} · مقعد ${b['seatNo']}',
                                style:  TextStyle(
                                    fontWeight: FontWeight.w700, color: S.text)),
                            subtitle: Text(
                                '${_when(b['departsAt'])} · ${formatDzd((b['priceCentimes'] as num).toInt())} · ${b['status'] == 'booked' ? 'محجوز' : 'ملغي'}'),
                            trailing: b['status'] == 'booked'
                                ? TextButton(
                                    onPressed: () =>
                                        _cancelBooking(b['id'] as int),
                                    child: const Text('إلغاء',
                                        style: TextStyle(color: T.danger)),
                                  )
                                : null,
                          ),
                        )),
                  ],
                ] else if (_trip == null) ...[
                  TextButton.icon(
                    onPressed: () => setState(() => _route = null),
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: const Text('رجوع للخطوط'),
                  ),
                  Text('${_route!['origin']} ← ${_route!['destination']}',
                      style:  TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                  const SizedBox(height: 10),
                  if (_trips.isEmpty)
                     Text('ما كاش رحلات مبرمجة حالياً على هذا الخط',
                        style: TextStyle(color: S.muted)),
                  ..._trips.map((t) => Card(
                        color: S.cardGlass,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18)),
                        child: ListTile(
                          leading: const Icon(Icons.directions_bus,
                              color: T.goldDeep),
                          title: Text(_when(t['departsAt'] as String?),
                              style:  TextStyle(
                                  fontWeight: FontWeight.w800, color: S.text)),
                          subtitle: Text(
                              'مقاعد حرة: ${t['seatsFree']} من ${t['seatsTotal']}'),
                          trailing: Text(
                              formatDzd((t['priceCentimes'] as num).toInt()),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, color: T.goldDeep)),
                          onTap: () => _pickTrip(t as Map<String, dynamic>),
                        ),
                      )),
                ] else ...[
                  TextButton.icon(
                    onPressed: () => setState(() => _trip = null),
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: const Text('رجوع للرحلات'),
                  ),
                  Text('اختر مقعدك — ${_when(_trip!['departsAt'] as String?)}',
                      style:  TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                  const SizedBox(height: 12),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1.15,
                    ),
                    itemCount: (_trip!['seatsTotal'] as num).toInt(),
                    itemBuilder: (context, i) {
                      final seat = i + 1;
                      final taken = _taken.contains(seat);
                      final chosen = _seat == seat;
                      return InkWell(
                        onTap: taken
                            ? null
                            : () => setState(() => _seat = seat),
                        child: Container(
                          decoration: BoxDecoration(
                            color: taken
                                ? S.bg
                                : chosen
                                    ? T.gold
                                    : S.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: chosen ? T.goldDeep : S.bg),
                          ),
                          child: Center(
                            child: Text('$seat',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: taken
                                        ? S.muted
                                        : T.ink)),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                   Text('الرمادي = محجوز · الذهبي = مقعدك',
                      style: TextStyle(fontSize: 12.5, color: S.muted)),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: S.hero,
                      foregroundColor: T.gold,
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: (_seat == null || _busy) ? null : _book,
                    child: Text(
                        _seat == null
                            ? 'اختر مقعداً أولاً'
                            : 'أكّد حجز المقعد $_seat — ${formatDzd((_trip!['priceCentimes'] as num).toInt())}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ],
            ),
    );
  }
}
