import '../../../../core/di/service_locator.dart';
import '../../../planner/domain/entities/planner_checklist_source.dart';
import '../../../planner/domain/repositories/planner_repository.dart';
import '../../../planner/presentation/widgets/checklist_schedule_sheet.dart';
import '../../../../core/widgets/user_avatar.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../../projects/domain/entities/task_assignee_model.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import '../../../../core/widgets/app_form_surface.dart';
import '../../../../core/widgets/app_action_menu.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/task_detail_model.dart';
import '../cubit/task_details_cubit.dart';

enum _ItemField { text, assignees, dueDate }

String _id() => 'check_${DateTime.now().microsecondsSinceEpoch}';

Future<String?> _askName(BuildContext context, String title, String initial) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppColors.of(context).canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      builder: (_) => _NameSheet(title: title, initial: initial),
    );

Future<bool> _confirm(BuildContext context, String title) =>
    showAppConfirmation(
      context,
      title,
      tr(context, 'Это действие нельзя отменить.'),
      confirmLabel: 'Удалить',
      destructive: true,
    );

class TaskChecklistsEditor extends StatelessWidget {
  const TaskChecklistsEditor({
    super.key,
    required this.checklists,
    required this.enabled,
    this.showCreation = false,
    this.onCloseCreation,
  });
  final List<TaskChecklistModel> checklists;
  final bool enabled;
  final bool showCreation;
  final VoidCallback? onCloseCreation;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (showCreation)
        ChecklistQuickAdd(
          key: const ValueKey('new-checklist-inline'),
          label: tr(context, 'Добавить чек-лист'),
          hint: tr(context, 'Название чек-листа'),
          initiallyOpen: true,
          enabled: enabled,
          onClose: onCloseCreation,
          onSubmit: (name) async {
            final cubit = context.read<TaskDetailsCubit>();
            await cubit.addChecklist(name: name);
            final saved =
                !cubit.isClosed && cubit.state.actionErrorMessage == null;
            if (saved && context.mounted) onCloseCreation?.call();
            return saved;
          },
        ),
      if (checklists.isEmpty && !showCreation)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            tr(context, 'Нет чек-листов. Добавьте первый кнопкой «+».'),
            style: TextStyle(color: AppColors.of(context).muted),
          ),
        ),
      for (final list in checklists)
        _ListCard(key: ValueKey(list.id), list: list, enabled: enabled),
    ],
  );
}

class _ListCard extends StatefulWidget {
  const _ListCard({super.key, required this.list, required this.enabled});
  final TaskChecklistModel list;
  final bool enabled;

  @override
  State<_ListCard> createState() => _ListCardState();
}

class _ListCardState extends State<_ListCard> {
  TaskChecklistModel get list => widget.list;
  bool get enabled => widget.enabled;
  final _scheduled = <(String?, String)>{};

  PlannerChecklistRepository? get _planner {
    if (!sl.isRegistered<PlannerRepository>()) return null;
    final repository = sl<PlannerRepository>();
    return repository is PlannerChecklistRepository
        ? repository as PlannerChecklistRepository
        : null;
  }

  Future<void> _scheduleItem(
    BuildContext context,
    TaskChecklistItemModel item,
    String? sectionId,
  ) async {
    final repository = _planner;
    final task = context.read<TaskDetailsCubit>().state.task;
    if (repository == null || task == null || item.text.trim().isEmpty) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => ChecklistScheduleSheet(
        repository: repository,
        source: PlannerChecklistSource(
          taskId: task.id,
          projectId: task.projectId,
          checklistId: list.id,
          itemId: item.id,
          sectionId: sectionId,
        ),
        text: item.text,
        dueDate: item.dueDate,
      ),
    );
    if (saved == true && mounted) {
      setState(() => _scheduled.add((sectionId, item.id)));
    }
  }

  Future<void> _change(
    BuildContext context,
    TaskChecklistModel Function(TaskChecklistModel) transform,
  ) => context.read<TaskDetailsCubit>().modifyChecklist(list.id, transform);

  Future<void> _rename(
    BuildContext context, {
    TaskChecklistSectionModel? section,
  }) async {
    final cubit = context.read<TaskDetailsCubit>();
    final name = await _askName(
      context,
      section == null
          ? tr(context, 'Название чек-листа')
          : tr(context, 'Название раздела'),
      section?.name ?? list.name,
    );
    if (name == null || cubit.isClosed) return;
    await cubit.modifyChecklist(
      list.id,
      (current) => section == null
          ? current.copyWith(name: name)
          : current.copyWith(
              sections: [
                for (final value in current.sections)
                  value.id == section.id ? value.copyWith(name: name) : value,
              ],
            ),
    );
  }

  Future<void> _showAddItem(BuildContext context, {String? sectionId}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: AppColors.of(context).canvas,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        builder: (_) => _NameSheet(
          title: tr(context, 'Добавить пункт'),
          initial: '',
          onSubmit: (text) => _addItem(context, text, sectionId: sectionId),
        ),
      );

  Future<bool> _addItem(
    BuildContext context,
    String text, {
    String? sectionId,
  }) async {
    if (!context.mounted) return false;
    final cubit = context.read<TaskDetailsCubit>();
    final current = cubit.state.detail.checklists
        .where((entry) => entry.id == list.id)
        .firstOrNull;
    if (cubit.isClosed ||
        cubit.state.isSaving ||
        current == null ||
        (sectionId != null &&
            !current.sections.any((section) => section.id == sectionId))) {
      return false;
    }
    final item = TaskChecklistItemModel(id: _id(), text: text);
    await cubit.modifyChecklist(
      list.id,
      (current) => sectionId == null
          ? current.copyWith(items: [...current.items, item])
          : current.copyWith(
              sections: [
                for (final section in current.sections)
                  section.id == sectionId
                      ? section.copyWith(items: [...section.items, item])
                      : section,
              ],
            ),
    );
    return !cubit.isClosed && cubit.state.actionErrorMessage == null;
  }

  Future<void> _editItem(
    BuildContext context, {
    required TaskChecklistItemModel item,
    String? sectionId,
    _ItemField field = _ItemField.text,
  }) async {
    final cubit = context.read<TaskDetailsCubit>();
    final result = await showModalBottomSheet<TaskChecklistItemModel>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: AppColors.of(context).canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      builder: (_) => _ItemEditor(item: item, cubit: cubit, field: field),
    );
    if (result == null || cubit.isClosed) return;
    List<TaskChecklistItemModel> change(List<TaskChecklistItemModel> values) =>
        [
          for (final value in values)
            if (value.id != item.id)
              value
            else
              switch (field) {
                _ItemField.text => value.copyWith(text: result.text),
                _ItemField.assignees => value.copyWith(
                  assigneeIds: result.assigneeIds,
                ),
                _ItemField.dueDate => value.copyWith(dueDate: result.dueDate),
              },
        ];
    await cubit.modifyChecklist(
      list.id,
      (current) => sectionId == null
          ? current.copyWith(items: change(current.items))
          : current.copyWith(
              sections: [
                for (final section in current.sections)
                  section.id == sectionId
                      ? section.copyWith(items: change(section.items))
                      : section,
              ],
            ),
    );
  }

  Future<void> _deleteItem(BuildContext context, String itemId) async {
    final cubit = context.read<TaskDetailsCubit>();
    if (!await _confirm(context, tr(context, 'Удалить пункт?')) ||
        cubit.isClosed) {
      return;
    }
    await cubit.modifyChecklist(
      list.id,
      (current) => current.copyWith(
        items: current.items.where((item) => item.id != itemId).toList(),
        sections: [
          for (final section in current.sections)
            section.copyWith(
              items: section.items.where((item) => item.id != itemId).toList(),
            ),
        ],
      ),
    );
  }

  List<T> _move<T>(List<T> values, int index, int direction) {
    final result = [...values];
    final target = index + direction;
    if (index < 0 || target < 0 || target >= values.length) return result;
    result.insert(target, result.removeAt(index));
    return result;
  }

  Future<void> _moveItem(
    BuildContext context,
    String itemId,
    String? sectionId,
    int direction,
  ) => _change(context, (current) {
    List<TaskChecklistItemModel> move(List<TaskChecklistItemModel> values) =>
        _move(
          values,
          values.indexWhere((item) => item.id == itemId),
          direction,
        );
    return sectionId == null
        ? current.copyWith(items: move(current.items))
        : current.copyWith(
            sections: [
              for (final section in current.sections)
                section.id == sectionId
                    ? section.copyWith(items: move(section.items))
                    : section,
            ],
          );
  });

  Widget _item(
    BuildContext context,
    TaskChecklistItemModel item,
    int index,
    int length, {
    String? sectionId,
  }) => Row(
    key: ValueKey(item.id),
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      SizedBox.square(
        dimension: 44,
        child: Checkbox(
          value: item.done,
          shape: const CircleBorder(),
          side: BorderSide(color: AppColors.of(context).muted),
          activeColor: AppColors.of(context).accent,
          checkColor: AppColors.of(context).onAccent,
          onChanged: enabled
              ? (_) => context.read<TaskDetailsCubit>().toggleChecklistItem(
                  list.id,
                  item.id,
                )
              : null,
        ),
      ),
      Expanded(
        child: InkWell(
          onTap: enabled
              ? () => _editItem(context, item: item, sectionId: sectionId)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.text,
                  style: TextStyle(
                    height: 1.35,
                    color: item.done
                        ? AppColors.of(context).muted
                        : AppColors.of(context).ink,
                  ),
                ),
                if (item.dueDate != null)
                  Text(
                    '${item.dueDate!.day}.${item.dueDate!.month}.${item.dueDate!.year}',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.of(context).muted,
                    ),
                  ),
                if (item.assigneeIds.isNotEmpty)
                  Text(
                    item.assigneeIds
                        .map(
                          (id) =>
                              context
                                  .read<TaskDetailsCubit>()
                                  .state
                                  .task
                                  ?.assignees
                                  .where((user) => user.userId == id)
                                  .firstOrNull
                                  ?.name ??
                              tr(context, 'Исполнитель'),
                        )
                        .join(', '),
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.of(context).muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      AppActionMenuButton<String>(
        title: item.text,
        grouped: true,
        tooltip: tr(context, 'Действия пункта'),
        enabled: enabled,
        onSelected: (action) async {
          switch (action) {
            case 'assignees':
            case 'due':
              await _editItem(
                context,
                item: item,
                sectionId: sectionId,
                field: action == 'assignees'
                    ? _ItemField.assignees
                    : _ItemField.dueDate,
              );
            case 'planner':
              await _scheduleItem(context, item, sectionId);
            case 'delete':
              await _deleteItem(context, item.id);
            case 'up':
            case 'down':
              await _moveItem(
                context,
                item.id,
                sectionId,
                action == 'up' ? -1 : 1,
              );
          }
        },
        groups: [
          [
            AppMenuAction(
              value: 'assignees',
              label: tr(context, 'Участники'),
              icon: LucideIcons.users,
              opensSubmenu: true,
            ),
            AppMenuAction(
              value: 'due',
              label: tr(context, 'Срок'),
              icon: LucideIcons.calendarDays,
              opensSubmenu: true,
            ),
            if (_planner != null)
              AppMenuAction(
                value: 'planner',
                label: tr(
                  context,
                  _scheduled.contains((sectionId, item.id))
                      ? 'В ежедневнике'
                      : 'Добавить в ежедневник',
                ),
                icon: _scheduled.contains((sectionId, item.id))
                    ? LucideIcons.check
                    : LucideIcons.calendarPlus,
                enabled:
                    !_scheduled.contains((sectionId, item.id)) &&
                    item.text.trim().isNotEmpty,
                opensSubmenu: true,
              ),
          ],
          [
            AppMenuAction(
              value: 'up',
              label: tr(context, 'Выше'),
              icon: LucideIcons.arrowUp,
              enabled: index > 0,
            ),
            AppMenuAction(
              value: 'down',
              label: tr(context, 'Ниже'),
              icon: LucideIcons.arrowDown,
              enabled: index < length - 1,
            ),
          ],
          [
            AppMenuAction(
              value: 'delete',
              label: tr(context, 'Удалить'),
              icon: LucideIcons.trash2,
              destructive: true,
            ),
          ],
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
    decoration: BoxDecoration(
      color: AppColors.of(context).subtleSurface,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                list.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: AppColors.of(context).badgeSurface,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  '${list.completed}/${list.total}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.of(context).ink,
                  ),
                ),
              ),
            ),
            AppActionMenuButton<String>(
              title: list.name,
              grouped: true,
              tooltip: tr(context, 'Действия чек-листа'),
              enabled: enabled,
              onSelected: (action) async {
                final cubit = context.read<TaskDetailsCubit>();
                if (action == 'rename') {
                  await _rename(context);
                  return;
                }
                if (action == 'up' || action == 'down') {
                  await cubit.moveChecklist(list.id, action == 'up' ? -1 : 1);
                  return;
                }
                if (action == 'delete' &&
                    await _confirm(
                      context,
                      tr(context, 'Удалить чек-лист со всеми пунктами?'),
                    ) &&
                    !cubit.isClosed) {
                  await cubit.deleteChecklist(list.id);
                }
              },
              groups: [
                [
                  AppMenuAction(
                    value: 'rename',
                    label: tr(context, 'Переименовать'),
                    icon: LucideIcons.pencil,
                    opensSubmenu: true,
                  ),
                  AppMenuAction(
                    value: 'up',
                    label: tr(context, 'Выше'),
                    icon: LucideIcons.arrowUp,
                    enabled: true,
                  ),
                  AppMenuAction(
                    value: 'down',
                    label: tr(context, 'Ниже'),
                    icon: LucideIcons.arrowDown,
                    enabled: true,
                  ),
                ],
                [
                  AppMenuAction(
                    value: 'delete',
                    label: tr(context, 'Удалить чек-лист'),
                    icon: LucideIcons.trash2,
                    destructive: true,
                  ),
                ],
              ],
            ),
          ],
        ),
        LinearProgressIndicator(
          value: list.progress,
          minHeight: 3,
          color: AppColors.of(context).accent,
          borderRadius: BorderRadius.circular(2),
          backgroundColor: AppColors.of(context).skeletonTrack,
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < list.items.length; i++) ...[
          if (i > 0) const _ChecklistItemDivider(),
          _item(context, list.items[i], i, list.items.length),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: ValueKey('add-item-${list.id}'),
            style: _checklistAddStyle(context),
            onPressed: enabled ? () => _showAddItem(context) : null,
            icon: const Icon(LucideIcons.plus, size: AppIconSizes.standard),
            label: Text(tr(context, 'Добавить пункт')),
          ),
        ),
        for (final section in list.sections) ...[
          const SizedBox(height: 4),
          Divider(height: 1, color: AppColors.of(context).border),
          Row(
            children: [
              Expanded(
                child: Text(
                  section.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              AppActionMenuButton<String>(
                title: section.name,
                grouped: true,
                tooltip: tr(context, 'Действия раздела'),
                enabled: enabled,
                onSelected: (action) async {
                  if (action == 'rename') {
                    await _rename(context, section: section);
                    return;
                  }
                  if (action == 'up' || action == 'down') {
                    await _change(
                      context,
                      (current) => current.copyWith(
                        sections: _move(
                          current.sections,
                          current.sections.indexWhere(
                            (value) => value.id == section.id,
                          ),
                          action == 'up' ? -1 : 1,
                        ),
                      ),
                    );
                    return;
                  }
                  if (action == 'delete') {
                    final cubit = context.read<TaskDetailsCubit>();
                    if (await _confirm(
                          context,
                          tr(context, 'Удалить раздел со всеми пунктами?'),
                        ) &&
                        !cubit.isClosed) {
                      await cubit.modifyChecklist(
                        list.id,
                        (current) => current.copyWith(
                          sections: current.sections
                              .where((value) => value.id != section.id)
                              .toList(),
                        ),
                      );
                    }
                  }
                },
                groups: [
                  [
                    AppMenuAction(
                      value: 'rename',
                      label: tr(context, 'Переименовать'),
                      icon: LucideIcons.pencil,
                      opensSubmenu: true,
                    ),
                    AppMenuAction(
                      value: 'up',
                      label: tr(context, 'Выше'),
                      icon: LucideIcons.arrowUp,
                      enabled: true,
                    ),
                    AppMenuAction(
                      value: 'down',
                      label: tr(context, 'Ниже'),
                      icon: LucideIcons.arrowDown,
                      enabled: true,
                    ),
                  ],
                  [
                    AppMenuAction(
                      value: 'delete',
                      label: tr(context, 'Удалить раздел'),
                      icon: LucideIcons.trash2,
                      destructive: true,
                    ),
                  ],
                ],
              ),
            ],
          ),
          for (var i = 0; i < section.items.length; i++) ...[
            if (i > 0) const _ChecklistItemDivider(),
            _item(
              context,
              section.items[i],
              i,
              section.items.length,
              sectionId: section.id,
            ),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: ValueKey('add-section-item-${section.id}'),
              style: _checklistAddStyle(context),
              onPressed: enabled
                  ? () => _showAddItem(context, sectionId: section.id)
                  : null,
              icon: const Icon(LucideIcons.plus, size: AppIconSizes.standard),
              label: Text(tr(context, 'Добавить пункт в раздел')),
            ),
          ),
        ],
      ],
    ),
  );
}

class _ChecklistItemDivider extends StatelessWidget {
  const _ChecklistItemDivider();

  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    indent: 44,
    endIndent: 12,
    color: AppColors.of(context).border,
  );
}

ButtonStyle _checklistAddStyle(BuildContext context) {
  final colors = AppColors.of(context);
  return TextButton.styleFrom(
    backgroundColor: colors.badgeSurface,
    foregroundColor: colors.accent,
    shape: const StadiumBorder(),
    minimumSize: const Size(0, 44),
  );
}

class ChecklistQuickAdd extends StatefulWidget {
  const ChecklistQuickAdd({
    super.key,
    required this.label,
    required this.hint,
    required this.enabled,
    required this.onSubmit,
    this.initiallyOpen = false,
    this.compact = false,
    this.onClose,
  });
  final String label, hint;
  final bool enabled, initiallyOpen, compact;
  final Future<bool> Function(String text) onSubmit;
  final VoidCallback? onClose;
  @override
  State<ChecklistQuickAdd> createState() => _ChecklistQuickAddState();
}

class _ChecklistQuickAddState extends State<ChecklistQuickAdd> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  late bool _open = widget.initiallyOpen;
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !widget.enabled) return;
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Введите текст');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    bool saved;
    try {
      saved = await widget.onSubmit(text);
    } catch (_) {
      saved = false;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (saved) {
        _text.clear();
      } else {
        _error = 'Не удалось сохранить. Попробуйте ещё раз.';
      }
    });
    if (saved) _focus.requestFocus();
  }

  void _cancel() {
    _text.clear();
    setState(() {
      _open = false;
      _error = null;
    });
    widget.onClose?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: widget.enabled ? () => setState(() => _open = true) : null,
          style: widget.compact
              ? TextButton.styleFrom(
                  foregroundColor: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                  ),
                )
              : _checklistAddStyle(context),
          icon: Icon(
            LucideIcons.plus,
            size: widget.compact ? 16 : AppIconSizes.standard,
          ),
          label: Text(tr(context, widget.label)),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(vertical: widget.compact ? 2 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('quick-add-${widget.hint}'),
                  controller: _text,
                  focusNode: _focus,
                  autofocus: true,
                  enabled: widget.enabled && !_saving,
                  textInputAction: TextInputAction.done,
                  style: widget.compact
                      ? const TextStyle(fontSize: 14, height: 1.4)
                      : null,
                  decoration: InputDecoration(
                    hintText: tr(context, widget.hint),
                    filled: true,
                    fillColor: widget.compact
                        ? Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: .035)
                        : AppColors.of(context).badgeSurface,
                    isDense: widget.compact,
                    border: widget.compact
                        ? OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none,
                          )
                        : OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                    enabledBorder: widget.compact
                        ? OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none,
                          )
                        : null,
                    focusedBorder: widget.compact
                        ? OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: AppColors.of(
                                context,
                              ).accent.withValues(alpha: .4),
                            ),
                          )
                        : null,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onSubmitted: (_) => _save(),
                ),
              ),
              IconButton(
                tooltip: tr(context, 'Сохранить'),
                style: widget.compact
                    ? null
                    : IconButton.styleFrom(
                        backgroundColor: AppColors.of(context).outgoingMessage,
                        minimumSize: const Size.square(44),
                      ),
                onPressed: _saving || !widget.enabled ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.check,
                        color: AppColors.of(context).accent,
                        size: AppIconSizes.standard,
                      ),
              ),
              IconButton(
                tooltip: tr(context, 'Отмена'),
                style: widget.compact
                    ? null
                    : IconButton.styleFrom(
                        backgroundColor: AppColors.of(context).badgeSurface,
                        minimumSize: const Size.square(44),
                      ),
                onPressed: _saving ? null : _cancel,
                icon: const Icon(Icons.close, size: AppIconSizes.standard),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                tr(context, _error!),
                style: TextStyle(
                  color: AppColors.of(context).error,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.title, required this.initial, this.onSubmit});
  final Future<bool> Function(String)? onSubmit;
  final String title, initial;
  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );
  String? _error;
  bool _saving = false;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final text = _text.text.trim();
    final submit = widget.onSubmit;
    if (text.isEmpty) {
      setState(
        () => _error = submit == null
            ? 'Введите название'
            : 'Введите текст пункта',
      );
      return;
    }
    if (submit == null) {
      Navigator.pop(context, text);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    final saved = await submit(text);
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _error = 'Не удалось сохранить изменения';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ChecklistSheetHeader(
              title: widget.title,
              saveKey: Key(
                widget.onSubmit == null
                    ? 'checklist-name-save'
                    : 'checklist-add-save',
              ),
              busy: _saving,
              onSave: _save,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: TextField(
                key: Key(
                  widget.onSubmit == null
                      ? 'checklist-name-input'
                      : 'checklist-add-input',
                ),
                enabled: !_saving,
                controller: _text,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: tr(
                    context,
                    widget.onSubmit == null ? 'Название' : 'Текст пункта',
                  ),
                  filled: true,
                  fillColor: AppColors.of(context).subtleSurface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                  errorText: trn(context, _error),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _save(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({
    required this.item,
    required this.cubit,
    required this.field,
  });
  final _ItemField field;
  final TaskChecklistItemModel item;
  final TaskDetailsCubit cubit;
  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final TextEditingController _text = TextEditingController(
    text: widget.item.text,
  );
  late DateTime? _due = widget.item.dueDate;
  late final Set<String> _selected = {...widget.item.assigneeIds};
  late List<TaskAssigneeModel> _users =
      widget.cubit.state.task?.assignees ?? [];
  final _textFieldKey = GlobalKey();
  bool _loading = true;
  String? _error, _loadError;
  @override
  void initState() {
    super.initState();
    if (widget.field == _ItemField.assignees) _loadUsers();
  }

  Future<void> _pickDueDate() async {
    final initial = _due ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year < 2020 ? initial.year : 2020),
      lastDate: DateTime(initial.year > 2100 ? initial.year : 2100, 12, 31),
    );
    if (date != null && mounted) setState(() => _due = date);
  }

  Future<void> _loadUsers() async {
    try {
      final users = await widget.cubit.getAssigneeCandidates();
      if (mounted) {
        setState(() {
          _users = {
            for (final user in [..._users, ...users]) user.userId: user,
          }.values.toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = 'Не удалось загрузить список исполнителей';
        });
      }
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (widget.field == _ItemField.text && _text.text.trim().isEmpty) {
      setState(() => _error = 'Введите текст пункта');
      if (_textFieldKey.currentContext case final field?) {
        Scrollable.ensureVisible(field);
      }
      return;
    }
    Navigator.pop(
      context,
      widget.item.copyWith(
        text: _text.text.trim(),
        dueDate: _due,
        assigneeIds: _selected.toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ChecklistSheetHeader(
              title: tr(context, switch (widget.field) {
                _ItemField.text => 'Текст пункта',
                _ItemField.assignees => 'Участники',
                _ItemField.dueDate => 'Срок',
              }),
              saveKey: const Key('checklist-item-save'),
              onSave: _save,
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.field == _ItemField.text)
                      AppFormField(
                        key: _textFieldKey,
                        label: tr(context, 'Текст пункта'),
                        child: TextField(
                          key: const Key('checklist-item-text'),
                          controller: _text,
                          autofocus: true,
                          minLines: 1,
                          maxLines: 4,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: colors.subtleSurface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                            errorText: trn(context, _error),
                          ),
                        ),
                      ),
                    if (widget.field == _ItemField.dueDate)
                      Material(
                        color: colors.subtleSurface,
                        borderRadius: BorderRadius.circular(18),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          leading: const Icon(
                            Icons.calendar_today_outlined,
                            size: AppIconSizes.standard,
                          ),
                          title: Text(
                            _due == null
                                ? tr(context, 'Не задан')
                                : '${_due!.day}.${_due!.month}.${_due!.year}',
                          ),
                          onTap: _pickDueDate,
                          trailing: _due == null
                              ? null
                              : IconButton(
                                  tooltip: tr(context, 'Убрать срок'),
                                  onPressed: () => setState(() => _due = null),
                                  icon: const Icon(
                                    Icons.close,
                                    size: AppIconSizes.standard,
                                  ),
                                ),
                        ),
                      ),
                    if (widget.field == _ItemField.assignees) ...[
                      if (_loading) const LinearProgressIndicator(),
                      if (_loadError != null)
                        ListTile(
                          title: Text(tr(context, _loadError!)),
                          trailing: TextButton(
                            onPressed: () {
                              setState(() {
                                _loading = true;
                                _loadError = null;
                              });
                              _loadUsers();
                            },
                            child: Text(tr(context, 'Повторить')),
                          ),
                        ),
                      if (_users.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Material(
                          color: colors.subtleSurface,
                          borderRadius: BorderRadius.circular(20),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (final (index, user) in _users.indexed) ...[
                                if (index > 0)
                                  Divider(
                                    height: 1,
                                    indent: 56,
                                    endIndent: 16,
                                    color: colors.border,
                                  ),
                                Semantics(
                                  checked: _selected.contains(user.userId),
                                  child: ListTile(
                                    minTileHeight: 48,
                                    title: Text(
                                      user.name.isEmpty
                                          ? tr(context, 'Пользователь')
                                          : user.name,
                                    ),
                                    leading: UserAvatar(
                                      size: 30,
                                      userId: user.userId,
                                      name: user.name,
                                      avatarUrl: user.avatarUrl,
                                    ),
                                    trailing: SizedBox.square(
                                      dimension: 20,
                                      child: _selected.contains(user.userId)
                                          ? Icon(
                                              LucideIcons.check,
                                              color: colors.accent,
                                              size: 20,
                                            )
                                          : null,
                                    ),
                                    onTap: () => setState(() {
                                      if (!_selected.remove(user.userId)) {
                                        _selected.add(user.userId);
                                      }
                                    }),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChecklistSheetHeader extends StatelessWidget {
  const _ChecklistSheetHeader({
    required this.title,
    required this.saveKey,
    required this.onSave,
    this.busy = false,
  });

  final String title;
  final Key saveKey;
  final VoidCallback onSave;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final glass =
        defaultTargetPlatform == TargetPlatform.iOS &&
        !MediaQuery.highContrastOf(context);
    Widget headerButton(IconButton button, Color tint) => SizedBox.square(
      dimension: 44,
      child: glass
          ? LiquidGlassContainer(
              shape: const LiquidGlassShape.circle(),
              tint: tint,
              child: button,
            )
          : button,
    );

    final cancel = IconButton(
      tooltip: tr(context, 'Отмена'),
      onPressed: busy ? null : () => Navigator.of(context).pop(),
      icon: const Icon(LucideIcons.x, size: 22),
      style: IconButton.styleFrom(
        foregroundColor: colors.ink,
        backgroundColor: glass ? Colors.transparent : colors.badgeSurface,
      ),
    );
    final save = IconButton(
      key: saveKey,
      tooltip: tr(context, 'Сохранить'),
      onPressed: busy ? null : onSave,
      icon: busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(LucideIcons.check, size: 22),
      style: IconButton.styleFrom(
        foregroundColor: glass ? colors.accent : colors.onAccent,
        backgroundColor: glass ? Colors.transparent : colors.accent,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          headerButton(cancel, colors.ink.withValues(alpha: .06)),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          headerButton(save, colors.accent.withValues(alpha: .14)),
        ],
      ),
    );
  }
}
