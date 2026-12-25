import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import 'otp_screen.dart';

/// Phone login (model set 3 + L2 pattern): adaptive day/night card,
/// WhatsApp OTP. Errors are always visible - no silent failures.
class LoginScreen extends StatefulWidget {
  final String intendedRole;
  const LoginScreen({super.key, required this.intendedRole});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  bool _sending = false;
  String? _error;

  String get _normalized {
    var d = _phone.text.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('00213')) d = d.substring(2);
    if (d.startsWith('213')) d = d.substring(3);
    if (d.startsWith('0')) d = d.substring(1);
    return d; // 9 digits expected, server validates
  }

  Future<void> _send() async {
    final local = _normalized;
    if (local.length != 9) {
      setState(() => _error = 'اكتب رقم هاتف صحيح (9 أرقام بعد الصفر)');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await api.sendOtp('0$local');
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => OtpScreen(phone: '0$local', intendedRole: widget.intendedRole),
        ),
      );
    } on ApiException catch (e) {
      setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: S.text),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'الدخول برقم الهاتف',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: S.text),
              ),
              const SizedBox(height: 6),
              Text(
                'نرسلولك رمز من 6 أرقام في واتساب',
                style: TextStyle(fontSize: 14, color: S.softText),
              ),
              const SizedBox(height: 26),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: S.card,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: S.border),
                  boxShadow: S.shadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('رقم الهاتف',
                        style: TextStyle(color: S.muted, fontSize: 13)),
                    const SizedBox(height: 8),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        maxLength: 10,
                        style: TextStyle(
                            color: S.text, fontSize: 19, letterSpacing: 1.5),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: '06xx xx xx xx',
                          hintStyle: TextStyle(color: S.muted),
                          prefixText: '+213 ',
                          prefixStyle: const TextStyle(
                              color: T.gold, fontSize: 17, fontWeight: FontWeight.w700),
                          filled: true,
                          fillColor: S.field,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!,
                          style: TextStyle(color: S.error, fontSize: 14)),
                    ],
                        const SizedBox(height: 18),
                        SizedBox(
                          height: 54,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: T.goldGradient,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16)),
                              ),
                              onPressed: _sending ? null : _send,
                              child: _sending
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                          color: T.ink, strokeWidth: 2.5),
                                    )
                                  : const Text(
                                      'أرسل رمز التحقق',
                                      style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          color: T.ink),
                                    ),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
