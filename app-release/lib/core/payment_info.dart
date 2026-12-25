import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api_client.dart';
import 'tokens.dart';
import 'theme_mode.dart';

/// BaridiMob payment info (owner, 2026-11-23): when a user picks
/// BaridiMob for a wallet topup, this card shows the RIP to send
/// the money to and, under it, the email the payment proof goes
/// to once the payment is done. Values come from GET /me/config
/// (admin settings, key 'payment'), so the administration can
/// change them with no app update. The card renders nothing
/// until a RIP is set - an empty card would only confuse.
class BaridimobInfoCard extends StatefulWidget {
  const BaridimobInfoCard({super.key});

  @override
  State<BaridimobInfoCard> createState() => _BaridimobInfoCardState();
}

class _BaridimobInfoCardState extends State<BaridimobInfoCard> {
  static Map<String, dynamic>? _cache;
  Map<String, dynamic>? _payment;

  @override
  void initState() {
    super.initState();
    _payment = _cache;
    if (_cache == null) _fetch();
  }

  Future<void> _fetch() async {
    try {
      final r = await api.request('GET', '/me/config');
      final p = (r['payment'] as Map?)?.cast<String, dynamic>();
      _cache = p;
      if (mounted) setState(() => _payment = p);
    } catch (_) {
      // no card rather than a broken one; the topup still works
    }
  }

  void _copy(BuildContext context, String value, String what) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تنسخ $what')),
    );
  }

  Widget _row(BuildContext context, String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(fontSize: 12, color: S.muted)),
              const SizedBox(height: 2),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(value,
                    textAlign: TextAlign.left,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: S.text)),
              ),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.copy, size: 19),
          color: S.muted,
          tooltip: 'انسخ',
          onPressed: () => _copy(context, value, label),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _payment;
    final rip = (p?['baridimob_rip'] ?? '').toString().trim();
    if (p == null || rip.isEmpty) return const SizedBox.shrink();
    final email = (p['baridimob_email'] ?? '').toString().trim();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: S.field,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: S.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_wallet_outlined,
                  size: 19, color: T.goldDeep),
              const SizedBox(width: 7),
              Text('الدفع عبر بريدي موب',
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: S.text)),
            ],
          ),
          const SizedBox(height: 10),
          _row(context, 'رقم الـ RIP', rip),
          if (email.isNotEmpty) ...[
            const Divider(height: 18),
            _row(context, 'إيميل إثبات الدفع', email),
          ],
          const SizedBox(height: 8),
          Text(
            email.isNotEmpty
                ? 'حوّل المبلغ لهذا الرقم من تطبيق بريدي موب، ومن بعد ما تكمّل الدفع ابعث صورة إثبات الدفع + المبلغ للإيميل الفوق، والإدارة تأكّد الشحن.'
                : 'حوّل المبلغ لهذا الرقم من تطبيق بريدي موب، ومن بعد ما تكمّل الدفع تواصل مع الإدارة باش تأكّد الشحن.',
            style: TextStyle(fontSize: 12.5, height: 1.5, color: S.muted),
          ),
        ],
      ),
    );
  }
}
