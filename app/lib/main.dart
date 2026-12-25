import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/tokens.dart';
import 'core/theme_mode.dart';
import 'core/api_client.dart';
import 'core/update_api.dart';
import 'core/push.dart';
import 'core/crash.dart';
import 'core/audio_handler.dart';
import 'core/splash_sting.dart';
import 'core/route_observer.dart';
import 'screens/splash_screen.dart';
import 'screens/update_required_screen.dart';
import 'screens/role_screen.dart';
import 'screens/profile_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initAppTheme();
  try {
    // Background audio (551): the shared radio/MP3 player and
    // its system media notification. Never blocks the app.
    await AudioCore.init();
  } catch (_) {}
  await PushService.init();
  try {
    await CrashService.init();
  } catch (_) {
    // Reporting must never block the app it observes.
  }
  runApp(const WassalniApp());
}

class WassalniApp extends StatelessWidget {
  const WassalniApp({super.key});

  @override
  Widget build(BuildContext context) {
    // A mode flip (the clock reaching 19:00, or the المظهر override)
    // rebuilds the app shell; route states survive, colours re-read
    // from the adaptive surfaces (S in theme_mode.dart).
    return ValueListenableBuilder<bool>(
      valueListenable: appDark,
      builder: (context, dark, _) => MaterialApp(
        title: 'وصلني 58',
        debugShowCheckedModeBanner: false,
        navigatorObservers: [appRouteObserver],
        // Arabic first: RTL directionality at the root (owner's standing
        // rule) - text starts from the right, centred stays centred.
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: T.theme(dark: dark),
        home: const SplashGate(),
      ),
    );
  }
}

/// Splash for a beat, restore the session if a valid one exists,
/// otherwise go to role selection. Every failure lands somewhere visible.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _offline = false;

  // Splash timing (owner, 2026-11-29): the ident plays 3 s; a tap
  // on the splash completes this early and the gate proceeds.
  final Completer<void> _splashSkip = Completer<void>();

  @override
  void initState() {
    super.initState();
    // Cold start only (this gate is built once per process): the
    // audio signature runs alongside the splash ident, honouring
    // the phone's ringer mode, and never blocks the gate.
    SplashSting.playOnce();
    _decide();
  }

  Future<void> _decide() async {
    // Force-update gate first (owner, 2026-11-21): production
    // builds below the server's minimum version stop here. The
    // check exempts dev/trial builds and fails open on any error.
    final blockedUrl = await checkForceUpdate();
    if (blockedUrl != null) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
            builder: (_) => UpdateRequiredScreen(storeUrl: blockedUrl)),
      );
      return;
    }
    await api.loadTokens();
    Map<String, dynamic>? user;
    if (api.hasTokens) {
      try {
        user = await api.me();
      } on ApiException {
        // me() returns null ONLY for a definitive rejection; every
        // throw is transient (network, server error). A dead
        // server/link must NOT log him out (owner, 2026-11-19:
        // register once). Keep the tokens, show the retry gate.
        if (mounted) setState(() => _offline = true);
        return;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final entryRole = prefs.getString('entry_role');
    // The splash ident runs 3 s (was a 1.4 s static hold); a tap
    // skips the rest of the wait, never the checks above.
    await Future.any([
      Future.delayed(const Duration(milliseconds: 3000)),
      _splashSkip.future,
    ]);
    if (!mounted) return;
    final restored = user;
    if (restored != null) {
      CrashService.tagUser(
        id: (restored['id'] as num).toInt(),
        role: entryRole ?? '${restored['role'] ?? ''}',
      );
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => restored != null
            ? gateForUser(restored, entryRole: entryRole)
            : const RoleScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_offline) {
      return SplashScreen(onSkip: () {
        if (!_splashSkip.isCompleted) _splashSkip.complete();
      });
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, color: T.gold, size: 44),
              const SizedBox(height: 16),
              const Text('تعذر الاتصال بالخادم',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text(
                  'جلستك محفوظة — غير يرجع الاتصال تدخل مباشرة بلا إعادة تسجيل',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 14)),
              const SizedBox(height: 22),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: T.gold, foregroundColor: T.ink),
                onPressed: () {
                  setState(() => _offline = false);
                  _decide();
                },
                child: const Text('إعادة المحاولة',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
