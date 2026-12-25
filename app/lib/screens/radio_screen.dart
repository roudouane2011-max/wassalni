import 'package:flutter/material.dart';
import '../widgets/glass.dart';
import 'package:just_audio/just_audio.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/extras_api.dart';
import '../core/radio_player.dart';

/// «راديو وصلني» (fix-plan appendix, owner-approved 2026-11-29):
/// live radio inside the app - local first (Radio Algérienne
/// national channels + Ghardaia regional + Quran radio), a few
/// world picks. The station list comes from the server (settings
/// key 'radio') so a dead stream is swapped from the admin app
/// without an app update. No points, no tracking - just listening.
/// Playback pauses automatically when a ride offer arrives
/// (RadioPlayer.pauseForPriority, called from the driver home).
class RadioScreen extends StatefulWidget {
  const RadioScreen({super.key});

  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  List<dynamic> _stations = [];
  bool _loading = true;
  String? _error;
  final _radio = RadioPlayer.instance;

  @override
  void initState() {
    super.initState();
    _radio.addListener(_onRadio);
    _load();
  }

  @override
  void dispose() {
    _radio.removeListener(_onRadio);
    super.dispose();
  }

  /// Stream errors surface through the player (2026-11-29): show
  /// the message once instead of sitting on «جارٍ الاتصال…».
  void _onRadio() {
    if (!mounted) return;
    final err = _radio.lastError;
    if (err != null) {
      _radio.clearError();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
    setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await getRadioStations();
      if (!mounted) return;
      _radio.setStations((r['stations'] as List?) ?? []);
      setState(() {
        _stations = (r['stations'] as List?) ?? [];
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل المحطات';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'راديو وصلني'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _errorView()
              : _list(),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off, size: 44, color: S.muted),
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: S.text)),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list() {
    final local =
        _stations.where((s) => (s['group'] ?? 'local') != 'world').toList();
    final world =
        _stations.where((s) => (s['group'] ?? 'local') == 'world').toList();
    return StreamBuilder<PlayerState>(
      stream: _radio.player.playerStateStream,
      builder: (context, snap) {
        final playing = snap.data?.playing ?? false;
        final buffering = snap.data?.processingState ==
                ProcessingState.loading ||
            snap.data?.processingState == ProcessingState.buffering;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (_radio.currentUrl != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await _radio.stop();
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text('إيقاف — ${_radio.currentName ?? ''}'),
                ),
              ),
            _groupTitle('محطاتنا'),
            ...local.map((s) => _stationTile(s, playing, buffering)),
            if (world.isNotEmpty) ...[
              const SizedBox(height: 14),
              _groupTitle('من العالم'),
              ...world.map((s) => _stationTile(s, playing, buffering)),
            ],
            const SizedBox(height: 14),
            Text(
              'تتوقف الإذاعة تلقائياً عند وصول طلب رحلة باش تسمع التنبيه.',
              style: TextStyle(color: S.muted, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
        );
      },
    );
  }

  Widget _groupTitle(String t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text(t,
          style: TextStyle(
              color: S.text, fontWeight: FontWeight.w800, fontSize: 15)),
    );
  }

  Widget _stationTile(dynamic s, bool playing, bool buffering) {
    final url = s['url'] as String;
    final name = s['name_ar'] as String;
    final isCurrent = _radio.currentUrl == url;
    final isPlaying = isCurrent && playing;
    final isBuffering = isCurrent && buffering;
    return Card(
      color: S.cardGlass,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isCurrent ? T.gold : S.border,
          width: isCurrent ? 1.4 : 1,
        ),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor:
              isCurrent ? T.gold : S.field,
          child: Icon(
            isPlaying ? Icons.pause : Icons.play_arrow,
            color: isCurrent ? Colors.black : S.text,
          ),
        ),
        title: Text(name,
            style: TextStyle(
                color: S.text,
                fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600)),
        subtitle: isBuffering
            ? Text('جارٍ الاتصال…', style: TextStyle(color: S.muted))
            : isPlaying
                ? Text('تستمع الآن', style: TextStyle(color: T.gold))
                : null,
        onTap: () async {
          // Failures no longer throw out of toggle(): the player
          // records them in lastError and _onRadio shows the
          // message (2026-11-29).
          await _radio.toggle(url, name);
          if (mounted) setState(() {});
        },
      ),
    );
  }
}
