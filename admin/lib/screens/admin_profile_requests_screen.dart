import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';

/// Driver profile edit requests (owner, 2026-11-28): a driver
/// proposes changes to his personal / vehicle information; the LIVE
/// data stays untouched until here - approve applies it atomically,
/// reject sends it back with a written reason. Changed fields are
/// shown old → new; a proposed photo is previewed next to the
/// current one so nobody approves a face blind.
class AdminProfileRequestsScreen extends StatefulWidget {
  const AdminProfileRequestsScreen({super.key});

  @override
  State<AdminProfileRequestsScreen> createState() =>
      _AdminProfileRequestsScreenState();
}

class _AdminProfileRequestsScreenState
    extends State<AdminProfileRequestsScreen> {
  List<dynamic> _items = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  static const _labels = {
    'firstName': 'الاسم',
    'lastName': 'اللقب',
    'address': 'العنوان',
    'city': 'المدينة',
    'email': 'البريد الإلكتروني',
    'plate': 'رقم اللوحة',
    'make': 'نوع السيارة',
    'model': 'الموديل',
    'color': 'اللون',
    'year': 'السنة',
    'photoRef': 'الصورة الشخصية',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final j = await api.request('GET', '/admin/profile-requests');
      if (mounted) {
        setState(() {
          _items = (j['requests'] as List?) ?? [];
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

  Future<void> _approve(int id) async {
    final ok = await confirmDialog(context,
        title: 'موافقة على التعديل',
        body: 'المعلومات الجديدة تولي هي الرسمية عند السائق.',
        confirmLabel: 'موافقة');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await api.request('POST', '/admin/profile-requests/$id/approve');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تطبق التعديل')));
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.messageAr)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject(int id) async {
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: S.card,
        title: Text('رفض التعديل',
            style: TextStyle(color: S.text, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: noteCtrl,
          maxLength: 300,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: 'سبب الرفض (يوصل للسائق)',
            filled: true,
            fillColor: S.field,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('رجوع'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('رفض'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (noteCtrl.text.trim().length < 2) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('سبب الرفض لازم')));
      }
      return;
    }
    setState(() => _busy = true);
    try {
      await api.request('POST', '/admin/profile-requests/$id/reject',
          body: {'note': noteCtrl.text.trim()});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('ترفض الطلب')));
      }
      await _load();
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

  Widget _photoThumb(String label, ImageProvider? img) {
    return Column(
      children: [
        Container(
          width: 74,
          height: 74,
          decoration: BoxDecoration(
            color: S.field,
            borderRadius: BorderRadius.circular(14),
            image: img != null
                ? DecorationImage(image: img, fit: BoxFit.cover)
                : null,
          ),
          child: img == null
              ? Icon(Icons.person, color: S.muted, size: 30)
              : null,
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 11.5, color: S.muted)),
      ],
    );
  }

  Widget _requestCard(Map<String, dynamic> r) {
    final changes = (r['changes'] as Map?)?.cast<String, dynamic>() ?? {};
    final current = (r['current'] as Map?)?.cast<String, dynamic>() ?? {};
    final status = r['status']?.toString() ?? 'pending';
    final pending = status == 'pending';
    final statusText = pending
        ? 'معلّق'
        : status == 'approved'
            ? 'مقبول'
            : 'مرفوض';
    final statusColor = pending
        ? T.goldDeep
        : status == 'approved'
            ? T.success
            : T.danger;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: adminGlassDeco(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.manage_accounts, color: T.goldDeep, size: 21),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    '${r['driverName'] ?? ''} • ${r['driverPhone'] ?? ''}',
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: S.text)),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(statusText,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: statusColor)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(_fmtDate(r['createdAt']),
              style: TextStyle(fontSize: 12, color: S.muted)),
          const SizedBox(height: 10),
          for (final e in changes.entries)
            if (e.key != 'photoRef')
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 108,
                      child: Text(_labels[e.key] ?? e.key,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: S.muted)),
                    ),
                    Expanded(
                      child: Text(
                          '${current[e.key] ?? '—'} ← ${e.value}',
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: S.text)),
                    ),
                  ],
                ),
              ),
          if (changes.containsKey('photoRef')) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _photoThumb(
                    'الحالية',
                    current['photoRef'] != null
                        ? NetworkImage(
                            '$kApiBase/uploads/${current['photoRef']}')
                        : null),
                Icon(Icons.arrow_forward, color: S.muted, size: 20),
                _photoThumb(
                    'المقترحة',
                    NetworkImage(
                        '$kApiBase/admin/profile-requests/${r['id']}/photo',
                        headers: {
                          if (api.accessToken != null)
                            'Authorization': 'Bearer ${api.accessToken}',
                        })),
              ],
            ),
          ],
          if (status == 'rejected' && r['adminNote'] != null) ...[
            const SizedBox(height: 8),
            Text('سبب الرفض: ${r['adminNote']}',
                style: const TextStyle(fontSize: 12.5, color: T.danger)),
          ],
          if (pending) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                        gradient: T.goldGradient,
                        borderRadius: BorderRadius.circular(11)),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: _busy ? null : () => _approve(r['id'] as int),
                      child: Text('موافقة وتطبيق',
                          style: TextStyle(
                              fontWeight: FontWeight.w800, color: S.text)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: T.danger,
                      side: const BorderSide(color: T.danger),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11)),
                    ),
                    onPressed: _busy ? null : () => _reject(r['id'] as int),
                    child: const Text('رفض',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('طلبات تعديل السائقين'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: T.goldDeep))
          : _error != null
              ? Center(
                  child: Text(_error!,
                      style: const TextStyle(
                          color: T.danger, fontWeight: FontWeight.w700)))
              : _items.isEmpty
                  ? Center(
                      child: Text('لا طلبات تعديل',
                          style: TextStyle(fontSize: 14.5, color: S.muted)))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
                      children: [
                        for (final raw in _items)
                          _requestCard((raw as Map).cast<String, dynamic>()),
                      ],
                    ),
    );
  }
}
