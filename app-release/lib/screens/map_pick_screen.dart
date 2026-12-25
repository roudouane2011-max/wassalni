import '../widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:latlong2/latlong.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';

/// Full-screen map point picker: drag the map under the fixed pin,
/// confirm, and the centre point comes back. Used by the advance
/// booking form (من / إلى) - the customer can place both endpoints
/// on the map himself (owner, 2026-11-20).
class MapPickScreen extends StatefulWidget {
  final LatLng initial;
  final String title;
  const MapPickScreen({super.key, required this.initial, required this.title});

  @override
  State<MapPickScreen> createState() => _MapPickScreenState();
}

class _MapPickScreenState extends State<MapPickScreen> {
  late LatLng _target = widget.initial;
  String? _warmStyle;
  String? _nightStyle;

  @override
  void initState() {
    super.initState();
    rootBundle.loadString('assets/map_styles/warm.json').then((s) {
      if (mounted) setState(() => _warmStyle = s);
    }).catchError((_) {});
    rootBundle.loadString('assets/map_styles/night.json').then((s) {
      if (mounted) setState(() => _nightStyle = s);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: glassBar(context, widget.title),
      body: Stack(
        children: [
          gmaps.GoogleMap(
            initialCameraPosition: gmaps.CameraPosition(
              target: gmaps.LatLng(widget.initial.latitude, widget.initial.longitude),
              zoom: 15.5,
            ),
            style: S.dark ? _nightStyle : _warmStyle,
            onCameraMove: (pos) =>
                _target = LatLng(pos.target.latitude, pos.target.longitude),
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
          ),
          const Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: 40),
              child: Icon(Icons.place, size: 46, color: T.goldDeep),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 24,
            child: Container(
              decoration: BoxDecoration(
                gradient: T.goldGradient,
                borderRadius: BorderRadius.circular(16),
              ),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () => Navigator.of(context).pop(_target),
                child: Text('تأكيد هذا المكان',
                    style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: T.ink)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
