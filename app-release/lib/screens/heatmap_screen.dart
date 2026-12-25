import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/driverx_api.dart';
import '../core/map_icons.dart';

/// Demand heat map (model set 5): pickup density of the last 7 days.
/// Google Maps since the 2026-11-18 provider switch.
class HeatmapScreen extends StatefulWidget {
  const HeatmapScreen({super.key});

  @override
  State<HeatmapScreen> createState() => _HeatmapScreenState();
}

class _HeatmapScreenState extends State<HeatmapScreen> {
  List<dynamic> _cells = [];
  bool _loading = true;
  String? _error;
  String? _warmStyle;
  final Map<String, gmaps.BitmapDescriptor> _badges = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _warmStyle =
          await rootBundle.loadString('assets/map_styles/warm.json');
      final cells = await getHeatmap();
      for (final c in cells) {
        final n = '${(c as Map)['rides']}';
        _badges[n] ??= await countBadgeIcon(n);
      }
      if (!mounted) return;
      setState(() {
        _cells = cells;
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

  @override
  Widget build(BuildContext context) {
    final maxRides = _cells.fold<int>(
        1, (m, c) => ((c['rides'] as num?)?.toInt() ?? 0) > m
            ? (c['rides'] as num).toInt()
            : m);
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'خريطة الطلب'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _error != null
              ? Center(
                  child: Text(_error!, style: const TextStyle(color: T.danger)))
              : Column(
                  children: [
                    Expanded(
                      child: gmaps.GoogleMap(
                        initialCameraPosition: const gmaps.CameraPosition(
                          target: gmaps.LatLng(30.5755, 2.8833),
                          zoom: 13,
                        ),
                        style: _warmStyle,
                        myLocationEnabled: false,
                        myLocationButtonEnabled: false,
                        zoomControlsEnabled: false,
                        mapToolbarEnabled: false,
                        compassEnabled: false,
                        circles: {
                          for (final c in _cells)
                            gmaps.Circle(
                              circleId: gmaps.CircleId(
                                  'cell-${c['lat']}-${c['lng']}'),
                              center: gmaps.LatLng(
                                  (c['lat'] as num).toDouble(),
                                  (c['lng'] as num).toDouble()),
                              radius: 300 +
                                  700 *
                                      (((c['rides'] as num?)?.toInt() ?? 0) /
                                          maxRides),
                              fillColor: T.gold.withValues(alpha: 0.35),
                              strokeColor: T.goldDeep,
                              strokeWidth: 2,
                            ),
                        },
                        markers: {
                          for (final c in _cells)
                            if (_badges['${c['rides']}'] != null)
                              gmaps.Marker(
                                markerId: gmaps.MarkerId(
                                    'n-${c['lat']}-${c['lng']}'),
                                position: gmaps.LatLng(
                                    (c['lat'] as num).toDouble(),
                                    (c['lng'] as num).toDouble()),
                                icon: _badges['${c['rides']}']!,
                                anchor: const Offset(0.5, 0.5),
                              ),
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        _cells.isEmpty
                            ? 'ما كاش طلبات مسجلة في آخر 7 أيام بعد'
                            : 'الدوائر = مناطق الطلب في آخر 7 أيام — الرقم = عدد الطلبات',
                        style:  TextStyle(color: S.muted, fontSize: 13),
                      ),
                    ),
                  ],
                ),
    );
  }
}
