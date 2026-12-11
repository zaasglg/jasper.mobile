import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../../core/localization/app_translations.dart';
import '../../../chat/presentation/widgets/voice_message.dart';
import '../../domain/entities/inbox_voice_clip.dart';
import '../cubit/inbox_cubit.dart';

Future<bool> showInboxVoiceCapture(BuildContext context) async {
  final cubit = context.read<InboxCubit>();
  FocusManager.instance.primaryFocus?.unfocus();
  return await showModalBottomSheet<bool>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) =>
            BlocProvider.value(value: cubit, child: const _InboxVoiceCapture()),
      ) ??
      false;
}

class _InboxVoiceCapture extends StatefulWidget {
  const _InboxVoiceCapture();

  @override
  State<_InboxVoiceCapture> createState() => _InboxVoiceCaptureState();
}

class _InboxVoiceCaptureState extends State<_InboxVoiceCapture>
    with WidgetsBindingObserver {
  final _recorder = AudioRecorder();
  final _elapsed = Stopwatch();
  Timer? _ticker;
  bool _recording = false;
  bool _busy = false;
  bool _backgrounded = false;
  InboxVoiceClip? _clip;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    _backgrounded = state != AppLifecycleState.resumed;
    if (_backgrounded && _recording && !_busy) unawaited(_stop());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy || _recording || _clip != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final allowed = await _recorder.hasPermission();
      if (!mounted) return;
      if (!allowed) {
        _error = 'Разрешите доступ к микрофону.';
        return;
      }
      final temp = await getTemporaryDirectory();
      if (!mounted || _backgrounded) return;
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path:
            '${temp.path}/inbox-voice-${DateTime.now().microsecondsSinceEpoch}.m4a',
      );
      if (!mounted) return;
      _elapsed
        ..reset()
        ..start();
      _recording = true;
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (_busy) return;
        if (_elapsed.elapsed.inSeconds >= InboxVoiceClip.maxSeconds) {
          unawaited(_stop());
        } else if (_elapsed.isRunning) {
          setState(() {});
        }
      });
    } catch (_) {
      _error = 'Не удалось записать голосовую заметку.';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_backgrounded && _recording) unawaited(_stop());
      }
    }
  }

  Future<void> _togglePause() async {
    if (_busy || !_recording) return;
    setState(() => _busy = true);
    try {
      if (_elapsed.isRunning) {
        await _recorder.pause();
        _elapsed.stop();
      } else {
        await _recorder.resume();
        _elapsed.start();
      }
    } catch (_) {
      _error = 'Не удалось записать голосовую заметку.';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_backgrounded) unawaited(_stop());
      }
    }
  }

  Future<void> _stop() async {
    if (_busy || !_recording) return;
    _elapsed.stop();
    _ticker?.cancel();
    setState(() {
      _busy = true;
      _recording = false;
    });
    File? file;
    try {
      final path = await _recorder.stop();
      if (path == null) throw StateError('Missing recording');
      file = File(path);
      final size = await file.length();
      if (size == 0) throw StateError('Empty recording');
      if (size > InboxVoiceClip.maxBytes) {
        _error = 'Размер записи превышает 5 МБ.';
        return;
      }
      final bytes = await file.readAsBytes();
      _clip = InboxVoiceClip(
        id: _clipId(),
        dataUrl: UriData.fromBytes(bytes, mimeType: 'audio/mp4').toString(),
        durationSeconds: (_elapsed.elapsedMilliseconds / 1000).ceil().clamp(
          1,
          InboxVoiceClip.maxSeconds,
        ),
      );
      _error = null;
    } catch (_) {
      _error = 'Не удалось записать голосовую заметку.';
    } finally {
      try {
        await file?.delete();
      } on FileSystemException {
        // The recording lives in the temporary directory.
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  String _clipId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _save() async {
    final clip = _clip;
    if (clip == null || _busy) return;
    final cubit = context.read<InboxCubit>();
    setState(() {
      _busy = true;
      _error = null;
    });
    final saved = await cubit.create(
      tr(context, 'Голосовая заметка'),
      voice: clip,
    );
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error =
            cubit.state.creationErrorMessage ?? 'Не удалось сохранить запись.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final clip = _clip;
    final seconds = _elapsed.elapsed.inSeconds.clamp(
      0,
      InboxVoiceClip.maxSeconds,
    );
    final time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return PopScope(
      canPop: !_busy && !_recording && clip == null,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, 'Голосовая заметка'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: _busy || _recording || clip != null
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(LucideIcons.x),
                    tooltip: tr(context, 'Закрыть'),
                  ),
                ],
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_recording) ...[
                Text(time, textAlign: TextAlign.center),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _togglePause,
                      icon: Icon(
                        _elapsed.isRunning
                            ? LucideIcons.pause
                            : LucideIcons.play,
                      ),
                      label: Text(
                        _elapsed.isRunning
                            ? tr(context, 'Пауза')
                            : tr(context, 'Продолжить запись'),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _stop,
                      icon: const Icon(LucideIcons.square),
                      label: Text(tr(context, 'Остановить запись')),
                    ),
                  ],
                ),
              ] else if (clip != null) ...[
                VoiceMessagePlayer(
                  key: ValueKey(clip.id),
                  id: clip.id,
                  source: clip.dataUrl,
                  durationSeconds: clip.durationSeconds,
                  compact: true,
                ),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(tr(context, 'Сохранить запись')),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _clip = null;
                          _error = null;
                        }),
                  child: Text(tr(context, 'Удалить запись')),
                ),
              ] else
                FilledButton.icon(
                  onPressed: _busy ? null : _start,
                  icon: const Icon(LucideIcons.mic),
                  label: Text(tr(context, 'Начать запись')),
                ),
              if (_error case final error?)
                Text(
                  tr(context, error),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
