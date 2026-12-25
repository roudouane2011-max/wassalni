import 'package:flutter/material.dart';
import '../core/app_info.dart';
import '../core/theme_mode.dart';

/// Small muted line under the logout item of the ☰ menus showing the
/// installed app version (owner, 2026-11-28: a customer could not tell
/// which version he was running, and neither could support). Renders
/// nothing until the native side answers, and nothing at all if it
/// never does - the menu never waits on it.
class VersionLabel extends StatefulWidget {
  const VersionLabel({super.key});

  @override
  State<VersionLabel> createState() => _VersionLabelState();
}

class _VersionLabelState extends State<VersionLabel> {
  String? _label;

  @override
  void initState() {
    super.initState();
    AppInfo.versionName().then((n) {
      if (mounted && n != null && n.isNotEmpty) {
        setState(() => _label = 'الإصدار $n');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_label == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 10),
      child: Text(
        _label!,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: S.muted),
      ),
    );
  }
}
