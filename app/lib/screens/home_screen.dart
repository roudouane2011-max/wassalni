import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api_client.dart';
import '../core/crash.dart';
import '../core/driver_api.dart';
import 'role_screen.dart';
import 'passenger_home.dart';
import 'driver_home.dart';

/// Post-login shell. The ENTRY ROLE decides the surface (owner rule,
/// 2026-11-18): whoever enters as a driver lands on the driver
/// surface, as a passenger on the passenger surface - there is NO
/// in-app switch; changing sides means logging out and entering
/// again through the other door.
class HomeScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  final String? entryRole;
  const HomeScreen({super.key, required this.user, this.entryRole});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late String _surface;
  bool _driverRegistered = false;

  @override
  void initState() {
    super.initState();
    _surface = widget.entryRole == 'driver'
        ? 'driver'
        : widget.entryRole == 'passenger'
            ? 'passenger'
            : (widget.user['role'] == 'driver' ? 'driver' : 'passenger');
    _probeDriver();
  }

  Future<void> _probeDriver() async {
    try {
      final st = await getDriverStatus();
      if (mounted) setState(() => _driverRegistered = st['registered'] == true);
    } catch (_) {
      // probe failure keeps the passenger surface; the driver surface
      // itself surfaces errors when opened
    }
  }

  Future<void> _logout() async {
    await CrashService.clearUser();
    await api.clearTokens();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('entry_role');
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const RoleScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_surface == 'driver') {
      return DriverHome(
        user: widget.user,
        onLogout: _logout,
      );
    }
    return PassengerHome(
      user: widget.user,
      onLogout: _logout,
      driverRegistered: _driverRegistered,
    );
  }
}
