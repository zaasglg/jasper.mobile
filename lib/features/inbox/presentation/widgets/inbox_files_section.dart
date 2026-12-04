import '../../../tasks/domain/repositories/task_details_repository.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../../../../core/localization/app_translations.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../tasks/data/models/task_detail_model.dart';
import '../../../storage/data/storage_collector.dart';
import '../../domain/entities/inbox_task_model.dart';
import '../../domain/entities/inbox_attachment.dart';
import '../cubit/inbox_cubit.dart';
import 'inbox_attachment_picker.dart';

class InboxFilesSection extends StatefulWidget {
  const InboxFilesSection({super.key, required this.task});
  final InboxTaskModel task;
  @override
  State<InboxFilesSection> createState() => _InboxFilesSectionState();
}

class _InboxFilesSectionState extends State<InboxFilesSection> {
  bool _busy = false;
  List<InboxAttachment> _pending = [];
  String? _error;
  void _showError(String message) => ScaffoldMessenger.of(context).showSnackBar(
    appSnackBar(
      context: context,
      tone: AppSnackBarTone.error,
      content: Text(message),
    ),
  );
  Future<void> _add() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_pending.isEmpty) _pending = await pickInboxAttachments(context);
      if (!mounted || _pending.isEmpty) return;
      final error = await context.read<InboxCubit>().updateFiles(
        widget.task.id,
        add: _pending,
      );
      if (!mounted) return;
      if (error == null) {
        _pending = [];
      } else {
        setState(() => _error = error);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is TaskDetailsException
              ? error.message
              : 'Не удалось добавить файл. Проверьте размер: до 10 МБ.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    final error = await context.read<InboxCubit>().updateFiles(
      widget.task.id,
      removeId: id,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) _showError(error);
  }

  Future<void> _open(TaskFileModel file) async {
    try {
      final url = file.dataUrl;
      if (url == null || !url.startsWith('data:')) {
        throw const FormatException();
      }
      final bytes = UriData.parse(url).contentAsBytes();
      final temp = await getTemporaryDirectory();
      final directory = await Directory(
        '${temp.path}/inbox-${file.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}',
      ).create(recursive: true);
      var name = file.name.replaceAll(RegExp(r'[/\\\x00]'), '_');
      if (name.isEmpty || name == '.' || name == '..') name = 'attachment';
      final path = '${directory.path}/$name';
      await File(path).writeAsBytes(bytes, flush: true);
      final result = await OpenFilex.open(path, type: file.type);
      if (result.type != ResultType.done && mounted) {
        _showError(
          'Не удалось открыть файл. Установите приложение для этого формата.',
        );
      }
    } catch (_) {
      if (mounted) _showError('Не удалось открыть вложение.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final raw = widget.task.detail.unknownDetailFields['files'];
    final files = raw is List
        ? raw
              .whereType<Map>()
              .map(
                (file) =>
                    TaskFileModel.fromJson(Map<String, dynamic>.from(file)),
              )
              .toList()
        : <TaskFileModel>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr(context, 'Вложения'),
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            TextButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr(context, 'Добавить')),
            ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        for (final file in files)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Material(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: .035),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _open(file),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                  child: Row(
                    children: [
                      Icon(
                        file.type == 'application/pdf'
                            ? Icons.picture_as_pdf_outlined
                            : Icons.insert_drive_file_outlined,
                        size: 24,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              file.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w500),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              StorageCollector.formatSize(file.size),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: tr(context, 'Удалить вложение'),
                        onPressed: _busy ? null : () => _remove(file.id),
                        icon: const Icon(Icons.close, size: 19),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (files.isEmpty && !_busy)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              tr(context, 'Фото и документы · до 10 МБ на файл'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (_error != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
              TextButton(
                onPressed: _busy ? null : _add,
                child: Text(tr(context, 'Повторить')),
              ),
            ],
          ),
      ],
    );
  }
}
