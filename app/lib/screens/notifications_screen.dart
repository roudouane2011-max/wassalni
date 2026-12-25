import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import '../core/api_client.dart';
import '../core/notifications_api.dart';

/// The notifications bell (owner, 2026-11-20): same button on the
/// passenger home, the driver home and the admin console. Shows the
/// unread count; opens the notifications list.
class BellButton extends StatefulWidget {
  /// Routing for a tapped notification (owner fix list,
  /// 2026-11-28): the home that owns the ride state performs the
  /// navigation. Null = the tap only marks the item read.
  final void Function(String kind, Map<String, dynamic> data)?
      onNavigate;

  const BellButton({super.key, this.onNavigate});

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
      // the bell simply shows no badge when the API is unreachable
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        FloatBtn(
          icon: Icons.notifications_none,
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    NotificationsScreen(onNavigate: widget.onNavigate)));
            _load();
          },
        ),
        if (_unread > 0)
          Positioned(
            top: -2,
            left: -2,
            child: Container(
              constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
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
  if (kind == 'announcement') return Icons.campaign;
  if (kind == 'city_event') return Icons.celebration;
  return Icons.notifications;
}

String _when(dynamic iso) {
  final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (d == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
}

/// The notifications list: newest first, tap marks read, a header
/// action marks everything read.
class NotificationsScreen extends StatefulWidget {
  final void Function(String kind, Map<String, dynamic> data)?
      onNavigate;

  const NotificationsScreen({super.key, this.onNavigate});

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
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'تعذر الاتصال بالخادم';
          _loading = false;
        });
      }
    }
  }

  Future<void> _tap(Map<String, dynamic> n) async {
    if (n['isRead'] != true) {
      setState(() => n['isRead'] = true);
      try {
        await markNotificationRead((n['id'] as num).toInt());
      } catch (_) {
        // the local state already reflects the intent; a failed sync
        // re-shows as unread on the next load
      }
    }
    // Routing (owner fix list, 2026-11-28): a tap lands on what
    // the notification is about; the home navigates because it
    // owns the ride state.
    final cb = widget.onNavigate;
    if (cb != null && mounted) {
      final data = (n['data'] as Map?)?.cast<String, dynamic>() ??
          <String, dynamic>{};
      Navigator.of(context).pop();
      cb('${n['kind']}', data);
    }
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
      appBar: glassBar(context, 'التنبيهات', actions: [
          if (hasUnread)
            TextButton(
              onPressed: _readAll,
              child: Text('قراءة الكل',
                  style: TextStyle(
                      color: T.goldDeep, fontWeight: FontWeight.w800)),
            ),
        ]),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                  color: T.goldDeep, strokeWidth: 2.5))
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!,
                          style: TextStyle(fontSize: 15, color: S.error)),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: _load,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: T.gold,
                          foregroundColor: T.ink,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('أعد المحاولة',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                )
              : _items.isEmpty
                  ? const Center(
                      child: EmptyState(
                        image: 'assets/images/empty-bell.png',
                        title: 'لا تنبيهات بعد',
                        subtitle: 'أي جديد في رحلاتك أو حسابك يوصلك هنا',
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      color: T.goldDeep,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
                        itemCount: _items.length,
                        itemBuilder: (context, i) {
                          final n = _items[i] as Map<String, dynamic>;
                          final unread = n['isRead'] != true;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: glassCardDeco(radius: 14),
                            child: ListTile(
                              onTap: () => _tap(n),
                              leading: CircleAvatar(
                                backgroundColor:
                                    unread ? T.gold : S.field,
                                child: Icon(_kindIcon('${n['kind']}'),
                                    size: 19,
                                    color: unread ? T.ink : S.muted),
                              ),
                              title: Text('${n['title'] ?? ''}',
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: unread
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: S.text)),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if ('${n['body'] ?? ''}'.isNotEmpty)
                                    Text('${n['body']}',
                                        style: TextStyle(
                                            fontSize: 13, color: S.muted)),
                                  const SizedBox(height: 2),
                                  Text(_when(n['createdAt']),
                                      style: TextStyle(
                                          fontSize: 11, color: S.muted)),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
