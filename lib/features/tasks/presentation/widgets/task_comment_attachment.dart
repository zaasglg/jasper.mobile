import 'task_attachment_thumbnail.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../../chat/presentation/widgets/voice_message.dart';
import '../../../chat/data/services/chat_attachment_loader.dart';
import '../../../chat/presentation/widgets/video_note_message.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_ui_tokens.dart';
import '../../../storage/data/storage_collector.dart';
import '../../../storage/domain/entities/storage_enums.dart';
import '../../data/models/task_detail_model.dart';

class TaskCommentAttachment extends StatelessWidget {
  const TaskCommentAttachment({
    required this.file,
    required this.onOpen,
    super.key,
  });

  final TaskFileModel file;
  final VoidCallback onOpen;

  static final _videoNoteName = RegExp(r'^video-note-\d+-(\d+)s\.(webm|mp4)$');

  static bool isVideoNote(TaskFileModel file) =>
      _videoNoteName.hasMatch(file.name);

  static bool hasImagePreview(TaskFileModel file) =>
      file.dataUrl?.trim().isNotEmpty == true &&
      StorageCollector.classify(file.name, file.type) == StorageFileKind.image;

  static final _voiceNoteName = RegExp(r'^voice-note-\d+-(\d+)s\.m4a$');

  @override
  Widget build(BuildContext context) {
    final videoNote = _videoNoteName.firstMatch(file.name);
    final source = file.dataUrl?.trim();
    final sourceUri = source != null ? Uri.tryParse(source) : null;
    final networkSource =
        sourceUri != null &&
            (sourceUri.scheme == 'https' || sourceUri.scheme == 'http') &&
            sourceUri.host.isNotEmpty
        ? sourceUri
        : null;
    final voiceNote = _voiceNoteName.firstMatch(file.name);
    if (voiceNote != null &&
        source != null &&
        (source.startsWith('data:audio/') || networkSource != null)) {
      return VoiceMessagePlayer(
        id: file.id,
        source: source,
        durationSeconds: int.tryParse(voiceNote[1]!),
      );
    }
    if (videoNote != null &&
        source != null &&
        (source.startsWith('data:') || networkSource != null)) {
      final seconds = int.tryParse(videoNote[1]!) ?? 0;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: VideoNotePlayer(
          key: ValueKey((file.id, source)),
          id: file.name,
          durationLabel:
              '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
          showPreview: true,
          networkSource: networkSource,
          loadBytes: networkSource == null
              ? (_) async => ChatAttachmentLoader.decodePayload(source)
              : null,
        ),
      );
    }
    final colors = Theme.of(context).colorScheme;
    final kind = StorageCollector.classify(file.name, file.type);
    if (hasImagePreview(file)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('comment-file-${file.id}'),
            onTap: onOpen,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 252),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: Semantics(
                  image: true,
                  label: tr(context, 'Фото'),
                  child: TaskAttachmentThumbnail(
                    file: file,
                    fallback: Center(
                      child: Icon(LucideIcons.image, color: colors.primary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final (icon, label) = switch (kind) {
      StorageFileKind.pdf => (LucideIcons.fileText, 'PDF'),
      StorageFileKind.image => (LucideIcons.image, 'Изображение'),
      StorageFileKind.video => (LucideIcons.circlePlay, 'Видео'),
      StorageFileKind.audio => (LucideIcons.music2, 'Аудио'),
      _ => (LucideIcons.fileText, 'Файл'),
    };
    final extension = RegExp(
      r'\.([a-zA-Z0-9]{1,10})$',
    ).firstMatch(file.name)?.group(1)?.toUpperCase();
    final type = kind == StorageFileKind.pdf ? 'PDF' : extension ?? label;
    final metadata = [
      type,
      if (file.size > 0) StorageCollector.formatSize(file.size),
    ].join(' · ');
    final card = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          key: ValueKey('comment-file-${file.id}'),
          onTap: onOpen,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.smMd),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: label,
                  child: Icon(icon, color: colors.primary),
                ),
                const SizedBox(width: AppSpacing.smMd),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        file.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body(context)?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        metadata,
                        style: AppTypography.caption(
                          context,
                        )?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  LucideIcons.download,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (kind != StorageFileKind.pdf || source == null) return card;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 236),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onOpen,
              child: SizedBox(
                height: 128,
                child: TaskPdfThumbnail(
                  key: ValueKey((file.id, source)),
                  source: source,
                  fallback: Center(
                    child: Icon(
                      LucideIcons.fileText,
                      color: colors.primary,
                      size: 34,
                    ),
                  ),
                ),
              ),
            ),
          ),
          card,
        ],
      ),
    );
  }
}

class TaskDraftAttachment extends StatelessWidget {
  const TaskDraftAttachment({
    required this.file,
    required this.onOpen,
    required this.onRemove,
    super.key,
  });

  final TaskFileModel file;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final kind = StorageCollector.classify(file.name, file.type);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isPhoto = kind == StorageFileKind.image;
    final icon = switch (kind) {
      StorageFileKind.image => LucideIcons.image,
      StorageFileKind.video => LucideIcons.film,
      StorageFileKind.audio => LucideIcons.music2,
      _ => LucideIcons.fileText,
    };
    final iconTile = ColoredBox(
      color: colors.primary.withValues(alpha: .09),
      child: Center(child: Icon(icon, size: 20, color: colors.primary)),
    );
    return SizedBox(
      width: isPhoto ? 116 : 216,
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 0, 6),
                  child: isPhoto
                      ? Semantics(
                          label: tr(context, 'Фото'),
                          image: true,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(11),
                            child: SizedBox.expand(
                              child: TaskAttachmentThumbnail(
                                file: file,
                                cacheWidth: 216,
                                fallback: iconTile,
                              ),
                            ),
                          ),
                        )
                      : Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox.square(
                                dimension: 38,
                                child: iconTile,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    file.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelLarge,
                                  ),
                                  if (file.size > 0)
                                    Text(
                                      StorageCollector.formatSize(file.size),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
            IconButton(
              tooltip: tr(context, 'Удалить вложение'),
              onPressed: onRemove,
              icon: const Icon(LucideIcons.x, size: 17),
            ),
          ],
        ),
      ),
    );
  }
}
