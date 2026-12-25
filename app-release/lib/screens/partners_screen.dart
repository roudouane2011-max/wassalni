import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/extras_api.dart';
import '../core/driver_api.dart';

/// Partner offers (engagement plan idea 6, 2026-11-26): the digital
/// membership card the driver shows at local shops, and the list of
/// negotiated offers. Approved drivers only - the server enforces it
/// (403), this screen just explains the gate. Honor system at the
/// shop: no codes, no POS, the card IS the credential.
class PartnersScreen extends StatefulWidget {
  const PartnersScreen({super.key});

  @override
  State<PartnersScreen> createState() => _PartnersScreenState();
}

class _PartnersScreenState extends State<PartnersScreen> {
  List<dynamic> _partners = [];
  String _name = '';
  String _plate = '';
  String _vehicle = '';
  bool _loading = true;
  String? _error;
  bool _gated = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await getPartners();
      if (mounted) {
        setState(() {
          _partners = (p['partners'] as List?) ?? [];
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _gated = e.status == 403;
          _error = e.messageAr;
          _loading = false;
        });
      }
      return;
    }
    try {
      final me = await api.request('GET', '/me');
      final st = await getDriverStatus();
      if (!mounted) return;
      final user = (me['user'] as Map?)?.cast<String, dynamic>();
      final veh = (st['vehicle'] as Map?)?.cast<String, dynamic>();
      setState(() {
        _name = user?['fullName']?.toString() ?? '';
        _plate = veh?['plate']?.toString() ?? '';
        _vehicle = [veh?['make'], veh?['model'], veh?['color']]
            .where((v) => v != null && v.toString().isNotEmpty)
            .join(' • ');
      });
    } catch (_) {
      // the card still renders with whatever we have
    }
  }

  Widget _memberCard() => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF101216),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: T.gold, width: 1.4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text('W',
                    style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: T.gold)),
                const SizedBox(width: 10),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('وصلني 58',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Colors.white)),
                    Text('بطاقة سائق شريك',
                        style:
                            TextStyle(fontSize: 12, color: Colors.white70)),
                  ],
                ),
                const Spacer(),
                const Icon(Icons.handshake, color: T.gold, size: 26),
              ],
            ),
            const SizedBox(height: 16),
            Text(_name,
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Colors.white)),
            if (_vehicle.isNotEmpty)
              Text(_vehicle,
                  style: const TextStyle(
                      fontSize: 13, color: Colors.white70)),
            const SizedBox(height: 8),
            Text(_plate,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.end,
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                    color: T.gold)),
            const SizedBox(height: 6),
            const Text('بيّن هذي البطاقة في المحل باش تستفيد من العرض',
                style: TextStyle(fontSize: 12, color: Colors.white60)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'عروض السائقين'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _gated
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                        'عروض الشركاء خاصة بالسائقين المفعّلين — فعّل حسابك وارجع لهنا',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: S.muted)),
                  ),
                )
              : _error != null
                  ? Center(
                      child: Text(_error!,
                          style: const TextStyle(
                              color: T.danger, fontWeight: FontWeight.w700)))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
                      children: [
                        _memberCard(),
                        const SizedBox(height: 18),
                        if (_partners.isEmpty)
                          Text(
                              'لا عروض شركاء بعد — الإدارة تتفاوض مع محلات المنيعة، والعروض تبان هنا غير تتسجل',
                              style:
                                  TextStyle(fontSize: 14, color: S.muted))
                        else
                          for (final raw in _partners)
                            Builder(builder: (_) {
                              final p =
                                  (raw as Map).cast<String, dynamic>();
                              return Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(15),
                                decoration: glassCardDeco(radius: 18),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                              p['nameAr']?.toString() ?? '',
                                              style: TextStyle(
                                                  fontSize: 15.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: S.text)),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: T.gold
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(9),
                                          ),
                                          child: Text(
                                              p['category']?.toString() ??
                                                  '',
                                              style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: T.goldDeep)),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    Text(p['offerAr']?.toString() ?? '',
                                        style: TextStyle(
                                            fontSize: 14, color: S.text)),
                                    if (p['expiresOn'] != null) ...[
                                      const SizedBox(height: 4),
                                      Text('صالح حتى ${p['expiresOn']}',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: S.muted)),
                                    ],
                                  ],
                                ),
                              );
                            }),
                      ],
                    ),
    );
  }
}
