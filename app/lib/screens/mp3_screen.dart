import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/glass.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/extras_api.dart';
import '../core/mp3_player.dart';

/// «مشغّل MP3» (owner order 2026-11-29, «الزوج معاً»): one player,
/// two sources — the server library (settings key 'mp3', managed
/// from the admin app; seeded with verified Quran recitations)
/// and MP3 files picked from the phone (system picker, no broad
/// storage permission). The now-playing card carries a seek bar:
/// MP3s have durations, unlike the live radio. Playback pauses
/// automatically when a ride offer arrives (driver home calls
/// Mp3Player.pauseForPriority).
class Mp3Screen extends StatefulWidget {
  const Mp3Screen({super.key});

  @override
  State<Mp3Screen> createState() => _Mp3ScreenState();
}

class _Mp3ScreenState extends State<Mp3Screen> {
  List<Mp3Item> _server = [];
  final List<Mp3Item> _local = [];
  bool _loading = true;
  String? _error;
  final _mp3 = Mp3Player.instance;

  /// Local-library persistence (owner, 2026-11-30): the picked
  /// files/folder used to live in memory only, so a restart
  /// emptied «من هاتفي» like a first run. The selection is now
  /// saved on every change and restored at open.
  static const _prefsKey = 'mp3_local_v1';
  String _folderPath = '';

  @override
  void initState() {
    super.initState();
    _mp3.addListener(_onMp3);
    _load();
    _restoreLocal();
  }

  Future<void> _saveLocal() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _prefsKey,
        jsonEncode({
          'folder': _folderPath,
          'items': _local
              .where((e) => e.path != null)
              .map((e) => {'t': e.title, 'p': e.path})
              .toList(),
        }),
      );
    } catch (_) {}
  }

  Future<void> _restoreLocal() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      _folderPath = (data['folder'] as String?) ?? '';
      final seen = <String>{};
      final restored = <Mp3Item>[];
      for (final e in (data['items'] as List?) ?? []) {
        final m = e as Map<String, dynamic>;
        final path = m['p'] as String?;
        if (path == null || !seen.add(path)) continue;
        if (!io.File(path).existsSync()) continue;
        restored.add(Mp3Item(title: (m['t'] as String?) ?? '', path: path));
      }
      // A saved folder is re-scanned: files added since join,
      // files deleted drop out through the existence filter.
      if (_folderPath.isNotEmpty && await _ensureAudioPermission()) {
        final scan = await _scanFolder(_folderPath);
        if (!scan.failed) {
          for (final item in scan.items) {
            if (item.path != null && seen.add(item.path!)) {
              restored.add(item);
            }
          }
        }
      }
      if (!mounted || restored.isEmpty) return;
      setState(() {
        _local
          ..clear()
          ..addAll(restored);
      });
      _mp3.restoreLocalQueue(_local);
      _saveLocal();
    } catch (_) {}
  }

  @override
  void dispose() {
    _mp3.removeListener(_onMp3);
    super.dispose();
  }

  void _onMp3() {
    if (!mounted) return;
    final err = _mp3.lastError;
    if (err != null) {
      _mp3.clearError();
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
      final r = await getMp3Tracks();
      if (!mounted) return;
      setState(() {
        _server = ((r['tracks'] as List?) ?? [])
            .whereType<Map>()
            .map((t) => Mp3Item(
                title: '${t['title_ar'] ?? ''}', url: '${t['url'] ?? ''}'))
            .toList();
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
        _error = 'تعذّر تحميل المكتبة';
        _loading = false;
      });
    }
  }

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      allowMultiple: true,
    );
    if (res == null || !mounted) return;
    setState(() {
      for (final f in res.files) {
        final path = f.path;
        if (path == null) continue;
        var name = f.name;
        final dot = name.lastIndexOf('.');
        if (dot > 0) name = name.substring(0, dot);
        _local.add(Mp3Item(title: name, path: path));
      }
    });
    _saveLocal();
  }

  /// Recursive audio scan of one folder (shared by the picker
  /// and the restore path). Recursive because music usually
  /// sits in subfolders — a top-level-only scan read those
  /// folders as empty.
  Future<({List<Mp3Item> items, bool failed})> _scanFolder(
      String dirPath) async {
    const exts = {'.mp3', '.m4a', '.aac', '.wav', '.ogg', '.opus', '.flac'};
    final found = <Mp3Item>[];
    try {
      final entries = io.Directory(dirPath)
          .listSync(recursive: true, followLinks: false)
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final e in entries) {
        if (found.length >= 500) break;
        if (e is! io.File) continue;
        final lower = e.path.toLowerCase();
        final dot = lower.lastIndexOf('.');
        if (dot < 0 || !exts.contains(lower.substring(dot))) continue;
        var name = e.path.split('/').last;
        final nd = name.lastIndexOf('.');
        if (nd > 0) name = name.substring(0, nd);
        found.add(Mp3Item(title: name, path: e.path));
      }
      return (items: found, failed: false);
    } catch (_) {
      return (items: found, failed: true);
    }
  }

  /// Folder mode (owner order 2026-11-29): the customer/driver
  /// chooses freely between picking files one by one and picking
  /// a whole FOLDER - every audio file inside it joins the local
  /// list, sorted by name.
  static const _perms = MethodChannel('wassalni/perms');

  /// Scoped storage (owner bug report 2026-11-30): listing a
  /// picked folder with dart:io needs the audio permission -
  /// without it the listing throws and the folder falsely read
  /// as empty. Ask natively; a missing channel (older build)
  /// must not hard-block the scan.
  Future<bool> _ensureAudioPermission() async {
    try {
      if (await _perms.invokeMethod<bool>('audioGranted') ?? false) {
        return true;
      }
      return await _perms.invokeMethod<bool>('requestAudio') ?? false;
    } catch (_) {
      return true;
    }
  }

  Future<void> _pickFolder() async {
    if (!await _ensureAudioPermission()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لازم صلاحية الوصول لملفات الصوت باش نقراو المجلد'),
        ),
      );
      return;
    }
    final dirPath = await FilePicker.platform.getDirectoryPath();
    if (dirPath == null || !mounted) return;
    final scan = await _scanFolder(dirPath);
    final found = scan.items;
    if (!mounted) return;
    if (scan.failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذّرت قراءة المجلد — تحقق من صلاحية الوصول للملفات'),
        ),
      );
      return;
    }
    if (found.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('المجلد هذا ما فيه حتى ملف صوتي')),
      );
      return;
    }
    _folderPath = dirPath;
    setState(() => _local.addAll(found));
    _saveLocal();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'مشغّل MP3'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (_mp3.hasQueue) _nowPlaying(),
                _groupTitle('من السيرفر'),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_error!,
                        style: TextStyle(color: S.muted, fontSize: 13)),
                  ),
                ..._server.asMap().entries.map((e) => _tile(
                      e.value,
                      _mp3.queueTag == 'server' &&
                          _mp3.currentIndex == e.key &&
                          _mp3.hasQueue,
                      () => _mp3.playQueue(_server, e.key, tag: 'server'),
                    )),
                const SizedBox(height: 14),
                _groupTitle('من هاتفي'),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pick,
                        icon: const Icon(Icons.audio_file, size: 19),
                        label: const Text('اختيار ملفات'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickFolder,
                        icon: const Icon(Icons.folder_open, size: 19),
                        label: const Text('اختيار مجلد كامل'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_local.isEmpty)
                  Text('ما اخترت حتى ملف بعد.',
                      style: TextStyle(color: S.muted, fontSize: 13))
                else
                  ..._local.asMap().entries.map((e) => _tile(
                        e.value,
                        _mp3.queueTag == 'local' &&
                            _mp3.currentIndex == e.key &&
                            _mp3.hasQueue,
                        () => _mp3.playQueue(_local, e.key, tag: 'local'),
                      )),
                const SizedBox(height: 14),
                Text(
                  'يتوقف التشغيل تلقائياً عند وصول طلب رحلة باش تسمع التنبيه.',
                  style: TextStyle(color: S.muted, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
    );
  }

  Widget _nowPlaying() {
    final cur = _mp3.current!;
    return StreamBuilder<PlayerState>(
      stream: _mp3.player.playerStateStream,
      builder: (context, snap) {
        final playing = snap.data?.playing ?? false;
        final buffering =
            snap.data?.processingState == ProcessingState.loading ||
                snap.data?.processingState == ProcessingState.buffering;
        return Card(
          color: S.cardGlass,
          margin: const EdgeInsets.only(bottom: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: T.gold, width: 1.4),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Column(
              children: [
                Text(cur.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: S.text,
                        fontWeight: FontWeight.w800,
                        fontSize: 15)),
                StreamBuilder<Duration?>(
                  stream: _mp3.player.durationStream,
                  builder: (context, dSnap) {
                    final dur = dSnap.data ?? Duration.zero;
                    return StreamBuilder<Duration>(
                      stream: _mp3.player.positionStream,
                      builder: (context, pSnap) {
                        final pos = pSnap.data ?? Duration.zero;
                        final max = dur.inMilliseconds.toDouble();
                        final val = max > 0
                            ? pos.inMilliseconds
                                .toDouble()
                                .clamp(0.0, max)
                            : 0.0;
                        return Column(
                          children: [
                            Slider(
                              value: val,
                              max: max > 0 ? max : 1,
                              activeColor: T.gold,
                              onChanged: max > 0
                                  ? (v) => _mp3.seek(
                                      Duration(milliseconds: v.round()))
                                  : null,
                            ),
                            Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_fmt(pos),
                                    style: TextStyle(
                                        color: S.muted, fontSize: 12)),
                                Text(_fmt(dur),
                                    style: TextStyle(
                                        color: S.muted, fontSize: 12)),
                              ],
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // RTL flip (owner 2026-11-29): "forward"
                    // points left in Arabic, so the left-pointing
                    // glyph triggers NEXT (same swap as the bar).
                    IconButton(
                      icon: Icon(Icons.skip_previous, color: S.text),
                      onPressed: _mp3.next,
                      tooltip: 'المقطع التالي',
                    ),
                    IconButton(
                      icon: buffering
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2))
                          : Icon(
                              playing
                                  ? Icons.pause_circle_filled
                                  : Icons.play_circle_filled,
                              color: T.gold,
                              size: 38),
                      onPressed: _mp3.toggleCurrent,
                    ),
                    IconButton(
                      icon: Icon(Icons.skip_next, color: S.text),
                      onPressed: _mp3.previous,
                      tooltip: 'المقطع السابق',
                    ),
                    IconButton(
                      icon: Icon(Icons.stop_circle_outlined, color: S.muted),
                      onPressed: _mp3.stop,
                      tooltip: 'إيقاف',
                    ),
                  ],
                ),
              ],
            ),
          ),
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

  Widget _tile(Mp3Item item, bool isCurrent, VoidCallback onTap) {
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
          backgroundColor: isCurrent ? T.gold : S.field,
          child: Icon(
            item.isLocal ? Icons.smartphone : Icons.cloud,
            color: isCurrent ? Colors.black : S.text,
            size: 20,
          ),
        ),
        title: Text(item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: S.text,
                fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600)),
        subtitle: isCurrent
            ? Text('يُشغَّل الآن', style: TextStyle(color: T.gold))
            : null,
        onTap: onTap,
      ),
    );
  }
}
