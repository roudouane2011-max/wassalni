import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';

/// Admin announcements (owner, 2026-11-28): compose one message and
/// send it to everyone, to passengers only, to approved drivers
/// only, or to a single user picked by name/phone. Every recipient
/// gets a bell notification + a push; the history below is the
/// server's own record of what was sent, to whom, and to how many.
class AdminAnnouncementsScreen extends StatefulWidget {
  const AdminAnnouncementsScreen({super.key});

  @override
  State<AdminAnnouncementsScreen> createState() =>
      _AdminAnnouncementsScreenState();
}

class _AdminAnnouncementsScreenState extends State<AdminAnnouncementsScreen> {
  List<dynamic> _history = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _audience = 'all';
  Map<String, dynamic>? _target;
  int? _count;
  bool _counting = false;

  static const _labels = {
    'all': 'الكل',
    'passengers': 'الزبائن',
    'drivers': 'السائقون',
    'user': 'شخص واحد',
  };

  @override
  void initState() {
    super.initState();
    _load();
    _refreshCount();
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await api.request('GET', '/admin/announcements');
      if (mounted) {
        setState(() {
          _history = (j['announcements'] as List?) ?? [];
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

  Future<void> _refreshCount() async {
    if (_audience == 'user' && _target == null) {
      setState(() => _count = null);
      return;
    }
    setState(() => _counting = true);
    try {
      final q = _audience == 'user'
          ? '/admin/announcements/count?audience=user&userId=${_target!['id']}'
          : '/admin/announcements/count?audience=$_audience';
      final j = await api.request('GET', q);
      if (mounted) {
        setState(() {
          _count = (j['count'] as num?)?.toInt();
          _counting = false;
        });
      }
    } on ApiException {
      if (mounted) {
        setState(() {
          _count = null;
          _counting = false;
        });
      }
    }
  }

  Future<void> _pickUser() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: S.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => const _UserPickerSheet(),
    );
    if (picked != null && mounted) {
      setState(() => _target = picked);
      _refreshCount();
    }
  }

  Future<void> _send() async {
    if (_title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('العنوان لازم')));
      return;
    }
    if (_audience == 'user' && _target == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اختر الشخص المستهدف')));
      return;
    }
    final who = _audience == 'user'
        ? (_target!['full_name']?.toString() ?? 'شخص واحد')
        : _labels[_audience]!;
    final ok = await confirmDialog(context,
        title: 'إرسال الإعلان',
        body:
            'راح يوصل لـ ${who} (${_count ?? '…'} ${_count == 1 ? 'شخص' : 'أشخاص'}):\n\n${_title.text.trim()}',
        confirmLabel: 'ابعث');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      final j = await api.request('POST', '/admin/announcements', body: {
        'title': _title.text.trim(),
        'body': _body.text.trim(),
        'audience': _audience,
        if (_audience == 'user') 'targetUserId': _target!['id'],
      });
      final n = (j['recipients'] as num?)?.toInt() ?? 0;
      _title.clear();
      _body.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تبعث الإعلان لـ $n شخص')));
      }
      await _load();
      _refreshCount();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmtDate(dynamic iso) {
    final d = DateTime.tryParse(iso?.toString() ?? '');
    if (d == null) return '';
    final l = d.toLocal();
    String p(int v) => v.toString().padLeft(2, '0');
    return '${l.year}-${p(l.month)}-${p(l.day)} ${p(l.hour)}:${p(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('الإعلانات'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _error != null
              ? Center(
                  child: Text(_error!,
                      style: const TextStyle(
                          color: T.danger, fontWeight: FontWeight.w700)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: adminGlassDeco(radius: 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('إعلان جديد',
                              style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: S.text)),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _title,
                            maxLength: 80,
                            decoration: InputDecoration(
                              labelText: 'العنوان',
                              filled: true,
                              fillColor: S.field,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                          TextField(
                            controller: _body,
                            maxLength: 500,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: 'النص',
                              filled: true,
                              fillColor: S.field,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text('يوصل لـ:',
                              style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: S.muted)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final a in _labels.keys)
                                ChoiceChip(
                                  label: Text(_labels[a]!),
                                  selected: _audience == a,
                                  selectedColor: T.gold,
                                  onSelected: (_) {
                                    setState(() => _audience = a);
                                    _refreshCount();
                                  },
                                ),
                            ],
                          ),
                          if (_audience == 'user') ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: _pickUser,
                              icon: const Icon(Icons.person_search, size: 19),
                              label: Text(
                                  _target == null
                                      ? 'اختر الشخص'
                                      : '${_target!['full_name'] ?? ''} • ${_target!['phone'] ?? ''}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Text(
                            _counting
                                ? 'نحسب في المستلمين…'
                                : _count == null
                                    ? ''
                                    : 'راح يوصل لـ $_count ${_count == 1 ? 'شخص' : 'أشخاص'}',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: S.muted),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            decoration: BoxDecoration(
                                gradient: T.goldGradient,
                                borderRadius: BorderRadius.circular(12)),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                minimumSize: const Size.fromHeight(46),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: _busy ? null : _send,
                              child: Text('ابعث الإعلان',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: S.text)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('الإعلانات السابقة',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: S.text)),
                    const SizedBox(height: 10),
                    if (_history.isEmpty)
                      Text('لا إعلانات مبعوثة حتى الآن',
                          style: TextStyle(fontSize: 14, color: S.muted))
                    else
                      for (final raw in _history)
                        Builder(builder: (_) {
                          final a = (raw as Map).cast<String, dynamic>();
                          final who = a['audience'] == 'user'
                              ? (a['targetName']?.toString() ?? 'شخص واحد')
                              : _labels[a['audience']] ?? '';
                          return Container(
                            margin: const EdgeInsets.only(bottom: 9),
                            decoration: adminGlassDeco(radius: 16),
                            child: ListTile(
                              leading: const Icon(Icons.campaign,
                                  color: T.goldDeep),
                              title: Text(a['title']?.toString() ?? '',
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: S.text)),
                              subtitle: Text(
                                  '$who • وصل لـ ${a['recipients']} • ${_fmtDate(a['createdAt'])}',
                                  style: TextStyle(
                                      fontSize: 12, color: S.muted)),
                            ),
                          );
                        }),
                  ],
                ),
    );
  }
}

/// Searchable picker over the customers + drivers lists (merged,
/// one row per user). Returns {id, full_name, phone}.
class _UserPickerSheet extends StatefulWidget {
  const _UserPickerSheet();

  @override
  State<_UserPickerSheet> createState() => _UserPickerSheetState();
}

class _UserPickerSheetState extends State<_UserPickerSheet> {
  List<Map<String, dynamic>> _all = [];
  String _q = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final byId = <int, Map<String, dynamic>>{};
    try {
      final c = await api.request('GET', '/admin/customers');
      for (final raw in ((c['customers'] as List?) ?? [])) {
        final m = (raw as Map).cast<String, dynamic>();
        final id = (m['id'] as num?)?.toInt();
        if (id != null) byId[id] = m;
      }
    } on ApiException {
      // one list failing must not block the other
    }
    try {
      final d = await api.request('GET', '/admin/drivers');
      for (final raw in ((d['drivers'] as List?) ?? [])) {
        final m = (raw as Map).cast<String, dynamic>();
        final id = (m['user_id'] as num?)?.toInt();
        if (id != null) {
          byId.putIfAbsent(id,
              () => {'id': id, 'full_name': m['full_name'], 'phone': m['phone']});
        }
      }
    } on ApiException {
      // same tolerance as above
    }
    if (mounted) {
      setState(() {
        _all = byId.values.toList()
          ..sort((a, b) => (a['full_name']?.toString() ?? '')
              .compareTo(b['full_name']?.toString() ?? ''));
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _q.isEmpty
        ? _all
        : _all
            .where((u) =>
                (u['full_name']?.toString() ?? '').contains(_q) ||
                (u['phone']?.toString() ?? '').contains(_q))
            .toList();
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: 480,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _q = v.trim()),
                decoration: InputDecoration(
                  labelText: 'ابحث بالاسم أو رقم الهاتف',
                  filled: true,
                  fillColor: S.field,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(color: T.goldDeep))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final u = shown[i];
                        return ListTile(
                          leading: const Icon(Icons.person_outline,
                              color: T.goldDeep),
                          title: Text(u['full_name']?.toString() ?? '',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700, color: S.text)),
                          subtitle: Text(u['phone']?.toString() ?? '',
                              style: TextStyle(color: S.muted)),
                          onTap: () => Navigator.of(context).pop(u),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
