import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/tokens.dart';
import 'core/theme_mode.dart';
import 'core/api_client.dart';
import 'core/crash.dart';
import 'core/push.dart';
import 'screens/login_screen.dart';
import 'screens/dashboard_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initAppTheme();
  await api.loadTokens();
  await PushService.init();
  try {
    await CrashService.init();
  } catch (_) {
    // Reporting must never block the app it observes.
  }
  runApp(const WassalniAdminApp());
}

class WassalniAdminApp extends StatelessWidget {
  const WassalniAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: appDark,
      builder: (context, dark, _) => MaterialApp(
        title: 'إدارة وصلني',
        debugShowCheckedModeBanner: false,
        // Arabic first: RTL at the root (owner's standing rule).
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: T.theme(dark: dark),
        home: const AdminGate(),
      ),
    );
  }
}

/// Restore the session if a valid admin one exists; a network failure
/// keeps the tokens and offers a retry instead of logging out (the
/// main app's stay-signed-in rule).
class AdminGate extends StatefulWidget {
  const AdminGate({super.key});

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  Map<String, dynamic>? _user;
  bool _checking = true;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    setState(() {
      _checking = true;
      _offline = false;
    });
    if (!api.hasTokens) {
      setState(() => _checking = false);
      return;
    }
    try {
      final user = await api.me();
      if (!mounted) return;
      if (user != null && user['role'] == 'admin') {
        CrashService.tagUser((user['id'] as num).toInt());
        PushService.register(api);
        setState(() {
          _user = user;
          _checking = false;
        });
      } else {
        // rejected session, or a non-admin account: wipe and re-login
        await api.clearTokens();
        if (mounted) setState(() => _checking = false);
      }
    } on ApiException {
      if (mounted) {
        setState(() {
          _offline = true;
          _checking = false;
        });
      }
    }
  }

  Future<void> _logout() async {
    await api.clearTokens();
    if (mounted) setState(() => _user = null);
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return Scaffold(
        backgroundColor: S.bg,
        body: const Center(
            child:
                CircularProgressIndicator(color: T.goldDeep, strokeWidth: 2.5)),
      );
    }
    if (_offline) {
      return Scaffold(
        backgroundColor: S.bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('تعذر الاتصال بالخادم — جلستك محفوظة',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15.5, color: S.text)),
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: _restore,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: T.gold,
                    foregroundColor: T.ink,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('أعد المحاولة',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_user == null) {
      return AdminLoginScreen(
        onLoggedIn: (user) {
          PushService.register(api);
          setState(() => _user = user);
        },
      );
    }
    return DashboardScreen(user: _user!, onLogout: _logout);
  }
}
