import 'package:flutter/material.dart';
import '../core/version.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/ui.dart';
import 'drivers_screen.dart';
import 'topups_screen.dart';
import 'admin_settings_screen.dart';
import 'promos_screen.dart';
import 'gazetteer_screen.dart';
import 'admin_duty_screen.dart';
import 'admin_champion_screen.dart';
import 'admin_demand_screen.dart';
import 'admin_events_screen.dart';
import 'admin_partners_screen.dart';
import 'admin_announcements_screen.dart';
import 'admin_profile_requests_screen.dart';
import 'customers_screen.dart';
import 'stats_screen.dart';
import 'notifications_screen.dart';
import 'subscription_offers_screen.dart';

/// Admin home: what waits for a decision (pending drivers / topups
/// counts, live from the API) and the five console sections.
class DashboardScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  final VoidCallback onLogout;
  const DashboardScreen({super.key, required this.user, required this.onLogout});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int? _pendingDrivers;
  int? _pendingTopups;
  int? _pendingOffers;
  bool _loadingCounts = true;

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    setState(() => _loadingCounts = true);
    try {
      final d = await api.request('GET', '/admin/drivers/pending');
      final t = await api.request('GET', '/admin/topups/pending');
      final o = await api.request('GET', '/admin/subscription-offers?status=pending');
      if (mounted) {
        setState(() {
          _pendingDrivers = (d['drivers'] as List?)?.length ?? 0;
          _pendingTopups = (t['topups'] as List?)?.length ?? 0;
          _pendingOffers = (o['offers'] as List?)?.length ?? 0;
          _loadingCounts = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingCounts = false);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => screen));
    _loadCounts();
  }

  Widget _tile(IconData icon, String label, String sub, VoidCallback go,
      {int? badge}) {
    return cardBox(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: ListTile(
        leading: Icon(icon, color: T.goldDeep, size: 26),
        title: Text(label,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w800, color: S.text)),
        subtitle: Text(sub, style: TextStyle(fontSize: 12.5, color: S.muted)),
        trailing: badge != null && badge > 0
            ? Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: T.danger,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('$badge',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800)),
              )
            : const SizedBox.shrink(),
        onTap: go,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.user['fullName'] ?? 'الإدارة').toString();
    final phone = (widget.user['phone'] ?? '').toString();
    return Scaffold(
      backgroundColor: S.bg,
      appBar: adminAppBar('إدارة وصلني', actions: [
        const BellButton(),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'تحديث',
          onPressed: _loadCounts,
        ),
        IconButton(
          icon: const Icon(Icons.brightness_6),
          tooltip: 'المظهر',
          onPressed: () => showAppearanceSheet(context),
        ),
      ]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
        children: [
          cardBox(
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 24,
                  backgroundColor: T.gold,
                  child: Icon(Icons.admin_panel_settings, color: T.ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: S.text)),
                      Text(phone,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 13, color: S.muted)),
                    ],
                  ),
                ),
                if (_loadingCounts)
                  const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                          color: T.goldDeep, strokeWidth: 2.2)),
              ],
            ),
          ),
          _tile(Icons.directions_car, 'السائقون',
              'الكل + طلبات التسجيل المعلقة',
              () => _open(const DriversScreen()),
              badge: _pendingDrivers),
          _tile(Icons.people, 'الزبائن',
              'رحلاتهم، اشتراكاتهم، شكاويهم',
              () => _open(const CustomersScreen())),
          _tile(Icons.bar_chart, 'الإحصائيات',
              'كل أرقام المنصة في صفحة واحدة',
              () => _open(const StatsScreen())),
          _tile(Icons.account_balance_wallet, 'شحنات المحافظ',
              'طلبات شحن تنتظر التأكيد',
              () => _open(const TopupsScreen()),
              badge: _pendingTopups),
          _tile(Icons.tune, 'الإعدادات',
              'التسعير، الميزات، أهداف السائقين',
              () => _open(const AdminSettingsScreen())),
          _tile(Icons.local_offer, 'أكواد الخصم',
              'إنشاء الأكواد ومتابعة استعمالها',
              () => _open(const PromosScreen())),
          _tile(Icons.card_membership, 'عروض الاشتراكات',
              'أسعار السائقين — موافقة ولا رفض برك',
              () => _open(const SubscriptionOffersScreen()),
              badge: _pendingOffers),
          _tile(Icons.place, 'سجل الأماكن',
              'أماكن المنيعة في بحث الوجهات',
              () => _open(const GazetteerScreen())),
          _tile(Icons.nightlight_round, 'مناوبة الصيدليات',
              'صيدلية كل ليلة في صفحة «مدينتي اليوم»',
              () => _open(const AdminDutyScreen())),
          _tile(Icons.emoji_events, 'سائق الأسبوع',
              'الترتيب الأسبوعي + تأكيد البطل + نص الإعلان',
              () => _open(const AdminChampionScreen())),
          _tile(Icons.local_fire_department, 'نشرة الطلب',
              'نوافذ الذروة المعتادة عند السائقين',
              () => _open(const AdminDemandScreen())),
          _tile(Icons.celebration, 'مناسبات المدينة',
              'سوق، دخول مدرسي، موسم أعراس — شريط + إشعار',
              () => _open(const AdminEventsScreen())),
          _tile(Icons.handshake, 'عروض الشركاء',
              'خصومات محلات المنيعة للسائقين + البطاقة',
              () => _open(const AdminPartnersScreen())),
          _tile(Icons.campaign, 'الإعلانات',
              'رسالة للكل، للزبائن، للسائقين، أو لشخص واحد',
              () => _open(const AdminAnnouncementsScreen())),
          _tile(Icons.manage_accounts, 'طلبات تعديل السائقين',
              'تعديلات المعلومات — ما تتطبق إلا بموافقتك',
              () => _open(const AdminProfileRequestsScreen())),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final ok = await confirmDialog(context,
                  title: 'تسجيل الخروج',
                  body: 'تخرج من لوحة الإدارة؟',
                  confirmLabel: 'خروج');
              if (ok) widget.onLogout();
            },
            icon: const Icon(Icons.logout, size: 19),
            label: const Text('تسجيل الخروج',
                style: TextStyle(fontWeight: FontWeight.w800)),
            style: OutlinedButton.styleFrom(
              foregroundColor: S.error,
              side: BorderSide(color: S.border),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(kAppVersionLabel,
                style: TextStyle(fontSize: 12, color: S.muted)),
          ),
        ],
      ),
    );
  }
}
