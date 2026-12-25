import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_client.dart';
import 'app_info.dart';

/// Force-update gate (owner, 2026-11-21). Returns the store URL when
/// this build is blocked by the server's minimum version code, else
/// null. Enforcement applies ONLY to the production package
/// (com.wassalni.client): dev/trial builds (.dev) are exempt by
/// design, and every failure fails OPEN - a network hiccup must
/// never brick the app.
Future<String?> checkForceUpdate() async {
  try {
    final pkg = await AppInfo.packageName();
    if (pkg != 'com.wassalni.client') return null;
    final code = await AppInfo.versionCode();
    if (code == null) return null;
    final res = await http
        .get(Uri.parse('$kApiBase/app/version'))
        .timeout(const Duration(seconds: 4));
    if (res.statusCode != 200) return null;
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final minCode = (j['min_code'] as num?)?.toInt() ?? 0;
    if (minCode > 0 && code < minCode) {
      final url = (j['update_url'] as String?) ?? '';
      return url.isNotEmpty
          ? url
          : 'https://play.google.com/store/apps/details?id=com.wassalni.client';
    }
  } catch (_) {
    // fail open
  }
  return null;
}
