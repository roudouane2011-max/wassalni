import 'api_client.dart';

// Ratings, saved places, support (contracts in src/extras.js).

Future<Map<String, dynamic>> rateRide(int rideId, int stars, {String? comment}) =>
    api.request('POST', '/rides/$rideId/rating', body: {
      'stars': stars,
      if (comment != null && comment.isNotEmpty) 'comment': comment,
    });

Future<Map<String, dynamic>> getMyRating() => api.request('GET', '/me/rating');

/// City page payload: tonight's duty pharmacy + emergency numbers.
Future<Map<String, dynamic>> getCityToday() => api.request('GET', '/city/today');

/// Latest confirmed driver of the week (+ my rank, for drivers).
Future<Map<String, dynamic>> getChampion() => api.request('GET', '/champion');

/// Demand bulletin: the city's usual peak windows, evaluated now.
Future<Map<String, dynamic>> getDemand() => api.request('GET', '/demand');

/// Upcoming city events (nearest first).
Future<Map<String, dynamic>> getEvents() => api.request('GET', '/events');

/// Partner offers - approved drivers only (403 otherwise).
Future<Map<String, dynamic>> getPartners() => api.request('GET', '/partners');

/// Radio Wassalni station list (server-side, admin-editable).
Future<Map<String, dynamic>> getRadioStations() =>
    api.request('GET', '/radio/stations');

/// MP3 library: the server-fed track list for the MP3 player
/// (settings key 'mp3' on the server, admin-editable).
Future<Map<String, dynamic>> getMp3Tracks() =>
    api.request('GET', '/media/mp3');

/// Games: today's shared-cap state, quiz session, weekly board.
Future<Map<String, dynamic>> getGameToday() =>
    api.request('GET', '/games/today');

Future<Map<String, dynamic>> startQuiz() =>
    api.request('POST', '/games/quiz/start');

Future<Map<String, dynamic>> finishQuiz(int sessionId, List<int> answers) =>
    api.request('POST', '/games/quiz/finish',
        body: {'sessionId': sessionId, 'answers': answers});

Future<Map<String, dynamic>> getLeaderboard(String game) =>
    api.request('GET', '/games/leaderboard?game=$game');

Future<Map<String, dynamic>> startDrive() =>
    api.request('POST', '/games/drive/start');

Future<Map<String, dynamic>> finishDrive(
        int sessionId, int score, int durationMs) =>
    api.request('POST', '/games/drive/finish', body: {
      'sessionId': sessionId,
      'score': score,
      'durationMs': durationMs,
    });

Future<Map<String, dynamic>> sendSos(int rideId) =>
    api.request('POST', '/rides/$rideId/sos');

Future<Map<String, dynamic>> shareRide(int rideId) =>
    api.request('POST', '/rides/$rideId/share');

Future<List<dynamic>> getPlaces() async {
  final r = await api.request('GET', '/places');
  return (r['places'] as List?) ?? [];
}

Future<Map<String, dynamic>> createPlace({
  required String label,
  required double lat,
  required double lng,
  String? addressLabel,
}) =>
    api.request('POST', '/places', body: {
      'label': label,
      'lat': lat,
      'lng': lng,
      if (addressLabel != null) 'addressLabel': addressLabel,
    });

Future<void> deletePlace(int id) => api.request('DELETE', '/places/$id');

Future<Map<String, dynamic>> createTicket(String subject, String body) =>
    api.request('POST', '/support/tickets', body: {'subject': subject, 'body': body});

Future<List<dynamic>> getTickets() async {
  final r = await api.request('GET', '/support/tickets');
  return (r['tickets'] as List?) ?? [];
}

Future<Map<String, dynamic>> getTicket(int id) =>
    api.request('GET', '/support/tickets/$id');

Future<Map<String, dynamic>> addTicketMessage(int id, String body) =>
    api.request('POST', '/support/tickets/$id/messages', body: {'body': body});
