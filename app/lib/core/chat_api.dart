import 'dart:convert';
import 'dart:io';
import 'api_client.dart';

// In-app ride chat (owner order, 2026-11-21): messages between the
// passenger and the assigned driver of one ride, served by
// /rides/:id/messages. Sending is open only while the ride is
// active; the API answers 409 CHAT_CLOSED afterwards.

Future<List<Map<String, dynamic>>> listRideMessages(int rideId) async {
  final r = await api.request('GET', '/rides/$rideId/messages');
  return (r['messages'] as List).cast<Map<String, dynamic>>();
}

// Returns the message AS STORED by the server (owner fix,
// 2026-11-23): the chat screen appends this copy the instant the
// send succeeds, instead of re-downloading the whole list and
// hoping the refresh lands in order.
Future<Map<String, dynamic>> sendRideMessage(int rideId, String body) async {
  final r = await api.request('POST', '/rides/$rideId/messages',
      body: {'body': body});
  return (r['message'] as Map).cast<String, dynamic>();
}

/// Voice message (owner, 2026-11-23): the recorded clip goes up
/// as base64 JSON (the API caps it at 700 KB / 90 s and stores it
/// in the message row) and the stored message comes back, same
/// contract as a text send.
Future<Map<String, dynamic>> sendVoiceMessage(
    int rideId, String filePath, int durationMs) async {
  final bytes = await File(filePath).readAsBytes();
  final r = await api.request('POST', '/rides/$rideId/messages/audio',
      body: {
        'audio_base64': base64Encode(bytes),
        'duration_ms': durationMs,
      });
  return (r['message'] as Map).cast<String, dynamic>();
}

/// Where one voice clip streams from, and the header the player
/// must send with it (the endpoint is party-only).
String voiceClipUrl(int rideId, int messageId) =>
    '$kApiBase/rides/$rideId/messages/$messageId/audio';

Map<String, String> voiceClipHeaders() =>
    {'Authorization': 'Bearer ${api.accessToken}'};
