import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/crash.dart';
import 'profile_screen.dart';

/// OTP V2 - the adopted pattern (identical across our apps, only the centre
/// icon changes): emerald liquid rises in each cell as you type, 60 s resend
/// lock, shake on error, success merges the cells into one emerald seal
/// with a drawn check.
class OtpScreen extends StatefulWidget {
  final String phone;
  final String intendedRole;
  const OtpScreen({super.key, required this.phone, required this.intendedRole});

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _input = TextEditingController();
  final _focus = FocusNode();
  late final AnimationController _shake;
  int _resendIn = 60;
  Timer? _timer;
  bool _verifying = false;
  bool _success = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _shake = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 420));
    _startTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  /// Re-show the keyboard after the app returns from the background
  /// (the user went to WhatsApp to read the rest of the code). A plain
  /// requestFocus() is a no-op when the node still holds focus but the
  /// system dismissed the IME - so drop focus first, then re-take it.
  void _refocus() {
    if (_success || _verifying) return;
    if (_focus.hasFocus) {
      _focus.unfocus();
      Future.delayed(const Duration(milliseconds: 60), () {
        if (mounted) _focus.requestFocus();
      });
    } else {
      _focus.requestFocus();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refocus();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _resendIn = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _shake.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _onChanged(String v) async {
    setState(() => _error = null);
    if (v.length < 6 || _verifying || _success) return;
    setState(() => _verifying = true);
    try {
      final user = await api.verifyOtp(widget.phone, v);
      if (!mounted) return;
      // The chosen door decides the landing surface (owner rule) and
      // is remembered with the session for silent restores.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('entry_role', widget.intendedRole);
      CrashService.tagUser(
          id: (user['id'] as num).toInt(), role: widget.intendedRole);
      setState(() => _success = true);
      await Future.delayed(const Duration(milliseconds: 1100));
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
            builder: (_) => gateForUser(user, entryRole: widget.intendedRole)),
        (_) => false,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _verifying = false;
      });
      _shake.forward(from: 0);
      _input.clear();
    }
  }

  Future<void> _resend() async {
    if (_resendIn > 0) return;
    try {
      await api.sendOtp(widget.phone);
      _startTimer();
    } on ApiException catch (e) {
      setState(() => _error = e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _input.text;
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
                'رمز التحقق',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: S.text),
              ),
              const SizedBox(height: 6),
              Text(
                'بعتنالك رمز من 6 أرقام في واتساب على ${widget.phone}',
                style: TextStyle(fontSize: 14, color: S.softText),
              ),
              const SizedBox(height: 34),
              AnimatedBuilder(
                animation: _shake,
                builder: (context, child) {
                  final dx = _shake.isAnimating
                      ? 10 * (1 - _shake.value) *
                          (DateTime.now().millisecond % 2 == 0 ? 1 : -1)
                      : 0.0;
                  return Transform.translate(offset: Offset(dx, 0), child: child);
                },
                child: _success
                    ? _seal()
                    : Stack(
                        children: [
                          _cells(code),
                          // The real input sits invisibly ON the cells:
                          // any tap on a cell lands on the field itself,
                          // so the keyboard always opens - also after
                          // returning from another app. No borders, no
                          // underline (the old height-0 field painted
                          // its gold focused underline under the cells).
                          Positioned.fill(
                            child: Opacity(
                              opacity: 0,
                              child: TextField(
                                controller: _input,
                                focusNode: _focus,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                showCursor: false,
                                enableInteractiveSelection: false,
                                onChanged: _onChanged,
                                style: const TextStyle(
                                    color: Colors.transparent, fontSize: 1),
                                cursorColor: Colors.transparent,
                                decoration: const InputDecoration(
                                  counterText: '',
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 8),
              if (_error != null)
                Text(_error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: S.error, fontSize: 14)),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _resendIn > 0 ? null : _resend,
                child: Text(
                  _resendIn > 0
                      ? 'إعادة الإرسال بعد $_resendIn ثانية'
                      : 'إعادة إرسال الرمز',
                  style: TextStyle(
                    color: _resendIn > 0 ? S.muted : T.goldDeep,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_verifying)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Center(
                    child: CircularProgressIndicator(color: T.emerald, strokeWidth: 2.5),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cells(String code) {
    return Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(6, (i) {
            final filled = i < code.length;
            final current = i == code.length;
            return Container(
              width: 48,
              height: 60,
              decoration: BoxDecoration(
                color: S.field,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: current ? T.emerald : S.border,
                  width: current ? 1.6 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOut,
                      height: filled ? 60 : (current ? 14 : 0),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [T.emeraldLight, T.emeraldDeep],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        filled ? code[i] : '',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
    );
  }

  Widget _seal() {
    return Center(
      child: Container(
        width: 84,
        height: 84,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: [T.emeraldLight, T.emeraldDeep],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: const Icon(Icons.check, color: Colors.white, size: 44),
      ),
    );
  }
}
