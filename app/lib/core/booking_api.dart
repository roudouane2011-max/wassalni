import 'api_client.dart';

// Scheduled bookings + subscriptions (contracts in src/bookings.js,
// src/subscriptions.js).

Future<Map<String, dynamic>> createBooking({
  required String pickupLabel,
  required double pickupLat,
  required double pickupLng,
  required String dropoffLabel,
  required double dropoffLat,
  required double dropoffLng,
  required DateTime scheduledFor,
}) =>
    api.request('POST', '/bookings', body: {
      'pickup': {'label': pickupLabel, 'lat': pickupLat, 'lng': pickupLng},
      'dropoff': {'label': dropoffLabel, 'lat': dropoffLat, 'lng': dropoffLng},
      'scheduled_for': scheduledFor.toUtc().toIso8601String(),
    });

Future<List<dynamic>> getBookings() async {
  final r = await api.request('GET', '/bookings');
  return (r['bookings'] as List?) ?? [];
}

Future<void> cancelBooking(int id) =>
    api.request('POST', '/bookings/$id/cancel');

Future<List<dynamic>> getPlans() async {
  final r = await api.request('GET', '/subscriptions/plans');
  return (r['plans'] as List?) ?? [];
}

Future<Map<String, dynamic>> subscribe(int planId) =>
    api.request('POST', '/subscriptions', body: {'planId': planId});

Future<List<dynamic>> getDriverSubscribers() async {
  final r = await api.request('GET', '/driver/subscriptions');
  return (r['subscribers'] as List?) ?? [];
}

Future<List<dynamic>> getMySubscriptions() async {
  final r = await api.request('GET', '/subscriptions/mine');
  return (r['subscriptions'] as List?) ?? [];
}

Future<void> cancelSubscription(int id) =>
    api.request('POST', '/subscriptions/$id/cancel');

// ---- driver booking board (owner rework, 2026-11-20) ---------------

Future<List<dynamic>> getDriverBookings() async {
  final r = await api.request('GET', '/driver/bookings');
  return (r['bookings'] as List?) ?? [];
}

Future<List<dynamic>> getMyClaimedBookings() async {
  final r = await api.request('GET', '/driver/bookings/mine');
  return (r['bookings'] as List?) ?? [];
}

Future<Map<String, dynamic>> acceptBooking(int id) =>
    api.request('POST', '/driver/bookings/$id/accept');

// ---- subscription driver offers -------------------------------------

Future<List<dynamic>> getMyOffers() async {
  final r = await api.request('GET', '/driver/subscription-offers/mine');
  return (r['offers'] as List?) ?? [];
}

Future<Map<String, dynamic>> createOffer({
  required String name,
  required int priceCentimes,
  required int ridesIncluded,
  required int validityDays,
}) =>
    api.request('POST', '/driver/subscription-offers', body: {
      'name': name,
      'priceCentimes': priceCentimes,
      'ridesIncluded': ridesIncluded,
      'validityDays': validityDays,
    });

Future<void> deleteOffer(int id) =>
    api.request('DELETE', '/driver/subscription-offers/$id');
