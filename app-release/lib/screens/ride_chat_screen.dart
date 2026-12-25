import 'dart:async';
import '../widgets/glass.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/tokens.dart';
import '../core/theme_mode.dart';
import '../core/api_client.dart';
import '../core/sound.dart';
import '../core/chat_api.dart';

/// In-app chat between a ride's passenger and its driver (owner
/// order, 2026-11-21). Polls the ride's message list every 3 s;
/// sending closes with the ride (the API answers CHAT_CLOSED and
/// the composer disables). Quick presets cover the usual curbside
/// exchange; free text is available too.
class RideChatScreen extends StatefulWidget {
  final int rideId;
  final String peerName;
  final bool isDriver;
  // WhatsApp stays available as the SECOND option (owner, 2026-11-21):
  // a «واتساب» action in the app bar deep-links to the peer's number.
  final String peerPhone;
  const RideChatScreen(
      {super.key,
      required this.rideId,
      required this.peerName,
      required this.isDriver,
      this.peerPhone = ''});

  @override
  State<RideChatScreen> createState() => _RideChatScreenState();
}

class _RideChatScreenState extends State<RideChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _messages = [];
  int? _myId;
  bool _loading = true;
  bool _closed = false;
  bool _sending = false;
  Timer? _timer;
  // Monotonic load counter (owner fix, 2026-11-23): on a slow
  // connection several polls can be in flight at once and an OLD
  // response landing last used to overwrite the list - the
  // sender's own fresh message vanished until a later poll won
  // the race. Only the newest load may replace the list now.
  int _loadSeq = 0;
  // Voice messages (owner, 2026-11-23): in-screen recorder +
  // player. One player for the whole screen; _playingId says
  // which bubble it is attached to.
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  bool _recording = false;
  int _recSecs = 0;
  Timer? _recTimer;
  String? _recPath;
  int? _playingId;
  bool _hasText = false;
  StreamSubscription? _playerSub;

  List<String> get _presets => widget.isDriver
      ? ['وصلت', 'راني قدامك', 'أنا في الطريق', 'وين راك بالضبط؟']
      : ['راني برا', 'أنا عند الباب', 'راني نستنى', 'أنا جاي'];

  @override
  void initState() {
    super.initState();
    _loadMine();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _load());
    // The composer swaps send <-> mic on whether the field holds
    // text (the usual voice-note pattern).
    _input.addListener(() {
      final h = _input.text.trim().isNotEmpty;
      if (h != _hasText && mounted) setState(() => _hasText = h);
    });
    _playerSub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        _player.stop();
        if (mounted) setState(() => _playingId = null);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recTimer?.cancel();
    _playerSub?.cancel();
    _recorder.dispose();
    _player.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadMine() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('user_json');
    if (raw != null) {
      try {
        final u = jsonDecode(raw) as Map<String, dynamic>;
        if (mounted) setState(() => _myId = (u['id'] as num?)?.toInt());
      } catch (_) {}
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final msgs = await listRideMessages(widget.rideId);
      // A newer load (or the send path) already owns the list -
      // this response is a stale snapshot; dropping it is what
      // keeps a just-sent message from vanishing (2026-11-23).
      if (!mounted || seq != _loadSeq) return;
      final grew = msgs.length != _messages.length;
      final hadAny = _messages.isNotEmpty;
      setState(() {
        _messages = msgs;
        _loading = false;
      });
      if (grew &&
          hadAny &&
          msgs.isNotEmpty &&
          (msgs.last['senderId'] as num?)?.toInt() != _myId) {
        SoundService.general();
      }
      if (grew) _scrollToBottom();
    } catch (_) {
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _sending || _closed) return;
    setState(() => _sending = true);
    try {
      final sent = await sendRideMessage(widget.rideId, text);
      _input.clear();
      // Show MY message the instant the server stores it
      // (owner, 2026-11-23: «يجب أن تظهر عند ارسال رساله») -
      // appended from the server's own copy, deduped by id, so
      // no refresh race can take it away afterwards.
      _appendSent(sent);
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'CHAT_CLOSED') {
        setState(() => _closed = true);
        _snack('المحادثة مغلقة — الرحلة انتهت');
      } else {
        _snack(e.messageAr);
      }
    } catch (_) {
      if (mounted) _snack('تعذّر الإرسال — تحقق من الاتصال');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _appendSent(Map<String, dynamic> sent) {
    if (!mounted) return;
    final sentId = (sent['id'] as num?)?.toInt();
    setState(() {
      if (!_messages.any((m) => (m['id'] as num?)?.toInt() == sentId)) {
        _messages = [..._messages, sent];
      }
    });
    _scrollToBottom();
  }

  // ---------- voice messages ----------

  String _mmss(int ms) {
    final s = (ms / 1000).round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _startRecording() async {
    if (_closed || _sending || _recording) return;
    try {
      if (!await _recorder.hasPermission()) {
        _snack('لازم إذن الميكروفون باش تسجل رسالة صوتية');
        return;
      }
      final dir = await getTemporaryDirectory();
      _recPath =
          '${dir.path}/voice_${widget.rideId}_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(
            encoder: AudioEncoder.aacLc,
            bitRate: 32000,
            sampleRate: 16000,
            numChannels: 1),
        path: _recPath!,
      );
      setState(() {
        _recording = true;
        _recSecs = 0;
      });
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recSecs++);
        if (_recSecs >= 90) _stopRecording(send: true);
      });
    } catch (_) {
      _snack('تعذّر بدء التسجيل');
    }
  }

  Future<void> _stopRecording({required bool send}) async {
    _recTimer?.cancel();
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {}
    final secs = _recSecs;
    if (mounted) {
      setState(() {
        _recording = false;
        _recSecs = 0;
      });
    }
    final p = path ?? _recPath;
    _recPath = null;
    Future<void> drop() async {
      if (p != null) {
        try {
          await File(p).delete();
        } catch (_) {}
      }
    }

    if (!send || p == null || secs < 1) {
      await drop();
      return;
    }
    setState(() => _sending = true);
    try {
      final sent = await sendVoiceMessage(widget.rideId, p, secs * 1000);
      _appendSent(sent);
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'CHAT_CLOSED') {
        setState(() => _closed = true);
        _snack('المحادثة مغلقة — الرحلة انتهت');
      } else {
        _snack(e.messageAr);
      }
    } catch (_) {
      if (mounted) _snack('تعذّر الإرسال — تحقق من الاتصال');
    } finally {
      await drop();
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _togglePlay(Map<String, dynamic> m) async {
    final id = (m['id'] as num?)?.toInt();
    if (id == null) return;
    try {
      if (_playingId == id) {
        if (_player.playing) {
          await _player.pause();
        } else {
          _player.play();
        }
        if (mounted) setState(() {});
        return;
      }
      setState(() => _playingId = id);
      await _player.setAudioSource(AudioSource.uri(
        Uri.parse(voiceClipUrl(widget.rideId, id)),
        headers: voiceClipHeaders(),
      ));
      _player.play();
    } catch (_) {
      if (mounted) {
        setState(() => _playingId = null);
        _snack('تعذّر تشغيل الرسالة الصوتية');
      }
    }
  }

  Widget _voiceRow(Map<String, dynamic> m, bool mine) {
    final id = (m['id'] as num?)?.toInt();
    final playing = _playingId == id && _player.playing;
    final durMs = (m['durationMs'] as num?)?.toInt() ?? 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          icon: Icon(
              playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
              size: 34,
              color: mine ? T.ink : T.goldDeep),
          onPressed: () => _togglePlay(m),
        ),
        const SizedBox(width: 8),
        Icon(Icons.mic,
            size: 16,
            color: mine ? T.ink.withValues(alpha: 0.7) : S.muted),
        const SizedBox(width: 4),
        Text(_mmss(durMs),
            style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: mine ? T.ink : S.text)),
      ],
    );
  }

  Future<void> _whatsPeer() async {
    final digits = widget.peerPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return;
    final ok = await launchUrl(Uri.parse('https://wa.me/$digits'),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) _snack('تعذّر فتح واتساب');
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  String _hhmm(dynamic iso) {
    try {
      final d = DateTime.parse(iso.toString()).toLocal();
      final h = d.hour.toString().padLeft(2, '0');
      final m = d.minute.toString().padLeft(2, '0');
      return '$h:$m';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: S.bg,
      appBar: glassBar(context, 'محادثة — ${widget.peerName}', actions: [
          if (widget.peerPhone.isNotEmpty)
            TextButton(
              onPressed: _whatsPeer,
              child: const Text('واتساب',
                  style: TextStyle(
                      color: Color(0xFF25D366),
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5)),
            ),
        ]),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? Center(
                        child: Text('لا رسائل بعد — ابدأ المحادثة',
                            style: TextStyle(color: S.muted, fontSize: 14)))
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        itemCount: _messages.length,
                        itemBuilder: (context, i) {
                          final m = _messages[i];
                          final mine = _myId != null &&
                              (m['senderId'] as num?)?.toInt() == _myId;
                          return Align(
                            alignment: mine
                                ? AlignmentDirectional.centerEnd
                                : AlignmentDirectional.centerStart,
                            child: Container(
                              constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width *
                                          0.74),
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 13, vertical: 9),
                              decoration: BoxDecoration(
                                gradient: mine ? T.goldGradient : null,
                                color: mine ? null : S.card,
                                borderRadius: BorderRadius.circular(16),
                                border: mine
                                    ? null
                                    : Border.all(color: S.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (m['kind'] == 'voice')
                                    _voiceRow(m, mine)
                                  else
                                    Text(m['body']?.toString() ?? '',
                                        style: TextStyle(
                                            fontSize: 14.5,
                                            height: 1.35,
                                            color: mine ? T.ink : S.text)),
                                  const SizedBox(height: 3),
                                  Text(_hhmm(m['createdAt']),
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: mine
                                              ? T.ink.withValues(alpha: 0.6)
                                              : S.muted)),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          if (_closed)
            Container(
              width: double.infinity,
              color: S.field,
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Text('المحادثة مغلقة — الرحلة انتهت',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: S.muted, fontSize: 13)),
            )
          else ...[
            if (_recording)
              SafeArea(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.fiber_manual_record,
                          color: Colors.red, size: 16),
                      const SizedBox(width: 8),
                      Text(_mmss(_recSecs * 1000),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: S.text)),
                      const SizedBox(width: 10),
                      Text('نسجل…',
                          style: TextStyle(fontSize: 13, color: S.muted)),
                      const Spacer(),
                      TextButton(
                        onPressed: () => _stopRecording(send: false),
                        child: const Text('حذف',
                            style: TextStyle(
                                color: T.danger, fontWeight: FontWeight.w700)),
                      ),
                      Container(
                        decoration: const BoxDecoration(
                            gradient: T.goldGradient, shape: BoxShape.circle),
                        child: IconButton(
                          icon: const Icon(Icons.send, color: T.ink, size: 20),
                          onPressed: () => _stopRecording(send: true),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final p in _presets)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ActionChip(
                        label: Text(p, style: const TextStyle(fontSize: 13)),
                        backgroundColor: S.field,
                        side: BorderSide(color: S.border),
                        onPressed: () => _send(p),
                      ),
                    ),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 3,
                        maxLength: 500,
                        decoration: InputDecoration(
                          hintText: 'اكتب رسالة…',
                          counterText: '',
                          filled: true,
                          fillColor: S.field,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 11),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide(color: S.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide(color: S.border),
                          ),
                        ),
                        onSubmitted: _send,
                      ),
                    ),
                    const SizedBox(width: 9),
                    if (_hasText)
                      Container(
                        decoration: const BoxDecoration(
                            gradient: T.goldGradient, shape: BoxShape.circle),
                        child: IconButton(
                          icon: const Icon(Icons.send,
                              color: T.ink, size: 20),
                          onPressed:
                              _sending ? null : () => _send(_input.text),
                        ),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: S.field,
                            border: Border.all(color: S.border)),
                        child: IconButton(
                          icon: Icon(Icons.mic, color: S.text, size: 20),
                          onPressed: _sending ? null : _startRecording,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            ],
          ],
        ],
      ),
    );
  }
}
