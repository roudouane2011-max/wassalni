import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import '../core/format.dart';
import 'customer_detail_screen.dart';

/// Customers (passengers + both-role accounts): rides count, total
/// spent, active subscription, open complaints - tap for the file.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  List<dynamic> _items = [];
  bool _loading = true;
  String? _error;
  String _q = '';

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
      final j = await api.request('GET', '/admin/customers');
      if (mounted) {
        setState(() {
          _items = (j['customers'] as List?) ?? [];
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
    }
  }

  List<dynamic> get _shown {
    if (_q.trim().isEmpty) return _items;
    final q = _q.trim();
    return _items.where((raw) {
      final c = raw as Map;
      return '${c['full_name'] ?? ''}'.contains(q) ||
          '${c['phone'] ?? ''}'.contains(q);
    }).toList();
  }

  Widget _chip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('الزبائن', actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
      ]),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              onChanged: (v) => setState(() => _q = v),
              style: TextStyle(fontSize: 15, color: S.text),
              decoration: fieldDeco('ابحث بالاسم أو الرقم…'),
            ),
          ),
          Expanded(
            child: stateView(
              loading: _loading,
              error: _error,
              empty: _shown.isEmpty,
              emptyText: 'لا زبائن',
              onRetry: _load,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                itemCount: _shown.length,
                itemBuilder: (ctx, i) {
                  final c = (_shown[i] as Map).cast<String, dynamic>();
                  final rides = (c['rides_count'] as num?)?.toInt() ?? 0;
                  final spent = (c['spent_centimes'] as num?)?.toInt() ?? 0;
                  final tickets = (c['open_tickets'] as num?)?.toInt() ?? 0;
                  final subLeft = (c['sub_rides_left'] as num?)?.toInt();
                  return cardBox(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    child: ListTile(
                      title: Text((c['full_name'] ?? '—').toString(),
                          style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: S.text)),
                      subtitle: Text(
                          '${c['phone']} · $rides رحلة · ${formatDzd(spent)}',
                          style: TextStyle(fontSize: 12.5, color: S.muted)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (subLeft != null)
                            _chip('اشتراك: $subLeft', T.success),
                          if (tickets > 0) ...[
                            const SizedBox(width: 6),
                            _chip('شكوى $tickets', T.danger),
                          ],
                        ],
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CustomerDetailScreen(
                                customerId: (c['id'] as num).toInt()),
                          ),
                        );
                        _load();
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
