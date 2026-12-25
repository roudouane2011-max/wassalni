import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/landmarks.dart';
import '../core/gazetteer.dart';

/// City directory (engagement plan idea 2, 2026-11-26): browse the
/// whole El Menia gazetteer by category instead of only searching it
/// when a ride is needed. Data is the same local Gazetteer cache the
/// destination search uses - no new server work, works offline.
///
/// In pick mode (opened from the passenger menu) tapping a place
/// offers «روّحني لهنا», which pops the Landmark back so the caller
/// can set it as the ride destination. In browse mode (driver menu)
/// the sheet is informational only.
class DirectoryScreen extends StatefulWidget {
  final bool pickMode;
  const DirectoryScreen({super.key, this.pickMode = false});

  @override
  State<DirectoryScreen> createState() => _DirectoryScreenState();
}

/// Display order + icon per gazetteer category. Categories not listed
/// here still appear (after the known ones, with a generic pin).
const _kCatOrder = <String>[
  'مسجد', 'مدرسة', 'صحة', 'صيدلية', 'إدارة', 'بريد', 'بنك', 'نقل',
  'سوق', 'متجر', 'مطعم', 'مقهى', 'فندق', 'محطة وقود', 'ترفيه',
  'مسبح', 'كنيسة', 'حي',
];

IconData _catIcon(String cat) {
  switch (cat) {
    case 'مسجد':
      return Icons.mosque;
    case 'مدرسة':
      return Icons.school;
    case 'صحة':
      return Icons.local_hospital;
    case 'صيدلية':
      return Icons.local_pharmacy;
    case 'إدارة':
      return Icons.business;
    case 'بريد':
      return Icons.local_post_office;
    case 'بنك':
      return Icons.account_balance;
    case 'نقل':
      return Icons.directions_bus;
    case 'سوق':
    case 'متجر':
      return Icons.storefront;
    case 'مطعم':
      return Icons.restaurant;
    case 'مقهى':
      return Icons.local_cafe;
    case 'فندق':
      return Icons.hotel;
    case 'محطة وقود':
      return Icons.local_gas_station;
    case 'ترفيه':
      return Icons.park;
    case 'مسبح':
      return Icons.pool;
    case 'كنيسة':
      return Icons.church;
    case 'حي':
      return Icons.location_city;
    default:
      return Icons.place;
  }
}

class _DirectoryScreenState extends State<DirectoryScreen> {
  final _search = TextEditingController();
  String _query = '';
  String? _cat; // null = الكل

  @override
  void initState() {
    super.initState();
    Gazetteer.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<String> _categories(List<Landmark> all) {
    final present = <String>{for (final p in all) p.category}
      ..remove('');
    final ordered = <String>[
      for (final c in _kCatOrder)
        if (present.contains(c)) c,
      ...(present.where((c) => !_kCatOrder.contains(c)).toList()..sort()),
    ];
    return ordered;
  }

  void _openPlace(Landmark lm) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: S.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(_catIcon(lm.category), color: T.goldDeep, size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(lm.name,
                      style: TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                ),
              ],
            ),
            if (lm.category.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(lm.category,
                  style: TextStyle(fontSize: 13, color: S.muted)),
            ],
            if (widget.pickMode) ...[
              const SizedBox(height: 18),
              Container(
                decoration: BoxDecoration(
                    gradient: T.goldGradient,
                    borderRadius: BorderRadius.circular(14)),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context).pop(lm);
                  },
                  child: Text('روّحني لهنا',
                      style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = Gazetteer.places;
    final cats = _categories(all);
    final filtered = all.where((p) {
      if (_cat != null && p.category != _cat) return false;
      if (_query.isNotEmpty && !placeMatches(p.name, _query)) return false;
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'دليل المنيعة'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: TextField(
              controller: _search,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'حوّس على مكان…',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: S.card,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: ChoiceChip(
                    label: Text('الكل (${all.length})'),
                    selected: _cat == null,
                    selectedColor: T.gold,
                    onSelected: (_) => setState(() => _cat = null),
                  ),
                ),
                for (final c in cats)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      avatar: Icon(_catIcon(c), size: 16),
                      label: Text(
                          '$c (${all.where((p) => p.category == c).length})'),
                      selected: _cat == c,
                      selectedColor: T.gold,
                      onSelected: (_) => setState(() => _cat = c),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text('لا أماكن مطابقة',
                        style: TextStyle(color: S.muted, fontSize: 14)))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 26),
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final p = filtered[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 9),
                        decoration: glassCardDeco(radius: 16),
                        child: ListTile(
                          leading: Icon(_catIcon(p.category),
                              color: T.goldDeep, size: 24),
                          title: Text(p.name,
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: S.text)),
                          subtitle: p.category.isEmpty
                              ? null
                              : Text(p.category,
                                  style: TextStyle(
                                      fontSize: 12, color: S.muted)),
                          trailing: widget.pickMode
                              ? const Icon(Icons.directions_car,
                                  color: T.goldDeep, size: 20)
                              : null,
                          onTap: () => _openPlace(p),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
