import 'dart:ui' show ImageFilter;

import 'package:jospar/core/localization/app_translations.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/widgets/app_action_menu.dart';
import '../../data/models/task_detail_model.dart';
import '../../data/services/task_file_picker.dart';
import '../../domain/entities/task_attachment_source.dart';

Future<List<TaskFileModel>> pickTaskAttachments(
  BuildContext context, {
  String? author,
  String? authorId,
  bool compactMenu = false,
}) async {
  final source = await (compactMenu
      ? _showAttachmentMenu(context)
      : showAppActionMenu<TaskAttachmentSource>(
          context,
          title: 'Добавить вложение',
          eyebrow: 'Фото, видео и документы · до 10 МБ на файл',
          groups: [
            [
              AppMenuAction(
                value: TaskAttachmentSource.gallery,
                label: tr(context, 'Галерея'),
                icon: LucideIcons.images,
              ),
              AppMenuAction(
                value: TaskAttachmentSource.files,
                label: tr(context, 'Файлы'),
                icon: LucideIcons.file,
              ),
            ],
          ],
        ));
  if (source == null || !context.mounted) return [];
  final files = await TaskFilePicker.pick(
    source: source,
    author: author,
    authorId: authorId,
  );
  return context.mounted ? files : [];
}

Future<TaskAttachmentSource?> _showAttachmentMenu(BuildContext context) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<TaskAttachmentSource>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black26,
    builder: (context) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final highContrast = MediaQuery.highContrastOf(context);
      final isDark = theme.brightness == Brightness.dark;
      final radius = BorderRadius.circular(30);
      final panel = Material(
        color: colors.surface.withValues(alpha: highContrast ? 1 : .84),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: colors.onSurface.withValues(alpha: .13)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 4,
                  decoration: ShapeDecoration(
                    color: colors.onSurfaceVariant.withValues(alpha: .34),
                    shape: const StadiumBorder(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 0, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(context, 'Добавить вложение'),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              tr(context, 'До 10 МБ на файл'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: tr(context, 'Закрыть'),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(LucideIcons.x, size: 18),
                      ),
                    ],
                  ),
                ),
                Material(
                  color: colors.onSurface.withValues(alpha: isDark ? .08 : .05),
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _AttachmentChoice(
                        source: TaskAttachmentSource.gallery,
                        icon: LucideIcons.images,
                        label: tr(context, 'Галерея'),
                      ),
                      Divider(
                        height: 1,
                        indent: 54,
                        endIndent: 14,
                        color: colors.outlineVariant.withValues(alpha: .55),
                      ),
                      _AttachmentChoice(
                        source: TaskAttachmentSource.files,
                        icon: LucideIcons.fileText,
                        label: tr(context, 'Файлы'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return SafeArea(
        minimum: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? .36 : .14),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: highContrast
                ? panel
                : BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                    child: panel,
                  ),
          ),
        ),
      );
    },
  );
}

class _AttachmentChoice extends StatelessWidget {
  const _AttachmentChoice({
    required this.source,
    required this.icon,
    required this.label,
  });

  final TaskAttachmentSource source;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: () => Navigator.pop(context, source),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Icon(icon, color: colors.primary, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
