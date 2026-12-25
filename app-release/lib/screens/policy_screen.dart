import 'package:flutter/material.dart';
import '../core/api_client.dart';
import '../core/theme_mode.dart';
import '../widgets/glass.dart';

/// شروط استعمال تطبيق وصلني58 وسياسة الخصوصية (owner, 2026-12-01).
/// Framing (owner, 2026-12-01): the text is written in NEUTRAL
/// delivery language - the platform intermediates a «خدمة توصيل»
/// (moving the requester or his goods from a point to a point)
/// without ever specifying passenger transport or parcel delivery,
/// because Algerian transport law is strict. Parties are «طالب
/// الخدمة» and «مقدم الخدمة»; the operational rules mirror the app's
/// REAL live rules (pricing, cancel/waiting fees, 10% commission,
/// points cycle, provider documents) with amounts marked «حالياً»
/// because the admin can tune them - the app display governs.
///
/// Text source (owner, 2026-12-03): the screen renders the SERVER
/// text (settings key 'policy', edited from the admin app, served
/// in GET /me/config) whenever it is present, so a wording change
/// needs no app release; the bundled sections below are only the
/// fallback for an unreachable server or an empty setting. The
/// screen is reachable from the profile-gate consent link - the
/// ☰ menu entries were removed the same day on the owner's order.
class PolicyScreen extends StatefulWidget {
  const PolicyScreen({super.key});

  @override
  State<PolicyScreen> createState() => _PolicyScreenState();
}

class _PolicyScreenState extends State<PolicyScreen> {
  List<(String, String)> _sections = _bundled;
  String _dateLabel = '1 ديسمبر 2026';

  static const _bundled = <(String, String)>[
    (
      '1) واش هي وصلني',
      'وصلني58 منصة تقنية لخدمات التوصيل في ولاية المنيعة (المنيعة، حاسي '
          'القارة وما جاورها)، تربط طالبي خدمة التوصيل — نقل طالب الخدمة '
          'أو أغراضه من نقطة إلى نقطة — بمقدمي خدمة مستقلين مسجلين لديها. '
          'وصلني وسيط تقني لا يقدّم خدمة التوصيل بنفسه: اتفاق التوصيل يتم '
          'بين طالب الخدمة ومقدمها، والمنصة تنظّم الطلب والتسعير والتقييم.',
    ),
    (
      '2) الحساب والتسجيل',
      'التسجيل برقم هاتف ورمز تأكيد. لإكمال الحساب: الاسم واللقب والعنوان '
          'والمدينة إجبارية، والبريد الإلكتروني والصورة اختياريان. أنت مسؤول '
          'عن صحة معلوماتك وعن كل نشاط يتم من حسابك. يُمنع إنشاء حسابات '
          'وهمية أو انتحال هوية الغير.',
    ),
    (
      '3) الأسعار والدفع',
      'سعر عملية التوصيل يُحسب قبل الطلب (مبلغ الانطلاق + المسافة + رسم '
          'الاقتراب) ويظهر لك مبلغاً واحداً كاملاً قبل التأكيد، ويُثبَّت '
          'عند إرسال الطلب — لا يتغيّر بعد قبول مقدم الخدمة. قد تُطبَّق '
          'زيادة معلنة في أوقات الذروة (حالياً: الليل 22:00–06:00 '
          'والقيلولة 13:00–16:00 بنسبة +20%). الدفع نقداً لمقدم الخدمة '
          'أو من اشتراك مفعَّل. تعريفة التطبيق المعروضة وقت الطلب هي '
          'المرجع عند أي اختلاف.',
    ),
    (
      '4) الإلغاء والانتظار',
      'الإلغاء خلال دقيقتين من إرسال الطلب مجاني. بعد قبول مقدم الخدمة، '
          'إلغاء طالب الخدمة يرتّب رسماً (حالياً 100 دج، منها 80 دج '
          'لمقدم الخدمة). بعد وصول مقدم الخدمة إلى نقطة الاستلام: خمس '
          'دقائق انتظار مجانية، ثم رسم انتظار (حالياً 10 دج للدقيقة) '
          'يذهب كاملاً لمقدم الخدمة. الرسوم غير المدفوعة تُسجَّل في '
          'محفظتك كرصيد سالب.',
    ),
    (
      '5) محفظة مقدم الخدمة والعمولة',
      'في عمليات التوصيل النقدية يبقى مبلغ العملية كاملاً عند مقدم '
          'الخدمة، وتُقتطع من محفظته عمولة المنصة (حالياً 10% من سعر '
          'العملية). الشحن نقداً أو عبر BaridiMob لدى الإدارة. يمكن أن '
          'يصبح الرصيد سالباً عند إتمام عملية، لكن قبول طلبات جديدة '
          'يتوقف إذا نزل الرصيد عن الحد الأدنى المعلن (حالياً 50 دج).',
    ),
    (
      '6) النقاط',
      'تُكسب النقاط من عمليات التوصيل النقدية المكتملة، وتُستعمل كخصم '
          'عند الدفع (1 نقطة = 1 دج، حتى 50% من سعر العملية، وبحد أدنى '
          '50 نقطة). النقاط تنتهي صلاحيتها بانتهاء دورتها الأسبوعية، '
          'ولا تُستبدل نقداً ولا تُنقل لحساب آخر.',
    ),
    (
      '7) الاشتراكات والحجز المسبق',
      'الاشتراك باقة عمليات توصيل بسعر ثابت يُدفع من محفظة طالب '
          'الخدمة، ولا يمكن تفعيل أكثر من اشتراك واحد في نفس الوقت. '
          'الحجز المسبق طلب توصيل مجدول يُسعَّر ويُثبَّت وقت الحجز، '
          'ويُلغى من نفس صفحة حجوزاتك قبل التنفيذ.',
    ),
    (
      '8) مقدمو الخدمة والوثائق والاعتماد',
      'التسجيل كمقدم خدمة يتطلب بيانات وسيلة النقل كاملة (اللوحة، '
          'النوع، الموديل، اللون، سنة الصنع) ووثائق: رخصة السياقة '
          'والبطاقة الرمادية وصورة وسيلة النقل (الصورة إجبارية) '
          'والتأمين. الاعتماد قرار للإدارة بعد مراجعة الوثائق، ويجوز '
          'للإدارة طلب تحديث أي وثيقة منتهية. تقديم وثائق مزوّرة يؤدي '
          'إلى إيقاف فوري.',
    ),
    (
      '9) قواعد الاستعمال والسلامة',
      'يُمنع التلاعب بالموقع أو بالأسعار، إرسال طلبات وهمية، إزعاج أو '
          'تهديد الطرف الآخر، أو استعمال التطبيق لأغراض غير قانونية. '
          'عند الخطر استعمل زر الاستغاثة (SOS) واتصل بمصالح الأمن. '
          'قيّم الطرف الآخر بصدق بعد كل عملية.',
    ),
    (
      '10) الإيقاف وإنهاء الحساب',
      'يحق للإدارة إيقاف أي حساب يخالف هذه الشروط أو يسيء استعمال '
          'الخدمة، مع إشعار صاحبه بسبب الإيقاف متى أمكن. يمكنك طلب حذف '
          'حسابك بالتواصل معنا من داخل التطبيق.',
    ),
    (
      '11) الخصوصية والبيانات',
      'نجمع: رقم الهاتف، الاسم واللقب والعنوان والمدينة، موقعك أثناء '
          'استعمال الخدمة (موقع مقدم الخدمة أثناء اتصاله، وموقع طالب '
          'الخدمة أثناء تنفيذ طلبه يظهر لمقدم الخدمة المعيَّن له)، '
          'وثائق مقدم الخدمة، وسجل الطلبات والمدفوعات. نستعمل هذه '
          'البيانات لتشغيل الخدمة والسلامة والدعم فقط، ولا نبيعها لأي '
          'طرف ثالث. صور الوثائق لا يطّلع عليها إلا إدارة المنصة لغرض '
          'المراجعة. يمكنك طلب تصحيح بياناتك في أي وقت من صفحة '
          'البروفيل أو بالتواصل معنا.',
    ),
    (
      '12) حدود المسؤولية',
      'المنصة وسيط تقني: لا تملك وسائل النقل ولا توظّف مقدمي الخدمة، '
          'ووظيفتها هي الربط بين طالب الخدمة ومقدمها فقط. المنصة غير '
          'مسؤولة عن فقدان أو تلف الأغراض المنقولة أثناء عملية '
          'التوصيل، ومسؤولية تنفيذ العملية وسلامة الطرفين والأغراض '
          'أثناءها تقع على طرفيها. نبذل جهداً معقولاً لضمان استمرارية '
          'الخدمة دون ضمان عدم الانقطاع.',
    ),
    (
      '13) تعديل الشروط',
      'أي تعديل على هذه الشروط يُنشر في التطبيق، واستمرارك في استعمال '
          'الخدمة بعد النشر يعني قبولك النسخة الجديدة.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final r = await api.request('GET', '/me/config');
      final p = (r['policy'] as Map?)?.cast<String, dynamic>();
      final raw = (p?['sections'] as List?) ?? const [];
      final sections = <(String, String)>[
        for (final s in raw)
          if (s is Map && s['h'] is String && s['b'] is String)
            (s['h'] as String, s['b'] as String),
      ];
      if (sections.isEmpty || !mounted) return;
      setState(() {
        _sections = sections;
        final d = p?['date_label'];
        if (d is String && d.trim().isNotEmpty) _dateLabel = d.trim();
      });
    } catch (_) {
      // Bundled text stays - the consent must never break on a
      // network hiccup.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'شروط الاستعمال والخصوصية'),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 6, 22, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'شروط استعمال تطبيق وصلني58 وسياسة الخصوصية',
                style: TextStyle(
                    fontSize: 21, fontWeight: FontWeight.w800, color: S.text),
              ),
              const SizedBox(height: 4),
              Text(
                'آخر تحديث: $_dateLabel',
                style: TextStyle(fontSize: 13, color: S.softText),
              ),
              const SizedBox(height: 18),
              for (final s in _sections) ...[
                Text(
                  s.$1,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFD99A00)),
                ),
                const SizedBox(height: 5),
                Text(
                  s.$2,
                  style: TextStyle(fontSize: 14.5, height: 1.75, color: S.text),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                'بإكمال التسجيل والضغط على زر الموافقة أنت تُقرّ بأنك قرأت '
                'هذه الشروط وقبلتها.',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: S.softText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
