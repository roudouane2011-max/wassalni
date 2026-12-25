import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/extras_api.dart';
import 'package:url_launcher/url_launcher.dart';

/// Support: WhatsApp contact card + tickets (create, list, thread).
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  List<dynamic> _tickets = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final _subject = TextEditingController();
  final _body = TextEditingController();
  // Administration contact block (owner, 2026-11-21): values come
  // from /me/config (settings key 'contact', editable in the admin
  // app); the literals are only the offline fallback - the business
  // contacts this screen already showed.
  String _phone = '0660395352';
  String _whatsapp = '0660395352';
  String _facebook = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cfg = await api.request('GET', '/me/config');
      final c = (cfg['contact'] as Map?) ?? {};
      if (mounted) {
        setState(() {
          _phone = (c['phone'] as String?)?.trim().isNotEmpty == true ? c['phone'] as String : _phone;
          _whatsapp = (c['whatsapp'] as String?)?.trim().isNotEmpty == true ? c['whatsapp'] as String : _whatsapp;
          _facebook = (c['facebook_url'] as String?) ?? '';
        });
      }
    } catch (_) {
      // contact falls back to the defaults above; tickets still load
    }
    try {
      final t = await getTickets();
      if (mounted) {
        setState(() {
          _tickets = t;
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

  String _intl(String phone) {
    var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.startsWith('00')) d = d.substring(2);
    if (d.startsWith('0')) d = '213${d.substring(1)}';
    return d;
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Widget _contactBtn(IconData icon, String label, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: T.gold, size: 21),
              const SizedBox(height: 4),
              Text(label,
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _create() async {
    if (_subject.text.trim().isEmpty || _body.text.trim().isEmpty) {
      setState(() => _error = 'عمّر الموضوع والرسالة');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await createTicket(_subject.text.trim(), _body.text.trim());
      _subject.clear();
      _body.clear();
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'open':
        return 'مفتوح';
      case 'answered':
        return 'تم الرد';
      case 'closed':
        return 'مغلق';
      default:
        return s;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'الدعم'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: S.hero,
              borderRadius: BorderRadius.circular(20),
              boxShadow: S.shadow,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Image.asset('assets/images/icon-support.png', width: 40, height: 40),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('تواصل مع الإدارة',
                              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white)),
                          SizedBox(height: 3),
                          Text('للمشاكل العاجلة — الرد أسرع في أوقات الخدمة',
                              style: TextStyle(fontSize: 12.5, color: Colors.white70)),
                        ],
                      ),
                    ),
                    Text(_phone,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: T.gold)),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _contactBtn(Icons.call, 'اتصال', () => _open('tel:${_intl(_phone)}')),
                    const SizedBox(width: 10),
                    _contactBtn(Icons.chat, 'واتساب', () => _open('https://wa.me/${_intl(_whatsapp)}')),
                    if (_facebook.trim().isNotEmpty) ...[
                      const SizedBox(width: 10),
                      _contactBtn(Icons.facebook, 'فيسبوك', () => _open(_facebook.trim())),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: T.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: T.danger.withValues(alpha: 0.45)),
              ),
              child: Text(_error!,
                  style: const TextStyle(color: T.danger, fontSize: 13.5, fontWeight: FontWeight.w700)),
            ),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: glassCardDeco(radius: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                 Text('افتح طلب دعم',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: S.text)),
                const SizedBox(height: 12),
                TextField(
                  controller: _subject,
                  decoration: InputDecoration(
                    labelText: 'الموضوع',
                    filled: true,
                    fillColor: S.bg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _body,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'رسالتك',
                    filled: true,
                    fillColor: S.bg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(14)),
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _busy ? null : _create,
                    child:  Text('أرسل الطلب',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: S.text)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
           Text('طلباتي',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
          const SizedBox(height: 10),
          if (_loading)
            const Center(child: CircularProgressIndicator(color: T.goldDeep))
          else if (_tickets.isEmpty)
             Text('لا طلبات بعد', style: TextStyle(color: S.muted, fontSize: 14))
          else
            ..._tickets.map((raw) {
              final t = (raw as Map).cast<String, dynamic>();
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: glassCardDeco(radius: 18),
                child: ListTile(
                  title: Text(t['subject']?.toString() ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                  subtitle: Text(
                    t['lastMessage']?.toString() ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: T.gold.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(_statusLabel(t['status']?.toString() ?? ''),
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: T.goldDeep)),
                  ),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => TicketThreadScreen(ticketId: t['id'] as int)),
                    );
                    _load();
                  },
                ),
              );
            }),
        ],
      ),
    );
  }
}

class TicketThreadScreen extends StatefulWidget {
  final int ticketId;
  const TicketThreadScreen({super.key, required this.ticketId});

  @override
  State<TicketThreadScreen> createState() => _TicketThreadScreenState();
}

class _TicketThreadScreenState extends State<TicketThreadScreen> {
  Map<String, dynamic>? _ticket;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final _reply = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final t = await getTicket(widget.ticketId);
      if (mounted) {
        setState(() {
          _ticket = t;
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

  Future<void> _send() async {
    if (_reply.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await addTicketMessage(widget.ticketId, _reply.text.trim());
      _reply.clear();
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = (_ticket?['messages'] as List?) ?? [];
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, _ticket?['subject']?.toString() ?? 'طلب دعم'),
      body: Column(
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Text(_error!, style: const TextStyle(color: T.danger, fontWeight: FontWeight.w700)),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    children: messages.map((raw) {
                      final m = (raw as Map).cast<String, dynamic>();
                      final mine = m['mine'] == true;
                      return Align(
                        alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 9),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.78,
                          ),
                          decoration: BoxDecoration(
                            color: mine ? S.card : T.ink,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: S.shadow,
                          ),
                          child: Text(
                            m['body']?.toString() ?? '',
                            style: TextStyle(
                                fontSize: 14, color: mine ? T.ink : Colors.white),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            color: S.bg,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _reply,
                    decoration: InputDecoration(
                      hintText: 'اكتب ردك…',
                      filled: true,
                      fillColor: S.field,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  decoration: BoxDecoration(gradient: T.goldGradient, borderRadius: BorderRadius.circular(14)),
                  child: IconButton(
                    onPressed: _busy ? null : _send,
                    icon:  Icon(Icons.send, color: S.text, size: 20),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
