import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/driver_api.dart';
import '../core/payment_info.dart';
import '../core/ride_api.dart';

/// Passenger wallet: balance, topup request (cash / BaridiMob, admin
/// confirms), pending requests, ledger entries.
class PassengerWalletScreen extends StatefulWidget {
  const PassengerWalletScreen({super.key});

  @override
  State<PassengerWalletScreen> createState() => _PassengerWalletScreenState();
}

class _PassengerWalletScreenState extends State<PassengerWalletScreen> {
  Map<String, dynamic>? _wallet;
  List<dynamic> _topups = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final w = await getWallet();
      final t = await getMyTopups();
      if (!mounted) return;
      setState(() {
        _wallet = w;
        _topups = t;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _loading = false;
        });
      }
    }
  }

  String _entryLabel(String type) {
    switch (type) {
      case 'topup_cash':
        return 'شحن كاش';
      case 'topup_baridimob':
        return 'شحن بريدي موب';
      case 'ride_payment':
        return 'دفع رحلة';
      case 'ride_fare':
        return 'أجرة رحلة';
      case 'commission':
        return 'عمولة المنصة';
      case 'subscription_payment':
        return 'دفع اشتراك';
      case 'tip':
        return 'إكرامية لسائق';
      default:
        return type;
    }
  }

  Future<void> _topupSheet() async {
    final amountCtrl = TextEditingController();
    String method = 'cash';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: S.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
               Text('شحن المحفظة',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: S.text)),
              const SizedBox(height: 14),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'المبلغ (دج)',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('كاش'),
                    selected: method == 'cash',
                    selectedColor: T.gold,
                    onSelected: (_) => setLocal(() => method = 'cash'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('بريدي موب'),
                    selected: method == 'baridimob',
                    selectedColor: T.gold,
                    onSelected: (_) => setLocal(() => method = 'baridimob'),
                  ),
                ],
              ),
              if (method == 'baridimob') ...[
                const SizedBox(height: 14),
                const BaridimobInfoCard(),
              ],
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(14)),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () async {
                    final dzd = int.tryParse(amountCtrl.text.trim()) ?? 0;
                    if (dzd <= 0) return;
                    try {
                      await requestTopup(dzd * 100, method);
                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    } on ApiException catch (e) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text(e.messageAr)),
                        );
                      }
                    }
                  },
                  child:  Text('أرسل طلب الشحن',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: S.text)),
                ),
              ),
              const SizedBox(height: 8),
               Text('الطلب يبقى «قيد الانتظار» حتى يؤكده المشرف بعد الدفع',
                  style: TextStyle(fontSize: 12, color: S.muted)),
            ],
          ),
        ),
      ),
    );
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final balance = (_wallet?['balanceCentimes'] as num?)?.toInt() ?? 0;
    final entries = (_wallet?['entries'] as List?) ?? [];
    final pending = _topups.where((t) => t['status'] == 'pending').toList();
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'محفظتي'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_error!,
                        style: const TextStyle(color: T.danger, fontWeight: FontWeight.w700)),
                  ),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: glassHeroDeco(radius: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Image.asset('assets/images/icon-wallet.png', width: 38, height: 38),
                          const SizedBox(width: 10),
                          const Text('الرصيد',
                              style: TextStyle(fontSize: 15, color: Colors.white70, fontWeight: FontWeight.w700)),
                          const Spacer(),
                          Text(formatDzd(balance),
                              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: T.gold)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(14)),
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: _topupSheet,
                          child:  Text('شحن',
                              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: S.text)),
                        ),
                      ),
                      if (pending.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        ...pending.map((t) => Text(
                              'طلب شحن ${formatDzd((t['amountCentimes'] as num?)?.toInt() ?? 0)} — قيد الانتظار',
                              style: const TextStyle(fontSize: 12.5, color: Colors.white70),
                            )),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                 Text('آخر الحركات',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
                const SizedBox(height: 10),
                if (entries.isEmpty)
                   Text('لا حركات بعد', style: TextStyle(color: S.muted, fontSize: 14))
                else
                  ...entries.map((raw) {
                    final e = (raw as Map).cast<String, dynamic>();
                    final amount = (e['amount_centimes'] as num?)?.toInt() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(_entryLabel(e['entry_type']?.toString() ?? ''),
                                style:  TextStyle(fontSize: 14, color: S.text)),
                          ),
                          Text(
                            '${amount >= 0 ? '+' : '−'}${formatDzd(amount.abs())}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: amount >= 0 ? T.emeraldDeep : T.danger,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}
