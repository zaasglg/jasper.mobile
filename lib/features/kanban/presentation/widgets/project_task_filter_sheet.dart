import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/localization/app_translations.dart';
import '../../../../core/theme/task_label_color.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../../projects/domain/entities/task_epic_model.dart';
import '../../../tasks/domain/entities/task_label_model.dart';
import '../../domain/entities/project_task_filters.dart';
import '../cubit/kanban_cubit.dart';
import '../cubit/kanban_state.dart';
import 'board_style.dart';

class ProjectTaskFilterButton extends StatelessWidget {
  const ProjectTaskFilterButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final (active, ready) = context.select(
      (KanbanCubit cubit) => (
        cubit.state.filters.isActive,
        cubit.state.status == KanbanStatus.success,
      ),
    );
    return IconButton(
      key: const Key('project-task-filters'),
      tooltip: tr(context, 'Фильтры'),
      onPressed: ready ? onPressed : null,
      icon: Badge(
        isLabelVisible: active,
        child: const Icon(LucideIcons.listFilter, size: BoardStyle.iconSize),
      ),
    );
  }
}

class ProjectTaskFilterSheet extends StatefulWidget {
  const ProjectTaskFilterSheet({
    super.key,
    required this.projectId,
    required this.userId,
    this.loadEpics,
  });

  final String projectId;
  final String? userId;
  final Future<List<TaskEpicModel>> Function()? loadEpics;

  @override
  State<ProjectTaskFilterSheet> createState() => _ProjectTaskFilterSheetState();
}

class _ProjectTaskFilterSheetState extends State<ProjectTaskFilterSheet> {
  Future<List<TaskEpicModel>>? _epics;

  @override
  void initState() {
    super.initState();
    _epics = widget.loadEpics?.call();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<KanbanCubit, KanbanState>(
      builder: (context, state) {
        if (state.projectId != widget.projectId) return const SizedBox.shrink();
        final colors = AppColors.of(context);
        final filters = state.filters;
        final tasks = state.tasks;
        final cubit = context.read<KanbanCubit>();
        void update(ProjectTaskFilters value) {
          if (!cubit.isClosed && cubit.state.projectId == widget.projectId) {
            cubit.setFilters(value);
          }
        }

        final assignees = <String, String>{};
        final creators = <String, String>{};
        final avatarUrls = <String, String>{};
        final taskEpics = <String, String>{};
        final labels = <String, TaskLabelModel>{};
        final personal = <String, TaskLabelModel>{};
        for (final task in tasks) {
          for (final person in task.assignees) {
            if (person.userId.isEmpty) continue;
            if (person.avatarUrl case final url?) {
              avatarUrls[person.userId] = url;
            }
            if (person.name.isNotEmpty ||
                !assignees.containsKey(person.userId)) {
              assignees[person.userId] = person.name.isEmpty
                  ? person.userId
                  : person.name;
            }
          }
          if (task.creator case final person?) {
            if (person.avatarUrl case final url?) {
              avatarUrls[person.userId] = url;
            }
            if (person.name.isNotEmpty ||
                !creators.containsKey(person.userId)) {
              creators[person.userId] = person.name.isEmpty
                  ? person.userId
                  : person.name;
            }
          }
          for (final epic in task.epics) {
            taskEpics[epic.id] = epic.name;
          }
          for (final label in task.labels.where((label) => !label.isPersonal)) {
            labels.putIfAbsent(label.color, () => label);
          }
          for (final label in ProjectTaskFilters.personalLabels(
            task,
            widget.userId,
          )) {
            personal.putIfAbsent(label.color, () => label);
          }
        }

        Widget avatar(MapEntry<String, String> option) => UserAvatar(
          key: ValueKey(option.key),
          userId: option.key,
          name: option.value == option.key ? '' : option.value,
          avatarUrl: avatarUrls[option.key],
          size: 28,
        );

        return FractionallySizedBox(
          heightFactor: .88,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(context, 'Фильтры'),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Visibility(
                            maintainState: true,
                            maintainAnimation: true,
                            maintainSize: true,
                            visible: filters.isActive,
                            child: TextButton(
                              onPressed: () =>
                                  update(const ProjectTaskFilters()),
                              child: Text(
                                tr(context, 'Сбросить всё'),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _DoneButton(onPressed: () => Navigator.of(context).pop()),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      12 + MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    children: [
                      _SectionTitle(tr(context, 'Сроки')),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          FilterChip(
                            shape: const StadiumBorder(),
                            side: BorderSide.none,
                            backgroundColor: colors.badgeSurface,
                            label: Text(tr(context, 'Просроченные')),
                            selected: filters.overdue,
                            onSelected: (value) =>
                                update(filters.copyWith(overdue: value)),
                          ),
                          FilterChip(
                            shape: const StadiumBorder(),
                            side: BorderSide.none,
                            backgroundColor: colors.badgeSurface,
                            label: Text(tr(context, 'Без срока')),
                            selected: filters.noDeadline,
                            onSelected: (value) =>
                                update(filters.copyWith(noDeadline: value)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _FilterGroup(
                        children: [
                          _FilterOptions(
                            title: tr(context, 'Участники'),
                            options: assignees,
                            leading: avatar,
                            selected: filters.assigneeIds,
                            extraSelection: filters.noAssignees
                                ? tr(context, 'Без участников')
                                : null,
                            onChanged: (values) =>
                                update(filters.copyWith(assigneeIds: values)),
                            extra: _SelectionRow(
                              label: tr(context, 'Без участников'),
                              value: filters.noAssignees,
                              onChanged: (value) =>
                                  update(filters.copyWith(noAssignees: value)),
                            ),
                          ),
                          const _GroupDivider(),
                          FutureBuilder<List<TaskEpicModel>>(
                            future: _epics,
                            builder: (context, snapshot) {
                              final options = {
                                ...taskEpics,
                                for (final epic
                                    in snapshot.data ?? const <TaskEpicModel>[])
                                  epic.id: epic.name,
                              };
                              return _FilterOptions(
                                title: tr(context, 'Эпик'),
                                options: {
                                  for (final entry in options.entries)
                                    entry.key: entry.value.trim().isEmpty
                                        ? tr(context, 'Без названия')
                                        : entry.value,
                                },
                                selected: filters.epicIds,
                                extraSelection: filters.noEpic
                                    ? tr(context, 'Без эпика')
                                    : null,
                                onChanged: (values) =>
                                    update(filters.copyWith(epicIds: values)),
                                extra: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _SelectionRow(
                                      label: tr(context, 'Без эпика'),
                                      value: filters.noEpic,
                                      onChanged: (value) => update(
                                        filters.copyWith(noEpic: value),
                                      ),
                                    ),
                                    if (snapshot.connectionState ==
                                        ConnectionState.waiting)
                                      const LinearProgressIndicator(),
                                    if (snapshot.hasError)
                                      TextButton(
                                        onPressed: () => setState(
                                          () =>
                                              _epics = widget.loadEpics?.call(),
                                        ),
                                        child: Text(tr(context, 'Повторить')),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                          const _GroupDivider(),
                          _FilterOptions(
                            title: tr(context, 'Создатель'),
                            options: creators,
                            leading: avatar,
                            selected: filters.creatorIds,
                            onChanged: (values) =>
                                update(filters.copyWith(creatorIds: values)),
                            empty: tr(context, 'Нет данных о создателях'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _SectionTitle(tr(context, 'Состояние')),
                      RadioGroup<TaskCompletionFilter>(
                        groupValue: filters.completion,
                        onChanged: (value) {
                          if (value != null) {
                            update(filters.copyWith(completion: value));
                          }
                        },
                        child: _FilterGroup(
                          children: [
                            RadioListTile<TaskCompletionFilter>(
                              value: TaskCompletionFilter.all,
                              title: Text(tr(context, 'Все задачи')),
                            ),
                            const _GroupDivider(),
                            RadioListTile<TaskCompletionFilter>(
                              value: TaskCompletionFilter.done,
                              title: Text(tr(context, 'Завершённые')),
                            ),
                            const _GroupDivider(),
                            RadioListTile<TaskCompletionFilter>(
                              value: TaskCompletionFilter.undone,
                              title: Text(tr(context, 'Незавершённые')),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _FilterGroup(
                        children: [
                          _FilterOptions(
                            title: tr(context, 'Метки'),
                            options: labels.map(
                              (color, label) => MapEntry(color, label.text),
                            ),
                            selected: filters.labelColors,
                            onChanged: (values) =>
                                update(filters.copyWith(labelColors: values)),
                            empty: tr(context, 'В задачах нет меток'),
                            showColors: true,
                          ),
                          if (widget.userId != null) ...[
                            const _GroupDivider(),
                            _FilterOptions(
                              title: tr(context, 'Личные метки'),
                              options: personal.map(
                                (color, label) => MapEntry(color, label.text),
                              ),
                              selected: filters.personalLabelColors,
                              onChanged: (values) => update(
                                filters.copyWith(personalLabelColors: values),
                              ),
                              empty: tr(context, 'У вас нет личных меток'),
                              showColors: true,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DoneButton extends StatelessWidget {
  const _DoneButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final useGlass =
        defaultTargetPlatform == TargetPlatform.iOS &&
        !MediaQuery.highContrastOf(context);
    final button = IconButton(
      key: const Key('project-filters-done'),
      tooltip: tr(context, 'Готово'),
      style: IconButton.styleFrom(
        backgroundColor: useGlass ? Colors.transparent : colors.accent,
        foregroundColor: useGlass ? colors.accent : colors.onAccent,
      ),
      icon: const Icon(LucideIcons.check, size: 22),
      onPressed: onPressed,
    );
    return SizedBox.square(
      dimension: 44,
      child: useGlass
          ? LiquidGlassContainer(
              shape: const LiquidGlassShape.circle(),
              tint: colors.accent.withValues(alpha: .14),
              child: button,
            )
          : button,
    );
  }
}

class _FilterGroup extends StatelessWidget {
  const _FilterGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.of(context).subtleSurface,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: Column(children: children),
  );
}

class _GroupDivider extends StatelessWidget {
  const _GroupDivider();

  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    indent: 16,
    endIndent: 16,
    color: AppColors.of(context).border,
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(title, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _FilterOptions extends StatefulWidget {
  const _FilterOptions({
    required this.title,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.extra,
    this.extraSelection,
    this.empty,
    this.showColors = false,
    this.leading,
  });

  final String title;
  final Map<String, String> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final Widget? extra;
  final String? extraSelection;
  final String? empty;
  final bool showColors;
  final Widget Function(MapEntry<String, String>)? leading;

  @override
  State<_FilterOptions> createState() => _FilterOptionsState();
}

class _FilterOptionsState extends State<_FilterOptions> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final options = widget.options.entries.where(
      (option) => option.value.toLowerCase().contains(_query),
    );
    final selectedLabels = [
      ?widget.extraSelection,
      for (final id in widget.selected) ?widget.options[id],
    ];
    final count =
        widget.selected.length + (widget.extraSelection == null ? 0 : 1);
    final summary = selectedLabels.isNotEmpty
        ? selectedLabels.join(', ')
        : widget.options.isEmpty
        ? widget.empty
        : null;
    final colors = AppColors.of(context);
    if (widget.options.isEmpty && widget.extra == null) {
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        title: Text(widget.title),
        subtitle: summary == null ? null : Text(summary),
      );
    }
    return ExpansionTile(
      title: Text(widget.title),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      minTileHeight: 48,
      shape: const Border(),
      collapsedShape: const Border(),
      onExpansionChanged: (expanded) {
        if (!expanded && _query.isNotEmpty) setState(() => _query = '');
      },
      subtitle: summary == null
          ? null
          : Text(
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.muted),
            ),
      trailing: count == 0
          ? null
          : Badge(
              label: Text('$count'),
              child: const Icon(LucideIcons.chevronDown),
            ),
      children: [
        if (widget.options.length > 8)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: TextField(
              decoration: InputDecoration(
                hintText: tr(context, 'Поиск'),
                prefixIcon: const Icon(LucideIcons.search, size: 16),
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(24)),
                ),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
        ?widget.extra,
        for (final option in options)
          _SelectionRow(
            label: option.value,
            leading:
                widget.leading?.call(option) ??
                (widget.showColors
                    ? Icon(
                        Icons.circle,
                        size: 12,
                        color: taskLabelColor(option.key),
                      )
                    : null),
            value: widget.selected.contains(option.key),
            onChanged: (selected) {
              final next = {...widget.selected};
              if (selected) {
                next.add(option.key);
              } else {
                next.remove(option.key);
              }
              widget.onChanged(next);
            },
          ),
      ],
    );
  }
}

class _SelectionRow extends StatelessWidget {
  const _SelectionRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.leading,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      checked: value,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 0),
        minTileHeight: 48,
        leading: leading,
        title: Text(label),
        selected: value,
        selectedColor: colors.ink,
        selectedTileColor: colors.accent.withValues(alpha: .09),
        trailing: SizedBox.square(
          dimension: 20,
          child: value
              ? Icon(LucideIcons.check, color: colors.accent, size: 20)
              : null,
        ),
        onTap: () => onChanged(!value),
      ),
    );
  }
}
