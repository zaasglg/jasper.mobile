import 'package:jospar/core/localization/app_translations.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:video_player/video_player.dart';
import '../../../../core/theme/app_theme.dart';

enum VideoNoteHoldAction { holding, release, cancel, lock }

class VideoNoteCapture extends StatefulWidget {
  const VideoNoteCapture({
    super.key,
    required this.onSend,
    this.maxFileBytes,
    this.holdAction,
    this.onClose,
    this.quickTap = false,
    this.allowHoldLock = false,
    this.sendOnStop = false,
    this.glassBackground = false,
  });

  final ValueListenable<VideoNoteHoldAction>? holdAction;
  final VoidCallback? onClose;
  final bool quickTap;
  final bool allowHoldLock;
  final bool sendOnStop;
  final bool glassBackground;
  final int? maxFileBytes;
  final Future<bool> Function(String path, int seconds) onSend;
  @override
  State<VideoNoteCapture> createState() => _VideoNoteCaptureState();
}

class _VideoNoteCaptureState extends State<VideoNoteCapture>
    with WidgetsBindingObserver {
  static const _maxSeconds = 60;
  List<CameraDescription> _cameras = [];
  CameraController? _camera;
  VideoPlayerController? _player;
  File? _draft;
  Timer? _timer;
  final _watch = Stopwatch();
  int _seconds = 0;
  int _generation = 0;
  bool _recording = false;
  bool _busy = true;
  bool _sending = false;
  bool _startedByHold = false;
  bool _startedByTap = false;
  bool _foreground = true;
  bool _interrupted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.holdAction?.addListener(_handleHold);
    _initialize();
  }

  Future<void> _initialize({CameraDescription? description}) async {
    final generation = ++_generation;
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    CameraController? controller;
    try {
      if (_cameras.isEmpty) _cameras = await availableCameras();
      if (!mounted || generation != _generation) return;
      if (_cameras.isEmpty) {
        throw CameraException('NoCamera', 'Камера недоступна');
      }
      final selected =
          description ??
          _cameras.firstWhere(
            (camera) => camera.lensDirection == CameraLensDirection.front,
            orElse: () => _cameras.first,
          );
      final previous = _camera;
      _camera = null;
      await previous?.dispose();
      final maxBytes = widget.maxFileBytes;
      controller = CameraController(
        selected,
        ResolutionPreset.medium,
        enableAudio: true,
        videoBitrate: maxBytes == null ? null : maxBytes * 7 ~/ _maxSeconds,
      );
      await controller.initialize();
      if (!mounted || generation != _generation) {
        await controller.dispose();
        return;
      }
      setState(() => _camera = controller);
    } catch (_) {
      await controller?.dispose();
      if (mounted && generation == _generation) {
        setState(
          () => _error =
              'Не удалось открыть камеру. Проверьте разрешения камеры и микрофона в настройках.',
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
        if (!_foreground) {
          unawaited(_releaseCamera());
        } else if (!_interrupted) {
          if (widget.quickTap && !_startedByTap && _camera != null) {
            _startedByTap = true;
            _start();
          } else {
            _handleHold();
          }
        }
      }
    }
  }

  Future<void> _switchCamera(CameraDescription next) async {
    final camera = _camera;
    if (_busy || !_foreground || camera == null) return;
    if (!_recording) {
      await _initialize(description: next);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await camera.setDescription(next);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Не удалось переключить камеру.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_interrupted) {
          unawaited(_suspend());
        } else if (_seconds >= _maxSeconds) {
          unawaited(_stop());
        } else {
          _handleHold();
        }
      }
    }
  }

  void _close() {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose();
    } else {
      Navigator.pop(context);
    }
  }

  void _requestClose() {
    if (_sending || (_busy && _recording)) return;
    if (_recording) {
      _stop(discard: true);
    } else {
      _close();
    }
  }

  void _handleHold() {
    if (_sending || !_foreground || _interrupted) return;
    final action = widget.holdAction?.value;
    if (_busy) {
      if ((action == VideoNoteHoldAction.cancel ||
              (widget.allowHoldLock &&
                  action == VideoNoteHoldAction.release)) &&
          !_startedByHold &&
          _draft == null) {
        _close();
      }
      return;
    }
    switch (action) {
      case VideoNoteHoldAction.holding:
      case VideoNoteHoldAction.lock:
        if (_camera != null &&
            !_recording &&
            _draft == null &&
            !_startedByHold) {
          _startedByHold = true;
          _start();
        } else if (mounted) {
          setState(() {});
        }
      case VideoNoteHoldAction.release:
        if (!_startedByHold) {
          if (widget.allowHoldLock) _close();
        } else if (_recording) {
          _stop(sendImmediately: true);
        } else if (_draft != null) {
          _startedByHold = false;
          _send();
        }
      case VideoNoteHoldAction.cancel:
        if (_recording) {
          _stop(discard: true);
        } else {
          _close();
        }
      case null:
        break;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _foreground = false;
      _interrupted = true;
      _startedByTap = true;
      if (!_busy && _camera != null) unawaited(_suspend());
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (_camera == null && _draft == null && !_busy) _initialize();
    }
  }

  Future<void> _suspend() async {
    if (_recording) {
      await _stop();
    } else {
      await _releaseCamera();
    }
  }

  Future<void> _releaseCamera() async {
    final camera = _camera;
    if (camera == null) return;
    setState(() => _camera = null);
    await camera.dispose();
  }

  Future<void> _start() async {
    if (_busy || !_foreground || _camera == null) return;
    _interrupted = false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _camera!.startVideoRecording();
      if (!mounted) return;
      _watch
        ..reset()
        ..start();
      setState(() {
        _recording = true;
        _seconds = 0;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _seconds = _watch.elapsed.inSeconds);
        if (_seconds >= _maxSeconds) _stop();
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Не удалось начать запись. Попробуйте ещё раз.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (!_foreground || _interrupted) {
          unawaited(_suspend());
        } else if (widget.holdAction?.value != VideoNoteHoldAction.holding) {
          _handleHold();
        }
      }
    }
  }

  Future<void> _stop({
    bool sendImmediately = false,
    bool discard = false,
  }) async {
    if (_busy || !_recording || _camera == null) return;
    setState(() => _busy = true);
    _timer?.cancel();
    _watch.stop();
    try {
      final recording = await _camera!.stopVideoRecording();
      final file = File(recording.path);
      if (!mounted) {
        await _delete(file);
        return;
      }
      setState(() => _recording = false);
      if (discard || widget.holdAction?.value == VideoNoteHoldAction.cancel) {
        await _delete(file);
        if (mounted) _close();
        return;
      }
      _draft = file;
      _seconds = _watch.elapsed.inSeconds.clamp(1, _maxSeconds);
      if (!sendImmediately || _interrupted) await _preparePreview(file);
    } catch (_) {
      if (mounted) {
        setState(() {
          _recording = false;
          _error =
              'Не удалось сохранить или просмотреть запись. Можно повторить запись.';
        });
      }
    } finally {
      if (mounted && _interrupted) {
        await _releaseCamera();
      }
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (_interrupted) {
      final draft = _draft;
      if (_player == null && draft != null) await _preparePreview(draft);
      return;
    }
    if (widget.holdAction?.value == VideoNoteHoldAction.cancel) {
      _close();
    } else if (sendImmediately ||
        (_startedByHold &&
            widget.holdAction?.value == VideoNoteHoldAction.release)) {
      _startedByHold = false;
      await _send();
    }
  }

  Future<void> _preparePreview(File file) async {
    final player = VideoPlayerController.file(file);
    _player = player;
    try {
      await player.initialize().timeout(const Duration(seconds: 8));
      if (!mounted || _player != player) return;
      await player.setLooping(true);
      if (mounted) setState(() {});
    } catch (_) {
      if (!mounted || _player != player) return;
      _player = null;
      unawaited(player.dispose().catchError((Object _) {}));
      setState(() => _error ??= 'Не удалось открыть предпросмотр видео.');
    }
  }

  Future<void> _retake() async {
    if (_busy || _sending) return;
    _startedByHold = false;
    setState(() => _busy = true);
    await _player?.dispose();
    _player = null;
    final draft = _draft;
    _draft = null;
    if (draft != null) await _delete(draft);
    if (mounted) await _initialize(description: _camera?.description);
  }

  Future<void> _send() async {
    final draft = _draft;
    if (draft == null || _sending || _busy) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await _player?.pause();
      final maxBytes = widget.maxFileBytes;
      if (maxBytes != null) {
        final length = await draft.length();
        if (!mounted) return;
        if (length == 0 || length > maxBytes) {
          setState(
            () => _error = length == 0
                ? 'Не удалось записать видео. Попробуйте ещё раз.'
                : 'Не удалось отправить запись. Максимальный размер — {p0} МБ.',
          );
          return;
        }
      }
      final sent = await widget.onSend(draft.path, _seconds);
      if (!mounted) return;
      if (sent) {
        _close();
      } else {
        setState(
          () => _error =
              'Не удалось отправить видеозаметку. Запись сохранена — повторите отправку.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Не удалось отправить видеозаметку. Запись сохранена — повторите отправку.',
        );
      }
    } finally {
      if (mounted && _error != null && _player == null && _draft == draft) {
        await _preparePreview(draft);
      }
      if (mounted) {
        setState(() => _sending = false);
      } else {
        await _delete(draft);
      }
    }
  }

  Future<void> _delete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  @override
  void dispose() {
    ++_generation;
    WidgetsBinding.instance.removeObserver(this);
    widget.holdAction?.removeListener(_handleHold);
    _timer?.cancel();
    _camera?.dispose();
    _player?.dispose();
    final draft = _draft;
    if (draft != null && !_sending) _delete(draft);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final camera = _camera;
    final nextLens =
        camera?.description.lensDirection == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    final nextCamera = _cameras
        .where((item) => item.lensDirection == nextLens)
        .firstOrNull;
    final isHeld = widget.holdAction?.value == VideoNoteHoldAction.holding;
    final isLocked = widget.holdAction?.value == VideoNoteHoldAction.lock;
    final discardButton = IconButton.filledTonal(
      tooltip: tr(context, 'Удалить запись'),
      style: IconButton.styleFrom(
        foregroundColor: const AppPalette(true).error,
        backgroundColor: Colors.white.withValues(alpha: 0.14),
        minimumSize: const Size.square(48),
      ),
      onPressed: _requestClose,
      icon: const Icon(LucideIcons.trash2, size: AppIconSizes.standard),
    );
    final content = Scaffold(
      backgroundColor: widget.glassBackground
          ? Colors.transparent
          : const Color(0xFF161525),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        systemOverlayStyle: SystemUiOverlayStyle.light,
        centerTitle: true,
        title: Text(
          tr(context, 'Видеозаметка'),
          style: const TextStyle(color: Colors.white),
        ),
        leading: Center(
          child: IconButton.filledTonal(
            tooltip: tr(context, 'Закрыть'),
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: 0.14),
            ),
            onPressed: _sending || (_busy && _recording) ? null : _requestClose,
            icon: const Icon(LucideIcons.x, size: AppIconSizes.standard),
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              Flexible(
                flex: 5,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipOval(
                        child: ColoredBox(
                          color: Colors.black,
                          child: player?.value.isInitialized == true
                              ? ValueListenableBuilder<VideoPlayerValue>(
                                  valueListenable: player!,
                                  builder: (_, value, _) => Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      VideoCover(controller: player),
                                      VideoNoteProgressRing(
                                        progress: videoNotePlaybackProgress(
                                          value,
                                        ),
                                        color: AppColors.accent,
                                      ),
                                      Center(
                                        child: IconButton.filledTonal(
                                          onPressed: () => value.isPlaying
                                              ? player.pause()
                                              : player.play(),
                                          icon: Icon(
                                            value.isPlaying
                                                ? LucideIcons.pause
                                                : LucideIcons.play,
                                            size: AppIconSizes.standard,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : _draft == null &&
                                    camera?.value.isInitialized == true
                              ? LayoutBuilder(
                                  builder: (_, constraints) => FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width: constraints.maxWidth,
                                      height:
                                          MediaQuery.orientationOf(context) ==
                                              Orientation.portrait
                                          ? constraints.maxWidth *
                                                camera!.value.aspectRatio
                                          : constraints.maxWidth /
                                                camera!.value.aspectRatio,
                                      child: CameraPreview(camera),
                                    ),
                                  ),
                                )
                              : Center(
                                  child: _busy
                                      ? const CircularProgressIndicator(
                                          color: Colors.white,
                                        )
                                      : const Icon(
                                          LucideIcons.cameraOff,
                                          color: Colors.white,
                                          size: 42,
                                        ),
                                ),
                        ),
                      ),
                      if (_recording)
                        VideoNoteProgressRing(
                          key: const Key('video-note-recording-progress'),
                          progress: _seconds / _maxSeconds,
                          color: Colors.redAccent,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                '${_recording ? '● ' : ''}${(_seconds ~/ 60).toString().padLeft(2, '0')}:${(_seconds % 60).toString().padLeft(2, '0')}',
                style: TextStyle(
                  color: _recording ? Colors.redAccent : Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  context,
                  isHeld
                      ? widget.allowHoldLock
                            ? 'Отпустите для отправки · ← отмена · ↑ фиксация'
                            : 'Отпустите для отправки · влево для отмены'
                      : isLocked && _recording
                      ? 'Запись зафиксирована'
                      : 'До 60 секунд',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    tr(context, _error!, {
                      'p0': (widget.maxFileBytes ?? 0) ~/ (1024 * 1024),
                    }),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
              const Spacer(),
              if (_sending || _busy)
                const CircularProgressIndicator(color: Colors.white)
              else if (_draft != null)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: _retake,
                      icon: const Icon(
                        LucideIcons.rotateCcw,
                        size: AppIconSizes.standard,
                      ),
                      label: Text(tr(context, 'Перезаписать')),
                    ),
                    FilledButton.icon(
                      onPressed: _send,
                      icon: const Icon(
                        LucideIcons.sendHorizontal,
                        size: AppIconSizes.standard,
                      ),
                      label: Text(tr(context, 'Отправить')),
                    ),
                    discardButton,
                  ],
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton.filledTonal(
                      tooltip: tr(context, 'Переключить камеру'),
                      style: IconButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.14),
                      ),
                      onPressed: camera == null || nextCamera == null
                          ? null
                          : () => _switchCamera(nextCamera),
                      icon: const Icon(
                        LucideIcons.switchCamera,
                        size: AppIconSizes.standard,
                      ),
                    ),
                    IconButton.filled(
                      key: const Key('video-note-record'),
                      iconSize: 36,
                      style: IconButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: _recording && !widget.sendOnStop
                            ? Colors.redAccent
                            : AppColors.accent,
                        padding: const EdgeInsets.all(16),
                      ),
                      tooltip: tr(
                        context,
                        _recording
                            ? (widget.sendOnStop
                                  ? 'Отправить'
                                  : 'Остановить запись')
                            : 'Начать запись',
                      ),
                      onPressed: _recording
                          ? () => _stop(sendImmediately: widget.sendOnStop)
                          : camera == null
                          ? _initialize
                          : _start,
                      icon: Icon(
                        !_recording
                            ? LucideIcons.video
                            : widget.sendOnStop
                            ? LucideIcons.sendHorizontal
                            : LucideIcons.square,
                        size: AppIconSizes.standard,
                      ),
                    ),
                    if (_recording)
                      discardButton
                    else
                      const SizedBox(width: 48),
                  ],
                ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: widget.onClose == null && !_sending && !(_busy && _recording),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.onClose != null) _requestClose();
      },
      child: widget.glassBackground
          ? Stack(
              fit: StackFit.expand,
              children: [
                ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                    child: const ColoredBox(color: Color(0xA6212130)),
                  ),
                ),
                content,
              ],
            )
          : content,
    );
  }
}

class VideoCover extends StatelessWidget {
  const VideoCover({super.key, required this.controller});
  final VideoPlayerController controller;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.cover,
    child: SizedBox(
      width: controller.value.size.width,
      height: controller.value.size.height,
      child: VideoPlayer(controller),
    ),
  );
}

double videoNotePlaybackProgress(VideoPlayerValue value) {
  final duration = value.duration.inMicroseconds;
  if (duration <= 0) return 0;
  return (value.position.inMicroseconds / duration).clamp(0.0, 1.0);
}

class VideoNoteProgressRing extends StatelessWidget {
  const VideoNoteProgressRing({
    super.key,
    required this.progress,
    required this.color,
  });

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: CircularProgressIndicator(
        value: progress,
        strokeWidth: 3,
        strokeCap: StrokeCap.round,
        backgroundColor: Colors.white38,
        color: color,
      ),
    ),
  );
}
