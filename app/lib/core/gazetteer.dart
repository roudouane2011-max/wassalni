import 'dart:convert';

import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'landmarks.dart';

/// Local gazetteer: the El Menia place list behind destination search
/// (server table gazetteer_places, migration 013). Fetched whole from
/// GET /gazetteer and cached on-device; the built-in kLandmarks remain
/// the fallback when nothing was ever fetched. Search filters locally,
/// so it works offline and needs no billed Places API.
class Gazetteer {
  static List<Landmark> _places = kLandmarks;
  static bool _loaded = false;

  static List<Landmark> get places => _places;

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString('gazetteer_v1');
      if (cached != null) {
        final list = _decode(cached);
        if (list.isNotEmpty) _places = list;
      }
      final r = await api.request('GET', '/gazetteer');
      final raw = (r['places'] as List?) ?? [];
      final list = _decodeList(raw);
      if (list.isNotEmpty) {
        _places = list;
        await prefs.setString('gazetteer_v1', jsonEncode(raw));
      }
    } catch (_) {
      // Offline / API down: keep whatever we have (cache or built-ins).
    }
  }

  static List<Landmark> _decode(String s) {
    try {
      return _decodeList(jsonDecode(s) as List);
    } catch (_) {
      return const [];
    }
  }

  static List<Landmark> _decodeList(List raw) => raw
      .map((p) => Landmark(
            (p['nameAr'] ?? '').toString(),
            LatLng((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble()),
            (p['category'] ?? '').toString(),
          ))
      .where((lm) => lm.name.isNotEmpty)
      .toList();
}

/// Arabic-insensitive matching for place search: unify alef forms,
/// teh marbuta/heh, alef maksura/yeh; strip diacritics and tatweel -
/// so «اولاد فرج» finds «أولاد فرج» and «المستشفي» finds «المستشفى».
String normalizeAr(String s) {
  var out = s.trim();
  out = out.replaceAll(RegExp('[ً-ٰٟ]'), '');
  out = out.replaceAll('ـ', '');
  out = out.replaceAll(RegExp('[إأآ]'), 'ا');
  out = out.replaceAll('ة', 'ه');
  out = out.replaceAll('ى', 'ي');
  return out.toLowerCase();
}

bool placeMatches(String name, String query) =>
    normalizeAr(name).contains(normalizeAr(query));
