import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sora/features/assistant/bloc/engine_cubit.dart';
import 'package:sora/features/assistant/engine/engine.dart';
import 'package:sora/features/chat/data/chat_bridge.dart';
import 'package:sora/features/chat/data/chat_transport.dart';
import 'package:sora/features/chat/view/reply_text.dart';
import 'package:sora/features/chat/view/widgets/file_card.dart';
import 'package:sora/features/chat/view/widgets/plan_card.dart';
import 'package:sora/l10n/l10n.dart';
import 'package:sora/ui/voice/edge_glow.dart';
import 'package:sora/ui/voice/voice_ring.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/camera_frame.dart';

/// Full-screen live camera with voice/typed Q&A: captures a sharp JPEG frame on each utterance.
class LiveCameraPage extends StatefulWidget {
  const LiveCameraPage({super.key, this.keepVoice = false});

  /// When opened from active voice mode, keep voice mode active after closing the camera.
  final bool keepVoice;

  @override
  State<LiveCameraPage> createState() => _LiveCameraPageState();
}

class _LiveCameraPageState extends State<LiveCameraPage> {
  late final Engine _engine = context.read<EngineCubit>().engine;
  late final AppLifecycleListener _life;
  final _scroll = ScrollController();
  final _text = TextEditingController();

  CameraController? _ctrl;
  List<CameraDescription> _cameras = const [];
  CameraLensDirection _lens = CameraLensDirection.back;
  bool _flashOn = false;
  bool _typing = false;
  bool _capturing = false;
  bool _scanFlash = false;
  bool _denied = false;
  bool _unavailable = false;
  bool _stickToBottom = true;
  String _lastReply = '';

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onStateChange: (s) {
        if (s == AppLifecycleState.inactive || s == AppLifecycleState.paused) {
          unawaited(_releaseCamera());
        } else if (s == AppLifecycleState.resumed && mounted) {
          unawaited(_initCamera());
        }
      },
    );
    _engine.setCameraCapture(_captureFrame);
    chatTransport.voice(true);
    unawaited(_initCamera());
  }

  Future<void> _initCamera() async {
    if (!mounted) return;
    setState(() {
      _denied = false;
      _unavailable = false;
    });
    final camStatus = await Permission.camera.request();
    if (!mounted) return;
    if (!camStatus.isGranted) {
      setState(() => _denied = true);
      return;
    }
    await _engine.ensureMic();
    try {
      final list = await availableCameras();
      if (!mounted) return;
      _cameras = list;
      final desc = pickCamera(list, preferred: _lens);
      if (desc == null) {
        setState(() => _unavailable = true);
        return;
      }
      _lens = desc.lensDirection;
      await _startController(desc);
    } catch (_) {
      if (mounted) setState(() => _unavailable = true);
    }
  }

  Future<void> _startController(CameraDescription desc) async {
    await _releaseCamera();
    for (final preset in const [ResolutionPreset.high, ResolutionPreset.medium]) {
      final c = CameraController(desc, preset, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      try {
        await c.initialize();
        if (!mounted) {
          await c.dispose();
          return;
        }
        setState(() {
          _ctrl = c;
          _flashOn = false;
          _unavailable = false;
        });
        return;
      } catch (_) {
        await c.dispose();
      }
    }
    if (mounted) setState(() => _unavailable = true);
  }

  Future<void> _releaseCamera() async {
    final c = _ctrl;
    _ctrl = null;
    if (mounted) setState(() {});
    if (c != null) await c.dispose();
  }

  Future<Attachment?> _captureFrame() async {
    final c = _ctrl;
    if (c == null || !c.value.isInitialized || _capturing) return null;
    _capturing = true;
    if (mounted) setState(() => _scanFlash = true);
    try {
      final file = await c.takePicture();
      final bytes = await file.readAsBytes();
      try {
        await File(file.path).delete();
      } catch (_) {}
      return buildCameraAttachment(bytes);
    } catch (_) {
      return null;
    } finally {
      _capturing = false;
      Future<void>.delayed(const Duration(milliseconds: 180), () {
        if (mounted) setState(() => _scanFlash = false);
      });
    }
  }

  Future<void> _flip() async {
    if (_cameras.length < 2) return;
    final nextLens = _lens == CameraLensDirection.back ? CameraLensDirection.front : CameraLensDirection.back;
    final desc = pickCamera(_cameras, preferred: nextLens);
    if (desc == null || desc.lensDirection == _lens) return;
    _lens = desc.lensDirection;
    await _startController(desc);
  }

  Future<void> _toggleFlash() async {
    final c = _ctrl;
    if (c == null || !c.value.isInitialized || _lens != CameraLensDirection.back) return;
    final next = !_flashOn;
    try {
      await c.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashOn = next);
    } catch (_) {}
  }

  void _sendTyped(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    _text.clear();
    _engine.askTyped(t);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_stickToBottom || !_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (target > _scroll.offset) _scroll.jumpTo(target);
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _engine.setCameraCapture(null);
    unawaited(_ctrl?.dispose());
    _ctrl = null;
    if (!widget.keepVoice) chatTransport.voice(false);
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final ctrl = _ctrl;

    return Theme(
      data: ThemeData(brightness: Brightness.dark, colorSchemeSeed: const Color(0xFF6750A4)),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: BlocBuilder<EngineCubit, EngineState>(
          builder: (context, state) {
            final view = state.view;
            final reply = view?.reply ?? '';
            final heard = view?.heard ?? '';
            if (reply != _lastReply) {
              if (reply.isEmpty || (_lastReply.isNotEmpty && !reply.startsWith(_lastReply))) {
                _stickToBottom = true;
              }
              _lastReply = reply;
              if (reply.trim().isNotEmpty && _stickToBottom) _scrollToBottom();
            }

            final status = switch (state.ringState) {
              VoiceRingState.processing => l.shellThinking,
              VoiceRingState.speaking => 'Sora',
              _ => l.shellListening,
            };

            return Stack(
              fit: StackFit.expand,
              children: [
                if (ctrl != null && ctrl.value.isInitialized)
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: ctrl.value.previewSize?.height ?? 1,
                      height: ctrl.value.previewSize?.width ?? 1,
                      child: CameraPreview(ctrl),
                    ),
                  )
                else if (_denied || _unavailable)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_denied ? Icons.videocam_off_outlined : Icons.error_outline, size: 48, color: Colors.white70),
                          const SizedBox(height: 16),
                          Text(
                            _denied ? l.cameraPermissionBody : l.cameraUnavailable,
                            textAlign: TextAlign.center,
                            style: t.bodyLarge?.copyWith(color: Colors.white),
                          ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _denied ? openAppSettings : _initCamera,
                            child: Text(_denied ? l.cameraOpenSettings : l.cameraRetry),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  const Center(child: CircularProgressIndicator()),

                IgnorePointer(
                  child: EdgeGlow(
                    level: () => _engine.voiceLevel().clamp(0.0, 1.0),
                    cornerRadius: 32,
                  ),
                ),

                if (_scanFlash)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(border: Border.all(color: Colors.white70, width: 3)),
                    ),
                  ),

                SafeArea(
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                        child: Row(
                          children: [
                            SizedBox.square(
                              dimension: 40,
                              child: FittedBox(
                                child: VoiceRing(state: state.ringState, level: _engine.voiceLevel, size: 96),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(status, style: t.titleMedium?.copyWith(color: Colors.white)),
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).maybePop(),
                              tooltip: l.shellCardClose,
                              icon: const Icon(Icons.close, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Container(
                        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          color: const Color(0xCC121216),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (heard.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Text(heard, style: t.bodyMedium?.copyWith(color: Colors.white70)),
                              ),
                            if (reply.trim().isNotEmpty)
                              ConstrainedBox(
                                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.34),
                                child: NotificationListener<ScrollNotification>(
                                  onNotification: (n) {
                                    if (n is ScrollUpdateNotification && n.dragDetails != null) {
                                      _stickToBottom = n.metrics.maxScrollExtent - n.metrics.pixels <= 24;
                                    } else if (n is ScrollEndNotification &&
                                        n.metrics.maxScrollExtent - n.metrics.pixels <= 24) {
                                      _stickToBottom = true;
                                    }
                                    return false;
                                  },
                                  child: SingleChildScrollView(
                                    controller: _scroll,
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: ReplyText(
                                      reply,
                                      style: t.bodyLarge?.copyWith(color: Colors.white),
                                      onAction: (kind, value) {
                                        if (kind == 'send') _sendTyped(value);
                                        if (kind == 'url') unawaited(launchUrl(Uri.parse(value)));
                                      },
                                      planBuilder: (json) => PlanCard(json, nextUser: null, onAnswer: _sendTyped),
                                      fileBuilder: (json) => FileCard(
                                        json,
                                        onOpen: (f) {
                                          if (f.url.isNotEmpty) unawaited(launchUrl(Uri.parse(f.url)));
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (_typing)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: TextField(
                                  controller: _text,
                                  autofocus: true,
                                  minLines: 1,
                                  maxLines: 3,
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: _sendTyped,
                                  decoration: InputDecoration(
                                    hintText: l.cameraHint,
                                    filled: true,
                                    fillColor: Colors.white.withValues(alpha: 0.08),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(20),
                                      borderSide: BorderSide.none,
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    suffixIcon: IconButton(
                                      onPressed: () => _sendTyped(_text.text),
                                      tooltip: l.shellCardSend,
                                      icon: const Icon(Icons.arrow_upward),
                                    ),
                                  ),
                                ),
                              ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  onPressed: _cameras.length > 1 ? _flip : null,
                                  tooltip: l.cameraFlip,
                                  icon: const Icon(Icons.cameraswitch_outlined),
                                ),
                                if (_lens == CameraLensDirection.back)
                                  IconButton(
                                    onPressed: _toggleFlash,
                                    tooltip: l.cameraFlash,
                                    icon: Icon(_flashOn ? Icons.flash_on : Icons.flash_off),
                                  ),
                                IconButton(
                                  onPressed: () => setState(() => _typing = !_typing),
                                  tooltip: _typing ? l.shellCardSpeak : l.shellCardType,
                                  icon: Icon(_typing ? Icons.mic_none : Icons.keyboard_outlined),
                                ),
                                IconButton.filled(
                                  style: IconButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                                  onPressed: () => Navigator.of(context).maybePop(),
                                  tooltip: l.shellCardClose,
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
