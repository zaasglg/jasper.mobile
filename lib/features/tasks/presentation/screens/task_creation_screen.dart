import 'package:jospar/core/localization/app_translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_form_surface.dart';
import '../../data/models/task_creation_models.dart';
import '../widgets/task_attachment_picker.dart';
import '../../domain/repositories/task_details_repository.dart';
import '../cubit/task_creation_cubit.dart';
import '../widgets/task_dates_sheet.dart';

class TaskCreationScreen extends StatefulWidget {
  const TaskCreationScreen({super.key});
  @override
  State<TaskCreationScreen> createState() => _TaskCreationScreenState();
}

class _TaskCreationScreenState extends State<TaskCreationScreen> {
  final _title = TextEditingController();
  final _days = TextEditingController(),
      _hours = TextEditingController(),
      _minutes = TextEditingController();
  bool _picking = false;
  String? _fileError;
  TaskCreationCubit get cubit => context.read<TaskCreationCubit>();
  @override
  void dispose() {
    _title.dispose();
    _days.dispose();
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Future<Set<String>?> _choose(
    String title,
    List<(String, String)> values,
    List<String> current,
  ) async {
    final selected = current.toSet();
    return showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => FractionallySizedBox(
          heightFactor: .7,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: values.isEmpty
                    ? Center(
                        child: Text(tr(context, 'Нет доступных вариантов')),
                      )
                    : ListView(
                        children: [
                          for (final value in values)
                            CheckboxListTile(
                              title: Text(
                                value.$2,
                                style: const TextStyle(fontSize: 13),
                              ),
                              value: selected.contains(value.$1),
                              onChanged: (checked) => setState(
                                () => checked == true
                                    ? selected.add(value.$1)
                                    : selected.remove(value.$1),
                              ),
                            ),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: AppFormButton(
                  onPressed: () => Navigator.pop(context, selected),
                  child: Text(tr(context, 'Готово')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _epics() async {
    final revisionProject = cubit.state.draft.projectId;
    final values = await _choose(
      'Эпики',
      cubit.state.options.epics.map((e) => (e.id, e.name)).toList(),
      cubit.state.draft.epicIds,
    );
    if (mounted &&
        values != null &&
        cubit.state.draft.projectId == revisionProject) {
      cubit.change(cubit.state.draft.copyWith(epicIds: values.toList()));
    }
  }

  Future<void> _members() async {
    final workspace = cubit.state.draft.workspaceId;
    final project = cubit.state.draft.projectId;
    final values = await _choose(
      'Участники',
      cubit.state.options.members.map((e) => (e.userId, e.name)).toList(),
      cubit.state.draft.assigneeIds,
    );
    if (mounted &&
        values != null &&
        cubit.state.draft.workspaceId == workspace &&
        cubit.state.draft.projectId == project) {
      cubit.change(cubit.state.draft.copyWith(assigneeIds: values.toList()));
    }
  }

  Future<void> _deadline() => showTaskDatesSheet(
    context,
    end: cubit.state.draft.end,
    allowStart: false,
    onSave: (_, end) async {
      cubit.change(
        end == null
            ? cubit.state.draft.copyWith(clearEnd: true)
            : cubit.state.draft.copyWith(end: end),
      );
      return true;
    },
  );

  void _estimate() {
    final days = int.tryParse(_days.text) ?? 0,
        hours = int.tryParse(_hours.text) ?? 0,
        minutes = int.tryParse(_minutes.text) ?? 0;
    cubit.change(
      cubit.state.draft.copyWith(
        estimateMinutes: days * 8 * 60 + hours * 60 + minutes,
      ),
    );
  }

  Future<void> _files() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _fileError = null;
    });
    try {
      final files = await pickTaskAttachments(
        context,
        author: cubit.state.catalog?.user.name,
        authorId: cubit.state.catalog?.user.id,
      );
      if (mounted) cubit.addFiles(files);
    } catch (error) {
      if (mounted) {
        setState(
          () => _fileError = error is TaskDetailsException
              ? error.message
              : 'Не удалось прочитать файлы',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    final result = await cubit.submit();
    if (mounted && result != null) context.pop<TaskCreationResult>(result);
  }

  Widget _field(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: AppFormField(label: label, child: child),
  );
  Widget _selectButton({
    required String text,
    required IconData icon,
    required VoidCallback? onTap,
    Widget? trailing,
    Key? key,
  }) => Material(
    color: AppColors.of(context).subtleSurface,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 16, color: AppColors.of(context).muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(fontSize: 13),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<TaskCreationCubit, TaskCreationState>(
    builder: (context, state) {
      final busy = state.submitting;
      final draft = state.draft;
      final ready =
          !state.loadingProjects &&
          !state.loadingOptions &&
          draft.projectId.isNotEmpty;
      final epicNames = state.options.epics
          .where((e) => draft.epicIds.contains(e.id))
          .map((e) => e.name)
          .join(', ');
      final memberNames = state.options.members
          .where((e) => draft.assigneeIds.contains(e.userId))
          .map((e) => e.name)
          .join(', ');
      return PopScope(
        canPop: !busy,
        child: AppFormSurface(
          child: Scaffold(
            backgroundColor: AppColors.of(context).canvas,
            appBar: AppBar(
              title: Text(
                tr(context, 'Добавить задачу'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              leading: IconButton(
                tooltip: tr(context, 'Отмена'),
                onPressed: busy ? null : context.pop,
                icon: const Icon(LucideIcons.x, size: 18),
              ),
              backgroundColor: AppColors.of(context).canvas,
              surfaceTintColor: Colors.transparent,
            ),
            body: SafeArea(
              child: Column(
                children: [
                  if (state.loading ||
                      state.loadingProjects ||
                      state.loadingOptions ||
                      busy)
                    const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(20),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        _field(
                          'Название *',
                          TextField(
                            key: const Key('create-task-title'),
                            controller: _title,
                            enabled: !busy,
                            autofocus: true,
                            textCapitalization: TextCapitalization.sentences,
                            minLines: 1,
                            maxLines: 3,
                            decoration: InputDecoration(
                              hintText: tr(context, 'Название задачи'),
                            ),
                            onChanged: (value) => cubit.change(
                              cubit.state.draft.copyWith(title: value),
                            ),
                          ),
                        ),
                        if (state.catalog != null &&
                            state.catalog!.workspaces.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Text(
                              tr(context, 'Нет доступных workspace'),
                              style: TextStyle(
                                color: AppColors.of(context).muted,
                              ),
                            ),
                          ),
                        _field(
                          'workspace',
                          DropdownButtonFormField<String>(
                            key: ValueKey(
                              'create-task-workspace-${draft.workspaceId}',
                            ),
                            initialValue: draft.workspaceId.isEmpty
                                ? null
                                : draft.workspaceId,
                            isExpanded: true,
                            decoration: InputDecoration(
                              hintText: tr(context, 'Выберите workspace'),
                            ),
                            items: [
                              for (final workspace
                                  in state.catalog?.workspaces ?? [])
                                DropdownMenuItem(
                                  value: workspace.id,
                                  child: Text(
                                    workspace.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: busy || state.loading
                                ? null
                                : (value) {
                                    if (value != null) {
                                      cubit.selectWorkspace(value);
                                    }
                                  },
                          ),
                        ),
                        _field(
                          'Проект *',
                          DropdownButtonFormField<String>(
                            key: ValueKey(
                              'create-task-project-${draft.workspaceId}-${draft.projectId}',
                            ),
                            initialValue: draft.projectId.isEmpty
                                ? null
                                : draft.projectId,
                            isExpanded: true,
                            decoration: InputDecoration(
                              hintText:
                                  state.projects.isEmpty &&
                                      !state.loadingProjects
                                  ? tr(context, 'Нет доступных проектов')
                                  : tr(context, 'Выберите проект'),
                            ),
                            items: [
                              for (final project in state.projects)
                                DropdownMenuItem(
                                  value: project.id,
                                  child: Text(
                                    project.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged:
                                busy || state.loadingProjects || state.loading
                                ? null
                                : (value) {
                                    if (value != null) {
                                      cubit.selectProject(value);
                                    }
                                  },
                          ),
                        ),
                        _field(
                          'Колонка *',
                          DropdownButtonFormField<String>(
                            key: ValueKey(
                              'create-task-column-${draft.projectId}-${draft.status}',
                            ),
                            initialValue: draft.status.isEmpty
                                ? null
                                : draft.status,
                            isExpanded: true,
                            decoration: InputDecoration(
                              hintText: draft.projectId.isEmpty
                                  ? tr(context, 'Сначала выберите проект')
                                  : state.loadingOptions
                                  ? tr(context, 'Загрузка колонок…')
                                  : tr(context, 'Выберите колонку'),
                            ),
                            items: [
                              for (final column in state.options.columns)
                                DropdownMenuItem(
                                  value: column.statusMap,
                                  child: Text(
                                    column.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: busy || !ready
                                ? null
                                : (value) {
                                    if (value != null) {
                                      cubit.selectColumn(value);
                                    }
                                  },
                          ),
                        ),
                        if (ready && state.options.columns.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Text(
                              tr(
                                context,
                                'В проекте нет активных колонок. Создайте колонку в проекте.',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.of(context).muted,
                              ),
                            ),
                          ),
                        _field(
                          'Порядок в колонке',
                          DropdownButtonFormField<int>(
                            key: ValueKey(
                              'create-task-order-${draft.status}-${draft.position}-${state.siblings.length}',
                            ),
                            initialValue: draft.position.clamp(
                              1,
                              state.siblings.length + 1,
                            ),
                            isExpanded: true,
                            items: [
                              for (
                                var i = 1;
                                i <= state.siblings.length + 1;
                                i++
                              )
                                DropdownMenuItem(
                                  value: i,
                                  child: Text(
                                    i == state.siblings.length + 1
                                        ? tr(context, "{p0} (в конец)", {
                                            'p0': i,
                                          })
                                        : '$i',
                                  ),
                                ),
                            ],
                            onChanged: busy || !ready || draft.status.isEmpty
                                ? null
                                : (value) {
                                    if (value != null) {
                                      cubit.change(
                                        cubit.state.draft.copyWith(
                                          position: value,
                                        ),
                                      );
                                    }
                                  },
                          ),
                        ),
                        _field(
                          'Эпик',
                          _selectButton(
                            key: const Key('create-task-epics'),
                            text: epicNames.isEmpty
                                ? 'Выберите эпики'
                                : epicNames,
                            icon: LucideIcons.layers,
                            onTap: busy || !ready ? null : _epics,
                            trailing: Icon(
                              LucideIcons.chevronDown,
                              size: 16,
                              color: AppColors.of(context).muted,
                            ),
                          ),
                        ),
                        _field(
                          'Срок · необязательно',
                          _selectButton(
                            key: const Key('create-task-end'),
                            text: draft.end == null
                                ? 'Без срока'
                                : '${draft.end!.day}.${draft.end!.month}.${draft.end!.year} ${draft.end!.hour.toString().padLeft(2, '0')}:${draft.end!.minute.toString().padLeft(2, '0')}',
                            icon: LucideIcons.calendarClock,
                            onTap: busy ? null : _deadline,
                            trailing: draft.end == null
                                ? Icon(
                                    LucideIcons.pencil,
                                    size: 16,
                                    color: AppColors.of(context).muted,
                                  )
                                : IconButton(
                                    tooltip: tr(context, 'Убрать срок'),
                                    onPressed: busy
                                        ? null
                                        : () => cubit.change(
                                            cubit.state.draft.copyWith(
                                              clearEnd: true,
                                            ),
                                          ),
                                    icon: const Icon(LucideIcons.x, size: 16),
                                  ),
                          ),
                        ),
                        _field(
                          'Тайминг · необязательно',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const Key('create-task-days'),
                                      controller: _days,
                                      enabled: !busy,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                        LengthLimitingTextInputFormatter(4),
                                      ],
                                      decoration: const InputDecoration(
                                        hintText: '0',
                                        suffixText: 'дн',
                                      ),
                                      onChanged: (_) => _estimate(),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      key: const Key('create-task-hours'),
                                      controller: _hours,
                                      enabled: !busy,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                        LengthLimitingTextInputFormatter(3),
                                      ],
                                      decoration: const InputDecoration(
                                        hintText: '0',
                                        suffixText: 'ч',
                                      ),
                                      onChanged: (_) => _estimate(),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      key: const Key('create-task-minutes'),
                                      controller: _minutes,
                                      enabled: !busy,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                        LengthLimitingTextInputFormatter(3),
                                      ],
                                      decoration: const InputDecoration(
                                        hintText: '0',
                                        suffixText: 'мин',
                                      ),
                                      onChanged: (_) => _estimate(),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                tr(context, 'Рабочий день — 8 часов'),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.of(context).muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _field(
                          'Участники',
                          _selectButton(
                            key: const Key('create-task-members'),
                            text: memberNames.isEmpty
                                ? 'Выберите участников'
                                : memberNames,
                            icon: LucideIcons.users,
                            onTap:
                                busy ||
                                    state.loadingOptions ||
                                    draft.projectId.isEmpty
                                ? null
                                : _members,
                            trailing: Icon(
                              LucideIcons.plus,
                              size: 16,
                              color: AppColors.of(context).muted,
                            ),
                          ),
                        ),
                        _field(
                          'Вложения · необязательно',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final file in draft.files)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    LucideIcons.file,
                                    size: 16,
                                  ),
                                  title: Text(
                                    file.name,
                                    style: const TextStyle(fontSize: 12),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: IconButton(
                                    tooltip: tr(context, 'Убрать файл'),
                                    onPressed: busy
                                        ? null
                                        : () => cubit.change(
                                            cubit.state.draft.copyWith(
                                              files: draft.files
                                                  .where((e) => e.id != file.id)
                                                  .toList(),
                                            ),
                                          ),
                                    icon: const Icon(LucideIcons.x, size: 16),
                                  ),
                                ),
                              TextButton.icon(
                                key: const Key('create-task-files'),
                                onPressed: busy || _picking ? null : _files,
                                icon: const Icon(
                                  LucideIcons.paperclip,
                                  size: 16,
                                ),
                                label: Text(
                                  _picking
                                      ? tr(context, 'Подготовка файлов…')
                                      : tr(context, 'Прикрепить файлы'),
                                ),
                              ),
                              Text(
                                tr(context, 'До 10 МБ на файл, до 35 МБ всего'),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.of(context).muted,
                                ),
                              ),
                              if (_fileError != null)
                                Text(
                                  _fileError!,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.of(context).error,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (!busy &&
                            state.error != null &&
                            state.catalog == null)
                          TextButton(
                            onPressed: () => cubit.initialize(),
                            child: Text(tr(context, 'Повторить загрузку')),
                          ),
                        if (!busy &&
                            state.error != null &&
                            state.draft.workspaceId.isNotEmpty &&
                            state.projects.isEmpty)
                          TextButton(
                            onPressed: () =>
                                cubit.selectWorkspace(state.draft.workspaceId),
                            child: Text(
                              tr(context, 'Повторить загрузку проектов'),
                            ),
                          ),
                        if (!busy &&
                            state.error != null &&
                            state.draft.projectId.isNotEmpty &&
                            state.options.columns.isEmpty)
                          TextButton(
                            onPressed: () =>
                                cubit.selectProject(state.draft.projectId),
                            child: Text(
                              tr(context, 'Повторить загрузку параметров'),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (state.error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: Text(
                        tr(context, state.error!),
                        key: const Key('create-task-error'),
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.of(context).error,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: AppFormButton(
                        key: const Key('create-task-submit'),
                        onPressed: state.canSubmit && !_picking
                            ? _submit
                            : null,
                        child: Text(
                          busy
                              ? tr(context, 'Создание…')
                              : tr(context, 'Добавить задачу'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
