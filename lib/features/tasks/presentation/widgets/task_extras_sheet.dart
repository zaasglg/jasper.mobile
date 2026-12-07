import 'package:jospar/core/localization/app_translations.dart';
import '../../../projects/domain/entities/task_epic_model.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import 'task_labels_editor.dart';
import 'task_attachment_picker.dart';
import '../../../../core/widgets/app_dialog.dart';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../../domain/repositories/task_details_repository.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_tokens.dart';
import '../../../../core/theme/task_label_color.dart';
import '../../../../core/widgets/app_form_surface.dart';
import '../../../../core/widgets/app_settings_group.dart';
import '../../data/models/task_detail_model.dart';
import '../cubit/task_details_cubit.dart';
import '../cubit/task_details_state.dart';

enum TaskExtraTab { labels, epics, resources, files }

Future<double?> showResourceCalculator(BuildContext context, double current) =>
    showAppDialog<double>(
      context: context,
      builder: (_) => _ResourceCalculator(current: current),
    );

Future<void> showTaskExtras(BuildContext context, TaskExtraTab tab) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useRootNavigator: tab == TaskExtraTab.labels,
      useSafeArea: true,
      builder: (_) => BlocProvider.value(
        value: context.read<TaskDetailsCubit>(),
        child: TaskExtrasSheet(tab: tab),
      ),
    );

class TaskExtrasSheet extends StatefulWidget {
  const TaskExtrasSheet({
    required this.tab,
    this.allowCatalogDeletion = false,
    super.key,
  });
  final TaskExtraTab tab;
  final bool allowCatalogDeletion;
  @override
  State<TaskExtrasSheet> createState() => _TaskExtrasSheetState();
}

class _TaskExtrasSheetState extends State<TaskExtrasSheet> {
  bool _picking = false;
  void _error(Object e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        appSnackBar(
          context: context,
          tone: AppSnackBarTone.error,
          content: Text(e.toString()),
        ),
      );
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<TaskDetailsCubit, TaskDetailsState>(
    builder: (context, state) {
      final cubit = context.read<TaskDetailsCubit>();
      final busy = state.isSaving || _picking;
      return AppFormSurface(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    (MediaQuery.sizeOf(context).height * .82 -
                            MediaQuery.viewInsetsOf(context).bottom)
                        .clamp(120.0, double.infinity),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            switch (widget.tab) {
                              TaskExtraTab.labels => tr(context, 'Метки'),
                              TaskExtraTab.epics => tr(context, 'Эпики'),
                              TaskExtraTab.resources => tr(context, 'Ресурсы'),
                              TaskExtraTab.files => tr(context, 'Файлы'),
                            },
                            style: GoogleFonts.inter(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: tr(context, 'Закрыть'),
                          onPressed: busy
                              ? null
                              : () => Navigator.maybePop(context),
                          icon: const Icon(
                            LucideIcons.x,
                            size: AppIconSizes.standard,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (busy) const LinearProgressIndicator(minHeight: 2),
                  if (state.actionErrorMessage != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        state.actionErrorMessage!,
                        style: TextStyle(color: AppColors.of(context).error),
                      ),
                    ),
                  Flexible(
                    child: switch (widget.tab) {
                      TaskExtraTab.labels => TaskLabelsEditor(
                        allowCatalogDeletion: widget.allowCatalogDeletion,
                      ),
                      TaskExtraTab.epics => _EpicsEditor(),
                      TaskExtraTab.resources => ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(20),
                        children: [
                          for (final resource in state.resources)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(resource.name),
                              subtitle: Text(
                                tr(context, "План: {p0} · Факт: {p1}", {
                                  'p0': resource.planValue,
                                  'p1': resource.factValue,
                                }),
                              ),
                              onTap: busy
                                  ? null
                                  : () => _editResource(cubit, resource),
                              trailing: IconButton(
                                tooltip: tr(context, 'Удалить ресурс'),
                                onPressed: busy
                                    ? null
                                    : () async {
                                        if (await showAppConfirmation(
                                          context,
                                          tr(context, 'Удалить ресурс?'),
                                          resource.name,
                                          confirmLabel: 'Удалить',
                                          destructive: true,
                                        )) {
                                          await cubit.deleteResource(
                                            resource.id,
                                          );
                                        }
                                      },
                                icon: const Icon(
                                  LucideIcons.trash2,
                                  size: AppIconSizes.standard,
                                ),
                              ),
                            ),
                          if (state.resources.isEmpty)
                            Text(tr(context, 'Нет ресурсов')),
                          TextButton.icon(
                            onPressed: busy
                                ? null
                                : () => _editResource(cubit, null),
                            icon: const Icon(
                              LucideIcons.plus,
                              size: AppIconSizes.standard,
                            ),
                            label: Text(tr(context, 'Добавить ресурс')),
                          ),
                        ],
                      ),
                      TaskExtraTab.files => ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(20),
                        children: [
                          for (final file
                              in state.detail.filesWithCommentAttachments)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(file.name),
                              subtitle: Text(
                                tr(context, "{p0} КБ", {
                                  'p0': (file.size / 1024).ceil(),
                                }),
                              ),
                              leading: const Icon(
                                LucideIcons.paperclip,
                                size: AppIconSizes.standard,
                              ),
                              onTap: () => _download(file),
                              trailing:
                                  state.detail.files.any(
                                    (item) => item.id == file.id,
                                  )
                                  ? IconButton(
                                      tooltip: tr(context, 'Удалить файл'),
                                      onPressed: busy
                                          ? null
                                          : () async {
                                              if (await showAppConfirmation(
                                                context,
                                                tr(context, 'Удалить файл?'),
                                                file.name,
                                                confirmLabel: 'Удалить',
                                                destructive: true,
                                              )) {
                                                await cubit.removeFile(file.id);
                                              }
                                            },
                                      icon: const Icon(
                                        LucideIcons.trash2,
                                        size: AppIconSizes.standard,
                                      ),
                                    )
                                  : null,
                            ),
                          if (state.detail.filesWithCommentAttachments.isEmpty)
                            Text(tr(context, 'Нет файлов')),
                          TextButton.icon(
                            onPressed: busy ? null : () => _pickFiles(cubit),
                            icon: const Icon(
                              LucideIcons.plus,
                              size: AppIconSizes.standard,
                            ),
                            label: Text(tr(context, 'Добавить файлы')),
                          ),
                        ],
                      ),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Future<void> _editResource(
    TaskDetailsCubit cubit,
    TaskResourceModel? resource,
  ) async {
    final result = await showAppDialog<List<String>>(
      context: context,
      builder: (_) => _ValuesDialog(
        title: resource == null ? 'Новый ресурс' : 'Изменить ресурс',
        labels: const ['Название', 'План', 'Факт'],
        values: [
          resource?.name ?? '',
          '${resource?.planValue ?? 0}',
          '${resource?.factValue ?? 0}',
        ],
        numericFields: true,
      ),
    );
    if (result == null || cubit.isClosed) return;
    await cubit.saveResource(
      TaskResourceModel(
        id: resource?.id ?? '',
        unit: resource?.unit ?? ResourceUnit.pieces,
        customUnit: resource?.customUnit ?? '',
        name: result[0],
        planValue: double.parse(result[1].replaceAll(',', '.')),
        factValue: double.parse(result[2].replaceAll(',', '.')),
        order: resource?.order ?? cubit.state.resources.length,
      ),
      create: resource == null,
    );
  }

  Future<void> _pickFiles(TaskDetailsCubit cubit) async {
    setState(() => _picking = true);
    try {
      final files = await pickTaskAttachments(
        context,
        author: cubit.state.currentUser?.name,
        authorId: cubit.state.currentUser?.id,
      );
      if (!mounted || files.isEmpty || cubit.isClosed) return;
      await cubit.addFiles(files);
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<Uint8List> _downloadBytes(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !['https', 'http'].contains(uri.scheme)) {
      throw const TaskDetailsException('Некорректная ссылка файла.');
    }
    // Signed storage URLs must be fetched without the application's bearer token.
    final client = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 60),
      ),
    );
    try {
      final response = await client.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(response.data ?? []);
    } finally {
      client.close();
    }
  }

  Future<void> _download(TaskFileModel file) async {
    try {
      final url = file.dataUrl;
      if (url == null) {
        throw const TaskDetailsException(
          'Файл не содержит данных для скачивания.',
        );
      }
      await FilePicker.saveFile(
        fileName: file.name,
        bytes: url.startsWith('data:')
            ? UriData.parse(url).contentAsBytes()
            : await _downloadBytes(url),
        mimeType: file.type.isEmpty ? 'application/octet-stream' : file.type,
      );
    } catch (e) {
      _error(e);
    }
  }
}

class _EpicsEditor extends StatefulWidget {
  @override
  State<_EpicsEditor> createState() => _EpicsEditorState();
}

class _EpicsEditorState extends State<_EpicsEditor> {
  late Future<List<TaskEpicModel>> _future;
  @override
  void initState() {
    super.initState();
    _future = context.read<TaskDetailsCubit>().getEpics();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<TaskEpicModel>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(heightFactor: 1, child: CircularProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        return Center(
          heightFactor: 1,
          child: TextButton(
            onPressed: () => setState(() {
              _future = context.read<TaskDetailsCubit>().getEpics();
            }),
            child: Text(tr(context, 'Повторить загрузку эпиков')),
          ),
        );
      }
      final cubit = context.read<TaskDetailsCubit>();
      final linked = cubit.state.task?.epics ?? <TaskEpicModel>[];
      final ids = linked.map((e) => e.id).toSet();
      final available = {
        for (final epic in [...snapshot.data!, ...linked]) epic.id: epic,
      }.values.toList();
      if (available.isEmpty) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.mdLg,
            AppSpacing.sm,
            AppSpacing.mdLg,
            AppSpacing.mdLg,
          ),
          child: Text(tr(context, 'В проекте пока нет эпиков.')),
        );
      }
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.mdLg,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              0,
              AppSpacing.xs,
              AppSpacing.smMd,
            ),
            child: Text(
              tr(context, 'Можно выбрать несколько'),
              style: AppTypography.caption(
                context,
              )?.copyWith(color: AppColors.of(context).muted),
            ),
          ),
          AppSettingsGroup(
            radius: 22,
            dividerInset: 42,
            children: [
              for (final epic in available)
                CheckboxListTile(
                  key: ValueKey<String>('task-epic-${epic.id}'),
                  dense: true,
                  checkboxShape: const CircleBorder(),
                  tileColor: Colors.transparent,
                  contentPadding: const EdgeInsetsDirectional.only(
                    start: AppSpacing.md,
                    end: AppSpacing.sm,
                  ),
                  controlAffinity: ListTileControlAffinity.trailing,
                  secondary: Container(
                    width: AppSpacing.smMd,
                    height: AppSpacing.smMd,
                    decoration: BoxDecoration(
                      color: taskLabelColor(epic.color),
                      shape: BoxShape.circle,
                    ),
                  ),
                  title: Text(
                    epic.name.trim().isEmpty
                        ? tr(context, 'Без названия')
                        : epic.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body(context)?.copyWith(
                      color: AppColors.of(context).ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  value: ids.contains(epic.id),
                  onChanged: cubit.state.isSaving
                      ? null
                      : (value) {
                          final updated = {...ids};
                          if (value == true) {
                            updated.add(epic.id);
                          } else {
                            updated.remove(epic.id);
                          }
                          cubit.updateEpics(updated.toList());
                        },
                ),
            ],
          ),
        ],
      );
    },
  );
}

class _ValuesDialog extends StatefulWidget {
  const _ValuesDialog({
    required this.title,
    required this.labels,
    required this.values,
    this.numericFields = false,
  });
  final String title;
  final List<String> labels, values;
  final bool numericFields;
  @override
  State<_ValuesDialog> createState() => _ValuesDialogState();
}

class _ValuesDialogState extends State<_ValuesDialog> {
  late final _controllers = widget.values
      .map((e) => TextEditingController(text: e))
      .toList();
  String? _error;
  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: Text(tr(context, widget.title)),
    content: AppFormSurface(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.labels.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: AppFormField(
                  label: widget.labels[i],
                  child: TextField(
                    controller: _controllers[i],
                    decoration: InputDecoration(
                      suffixIcon: widget.numericFields && i > 0
                          ? IconButton(
                              tooltip: tr(context, 'Калькулятор'),
                              icon: const Icon(LucideIcons.calculator),
                              onPressed: () async {
                                final current =
                                    double.tryParse(
                                      _controllers[i].text.replaceAll(',', '.'),
                                    ) ??
                                    0;
                                final result = await showAppDialog<double>(
                                  context: context,
                                  builder: (_) =>
                                      _ResourceCalculator(current: current),
                                );
                                if (!mounted || result == null) return;
                                _controllers[i].text =
                                    result == result.roundToDouble()
                                    ? result.toInt().toString()
                                    : result.toString();
                              },
                            )
                          : null,
                    ),
                    keyboardType: widget.numericFields && i > 0
                        ? const TextInputType.numberWithOptions(decimal: true)
                        : TextInputType.text,
                  ),
                ),
              ),
            if (_error != null)
              Text(
                tr(context, _error!),
                style: TextStyle(color: AppColors.of(context).error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'Отмена')),
      ),
      TextButton(
        onPressed: () {
          final values = _controllers.map((e) => e.text.trim()).toList();
          if (values.first.isEmpty) {
            setState(() => _error = 'Введите название');
            return;
          }
          if (widget.numericFields &&
              values.skip(1).any((e) {
                final n = double.tryParse(e.replaceAll(',', '.'));
                return n == null || !n.isFinite || n < 0;
              })) {
            setState(() => _error = 'План и факт должны быть числами от 0');
            return;
          }
          Navigator.pop(context, values);
        },
        child: Text(tr(context, 'Сохранить')),
      ),
    ],
  );
}

class _ResourceCalculator extends StatefulWidget {
  const _ResourceCalculator({required this.current});
  final double current;

  @override
  State<_ResourceCalculator> createState() => _ResourceCalculatorState();
}

class _ResourceCalculatorState extends State<_ResourceCalculator> {
  final _operand = TextEditingController();
  String _operation = '+';
  String? _error;

  @override
  void dispose() {
    _operand.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: Text(tr(context, 'Калькулятор')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(context, "Текущее значение: {p0}", {'p0': widget.current}),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: [
            for (final operation in ['+', '−', '×', '÷'])
              ButtonSegment(value: operation, label: Text(operation)),
          ],
          selected: {_operation},
          showSelectedIcon: false,
          onSelectionChanged: (value) => setState(() {
            _operation = value.first;
            _error = null;
          }),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _operand,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          decoration: InputDecoration(
            hintText: tr(context, 'Введите число'),
            errorText: trn(context, _error),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'Отмена')),
      ),
      FilledButton(
        onPressed: () {
          final operand = double.tryParse(
            _operand.text.trim().replaceAll(',', '.'),
          );
          if (operand == null || !operand.isFinite) {
            setState(() => _error = 'Введите корректное число');
            return;
          }
          if (_operation == '÷' && operand == 0) {
            setState(() => _error = 'Нельзя делить на ноль');
            return;
          }
          final result = switch (_operation) {
            '+' => widget.current + operand,
            '−' => widget.current - operand,
            '×' => widget.current * operand,
            _ => widget.current / operand,
          };
          if (!result.isFinite || result < 0) {
            setState(
              () => _error = 'Результат должен быть конечным числом от 0',
            );
            return;
          }
          Navigator.pop(context, result);
        },
        child: Text(tr(context, 'Применить')),
      ),
    ],
  );
}
