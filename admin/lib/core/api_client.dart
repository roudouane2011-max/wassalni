import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// Dev default: the local API on the PC, reached from the phone through
// `adb reverse tcp:3100 tcp:3100`. Production base URL replaces this at
// the transfer phase - one constant, one place.
const String kApiBase = 'https://wassalni.elgoleadevl.com';

class ApiException implements Exception {
  final String code;
  final String messageAr;
  final int status;
  ApiException(this.code, this.messageAr, this.status);
  @override
  String toString() => messageAr;
}

class ApiClient {
  String? _access;
  String? _refresh;

  Future<void> loadTokens() async {
    final p = await SharedPreferences.getInstance();
    _access = p.getString('access_token');
    _refresh = p.getString('refresh_token');
  }

  bool get hasTokens => _access != null && _refresh != null;
  String? get accessToken => _access;

  Future<void> saveTokens(String access, String refresh) async {
    _access = access;
    _refresh = refresh;
    final p = await SharedPreferences.getInstance();
    await p.setString('access_token', access);
    await p.setString('refresh_token', refresh);
  }

  Future<void> clearTokens() async {
    _access = null;
    _refresh = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('access_token');
    await p.remove('refresh_token');
    await p.remove('user_json');
  }

  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
    bool retried = false,
  }) async {
    final res = http.Request(method, Uri.parse('$kApiBase$path'))
      ..headers['Content-Type'] = 'application/json'
      ..body = body == null ? '' : jsonEncode(body);
    if (auth && _access != null) {
      res.headers['Authorization'] = 'Bearer $_access';
    }
    http.StreamedResponse streamed;
    try {
      streamed = await res.send().timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiException('NETWORK', 'تعذر الاتصال بالخادم، تحقق من الاتصال وحاول مجدداً', 0);
    }
    String text;
    try {
      // Same stall guard as the main app (2026-11-24): the send
      // timeout covers only the headers; a body that stalls mid-way
      // would hang the admin gate forever. A stall is NETWORK.
      text = await streamed.stream
          .bytesToString()
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw ApiException('NETWORK', 'تعذر الاتصال بالخادم، تحقق من الاتصال وحاول مجدداً', 0);
    }
    Map<String, dynamic> json = {};
    try {
      json = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException('BAD_RESPONSE', 'رد غير متوقع من الخادم', streamed.statusCode);
    }
    if (streamed.statusCode >= 200 && streamed.statusCode < 300) return json;

    final err = (json['error'] as Map?) ?? {};
    final code = err['code']?.toString() ?? 'UNKNOWN';
    // one silent refresh attempt, then surface the error - never loop
    if (auth && streamed.statusCode == 401 && !retried && _refresh != null &&
        (code == 'TOKEN_EXPIRED' || code == 'TOKEN_INVALID')) {
      final ok = await _tryRefresh();
      if (ok) return request(method, path, body: body, auth: auth, retried: true);
    }
    throw ApiException(
      code,
      err['message_ar']?.toString() ?? 'حدث خطأ غير متوقع',
      streamed.statusCode,
    );
  }

  // Single-flight refresh (audit fix, 2026-11-28): parallel
  // requests that all hit TOKEN_EXPIRED share ONE refresh call.
  // The server consumes the rotation grace exactly once, so a
  // second concurrent refresh with the same token would fail
  // REFRESH_INVALID and surface as a spurious logout.
  Future<bool>? _refreshing;

  Future<bool> _tryRefresh() {
    return _refreshing ??=
        _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool> _doRefresh() async {
    try {
      final json = await request('POST', '/auth/refresh',
          body: {'refreshToken': _refresh}, auth: false);
      await saveTokens(json['accessToken'], json['refreshToken']);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---- auth endpoints ----
  Future<void> sendOtp(String phone) =>
      request('POST', '/auth/otp/send', body: {'phone': phone}, auth: false);

  Future<Map<String, dynamic>> verifyOtp(String phone, String code) async {
    final json = await request('POST', '/auth/otp/verify',
        body: {'phone': phone, 'code': code}, auth: false);
    await saveTokens(json['accessToken'], json['refreshToken']);
    final p = await SharedPreferences.getInstance();
    await p.setString('user_json', jsonEncode(json['user']));
    return json['user'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> body) async {
    final json = await request('PUT', '/me/profile', body: body);
    final p = await SharedPreferences.getInstance();
    await p.setString('user_json', jsonEncode(json['user']));
    return json['user'] as Map<String, dynamic>;
  }

  /// Session restore. Returns the user, or null ONLY when the server
  /// definitively rejected the session. A NETWORK failure rethrows
  /// (owner, 2026-11-19: stay signed in) so the caller can keep the
  /// stored tokens and offer a retry instead of logging him out.
  Future<Map<String, dynamic>?> me() async {
    try {
      final json = await request('GET', '/me');
      return json['user'] as Map<String, dynamic>;
    } on ApiException catch (e) {
      // null ONLY on a definitive rejection (401/403). Anything
      // else - network, a transient 500 while the server restarts -
      // rethrows into the gate's offline/retry state instead of
      // wiping the session (audit fix, 2026-11-28; the doc comment
      // above always promised this, the code did not do it).
      if (e.status == 401 || e.status == 403) return null;
      rethrow;
    }
  }
}

final api = ApiClient();
