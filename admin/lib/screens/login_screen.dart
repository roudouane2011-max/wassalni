import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';

/// Admin login: phone -> OTP -> the account MUST have role 'admin'
/// (owner decision 2026-11-20: a separate admin app). A non-admin
/// account is rejected here and its tokens are wiped.
class AdminLoginScreen extends StatefulWidget {
  final void Function(Map<String, dynamic> user) onLoggedIn;
  const AdminLoginScreen({super.key, required this.onLoggedIn});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _fullPhone {
    var d = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('213')) d = d.substring(3);
    if (d.startsWith('0')) d = d.substring(1);
    return '+213$d';
  }

  Future<void> _send() async {
    if (_phone.text.replaceAll(RegExp(r'\D'), '').length < 9) {
      setState(() => _error = 'اكتب رقم هاتف صحيح');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.sendOtp(_fullPhone);
      if (mounted) {
        setState(() {
          _sent = true;
          _busy = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _busy = false;
        });
      }
    }
  }

  Future<void> _verify() async {
    if (_code.text.trim().length < 4) {
      setState(() => _error = 'اكتب رمز التحقق');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await api.verifyOtp(_fullPhone, _code.text.trim());
      if (user['role'] != 'admin') {
        await api.clearTokens();
        if (mounted) {
          setState(() {
            _error = 'هذا الحساب ليس حساب إدارة';
            _busy = false;
            _sent = false;
            _code.clear();
          });
        }
        return;
      }
      if (mounted) widget.onLoggedIn(user);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.admin_panel_settings,
                    size: 54, color: T.goldDeep),
                const SizedBox(height: 12),
                Text('إدارة وصلني',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: S.text)),
                const SizedBox(height: 6),
                Text('لوحة تحكم الإدارة — الدخول لحسابات الإدارة فقط',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: S.muted)),
                const SizedBox(height: 26),
                Text('رقم الهاتف',
                    style: TextStyle(fontSize: 13, color: S.muted)),
                const SizedBox(height: 5),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  enabled: !_sent,
                  style: TextStyle(fontSize: 16, color: S.text),
                  decoration: fieldDeco('06xx xx xx xx'),
                ),
                if (_sent) ...[
                  const SizedBox(height: 14),
                  Text('رمز التحقق',
                      style: TextStyle(fontSize: 13, color: S.muted)),
                  const SizedBox(height: 5),
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 4,
                        color: S.text),
                    decoration: fieldDeco('••••••'),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: S.error)),
                ],
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: _busy ? null : (_sent ? _verify : _send),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: T.gold,
                    foregroundColor: T.ink,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13)),
                  ),
                  child: _busy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                              color: T.ink, strokeWidth: 2.5))
                      : Text(_sent ? 'دخول' : 'إرسال الرمز',
                          style: const TextStyle(
                              fontSize: 15.5, fontWeight: FontWeight.w800)),
                ),
                if (_sent)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _sent = false;
                              _code.clear();
                              _error = null;
                            }),
                    child: Text('بدّل الرقم',
                        style: TextStyle(color: S.muted)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
