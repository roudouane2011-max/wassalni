import 'package:flutter/material.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import 'login_screen.dart';

/// Role selection (model set 3): one account, two doors - the chosen role
/// only steers the post-login flow; registration for drivers comes later.
class RoleScreen extends StatelessWidget {
  const RoleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
               Text(
                'أهلاً بيك في وصلني',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: S.text),
              ),
              const SizedBox(height: 6),
               Text(
                'اختار كيفاش تستعمل التطبيق',
                style: TextStyle(fontSize: 15, color: S.muted),
              ),
              const SizedBox(height: 28),
              _RoleCard(
                image: 'assets/images/icon-pin.png',
                title: 'راكب',
                subtitle: 'اطلب سيارة توصلك في المنيعة',
                onTap: () => _go(context, 'passenger'),
              ),
              const SizedBox(height: 18),
              _RoleCard(
                image: 'assets/images/car-hero-gold.png',
                title: 'سائق',
                subtitle: 'استقبل طلبات واربح مع وصلني',
                onTap: () => _go(context, 'driver'),
              ),
              const Spacer(),
               Text(
                'الدخول برقم الهاتف ورمز يوصلك في واتساب',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: S.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _go(BuildContext context, String role) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LoginScreen(intendedRole: role)),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final String image;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _RoleCard({
    required this.image,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: S.card,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: S.shadow,
          ),
          child: Row(
            children: [
              Image.asset(image, width: 74, height: 74, fit: BoxFit.contain),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style:  TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w800, color: S.text)),
                    const SizedBox(height: 3),
                    Text(subtitle,
                        style:  TextStyle(fontSize: 14, color: S.muted)),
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
