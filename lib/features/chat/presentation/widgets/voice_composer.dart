import 'video_note_button.dart';
import 'video_note_capture.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import '../../../../core/widgets/app_action_menu.dart';
import '../../../../core/widgets/app_composer_surface.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../../core/theme/app_theme.dart';

abstract class VoiceRecorder {
  Future<bool> hasPermission();
  Future<void> start();
  Future<String?> stop();
  Future<void> cancel();
  Future<void> dispose();
}

class DeviceVoiceRecorder implements VoiceRecorder {
  final _recorder = AudioRecorder();
  @override
  Future<bool> hasPermission() => _recorder.hasPermission();
  @override
  Future<void> start() async {
    final directory = await getTemporaryDirectory();
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 64000,
        sampleRate: 44100,
        numChannels: 1,
      ),
      path:
          '${directory.path}/voice-${DateTime.now().microsecondsSinceEpoch}.m4a',
    );
  }

  @override
  Future<String?> stop() => _recorder.stop();
  @override
  Future<void> cancel() => _recorder.cancel();
  @override
  Future<void> dispose() => _recorder.dispose();
}

class VoiceComposer extends StatefulWidget {
  const VoiceComposer({
    super.key,
    required this.textField,
    required this.hasText,
    required this.isSending,
    required this.onTextSend,
    required this.onVoiceSend,
    this.recorder,
    this.onFiles,
    this.onGallery,
    this.onVideo,
    this.onVideoHoldStart,
    this.onVideoHoldEnd,
    this.leading,
    this.controlSize = 48,
    this.useGlass = true,
    this.textSendKey = const Key('conversation-send'),
  });
  final Widget textField;
  final Widget? leading;
  final double controlSize;
  final bool useGlass;
  final Key textSendKey;
  final bool hasText;
  final bool isSending;
  final VoidCallback onTextSend;
  final Future<bool> Function(String path, int seconds) onVoiceSend;
  final VoiceRecorder? recorder;
  final VoidCallback? onFiles;
  final VoidCallback? onGallery;
  final VoidCallback? onVideo;
  final VoidCallback? onVideoHoldStart;
  final ValueChanged<VideoNoteHoldAction>? onVideoHoldEnd;
  @override
  State<VoiceComposer> createState() => _VoiceComposerState();
}

class _VoiceComposerState extends State<VoiceComposer>
    with WidgetsBindingObserver {
  VoiceRecorder? _recorder;
  Timer? _timer;
  final _watch = Stopwatch();
  bool _recording = false;
  bool _starting = false;
  bool _pauseRequested = false;
  bool _busy = false;
  bool _held = false;
  bool _released = false;
  bool _cancelled = false;
  String? _draft;
  String? _uploadingDraft;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // iOS briefly reports `inactive` while changing the audio session or
    // showing system UI. Stopping there truncates a valid recording before the
    // user releases the microphone button. Only an actual background/exit
    // transition should finish the draft.
    if (state == AppLifecycleState.inactive) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (_starting || _busy) {
        _pauseRequested = true;
      }
      if (_recording) _finish(send: false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _recorder?.dispose();
    final draft = _draft;
    if (draft != null && draft != _uploadingDraft) _delete(draft);
    super.dispose();
  }

  Future<void> _delete(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  void _error(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        appSnackBar(
          context: context,
          tone: AppSnackBarTone.error,
          content: Text(message),
        ),
      );
    }
  }

  Future<void> _start() async {
    if (_busy || _recording || widget.isSending) return;
    _released = false;
    _cancelled = false;
    _pauseRequested = false;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    try {
      final recorder = _recorder ??= widget.recorder ?? DeviceVoiceRecorder();
      if (!await recorder.hasPermission()) {
        _error('Разрешите доступ к микрофону в настройках приложения.');
        return;
      }
      if (!mounted || _cancelled || _pauseRequested) return;
      _starting = true;
      try {
        await recorder.start();
      } finally {
        _starting = false;
      }
      if (!mounted) {
        await recorder.cancel();
        return;
      }
      _watch
        ..reset()
        ..start();
      setState(() {
        _recording = true;
        _seconds = 0;
        _busy = false;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds = _watch.elapsed.inSeconds);
        if (_seconds >= 300) _finish(send: false);
      });
      if (_cancelled) {
        await _cancel();
      } else if (_pauseRequested) {
        await _finish(send: false);
      } else if (_released) {
        await _finish();
      }
    } catch (_) {
      _error('Не удалось начать запись. Проверьте доступ к микрофону.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    if (_busy) {
      _cancelled = true;
      return;
    }
    setState(() => _busy = true);
    _timer?.cancel();
    _watch.stop();
    try {
      if (_recording) await _recorder?.cancel();
      if (_draft != null) await _delete(_draft!);
      if (mounted) {
        setState(() {
          _recording = false;
          _draft = null;
          _held = false;
        });
      }
    } catch (_) {
      _error('Не удалось отменить запись.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish({bool send = true}) async {
    if (_busy || widget.isSending) {
      if (send) {
        _released = true;
      } else {
        _pauseRequested = true;
      }
      return;
    }
    setState(() => _busy = true);
    try {
      if (_recording) {
        _timer?.cancel();
        _watch.stop();
        _seconds = _watch.elapsed.inSeconds;
        _draft = await _recorder!.stop();
        if (!mounted) {
          if (_draft != null) await _delete(_draft!);
          return;
        }
        setState(() {
          _recording = false;
          _held = false;
        });
        if (_watch.elapsedMilliseconds < 500 || _draft == null) {
          if (_draft != null) await _delete(_draft!);
          _draft = null;
          _error('Запись слишком короткая.');
          return;
        }
        if (_seconds == 0) _seconds = 1;
      }
      if (!send || _draft == null) return;
      final draft = _draft!;
      _uploadingDraft = draft;
      var sent = false;
      try {
        sent = await widget.onVoiceSend(draft, _seconds);
      } finally {
        // The upload may still read the file after this widget is disposed.
        // Keep ownership until its future finishes, including error paths.
        if (sent || !mounted) {
          await _delete(draft);
          if (mounted) setState(() => _draft = null);
        }
        _uploadingDraft = null;
      }
    } catch (_) {
      _error('Не удалось отправить запись. Попробуйте ещё раз.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final voice = _recording || _draft != null;
    final canSend = voice || widget.hasText;
    final showAttachments =
        !voice && (widget.onGallery != null || widget.onFiles != null);
    final blocked = _busy || widget.isSending;
    final time =
        '${(_seconds ~/ 60).toString().padLeft(2, '0')}:${(_seconds % 60).toString().padLeft(2, '0')}';
    return Row(
      crossAxisAlignment: widget.leading == null
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.end,
      children: [
        if (showAttachments)
          AppActionMenuButton<String>(
            key: const Key('chat-attachments'),
            title: tr(context, 'Прикрепить'),
            tooltip: tr(context, 'Прикрепить'),
            enabled: !blocked,
            onSelected: (value) {
              switch (value) {
                case 'gallery':
                  widget.onGallery?.call();
                case 'files':
                  widget.onFiles?.call();
              }
            },
            groups: [
              [
                if (widget.onGallery != null)
                  AppMenuAction(
                    value: 'gallery',
                    label: tr(context, 'Фото и видео'),
                    icon: LucideIcons.images,
                    opensSubmenu: true,
                  ),
                if (widget.onFiles != null)
                  AppMenuAction(
                    value: 'files',
                    label: tr(context, 'Файлы'),
                    icon: LucideIcons.paperclip,
                    opensSubmenu: true,
                  ),
              ],
            ],
            child: AppComposerSurface(
              circular: true,
              child: SizedBox.square(
                dimension: 48,
                child: Icon(
                  LucideIcons.paperclip,
                  color: blocked ? colors.muted : colors.ink,
                  size: 20,
                ),
              ),
            ),
          ),
        if (showAttachments) const SizedBox(width: 8),
        if (!canSend && widget.onVideo != null) ...[
          AppComposerSurface(
            circular: true,
            useGlass: widget.useGlass,
            child: VideoNoteButton(
              buttonKey: const Key('conversation-video-note'),
              enabled: !blocked && !_starting,
              onTap: widget.onVideo!,
              onHoldStart: widget.onVideoHoldStart,
              onHoldEnd: widget.onVideoHoldEnd,
              allowLock: true,
              style: IconButton.styleFrom(
                minimumSize: Size.square(widget.controlSize),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: colors.ink,
                disabledForegroundColor: colors.muted,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (!voice && widget.leading != null) widget.leading!,
        Expanded(
          child: AppComposerSurface(
            useGlass: widget.useGlass,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.controlSize),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: voice
                    ? Row(
                        children: [
                          IconButton(
                            key: const Key('voice-cancel'),
                            tooltip: tr(context, 'Удалить запись'),
                            onPressed: blocked ? null : _cancel,
                            icon: Icon(
                              LucideIcons.trash2,
                              color: colors.error,
                              size: AppIconSizes.standard,
                            ),
                          ),
                          Icon(
                            _recording
                                ? LucideIcons.mic
                                : LucideIcons.audioLines,
                            size: AppIconSizes.standard,
                            color: _recording ? colors.error : colors.accent,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            time,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _held
                                  ? tr(context, '← Отмена · ↑ Закрепить')
                                  : _recording
                                  ? tr(context, 'Идёт запись…')
                                  : tr(context, 'Запись готова'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                      )
                    : widget.textField,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onLongPressStart: (_) {
            if (!voice && !widget.hasText && !blocked) {
              _held = true;
              _start();
            }
          },
          onLongPressMoveUpdate: (details) {
            if (details.offsetFromOrigin.dx < -70) {
              _held = false;
              _cancel();
            } else if (details.offsetFromOrigin.dy < -60 && mounted) {
              setState(() => _held = false);
            }
          },
          onLongPressEnd: (_) {
            if (_held) {
              _released = true;
              _finish();
            }
          },
          child: Semantics(
            label: voice
                ? tr(context, 'Отправить запись')
                : widget.hasText
                ? tr(context, 'Отправить сообщение')
                : tr(context, 'Записать голосовое сообщение'),
            child: AppComposerSurface(
              circular: true,
              accent: canSend && !blocked,
              useGlass: widget.useGlass,
              child: IconButton(
                key: voice
                    ? const Key('voice-send')
                    : widget.hasText
                    ? widget.textSendKey
                    : const Key('voice-record'),
                tooltip: !voice && widget.hasText
                    ? tr(context, 'Отправить')
                    : null,
                onPressed: blocked
                    ? null
                    : voice
                    ? _finish
                    : widget.hasText
                    ? widget.onTextSend
                    : _start,
                style: IconButton.styleFrom(
                  minimumSize: Size.square(widget.controlSize),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: canSend ? colors.onAccent : colors.ink,
                  disabledForegroundColor: colors.muted,
                ),
                icon: blocked
                    ? SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.accent,
                        ),
                      )
                    : Icon(
                        canSend ? LucideIcons.arrowUp : LucideIcons.mic,
                        size: 20,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
