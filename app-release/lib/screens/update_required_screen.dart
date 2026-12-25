import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/tokens.dart';

/// Force-update wall (owner, 2026-11-21): shown at the splash gate
/// when the server's minimum version code is above this build. No
/// way past it except updating - that is the point of the gate.
class UpdateRequiredScreen extends StatelessWidget {
  final String storeUrl;
  const UpdateRequiredScreen({super.key, required this.storeUrl});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.system_update, color: T.gold, size: 48),
              const SizedBox(height: 18),
              const Text('تحديث إجباري',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              const Text(
                  'هذه النسخة من وصلني توقفت. حدّث التطبيق من متجر Play باش تكمل تستعمل الخدمة.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 15)),
              const SizedBox(height: 26),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: T.goldGradient,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        foregroundColor: T.ink),
                    onPressed: () => launchUrl(Uri.parse(storeUrl),
                        mode: LaunchMode.externalApplication),
                    child: const Text('حدّث الآن',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
