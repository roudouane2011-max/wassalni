import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';

/// «علاش وصلني؟» - the app's benefits, as a popup at FIRST use
/// (owner, 2026-11-28: «مزايا اريدها ان تظهر كنافذة إعلان عند أول
/// استعمال»). Shown once per role (a flag in SharedPreferences),
/// after the home settles; the same dialog reopens any time from
/// the ☰ menu entry. Content is role-specific and lists only
/// features that really exist in the app.
class BenefitsDialog {
  static String _key(String role) => 'benefits_seen_$role';

  static Future<void> showIfFirstTime(BuildContext context, String role) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_key(role)) == true) return;
    await Future.delayed(const Duration(milliseconds: 700));
    if (!context.mounted) return;
    await show(context, role);
    await prefs.setBool(_key(role), true);
  }

  static Future<void> show(BuildContext context, String role) {
    final isDriver = role == 'driver';
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => Dialog(
        backgroundColor: S.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 62,
                    height: 62,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: T.goldGradient,
                    ),
                    child: Icon(
                        isDriver ? Icons.directions_car : Icons.local_taxi,
                        color: T.ink,
                        size: 32),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isDriver ? 'مرحباً بيك في وصلني 58' : 'مرحباً بيك في وصلني 58',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      color: S.text),
                ),
                const SizedBox(height: 4),
                Text(
                  isDriver
                      ? 'وش راح تربح كي تخدم معانا بسيارتك'
                      : 'وش راح يسهّل عليك التطبيق في تنقلاتك',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: S.muted),
                ),
                const SizedBox(height: 16),
                for (final b in (isDriver ? _driverBenefits : _passengerBenefits))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: S.field,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(b.$1, color: T.goldDeep, size: 21),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b.$2,
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: S.text)),
                              Text(b.$3,
                                  style: TextStyle(
                                      fontSize: 12.5, color: S.muted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                      gradient: T.goldGradient,
                      borderRadius: BorderRadius.circular(13)),
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      minimumSize: const Size.fromHeight(47),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13)),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('ابدأ',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15.5,
                            color: T.ink)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _passengerBenefits = <(IconData, String, String)>[
    (Icons.touch_app, 'طلب فوري', 'بضغطة وحدة، وأقرب سائق يجيك حتى لعندك'),
    (Icons.event_available, 'الحجز المسبق', 'احجز رحلتك من قبل — مدرسة، مستشفى، سوق'),
    (Icons.price_check, 'السعر واضح من الأول', 'تعرف الثمن قبل ما تركب، وما يتبدلش'),
    (Icons.stars, 'النقاط', 'كل رحلة تجمع بيها نقاط، وتتحول لخصم على رحلاتك'),
    (Icons.card_membership, 'الاشتراكات', 'باقات للتنقلات اليومية بسعر أرخص'),
    (Icons.explore, 'دليل المنيعة ومدينتي اليوم', 'أماكن المدينة، صيدلية المناوبة، والمناسبات'),
    (Icons.sports_esports, 'ألعاب ونقاط زايدة', 'تحدي المنيعة والسياقة الذهبية — العب واجمع'),
  ];

  static const _driverBenefits = <(IconData, String, String)>[
    (Icons.card_giftcard, '200 دج ترحيبية', 'كي يتفعّل حسابك، توصلك في محفظتك'),
    (Icons.schedule, 'اخدم وقت ما تحب', 'اتصل وقت ما حبيت واقبل الطلبات القريبة منك'),
    (Icons.event_available, 'لوحة الحجوزات', 'حجوزات مسبقة من الزبائن — اختر اللي يناسبك'),
    (Icons.bar_chart, 'مداخيلك واضحة', 'تابع أرباحك ومحفظتك من التطبيق مباشرة'),
    (Icons.handshake, 'عروض الشركاء', 'خصومات عند محلات المنيعة خاصة بالسائقين'),
    (Icons.emoji_events, 'سائق الأسبوع', 'أحسن سائق في الأسبوع يتشهر عندنا'),
  ];
}
