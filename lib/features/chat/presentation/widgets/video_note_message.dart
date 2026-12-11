import 'package:jospar/core/localization/app_translations.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, defaultTargetPlatform, debugPrint, debugPrintStack;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/chat_message_model.dart';
import '../../data/services/chat_attachment_loader.dart';
import 'video_note_capture.dart';

class VideoNoteMessage extends StatelessWidget {
  const VideoNoteMessage({super.key, required this.message});
  final ChatMessageModel message;
  @override
  Widget build(BuildContext context) => VideoNotePlayer(
    id: message.id,
    durationLabel: message.formattedDuration,
    loadThumbnail: message.attachmentDataUrl != null || sl.isRegistered<Dio>(),
    loadBytes: (cancelToken) async {
      final url = message.attachmentDataUrl;
      return url != null
          ? ChatAttachmentLoader.decodePayload(url)
          : ChatAttachmentLoader(
              sl<Dio>(),
            ).load(message.id, cancelToken: cancelToken);
    },
  );
}

class VideoNotePlayer extends StatefulWidget {
  const VideoNotePlayer({
    super.key,
    required this.id,
    this.loadBytes,
    this.networkSource,
    this.showPreview = false,
    this.loadThumbnail = false,
    this.durationLabel,
  }) : assert((loadBytes == null) != (networkSource == null));

  final String id;
  final Future<Uint8List> Function(CancelToken)? loadBytes;
  final Uri? networkSource;
  final bool showPreview;
  final bool loadThumbnail;
  final String? durationLabel;

  @override
  State<VideoNotePlayer> createState() => _VideoNotePlayerState();
}

class _VideoNotePlayerState extends State<VideoNotePlayer> {
  static const _previewChannel = MethodChannel('jospar/video_note_preview');
  static const _thumbnailCacheLimit = 32;
  static final _thumbnailCache = <String, Uint8List>{};
  static Future<void> _previewQueue = Future.value();

  final _cancelDownload = CancelToken();
  VideoPlayerController? _player;
  File? _file;
  Future<File?>? _fileLoad;
  Uint8List? _thumbnail;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    if (widget.showPreview) {
      unawaited(_load());
    } else if (widget.loadThumbnail &&
        widget.loadBytes != null &&
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      final cached = _thumbnailCache.remove(widget.id);
      if (cached != null) {
        _thumbnailCache[widget.id] = cached;
        _thumbnail = cached;
      } else {
        _previewQueue = _previewQueue.then((_) => _loadThumbnail());
      }
    }
  }

  Future<void> _loadThumbnail() async {
    if (!mounted) return;
    final cached = _thumbnailCache[widget.id];
    if (cached != null) {
      setState(() => _thumbnail = cached);
      return;
    }
    try {
      final file = await _loadLocalFile();
      if (!mounted || file == null) return;
      final bytes = await _previewChannel
          .invokeMethod<Uint8List>('thumbnail', file.path)
          .timeout(const Duration(seconds: 8));
      if (!mounted) return;
      if (bytes != null && bytes.isNotEmpty) {
        _thumbnailCache[widget.id] = bytes;
        if (_thumbnailCache.length > _thumbnailCacheLimit) {
          _thumbnailCache.remove(_thumbnailCache.keys.first);
        }
        setState(() => _thumbnail = bytes);
        return;
      }
    } catch (_) {}

    if (mounted) await _load();
  }

  Future<File?> _loadLocalFile() async {
    final file = _file;
    if (file != null) return file;
    final pending = _fileLoad;
    if (pending != null) return pending;
    final request = _downloadLocalFile();
    _fileLoad = request;
    try {
      return await request;
    } finally {
      _fileLoad = null;
    }
  }

  Future<File?> _downloadLocalFile() async {
    final bytes = await widget.loadBytes!(_cancelDownload);
    if (!mounted) return null;
    final extension = ChatAttachmentLoader.videoExtension(bytes);
    final dir = await getTemporaryDirectory();
    if (!mounted) return null;
    final file = File(
      '${dir.path}/video-note-${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    try {
      await file.writeAsBytes(bytes);
    } catch (_) {
      await _delete(file);
      rethrow;
    }
    if (!mounted) {
      await _delete(file);
      return null;
    }
    return _file = file;
  }

  Future<VideoPlayerController?> _load() async {
    final current = _player;
    if (current?.value.isInitialized == true) return current;
    if (_busy) return null;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final source = widget.networkSource;
      final VideoPlayerController player;
      if (source != null) {
        player = VideoPlayerController.networkUrl(source.removeFragment());
      } else {
        final file = await _loadLocalFile();
        if (!mounted || file == null) return null;
        player = VideoPlayerController.file(file);
      }
      _player = player;
      await player.initialize().timeout(const Duration(seconds: 12));
      return mounted ? player : null;
    } catch (error, stack) {
      await _playbackError(error, stack);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle() async {
    final player = await _load();
    if (player == null || !mounted) return;
    try {
      if (player.value.isPlaying) {
        await player.pause();
      } else {
        if (player.value.position >= player.value.duration) {
          await player.seekTo(Duration.zero);
        }
        await player.play();
      }
    } catch (error, stack) {
      await _playbackError(error, stack);
    }
  }

  Future<void> _playbackError(Object error, StackTrace stack) async {
    if (kDebugMode) {
      debugPrint('Video note ${widget.id}: ${error.runtimeType}');
      debugPrintStack(stackTrace: stack);
    }
    final player = _player;
    _player = null;
    final file = _file;
    _file = null;
    if (player != null) {
      unawaited(player.dispose().catchError((Object _) {}));
    }
    if (file != null) await _delete(file);
    if (mounted) {
      setState(() => _error = 'Не удалось воспроизвести. Повторить');
    }
  }

  Future<void> _delete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  @override
  void dispose() {
    _cancelDownload.cancel();
    _player?.dispose();
    final file = _file;
    if (file != null) _delete(file);
    super.dispose();
  }

  Widget _roundPreview(BuildContext context, VideoPlayerValue? value) {
    final theme = Theme.of(context).colorScheme;
    final playing = value?.isPlaying ?? false;
    final position = value?.position.inSeconds ?? 0;
    final time = playing
        ? '${position ~/ 60}:${(position % 60).toString().padLeft(2, '0')}'
        : widget.durationLabel;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (value?.isInitialized == true)
          VideoCover(controller: _player!)
        else if (_thumbnail case final bytes?)
          Image.memory(
            bytes,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || !identical(_thumbnail, bytes)) return;
                _thumbnailCache.remove(widget.id);
                setState(() => _thumbnail = null);
                unawaited(_load());
              });
              return const SizedBox.expand();
            },
          ),
        if (!playing) const ColoredBox(color: Colors.black26),
        VideoNoteProgressRing(
          progress: value == null ? 0 : videoNotePlaybackProgress(value),
          color: theme.primary,
        ),
        if (!playing)
          Center(
            child: _busy
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Colors.black45,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Icon(
                        _error == null
                            ? LucideIcons.play
                            : LucideIcons.rotateCcw,
                        size: 24,
                        color: Colors.white,
                      ),
                    ),
                  ),
          ),
        if (time != null)
          Positioned(
            bottom: 13,
            left: 0,
            right: 0,
            child: Center(
              child: DecoratedBox(
                decoration: const ShapeDecoration(
                  color: Colors.black54,
                  shape: StadiumBorder(),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    time,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (widget.showPreview) {
      return Semantics(
        label: tr(context, _error ?? 'Видеозаметка'),
        button: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200, maxHeight: 200),
          child: AspectRatio(
            aspectRatio: 1,
            child: ClipOval(
              child: Material(
                color: const Color(0xFF272733),
                child: InkWell(
                  key: Key('video-note-${widget.id}'),
                  onTap: _toggle,
                  child: player?.value.isInitialized == true
                      ? ValueListenableBuilder<VideoPlayerValue>(
                          valueListenable: player!,
                          builder: (context, value, _) =>
                              _roundPreview(context, value),
                        )
                      : _roundPreview(context, null),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      label: tr(context, _error ?? 'Видеозаметка'),
      button: true,
      child: SizedBox(
        width: 210,
        height: 210,
        child: ClipOval(
          child: Material(
            color: AppColors.accent.withValues(alpha: 0.15),
            child: InkWell(
              key: Key('video-note-${widget.id}'),
              onTap: _toggle,
              child: player?.value.isInitialized == true
                  ? ValueListenableBuilder<VideoPlayerValue>(
                      valueListenable: player!,
                      builder: (_, value, _) => LayoutBuilder(
                        builder: (_, constraints) {
                          final center = constraints.biggest.center(
                            Offset.zero,
                          );
                          bool seekAroundEdge(Offset position) {
                            final delta = position - center;
                            if (delta.distance < center.dx - 28) return false;
                            final sweep =
                                (math.atan2(delta.dy, delta.dx) + math.pi / 2) %
                                (2 * math.pi);
                            final micros =
                                value.duration.inMicroseconds *
                                sweep /
                                (2 * math.pi);
                            unawaited(
                              player
                                  .seekTo(
                                    Duration(microseconds: micros.round()),
                                  )
                                  .catchError(_playbackError),
                            );
                            return true;
                          }

                          return GestureDetector(
                            onTapUp: (details) {
                              if (!seekAroundEdge(details.localPosition)) {
                                unawaited(_toggle());
                              }
                            },
                            onPanUpdate: (details) =>
                                seekAroundEdge(details.localPosition),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                VideoCover(controller: player),
                                VideoNoteProgressRing(
                                  progress: videoNotePlaybackProgress(value),
                                  color: AppColors.accent,
                                ),
                                if (!value.isPlaying)
                                  const Center(
                                    child: Icon(
                                      LucideIcons.play,
                                      color: Colors.white,
                                      size: 40,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    )
                  : _thumbnail != null
                  ? _roundPreview(context, null)
                  : Center(
                      child: _busy
                          ? const CircularProgressIndicator()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _error == null
                                      ? LucideIcons.play
                                      : LucideIcons.rotateCcw,
                                  size: 40,
                                  color: AppColors.accent,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _error != null
                                      ? tr(context, _error!)
                                      : widget.durationLabel ??
                                            tr(context, 'Видеозаметка'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: AppColors.accent,
                                  ),
                                ),
                              ],
                            ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
