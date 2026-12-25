import 'api_client.dart';

// Driver-side endpoints (contracts verified against src/index.js).

Future<Map<String, dynamic>> getDriverStatus() =>
    api.request('GET', '/driver/status');

Future<Map<String, dynamic>> setOnline(bool online) => api.request(
      'PUT',
      '/driver/status',
      body: {'is_online': online, 'is_available': online},
    );

Future<List<dynamic>> getOffers() async {
  final r = await api.request('GET', '/driver/offers');
  return (r['offers'] as List?) ?? [];
}

Future<Map<String, dynamic>> respondOffer(int offerId, bool accept) =>
    api.request('POST', '/driver/offers/$offerId/${accept ? 'accept' : 'reject'}');

/// Open-rides board (551): rides still open that this driver may
/// claim - the pull twin of the push offers. Each entry is a
/// publicRide plus ageSeconds, viewers (real ride_offers count),
/// distanceToPickupM, myOfferId and rejectedByMe from the server.
Future<List<dynamic>> listOpenRides() async {
  final r = await api.request('GET', '/driver/open-rides');
  return (r['rides'] as List?) ?? [];
}

/// First claim wins; the loser gets 409 RIDE_TAKEN.
Future<Map<String, dynamic>> claimOpenRide(int rideId) =>
    api.request('POST', '/driver/open-rides/$rideId/claim');

/// Undo a reject (the 10 s SnackBar in driver_home): his offer
/// goes back to pending while the ride is still open.
Future<Map<String, dynamic>> unrejectOffer(int offerId) =>
    api.request('POST', '/driver/offers/$offerId/unreject');

Future<Map<String, dynamic>> registerDriver({
  required String plate,
  String? make,
  String? model,
  String? color,
  int? year,
}) =>
    api.request('POST', '/driver/register', body: {
      'plate': plate,
      if (make != null) 'make': make,
      if (model != null) 'model': model,
      if (color != null) 'color': color,
      if (year != null) 'year': year,
    });

Future<Map<String, dynamic>> getWallet() => api.request('GET', '/wallet');

/// The driver's own rides (رحلاتي page on the driver surface).
Future<List<dynamic>> getDriverRides() async {
  final res = await api.request('GET', '/driver/rides');
  return (res['rides'] as List?) ?? [];
}

Future<Map<String, dynamic>> requestTopup(int amountCentimes, String method) =>
    api.request('POST', '/wallet/topups',
        body: {'amount_centimes': amountCentimes, 'method': method});

Future<List<dynamic>> getMyTopups() async {
  final r = await api.request('GET', '/wallet/topups');
  return (r['topups'] as List?) ?? [];
}
