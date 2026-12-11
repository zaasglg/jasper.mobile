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

const _childIndent = 28.0;

/// Where elements are stored. Checklists and sections are not shown to the user.
typedef _Location = ({String listId, String? sectionId});

/// All elements of a task as one list with one level of nesting.
class TaskChecklistsEditor extends StatefulWidget {
  const TaskChecklistsEditor({
    super.key,
    required this.checklists,
    required this.enabled,
    this.showCreation = false,
    this.onCloseCreation,
  });
  final List<TaskChecklistModel> checklists;
  final bool enabled;

  /// Opens the input for a new top-level element.
  final bool showCreation;
  final VoidCallback? onCloseCreation;

  @override
  State<TaskChecklistsEditor> createState() => _TaskChecklistsEditorState();
}

class _TaskChecklistsEditorState extends State<TaskChecklistsEditor> {
  final _scheduled = <(_Location, String)>{};
  final _collapsed = <(_Location, String)>{};
  (_Location, String)? _childDraft;

  bool get enabled => widget.enabled;

  PlannerChecklistRepository? get _planner {
    if (!sl.isRegistered<PlannerRepository>()) return null;
    final repository = sl<PlannerRepository>();
    return repository is PlannerChecklistRepository
        ? repository as PlannerChecklistRepository
        : null;
  }

  List<(_Location, List<TaskChecklistItemModel>)> get _groups => [
    for (final list in widget.checklists) ...[
      ((listId: list.id, sectionId: null), list.items),
      for (final section in list.sections)
        ((listId: list.id, sectionId: section.id), section.items),
    ],
  ];

  Future<void> _changeItems(
    TaskDetailsCubit cubit,
    _Location at,
    List<TaskChecklistItemModel> Function(List<TaskChecklistItemModel>) change,
  ) => cubit.modifyChecklist(
    at.listId,
    (list) => at.sectionId == null
        ? list.copyWith(items: change(list.items))
        : list.copyWith(
            sections: [
              for (final section in list.sections)
                section.id == at.sectionId
                    ? section.copyWith(items: change(section.items))
                    : section,
            ],
          ),
  );

  Future<void> _scheduleItem(_Location at, TaskChecklistItemModel item) async {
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
          checklistId: at.listId,
          itemId: item.id,
          sectionId: at.sectionId,
        ),
        text: item.text,
        dueDate: item.dueDate,
      ),
    );
    if (saved == true && mounted) {
      setState(() => _scheduled.add((at, item.id)));
    }
  }

  Future<void> _editItem(
    _Location at,
    TaskChecklistItemModel item, {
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
    await _changeItems(
      cubit,
      at,
      (values) => [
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
      ],
    );
  }

  Future<void> _deleteItem(_Location at, ChecklistRow row) async {
    final cubit = context.read<TaskDetailsCubit>();
    final confirmed = await showAppConfirmation(
      context,
      tr(context, 'Удалить пункт?'),
      tr(
        context,
        row.childCount > 0
            ? 'Вложенные элементы тоже будут удалены.'
            : 'Это действие нельзя отменить.',
      ),
      confirmLabel: 'Удалить',
      destructive: true,
    );
    if (!confirmed || cubit.isClosed) return;
    await _changeItems(
      cubit,
      at,
      (values) => removeItemTree(values, row.item.id),
    );
  }

  Widget _rootInput() => ChecklistQuickAdd(
    // A new key reopens the input when the section header asks for it.
    key: ValueKey('new-element-${widget.showCreation}'),
    label: 'Добавить элемент',
    hint: 'Новый элемент...',
    initiallyOpen: widget.showCreation,
    enabled: enabled,
    onClose: widget.onCloseCreation,
    onSubmit: (text) => context.read<TaskDetailsCubit>().addChecklistItem(text),
  );

  Widget _childInput(_Location at, String parentId) => _Branch(
    // Keeps the typed text and focus while rows are inserted above.
    key: ValueKey(('child-input', at, parentId)),
    child: ChecklistQuickAdd(
      key: ValueKey(('new-child', at, parentId)),
      label: 'Добавить вложенный элемент',
      hint: 'Новый вложенный элемент...',
      initiallyOpen: true,
      compact: true,
      enabled: enabled,
      onClose: () => setState(() => _childDraft = null),
      onSubmit: (text) => context.read<TaskDetailsCubit>().addChecklistItem(
        text,
        listId: at.listId,
        sectionId: at.sectionId,
        parentId: parentId,
      ),
    ),
  );

  List<Widget> _rows() {
    final result = <Widget>[];
    for (final (at, items) in _groups) {
      final rows = checklistRows(
        items,
        collapsed: {
          for (final (location, id) in _collapsed)
            if (location == at) id,
        },
      );
      final siblings = <String?, List<String>>{};
      for (final row in rows) {
        siblings
            .putIfAbsent(row.isChild ? row.item.parentId : null, () => [])
            .add(row.item.id);
      }
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        final level = siblings[row.isChild ? row.item.parentId : null]!;
        if (result.isNotEmpty && !row.isChild) {
          result.add(const _ChecklistItemDivider());
        }
        final widgetRow = _item(at, row, level.indexOf(row.item.id), level);
        result.add(
          row.isChild
              ? _Branch(key: ValueKey((at, row.item.id)), child: widgetRow)
              : KeyedSubtree(
                  key: ValueKey((at, row.item.id)),
                  child: widgetRow,
                ),
        );
        // The child input closes the branch of its parent.
        final draft = _childDraft;
        final parentId = row.isChild ? row.item.parentId! : row.item.id;
        final endsBranch = i + 1 == rows.length || !rows[i + 1].isChild;
        if (endsBranch && draft == (at, parentId)) {
          result.add(_childInput(at, parentId));
        }
      }
    }
    return result;
  }

  Widget _item(_Location at, ChecklistRow row, int index, List<String> level) {
    final item = row.item;
    final colors = AppColors.of(context);
    final collapsed = _collapsed.contains((at, item.id));
    return Row(
      children: [
        SizedBox.square(
          dimension: 44,
          child: Checkbox(
            value: item.done,
            shape: const CircleBorder(),
            side: BorderSide(color: colors.muted),
            activeColor: colors.accent,
            checkColor: colors.onAccent,
            onChanged: enabled
                ? (_) => context.read<TaskDetailsCubit>().toggleChecklistItem(
                    at.listId,
                    item.id,
                  )
                : null,
          ),
        ),
        Expanded(
          child: InkWell(
            onTap: enabled ? () => _editItem(at, item) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.text,
                    style: TextStyle(
                      height: 1.35,
                      color: item.done ? colors.muted : colors.ink,
                    ),
                  ),
                  if (item.dueDate != null)
                    Text(
                      '${item.dueDate!.day}.${item.dueDate!.month}.${item.dueDate!.year}',
                      style: TextStyle(fontSize: 11, color: colors.muted),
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
                      style: TextStyle(fontSize: 11, color: colors.muted),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (row.childCount > 0)
          IconButton(
            tooltip: tr(
              context,
              collapsed ? 'Развернуть вложенные' : 'Свернуть вложенные',
            ),
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              if (!_collapsed.remove((at, item.id))) {
                _collapsed.add((at, item.id));
              }
            }),
            icon: Icon(
              collapsed ? LucideIcons.chevronRight : LucideIcons.chevronDown,
              size: 18,
              color: colors.muted,
            ),
          ),
        if (!row.isChild)
          IconButton(
            tooltip: tr(context, 'Добавить вложенный элемент'),
            visualDensity: VisualDensity.compact,
            onPressed: enabled
                ? () => setState(() {
                    _collapsed.remove((at, item.id));
                    _childDraft = (at, item.id);
                  })
                : null,
            icon: Icon(LucideIcons.plus, size: 18, color: colors.muted),
          ),
        AppActionMenuButton<String>(
          title: item.text,
          grouped: true,
          tooltip: tr(context, 'Действия пункта'),
          enabled: enabled,
          onSelected: (action) async {
            switch (action) {
              case 'assignees':
                await _editItem(at, item, field: _ItemField.assignees);
              case 'due':
                await _editItem(at, item, field: _ItemField.dueDate);
              case 'planner':
                await _scheduleItem(at, item);
              case 'delete':
                await _deleteItem(at, row);
              case 'up':
              case 'down':
                await _changeItems(
                  context.read<TaskDetailsCubit>(),
                  at,
                  (values) =>
                      moveSibling(values, item.id, action == 'up' ? -1 : 1),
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
                    _scheduled.contains((at, item.id))
                        ? 'В ежедневнике'
                        : 'Добавить в ежедневник',
                  ),
                  icon: _scheduled.contains((at, item.id))
                      ? LucideIcons.check
                      : LucideIcons.calendarPlus,
                  enabled:
                      !_scheduled.contains((at, item.id)) &&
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
                enabled: index < level.length - 1,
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
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    return Container(
      key: const Key('task-checklist-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.of(context).subtleSurface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isEmpty && !widget.showCreation)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                tr(context, 'Нет элементов. Добавьте первый кнопкой «+».'),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.of(context).muted),
              ),
            ),
          ...rows,
          _rootInput(),
        ],
      ),
    );
  }
}

/// Indents a child and draws the thin guide line of its branch.
class _Branch extends StatelessWidget {
  const _Branch({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsetsDirectional.only(start: 21),
    padding: const EdgeInsetsDirectional.only(start: _childIndent - 21),
    decoration: BoxDecoration(
      border: BorderDirectional(
        start: BorderSide(color: AppColors.of(context).border),
      ),
    ),
    child: child,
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
  });

  final String title;
  final Key saveKey;
  final VoidCallback onSave;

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
      onPressed: () => Navigator.of(context).pop(),
      icon: const Icon(LucideIcons.x, size: 22),
      style: IconButton.styleFrom(
        foregroundColor: colors.ink,
        backgroundColor: glass ? Colors.transparent : colors.badgeSurface,
      ),
    );
    final save = IconButton(
      key: saveKey,
      tooltip: tr(context, 'Сохранить'),
      onPressed: onSave,
      icon: const Icon(LucideIcons.check, size: 22),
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
