import 'api_client.dart';

/// Points («نقاطي»): balance, weekly unlock progress, history.
/// Rules live server-side (points.js): earn 1 pt per 20 DZD of the
/// cash-paid part of a completed cash ride once the week's 6th
/// qualifying ride unlocks the week; spend 1 pt = 1 DZD, min 50,
/// at most half the fare.
Future<Map<String, dynamic>> getPoints() => api.request('GET', '/points');
