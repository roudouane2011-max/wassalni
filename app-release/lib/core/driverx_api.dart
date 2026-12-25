import 'api_client.dart';

// Driver extras (contracts in src/driverx.js).
Future<Map<String, dynamic>> getEarnings({int days = 7}) =>
    api.request('GET', '/driver/earnings?days=$days');

Future<List<dynamic>> getDocuments() async {
  final r = await api.request('GET', '/driver/documents');
  return (r['documents'] as List?) ?? [];
}

Future<Map<String, dynamic>> addDocument(
        String docType, String? expiresOn, String? docNumber,
        {String? photoBase64}) =>
    api.request('POST', '/driver/documents', body: {
      'docType': docType,
      if (expiresOn != null) 'expiresOn': expiresOn,
      if (docNumber != null && docNumber.isNotEmpty) 'docNumber': docNumber,
      if (photoBase64 != null) 'photoBase64': photoBase64,
    });

Future<Map<String, dynamic>> setDestination(
        String label, double lat, double lng) =>
    api.request('PUT', '/driver/destination',
        body: {'label': label, 'lat': lat, 'lng': lng});

Future<Map<String, dynamic>> clearDestination() =>
    api.request('PUT', '/driver/destination', body: {'clear': true});

Future<Map<String, dynamic>> getProfileRequest() =>
    api.request('GET', '/driver/profile-request');

Future<Map<String, dynamic>> submitProfileRequest(
        Map<String, dynamic> body) =>
    api.request('POST', '/driver/profile-request', body: body);

Future<List<dynamic>> getHeatmap() async {
  final r = await api.request('GET', '/driver/heatmap');
  return (r['cells'] as List?) ?? [];
}
