import 'package:jospar/core/localization/app_translations.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, debugPrint, debugPrintStack;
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
    loadBytes: () async {
      final url = message.attachmentDataUrl;
      return url != null
          ? ChatAttachmentLoader.decodePayload(url)
          : ChatAttachmentLoader(sl<Dio>()).load(message.id);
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
    this.durationLabel,
  }) : assert((loadBytes == null) != (networkSource == null));

  final String id;
  final Future<Uint8List> Function()? loadBytes;
  final Uri? networkSource;
  final bool showPreview;
  final String? durationLabel;

  @override
  State<VideoNotePlayer> createState() => _VideoNotePlayerState();
}

class _VideoNotePlayerState extends State<VideoNotePlayer> {
  VideoPlayerController? _player;
  File? _file;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    if (widget.showPreview) _load();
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
        final bytes = await widget.loadBytes!();
        if (!mounted) return null;
        final extension = ChatAttachmentLoader.videoExtension(bytes);
        final dir = await getTemporaryDirectory();
        final file = File(
          '${dir.path}/video-note-${DateTime.now().microsecondsSinceEpoch}.$extension',
        );
        await file.writeAsBytes(bytes);
        if (!mounted) {
          await _delete(file);
          return null;
        }
        _file = file;
        player = VideoPlayerController.file(file);
      }
      _player = player;
      await player.initialize();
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
    await player?.dispose();
    final file = _file;
    _file = null;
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
    _player?.dispose();
    final file = _file;
    if (file != null) _delete(file);
    super.dispose();
  }

  Widget _roundPreview(BuildContext context, VideoPlayerValue? value) {
    final theme = Theme.of(context).colorScheme;
    final playing = value?.isPlaying ?? false;
    final position = value?.position.inSeconds ?? 0;
    final duration = value?.duration.inSeconds ?? 0;
    final time = playing
        ? '${position ~/ 60}:${(position % 60).toString().padLeft(2, '0')}'
        : widget.durationLabel;
    final progress = duration == 0
        ? 0.0
        : ((value?.position.inMilliseconds ?? 0) /
                  value!.duration.inMilliseconds)
              .clamp(0.0, 1.0);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (value?.isInitialized == true) VideoCover(controller: _player!),
        if (!playing) const ColoredBox(color: Colors.black26),
        Padding(
          padding: const EdgeInsets.all(3),
          child: CircularProgressIndicator(
            value: progress,
            strokeWidth: 3,
            backgroundColor: Colors.white38,
            color: theme.primary,
          ),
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
      label: tr(context, 'Видеозаметка'),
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
                      builder: (_, value, _) => Stack(
                        fit: StackFit.expand,
                        children: [
                          VideoCover(controller: player),
                          if (!value.isPlaying)
                            const Center(
                              child: Icon(
                                LucideIcons.play,
                                color: Colors.white,
                                size: 40,
                              ),
                            ),
                          Positioned(
                            bottom: 24,
                            left: 40,
                            right: 40,
                            child: VideoProgressIndicator(
                              player,
                              allowScrubbing: true,
                              colors: const VideoProgressColors(
                                playedColor: AppColors.accent,
                                backgroundColor: Colors.white38,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Center(
                      child: _busy
                          ? const CircularProgressIndicator()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.video,
                                  size: 40,
                                  color: AppColors.accent,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _error ??
                                      widget.durationLabel ??
                                      'Видеозаметка',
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
