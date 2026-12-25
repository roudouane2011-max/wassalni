import 'dart:convert';
import '../widgets/glass.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/driverx_api.dart';

/// Driver profile editing (owner, 2026-11-28): the driver proposes
/// changes to his personal + vehicle information, but NOTHING goes
/// live until the admin approves - the form therefore shows the
/// CURRENT official values, the pending request's state, and the
/// admin's rejection reason when there is one. The phone number is
/// not editable here by design (it is the login identity).
class DriverProfileEditScreen extends StatefulWidget {
  const DriverProfileEditScreen({super.key});

  @override
  State<DriverProfileEditScreen> createState() =>
      _DriverProfileEditScreenState();
}

class _DriverProfileEditScreenState extends State<DriverProfileEditScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _request;
  Uint8List? _photoBytes;
  String? _currentPhotoRef;

  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  final _email = TextEditingController();
  final _plate = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _year = TextEditingController();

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

  bool get _pending => _request?['status'] == 'pending';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _firstName, _lastName, _address, _city, _email,
      _plate, _make, _model, _color, _year,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final j = await getProfileRequest();
      final cur = (j['current'] as Map?)?.cast<String, dynamic>() ?? {};
      _firstName.text = cur['first_name']?.toString() ?? '';
      _lastName.text = cur['last_name']?.toString() ?? '';
      _address.text = cur['address']?.toString() ?? '';
      _city.text = cur['city']?.toString() ?? '';
      _email.text = cur['email']?.toString() ?? '';
      _plate.text = cur['plate']?.toString() ?? '';
      _make.text = cur['make']?.toString() ?? '';
      _model.text = cur['model']?.toString() ?? '';
      _color.text = cur['color']?.toString() ?? '';
      _year.text = cur['year']?.toString() ?? '';
      if (mounted) {
        setState(() {
          _request = (j['request'] as Map?)?.cast<String, dynamic>();
          _currentPhotoRef = cur['photo_ref']?.toString();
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

  Future<void> _pickPhoto() async {
    try {
      final x = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 512, imageQuality: 70);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > 400 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('الصورة كبيرة بزاف — اختر صورة أصغر')));
        }
        return;
      }
      setState(() => _photoBytes = bytes);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذّر اختيار الصورة')));
      }
    }
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      await submitProfileRequest({
        'firstName': _firstName.text.trim(),
        'lastName': _lastName.text.trim(),
        'address': _address.text.trim(),
        'city': _city.text.trim(),
        'email': _email.text.trim(),
        'plate': _plate.text.trim(),
        'make': _make.text.trim(),
        'model': _model.text.trim(),
        'color': _color.text.trim(),
        if (_year.text.trim().isNotEmpty)
          'year': int.tryParse(_year.text.trim()),
        if (_photoBytes != null) 'photoBase64': base64Encode(_photoBytes!),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('تبعث الطلب — الإدارة تراجعو قبل ما يتطبق')));
      }
      setState(() => _photoBytes = null);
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

  Widget _field(TextEditingController c, String label,
      {TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        enabled: !_pending,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: S.field,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _banner() {
    final r = _request;
    if (r == null) return const SizedBox.shrink();
    final changes = (r['changes'] as Map?)?.cast<String, dynamic>() ?? {};
    final changeLines = changes.entries
        .map((e) => e.key == 'photoRef'
            ? 'صورة شخصية جديدة'
            : '${_labels[e.key] ?? e.key}: ${e.value}')
        .join(' • ');
    if (r['status'] == 'pending') {
      return _bannerCard(
        color: T.goldDeep,
        icon: Icons.hourglass_top,
        title: 'طلبك عند الإدارة',
        body:
            'المعلومات الجديدة ما تتطبق حتى توافق الإدارة.\n$changeLines',
      );
    }
    if (r['status'] == 'rejected') {
      return _bannerCard(
        color: T.danger,
        icon: Icons.cancel_outlined,
        title: 'ترفض آخر طلب تعديل',
        body: 'السبب: ${r['adminNote'] ?? ''}\nصحّح وابعث طلب جديد.',
      );
    }
    return _bannerCard(
      color: T.success,
      icon: Icons.check_circle_outline,
      title: 'آخر طلب: تمت الموافقة عليه',
      body: 'معلوماتك الرسمية محدّثة.',
    );
  }

  Widget _bannerCard(
      {required Color color,
      required IconData icon,
      required String title,
      required String body}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(13),
      decoration: glassCardDeco(radius: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: S.text)),
                const SizedBox(height: 3),
                Text(body, style: TextStyle(fontSize: 12.5, color: S.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'تعديل معلوماتي'),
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
                    _banner(),
                    Center(
                      child: GestureDetector(
                        onTap: _pending ? null : _pickPhoto,
                        child: CircleAvatar(
                          radius: 42,
                          backgroundColor: S.field,
                          backgroundImage: _photoBytes != null
                              ? MemoryImage(_photoBytes!)
                              : (_currentPhotoRef != null
                                  ? NetworkImage(
                                      '$kApiBase/uploads/$_currentPhotoRef')
                                  : null) as ImageProvider?,
                          child: _photoBytes == null && _currentPhotoRef == null
                              ? Icon(Icons.person, size: 40, color: S.muted)
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: Text(
                          _photoBytes != null
                              ? 'صورة جديدة — تُستبدل بعد موافقة الإدارة'
                              : 'اضغط لتغيير الصورة',
                          style: TextStyle(fontSize: 12, color: S.muted)),
                    ),
                    const SizedBox(height: 16),
                    Text('المعلومات الشخصية',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: S.text)),
                    const SizedBox(height: 10),
                    _field(_firstName, 'الاسم'),
                    _field(_lastName, 'اللقب'),
                    _field(_address, 'العنوان'),
                    _field(_city, 'المدينة'),
                    _field(_email, 'البريد الإلكتروني',
                        keyboard: TextInputType.emailAddress),
                    const SizedBox(height: 8),
                    Text('السيارة',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: S.text)),
                    const SizedBox(height: 10),
                    _field(_plate, 'رقم اللوحة'),
                    _field(_make, 'النوع (مثال: Hyundai)'),
                    _field(_model, 'الموديل (مثال: Accent)'),
                    _field(_color, 'اللون'),
                    _field(_year, 'السنة',
                        keyboard: TextInputType.number),
                    const SizedBox(height: 6),
                    Text(
                        'رقم الهاتف ما يتبدلش من هنا — هو مفتاح الدخول، تغييره عند الإدارة.',
                        style: TextStyle(fontSize: 12, color: S.muted)),
                    const SizedBox(height: 12),
                    if (!_pending)
                      Container(
                        decoration: BoxDecoration(
                            gradient: T.goldGradient,
                            borderRadius: BorderRadius.circular(12)),
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            minimumSize: const Size.fromHeight(47),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _busy ? null : _submit,
                          child: Text('ابعث طلب التعديل',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, color: T.ink)),
                        ),
                      ),
                  ],
                ),
    );
  }
}
