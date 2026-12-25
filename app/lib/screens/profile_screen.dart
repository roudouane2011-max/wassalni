import '../widgets/glass.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import 'home_screen.dart';
import 'policy_screen.dart';

/// Profile completion - shown right after OTP login until the profile is
/// complete (owner spec 2026-11-18): first name, last name, address and
/// city are mandatory; the photo AND the email are optional (email made
/// optional by the owner 2026-12-01 - some people have none). The gate
/// has no skip: the form must be submitted before entering (2026-12-01).
class ProfileScreen extends StatefulWidget {
  final Map<String, dynamic> user;

  /// True when opened from the passenger menu (البروفيل): saving pops
  /// back with the updated user instead of resetting to HomeScreen.
  final bool fromMenu;

  /// The door the user entered through ('passenger' | 'driver'); it
  /// decides the landing surface after the profile is saved.
  final String? entryRole;
  const ProfileScreen(
      {super.key, required this.user, this.fromMenu = false, this.entryRole});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

/// The post-login gate: incomplete profile -> this screen, else home.
Widget gateForUser(Map<String, dynamic> user, {String? entryRole}) =>
    user['profileComplete'] == true
        ? HomeScreen(user: user, entryRole: entryRole)
        : ProfileScreen(user: user, entryRole: entryRole);

class _ProfileScreenState extends State<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _first = TextEditingController(text: widget.user['firstName'] ?? '');
  late final _last = TextEditingController(text: widget.user['lastName'] ?? '');
  late final _address = TextEditingController(text: widget.user['address'] ?? '');
  late final _city = TextEditingController(text: widget.user['city'] ?? 'المنيعة');
  late final _email = TextEditingController(text: widget.user['email'] ?? '');
  Uint8List? _photoBytes;
  bool _busy = false;
  String? _error;

  /// Terms consent (owner, 2026-12-01): in gate mode the save button
  /// stays DISABLED until this is ticked - «لا تفعّل الموافقة حتى
  /// يقبل الشروط». The server enforces the same rule and stamps
  /// users.terms_accepted_at.
  bool _agreed = false;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _address.dispose();
    _city.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final x = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 512, imageQuality: 70);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > 400 * 1024) {
        setState(() => _error = 'الصورة كبيرة بزاف — اختر صورة أصغر');
        return;
      }
      setState(() {
        _photoBytes = bytes;
        _error = null;
      });
    } catch (_) {
      setState(() => _error = 'تعذّر اختيار الصورة');
    }
  }

  String? _required(String? v) =>
      (v == null || v.trim().length < 2) ? 'هذا الحقل إجباري' : null;

  // Email is OPTIONAL (owner, 2026-12-01: some people have none) -
  // an empty field passes; a filled one must be a valid address.
  String? _emailValid(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final ok = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(v.trim());
    return ok ? null : 'البريد الإلكتروني غير صحيح';
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await api.updateProfile({
        'firstName': _first.text.trim(),
        'lastName': _last.text.trim(),
        'address': _address.text.trim(),
        'city': _city.text.trim(),
        'email': _email.text.trim(),
        if (!widget.fromMenu) 'termsAccepted': true,
        if (_photoBytes != null) 'photoBase64': base64Encode(_photoBytes!),
      });
      if (!mounted) return;
      if (widget.fromMenu) {
        Navigator.of(context).pop(updated);
        return;
      }
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
            builder: (_) =>
                HomeScreen(user: updated, entryRole: widget.entryRole)),
        (_) => false,
      );
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.messageAr;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'حدث خطأ — حاول مجدداً';
          _busy = false;
        });
      }
    }
  }

  Widget _field(String label, TextEditingController c,
      {TextInputType? kb,
      String? Function(String?)? validator,
      bool optional = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: c,
        keyboardType: kb,
        validator: validator ?? _required,
        style: TextStyle(color: S.text, fontSize: 16),
        decoration: InputDecoration(
          labelText: optional ? '$label (اختياري)' : '$label *',
          labelStyle: TextStyle(color: S.softText),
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
            borderSide: const BorderSide(color: T.gold, width: 1.6),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'البروفيل'),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.fromMenu ? 'بروفايلي' : 'أكمل معلوماتك',
                  style: TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w800, color: S.text),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.fromMenu
                      ? 'هادي معلوماتك المسجلة — عدّلها إذا حبيت واضغط حفظ. الرجوع للخريطة ما يحتاجش الحفظ.'
                      : 'معلوماتك تظهر للسائق عند قبول رحلتك. الحقول بنجمة إجبارية — لازم تكملها باش تستعمل التطبيق.',
                  style: TextStyle(fontSize: 14, color: S.softText),
                ),
                const SizedBox(height: 22),
                Center(
                  child: GestureDetector(
                    onTap: _pickPhoto,
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 44,
                          backgroundColor: S.field,
                          backgroundImage:
                              _photoBytes != null ? MemoryImage(_photoBytes!) : null,
                          child: _photoBytes == null
                              ? Image.asset('assets/images/icon-pin.png', height: 52)
                              : null,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'الصورة (اختيارية) — اضغط للاختيار',
                          style: TextStyle(fontSize: 13, color: T.goldDeep),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                _field('الاسم', _first),
                _field('اللقب', _last),
                _field('العنوان', _address),
                _field('المدينة', _city),
                _field('البريد الإلكتروني', _email,
                    kb: TextInputType.emailAddress,
                    validator: _emailValid,
                    optional: true),
                if (!widget.fromMenu) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: S.field,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: _agreed ? T.gold : S.border,
                          width: _agreed ? 1.6 : 1),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: _agreed,
                          activeColor: T.gold,
                          checkColor: T.ink,
                          onChanged: (v) =>
                              setState(() => _agreed = v ?? false),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => const PolicyScreen()),
                            ),
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                'أوافق على شروط الاستعمال وسياسة الخصوصية — اضغط هنا لقراءتها',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: S.text,
                                    decoration: TextDecoration.underline,
                                    decorationColor: T.goldDeep),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: S.error, fontSize: 14)),
                  ),
                SizedBox(
                  height: 54,
                  child: ElevatedButton(
                    onPressed:
                        (_busy || (!widget.fromMenu && !_agreed))
                            ? null
                            : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: T.gold,
                      foregroundColor: T.ink,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    child: _busy
                        ? const CircularProgressIndicator(color: T.ink, strokeWidth: 2.5)
                        : Text(widget.fromMenu ? 'حفظ' : 'حفظ ومتابعة',
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                ),
                if (widget.fromMenu) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: S.text,
                        side: BorderSide(color: S.border),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text('رجوع للخريطة',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
                // The GATE has NO exit (owner, 2026-12-01): after the
                // 2026-11-30 signup wave left 20 accounts nameless, the
                // skip-to-map button was removed — an incomplete
                // profile (new signup or an old one) must submit the
                // form (الاسم، اللقب، العنوان، المدينة، البريد) before
                // entering. The fromMenu edit above keeps its exit:
                // that profile is already complete by definition.
              ],
            ),
          ),
        ),
      ),
    );
  }
}
