import 'api_client.dart';

// Intercity (contracts in src/intercity.js).
Future<List<dynamic>> getIntercityRoutes() async {
  final r = await api.request('GET', '/intercity/routes');
  return (r['routes'] as List?) ?? [];
}

Future<List<dynamic>> getIntercityTrips(int routeId) async {
  final r = await api.request('GET', '/intercity/trips?route_id=$routeId');
  return (r['trips'] as List?) ?? [];
}

Future<Map<String, dynamic>> getIntercityTrip(int tripId) =>
    api.request('GET', '/intercity/trips/$tripId');

Future<Map<String, dynamic>> bookIntercitySeat(int tripId, int seatNo) =>
    api.request('POST', '/intercity/bookings',
        body: {'tripId': tripId, 'seatNo': seatNo});

Future<List<dynamic>> getMyIntercityBookings() async {
  final r = await api.request('GET', '/intercity/bookings/mine');
  return (r['bookings'] as List?) ?? [];
}

Future<Map<String, dynamic>> cancelIntercityBooking(int id) =>
    api.request('POST', '/intercity/bookings/$id/cancel');
