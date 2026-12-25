import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/ui.dart';
import '../core/format.dart';
import '../core/notifications_api.dart';

/// The admin's notifications bell (owner, 2026-11-20): an AppBar
/// action with the unread badge; opens the notifications list
/// (driver registrations and topup requests land here).
class BellButton extends StatefulWidget {
  const BellButton({super.key});

  @override
  State<BellButton> createState() => _BellButtonState();
}

class _BellButtonState extends State<BellButton> {
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final n = await getUnreadCount();
      if (mounted) setState(() => _unread = n);
    } catch (_) {
      // no badge when the API is unreachable
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          icon: const Icon(Icons.notifications_none),
          tooltip: 'التنبيهات',
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const NotificationsScreen()));
            _load();
          },
        ),
        if (_unread > 0)
          Positioned(
            top: 4,
            left: 4,
            child: Container(
              constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: T.danger,
                borderRadius: BorderRadius.circular(999),
              ),
              alignment: Alignment.center,
              child: Text(_unread > 99 ? '99+' : '$_unread',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800)),
            ),
          ),
      ],
    );
  }
}

IconData _kindIcon(String kind) {
  if (kind.startsWith('topup')) return Icons.account_balance_wallet;
  if (kind.startsWith('driver_')) return Icons.badge;
  if (kind.startsWith('ride')) return Icons.directions_car;
  if (kind == 'points') return Icons.stars;
  return Icons.notifications;
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<dynamic> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await getNotifications();
      if (mounted) {
        setState(() {
          _items = (r['notifications'] as List?) ?? [];
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر الاتصال بالخادم';
          _loading = false;
        });
      }
    }
  }

  Future<void> _tap(Map<String, dynamic> n) async {
    if (n['isRead'] == true) return;
    setState(() => n['isRead'] = true);
    try {
      await markNotificationRead((n['id'] as num).toInt());
    } catch (_) {}
  }

  Future<void> _readAll() async {
    setState(() {
      for (final n in _items) {
        (n as Map)['isRead'] = true;
      }
    });
    try {
      await markAllNotificationsRead();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final hasUnread = _items.any((n) => (n as Map)['isRead'] != true);
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('التنبيهات', actions: [
        if (hasUnread)
          TextButton(
            onPressed: _readAll,
            child: Text('قراءة الكل',
                style:
                    TextStyle(color: T.goldDeep, fontWeight: FontWeight.w800)),
          ),
      ]),
      body: stateView(
        loading: _loading,
        error: _error,
        empty: _items.isEmpty,
        emptyText: 'لا تنبيهات بعد',
        onRetry: _load,
        child: RefreshIndicator(
          onRefresh: _load,
          color: T.goldDeep,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
            itemCount: _items.length,
            itemBuilder: (context, i) {
              final n = _items[i] as Map<String, dynamic>;
              final unread = n['isRead'] != true;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: adminGlassDeco(radius: 14),
                child: ListTile(
                  onTap: () => _tap(n),
                  leading: CircleAvatar(
                    backgroundColor: unread ? T.gold : S.field,
                    child: Icon(_kindIcon('${n['kind']}'),
                        size: 19, color: unread ? T.ink : S.muted),
                  ),
                  title: Text('${n['title'] ?? ''}',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight:
                              unread ? FontWeight.w800 : FontWeight.w600,
                          color: S.text)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ('${n['body'] ?? ''}'.isNotEmpty)
                        Text('${n['body']}',
                            style: TextStyle(fontSize: 13, color: S.muted)),
                      const SizedBox(height: 2),
                      Text(formatWhen(n['createdAt']),
                          style: TextStyle(fontSize: 11, color: S.muted)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
