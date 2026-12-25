import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/driver_api.dart';
import '../core/driverx_api.dart';
import '../core/landmarks.dart';
import '../core/gazetteer.dart';

/// «وجهتي» page (moved out of the driver home into the ☰ menu, owner
/// 2026-11-18): while a destination is set, the driver only receives
/// offers whose dropoff heads his way (3.5 km server-side filter).
class DriverDestScreen extends StatefulWidget {
  const DriverDestScreen({super.key});

  @override
  State<DriverDestScreen> createState() => _DriverDestScreenState();
}

class _DriverDestScreenState extends State<DriverDestScreen> {
  Map<String, dynamic>? _destination;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    Gazetteer.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final st = await getDriverStatus();
      if (!mounted) return;
      setState(() =>
          _destination = (st['destination'] as Map?)?.cast<String, dynamic>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _set(Landmark lm) async {
    try {
      await setDestination(lm.name, lm.point.latitude, lm.point.longitude);
      if (!mounted) return;
      setState(() => _destination = {
            'label': lm.name,
            'lat': lm.point.latitude,
            'lng': lm.point.longitude,
          });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  Future<void> _clear() async {
    try {
      await clearDestination();
      if (mounted) setState(() => _destination = null);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dest = _destination;
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'وجهتي'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
              children: [
                if (dest != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _clear,
                        icon: const Icon(Icons.close, size: 18),
                        label: const Text('مسح الوجهة',
                            style: TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w800)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: T.danger,
                          side: const BorderSide(color: T.danger),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_error!,
                        style: const TextStyle(
                            color: T.danger, fontWeight: FontWeight.w700)),
                  ),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: glassCardDeco(radius: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dest == null
                            ? 'كي تفعّل وجهتي توصلك غير العروض اللي رايحة في اتجاهك'
                            : 'مفعّلة نحو: ${dest['label'] ?? ''}',
                        style:
                             TextStyle(fontSize: 13.5, color: S.muted),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final lm in Gazetteer.places)
                            ChoiceChip(
                              label: Text(lm.name,
                                  style: const TextStyle(fontSize: 12.5)),
                              selected: dest != null && dest['label'] == lm.name,
                              selectedColor: T.gold,
                              onSelected: (sel) => sel ? _set(lm) : _clear(),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
