import 'package:flutter/material.dart';
import '../core/api_client.dart';
import '../core/theme_mode.dart';
import '../core/tokens.dart';
import '../widgets/glass.dart';

/// Account deletion (Stage B, 2026-12-19 - Apple Guideline
/// 5.1.1(v) blocker closed server-side in Stage A): the user
/// types the confirmation word «حذف», the screen calls
/// DELETE /me, and the server's own refusal message is shown
/// as-is (active ride, or a positive wallet balance - the
/// owner's rule: we never eat anyone's money). On success the
/// caller logs out to the entry door; the phone number may
/// register again later as a brand-new account.
class DeleteAccountScreen extends StatefulWidget {
  /// Runs after the server confirms the deletion: clears the
  /// session and returns to the entry door (HomeScreen._logout).
  final VoidCallback onDeleted;
  const DeleteAccountScreen({super.key, required this.onDeleted});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _armed => _confirm.text.trim() == 'حذف';

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (!_armed || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.request('DELETE', '/me');
      if (!mounted) return;
      widget.onDeleted();
    } on ApiException catch (e) {
      // The server's message verbatim: it names the exact blocker
      // (ride in progress / wallet balance to settle first).
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.messageAr;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'تعذر الاتصال بالخادم، تحقق من الاتصال وحاول مجدداً';
        });
      }
    }
  }

  Widget _point(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: T.goldDeep),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 14, height: 1.6, color: S.text)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'حذف الحساب'),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                decoration: glassCardDeco(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded,
                            size: 22, color: T.danger),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text('حذف نهائي لا يمكن التراجع عنه',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: S.text)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _point(Icons.person_off_outlined,
                        'يُحذف اسمك ورقم هاتفك وصورتك وعنوانك من حسابك، وتخرج من التطبيق فوراً.'),
                    _point(Icons.receipt_long_outlined,
                        'سجلات الرحلات والمحاسبة تبقى محفوظة بدون اسمك أو رقمك، كما يفرضه القانون.'),
                    _point(Icons.account_balance_wallet_outlined,
                        'إذا كان في محفظتك رصيد موجب، يُرفض الحذف حتى تسوّيه مع الإدارة — مالك ما يضيعش.'),
                    _point(Icons.directions_car_outlined,
                        'إذا كانت عندك رحلة جارية، كمّلها أو ألغِها أولاً ثم احذف الحساب.'),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text('للتأكيد، اكتب كلمة «حذف» في الخانة التحتانية:',
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: S.text)),
              const SizedBox(height: 10),
              TextField(
                controller: _confirm,
                enabled: !_busy,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: S.text),
                decoration: InputDecoration(
                  hintText: 'حذف',
                  hintStyle: TextStyle(color: S.muted),
                  filled: true,
                  fillColor: S.field,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: S.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: S.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: T.goldDeep),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: T.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: T.danger.withValues(alpha: 0.45)),
                  ),
                  child: Text(_error!,
                      style: TextStyle(
                          fontSize: 14, height: 1.55, color: S.error)),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                height: 54,
                child: FilledButton(
                  onPressed: (_armed && !_busy) ? _delete : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: T.danger,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor:
                        T.danger.withValues(alpha: 0.35),
                    disabledForegroundColor: Colors.white70,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.4, color: Colors.white),
                        )
                      : const Text('احذف حسابي نهائياً',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text('رجوع — ما نحذفش',
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: S.muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
