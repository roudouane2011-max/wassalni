import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/driver_api.dart';
import '../core/payment_info.dart';
import '../core/ride_api.dart' show formatDzd;

/// Driver wallet page (moved out of the driver home into the ☰ menu,
/// owner 2026-11-18): balance, topup requests (cash / BaridiMob,
/// admin-confirmed) and the append-only ledger.
class DriverWalletScreen extends StatefulWidget {
  const DriverWalletScreen({super.key});

  @override
  State<DriverWalletScreen> createState() => _DriverWalletScreenState();
}

class _DriverWalletScreenState extends State<DriverWalletScreen> {
  Map<String, dynamic>? _wallet;
  List<dynamic> _topups = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;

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
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _entryLabel(String type) {
    switch (type) {
      case 'topup_cash':
        return 'شحن كاش';
      case 'topup_baridimob':
        return 'شحن بريدي موب';
      case 'ride_fare':
        return 'أجرة رحلة';
      case 'commission':
        return 'عمولة المنصة';
      case 'tip':
        return 'إكرامية';
      case 'bonus':
        return 'مكافأة هدف';
      case 'subscription_payout':
        return 'رحلة اشتراك';
      default:
        return type;
    }
  }

  String _fmtDate(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }

  void _showTopupSheet() {
    final amount = TextEditingController();
    var method = 'cash';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: S.bg,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              22, 20, 22, 22 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
               Text('شحن المحفظة',
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800, color: S.text)),
              const SizedBox(height: 6),
               Text('الطلب يوصل للإدارة، والرصيد يزيد بعد التأكيد.',
                  style: TextStyle(fontSize: 13, color: S.muted)),
              const SizedBox(height: 16),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'المبلغ (دج)',
                  filled: true,
                  fillColor: S.field,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Text('كاش'),
                      selected: method == 'cash',
                      onSelected: (_) => setSheet(() => method = 'cash'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      label: const Text('بريدي موب'),
                      selected: method == 'baridimob',
                      onSelected: (_) => setSheet(() => method = 'baridimob'),
                    ),
                  ),
                ],
              ),
              if (method == 'baridimob') ...[
                const SizedBox(height: 14),
                const BaridimobInfoCard(),
              ],
              const SizedBox(height: 18),
              Container(
                decoration: BoxDecoration(
                    gradient: T.goldGradient,
                    borderRadius: BorderRadius.circular(16)),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () async {
                    final dzd = int.tryParse(amount.text.trim()) ?? 0;
                    if (dzd <= 0) return;
                    Navigator.of(ctx).pop();
                    setState(() {
                      _busy = true;
                      _error = null;
                    });
                    try {
                      await requestTopup(dzd * 100, method);
                      await _load();
                      if (mounted) {
                        setState(() =>
                            _notice = 'طلب الشحن وصل — يستنى تأكيد الإدارة');
                      }
                    } on ApiException catch (e) {
                      if (mounted) setState(() => _error = e.messageAr);
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
                  child:  Text('أرسل طلب الشحن',
                      style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: S.text)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = ((_wallet?['entries'] as List?) ?? []).take(30).toList();
    final pending = _topups.where((t) => t['status'] == 'pending').toList();
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'المحفظة'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_error!,
                        style: const TextStyle(
                            color: T.danger, fontWeight: FontWeight.w700)),
                  ),
                if (_notice != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_notice!,
                        style: const TextStyle(
                            color: T.emeraldDeep, fontWeight: FontWeight.w700)),
                  ),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: glassCardDeco(radius: 20),
                  child: Row(
                    children: [
                      Image.asset('assets/images/icon-wallet.png',
                          width: 38, height: 38),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                           Text('رصيد المحفظة',
                              style: TextStyle(
                                  fontSize: 12.5, color: S.muted)),
                          Text(
                              formatDzd(
                                  (_wallet?['balanceCentimes'] as num?)
                                          ?.toInt() ??
                                      0),
                              style:  TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: S.text)),
                        ],
                      ),
                      const Spacer(),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: T.goldDeep,
                          side: const BorderSide(color: T.goldDeep),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _busy ? null : _showTopupSheet,
                        icon: const Icon(Icons.add, size: 17),
                        label: const Text('شحن',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
                if (pending.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ...pending.map((t) => Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'طلب شحن ${formatDzd((t['amountCentimes'] as num?)?.toInt() ?? 0)} — يستنى تأكيد الإدارة',
                          style: const TextStyle(
                              fontSize: 12.5,
                              color: T.goldDeep,
                              fontWeight: FontWeight.w700),
                        ),
                      )),
                ],
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: glassCardDeco(radius: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                       Text('حركات المحفظة',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: S.text)),
                      const Divider(height: 20),
                      if (entries.isEmpty)
                         Text('لا حركات بعد',
                            style:
                                TextStyle(fontSize: 13.5, color: S.muted))
                      else
                        ...entries.map((e) {
                          final amount = (e['amount_centimes'] as num).toInt();
                          final positive = amount >= 0;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          _entryLabel(
                                              e['entry_type']?.toString() ??
                                                  ''),
                                          style:  TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: S.text)),
                                      Text(_fmtDate(e['created_at']?.toString()),
                                          style:  TextStyle(
                                              fontSize: 11.5,
                                              color: S.muted)),
                                    ],
                                  ),
                                ),
                                Text(
                                    '${positive ? '+' : '−'}${formatDzd(amount.abs())}',
                                    style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        color: positive
                                            ? T.emeraldDeep
                                            : T.danger)),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
