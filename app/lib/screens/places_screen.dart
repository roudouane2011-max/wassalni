import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/landmarks.dart';
import '../core/gazetteer.dart';
import '../core/extras_api.dart';

/// Saved places: list, add (label + a landmark's coordinates), delete.
/// Saved places join the pickup/dropoff chips on the passenger home.
class PlacesScreen extends StatefulWidget {
  const PlacesScreen({super.key});

  @override
  State<PlacesScreen> createState() => _PlacesScreenState();
}

class _PlacesScreenState extends State<PlacesScreen> {
  List<dynamic> _places = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final _label = TextEditingController();
  Landmark _base = kLandmarks[0];

  @override
  void initState() {
    super.initState();
    Gazetteer.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await getPlaces();
      if (mounted) {
        setState(() {
          _places = p;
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

  Future<void> _add() async {
    if (_label.text.trim().isEmpty) {
      setState(() => _error = 'اكتب اسم المكان');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await createPlace(
        label: _label.text.trim(),
        lat: _base.point.latitude,
        lng: _base.point.longitude,
        addressLabel: _base.name,
      );
      _label.clear();
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(int id) async {
    setState(() => _busy = true);
    try {
      await deletePlace(id);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'أماكني المحفوظة'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        children: [
          if (_error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: T.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: T.danger.withValues(alpha: 0.45)),
              ),
              child: Text(_error!,
                  style: const TextStyle(color: T.danger, fontSize: 13.5, fontWeight: FontWeight.w700)),
            ),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: glassCardDeco(radius: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                 Text('زيد مكان',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: S.text)),
                const SizedBox(height: 12),
                TextField(
                  controller: _label,
                  decoration: InputDecoration(
                    labelText: 'اسم المكان (مثال: الدار، الخدمة)',
                    filled: true,
                    fillColor: S.bg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                 Text('الموقع (اختر أقرب معلم)',
                    style: TextStyle(fontSize: 13, color: S.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: Gazetteer.places.map((lm) {
                    return ChoiceChip(
                      label: Text(lm.name),
                      selected: lm.name == _base.name,
                      selectedColor: T.gold,
                      onSelected: (_) => setState(() => _base = lm),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Container(
                  decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(14)),
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _busy ? null : _add,
                    child:  Text('حفظ المكان',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: S.text)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (_loading)
            const Center(child: CircularProgressIndicator(color: T.goldDeep))
          else if (_places.isEmpty)
             Text('لا أماكن محفوظة بعد', style: TextStyle(color: S.muted, fontSize: 14))
          else
            ..._places.map((raw) {
              final p = (raw as Map).cast<String, dynamic>();
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: glassCardDeco(radius: 18),
                child: Row(
                  children: [
                    Image.asset('assets/images/icon-pin.png', width: 30, height: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p['label']?.toString() ?? '',
                              style:  TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: S.text)),
                          if (p['addressLabel'] != null)
                            Text(p['addressLabel'].toString(),
                                style:  TextStyle(fontSize: 12.5, color: S.muted)),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _busy ? null : () => _delete(p['id'] as int),
                      icon: const Icon(Icons.delete_outline, color: T.danger, size: 21),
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
