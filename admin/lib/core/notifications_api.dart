import 'api_client.dart';

// In-app notifications (bell) - contracts in src/notifications.js.

Future<Map<String, dynamic>> getNotifications() =>
    api.request('GET', '/notifications');

Future<int> getUnreadCount() async {
  final r = await api.request('GET', '/notifications/unread');
  return (r['unread'] as num?)?.toInt() ?? 0;
}

Future<void> markNotificationRead(int id) =>
    api.request('POST', '/notifications/$id/read');

Future<void> markAllNotificationsRead() =>
    api.request('POST', '/notifications/read-all');
