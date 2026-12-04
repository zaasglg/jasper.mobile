import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/localization/app_translations.dart';
import '../../../../core/widgets/app_dialog.dart';
import '../../../projects/domain/entities/project_model.dart';
import '../../../projects/domain/entities/project_task_model.dart';
import '../../domain/repositories/task_archive_repository.dart';
import '../cubit/task_archive_cubit.dart';

class TaskArchiveScreen extends StatefulWidget {
  const TaskArchiveScreen({
    super.key,
    required this.project,
    this.canDelete = false,
  });
  final ProjectModel project;
  final bool canDelete;
  @override
  State<TaskArchiveScreen> createState() => _TaskArchiveScreenState();
}

class _TaskArchiveScreenState extends State<TaskArchiveScreen> {
  String _query = '', _projectId = '';
  String _sort = 'updated';
  final _assignees = <String>{};
  @override
  Widget build(BuildContext context) {
    final projects = [widget.project, ...widget.project.children];
    final names = {for (final project in projects) project.id: project.name};
    return BlocProvider(
      create: (_) =>
          TaskArchiveCubit(sl<TaskArchiveRepository>(), names.keys.toList())
            ..load(),
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          title: Text(
            tr(context, 'Архив задач'),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        body: BlocBuilder<TaskArchiveCubit, TaskArchiveState>(
          builder: (context, state) {
            final cubit = context.read<TaskArchiveCubit>();
            final data = state.data;
            final busy = state.busyId != null;
            final people = {
              for (final task in data?.tasks ?? <ProjectTaskModel>[])
                for (final person in task.assignees) person.userId: person.name,
            };
            bool inScope(ProjectTaskModel task) =>
                (_projectId.isEmpty || task.projectId == _projectId) &&
                (_assignees.isEmpty ||
                    task.assignees.any(
                      (person) => _assignees.contains(person.userId),
                    ));
            bool matches(ProjectTaskModel task) =>
                inScope(task) &&
                '${task.displayId} ${task.title}'.toLowerCase().contains(
                  _query.trim().toLowerCase(),
                );
            int compareTasks(ProjectTaskModel a, ProjectTaskModel b) {
              if (_sort == 'title') return a.title.compareTo(b.title);
              if (_sort == 'project') {
                final order = (names[a.projectId] ?? '').compareTo(
                  names[b.projectId] ?? '',
                );
                return order == 0 ? a.title.compareTo(b.title) : order;
              }
              return (data?.updatedAt[b.id] ?? DateTime(1970)).compareTo(
                data?.updatedAt[a.id] ?? DateTime(1970),
              );
            }

            final colors = Theme.of(context).colorScheme;
            Widget taskTile(ProjectTaskModel task) => Padding(
              key: ValueKey('archive-task-${task.id}'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Material(
                color: colors.onSurface.withValues(alpha: .025),
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: busy
                      ? null
                      : () => context.push(
                          '/tasks/${Uri.encodeComponent(task.id)}',
                          extra: task,
                        ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                task.title.isEmpty
                                    ? tr(context, 'Без названия')
                                    : task.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                [
                                      task.displayId,
                                      if (task.projectId != widget.project.id)
                                        names[task.projectId] ?? '',
                                      '${(task.progress ?? 0).round()}%',
                                    ]
                                    .where((value) => value.isNotEmpty)
                                    .join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: tr(context, 'Восстановить задачу'),
                          onPressed: busy || state.loading
                              ? null
                              : () => cubit.restoreTask(task),
                          icon: Icon(
                            LucideIcons.archiveRestore,
                            size: 19,
                            color: busy
                                ? colors.onSurfaceVariant
                                : colors.primary,
                          ),
                        ),
                        if (widget.canDelete)
                          PopupMenuButton<String>(
                            tooltip: tr(context, 'Действия с задачей'),
                            enabled: !busy && !state.loading,
                            icon: Icon(
                              LucideIcons.ellipsis,
                              size: 19,
                              color: colors.onSurfaceVariant,
                            ),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(
                                  tr(context, 'Удалить навсегда'),
                                  style: TextStyle(color: colors.error),
                                ),
                              ),
                            ],
                            onSelected: (_) async {
                              final confirmed = await showAppConfirmation(
                                context,
                                'Удалить задачу?',
                                'Это действие нельзя отменить.',
                                confirmLabel: 'Удалить',
                                destructive: true,
                              );
                              if (confirmed == true && context.mounted) {
                                await cubit.deleteTask(task);
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            final tasks =
                data?.tasks.where(matches).toList() ?? <ProjectTaskModel>[];
            tasks.sort(compareTasks);
            final groupedIds = <String>{};
            final groups = <Widget>[];
            for (final column in data?.columns ?? []) {
              if (_projectId.isNotEmpty && column.projectId != _projectId) {
                continue;
              }
              final nested = (data?.tasks ?? <ProjectTaskModel>[])
                  .where(
                    (task) =>
                        task.projectId == column.projectId &&
                        task.status == column.statusMap,
                  )
                  .toList();
              groupedIds.addAll(nested.map((task) => task.id));
              final columnMatches = column.name.toLowerCase().contains(
                _query.trim().toLowerCase(),
              );
              final visible = nested
                  .where(
                    (task) => inScope(task) && (matches(task) || columnMatches),
                  )
                  .toList();
              visible.sort(compareTasks);
              if ((!columnMatches || _assignees.isNotEmpty) &&
                  visible.isEmpty) {
                continue;
              }
              groups.add(
                ExpansionTile(
                  key: ValueKey('archive-column-${column.id}'),
                  initiallyExpanded: true,
                  leading: const Icon(LucideIcons.columns3, size: 20),
                  title: Text(column.name),
                  subtitle: Text(
                    '${names[column.projectId] ?? ''} · ${visible.length}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tr(context, 'Восстановить колонку'),
                        onPressed: busy || state.loading
                            ? null
                            : () => cubit.restoreColumn(column),
                        icon: const Icon(LucideIcons.archiveRestore, size: 20),
                      ),
                      if (widget.canDelete)
                        IconButton(
                          tooltip: tr(context, 'Удалить колонку'),
                          icon: const Icon(LucideIcons.trash2, size: 20),
                          onPressed: busy || state.loading
                              ? null
                              : () async {
                                  final confirmed = await showAppConfirmation(
                                    context,
                                    'Удалить колонку и её задачи?',
                                    'Это действие нельзя отменить.',
                                    confirmLabel: 'Удалить',
                                    destructive: true,
                                  );
                                  if (confirmed == true && context.mounted) {
                                    await cubit.deleteColumn(column);
                                  }
                                },
                        ),
                    ],
                  ),
                  children: visible.map(taskTile).toList(),
                ),
              );
            }
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    style: Theme.of(context).textTheme.bodyMedium,
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      hintText: tr(context, 'Поиск задач'),
                      prefixIcon: const Icon(LucideIcons.search, size: 20),
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                  child: Row(
                    children: [
                      if (projects.length > 1) ...[
                        Tooltip(
                          message: tr(context, 'Фильтр по проекту'),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () async {
                              final selected =
                                  await showModalBottomSheet<Set<String>>(
                                    context: context,
                                    isScrollControlled: true,
                                    useSafeArea: true,
                                    showDragHandle: true,
                                    backgroundColor: Theme.of(
                                      context,
                                    ).scaffoldBackgroundColor,
                                    builder: (_) => _ArchiveChoiceSheet(
                                      title: tr(context, 'Проекты'),
                                      people: {
                                        '': tr(context, 'Все проекты'),
                                        ...names,
                                      },
                                      selected: {_projectId},
                                      multiple: false,
                                      id: 'project',
                                    ),
                                  );
                              if (selected != null && mounted) {
                                setState(() => _projectId = selected.single);
                              }
                            },
                            child: _ArchiveFilter(
                              label: _projectId.isEmpty
                                  ? tr(context, 'Все проекты')
                                  : names[_projectId] ?? '',
                              icon: LucideIcons.folder,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (people.isNotEmpty) ...[
                        Tooltip(
                          message: tr(context, 'Фильтр по исполнителям'),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () async {
                              final selected =
                                  await showModalBottomSheet<Set<String>>(
                                    context: context,
                                    isScrollControlled: true,
                                    useSafeArea: true,
                                    showDragHandle: true,
                                    backgroundColor: Theme.of(
                                      context,
                                    ).scaffoldBackgroundColor,
                                    builder: (_) => _ArchiveChoiceSheet(
                                      title: tr(context, 'Исполнители'),
                                      people: people,
                                      selected: _assignees,
                                    ),
                                  );
                              if (selected != null && mounted) {
                                setState(() {
                                  _assignees
                                    ..clear()
                                    ..addAll(selected);
                                });
                              }
                            },
                            child: _ArchiveFilter(
                              label:
                                  '${tr(context, 'Исполнители')}${_assignees.isEmpty ? '' : ' · ${_assignees.length}'}',
                              icon: LucideIcons.users,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Tooltip(
                        message: tr(context, 'Сортировка'),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () async {
                            final selected =
                                await showModalBottomSheet<Set<String>>(
                                  context: context,
                                  isScrollControlled: true,
                                  useSafeArea: true,
                                  showDragHandle: true,
                                  backgroundColor: Theme.of(
                                    context,
                                  ).scaffoldBackgroundColor,
                                  builder: (_) => _ArchiveChoiceSheet(
                                    title: tr(context, 'Сортировка'),
                                    people: {
                                      'updated': tr(context, 'По обновлению'),
                                      'title': tr(context, 'По названию'),
                                      'project': tr(context, 'По проекту'),
                                    },
                                    selected: {_sort},
                                    multiple: false,
                                    searchable: false,
                                    id: 'sort',
                                  ),
                                );
                            if (selected != null && mounted) {
                              setState(() => _sort = selected.single);
                            }
                          },
                          child: _ArchiveFilter(
                            label: tr(
                              context,
                              _sort == 'title'
                                  ? 'По названию'
                                  : _sort == 'project'
                                  ? 'По проекту'
                                  : 'По обновлению',
                            ),
                            icon: LucideIcons.arrowDownWideNarrow,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (state.loading || busy)
                  const LinearProgressIndicator(minHeight: 2),
                if (state.error != null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            state.error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: busy ? null : cubit.load,
                          child: Text(tr(context, 'Повторить')),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: cubit.load,
                    child: data == null && state.loading
                        ? ListView(
                            children: const [
                              SizedBox(height: 100),
                              Center(child: CircularProgressIndicator()),
                            ],
                          )
                        : ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              ...groups,
                              ...tasks
                                  .where(
                                    (task) => !groupedIds.contains(task.id),
                                  )
                                  .map(taskTile),
                              if (groups.isEmpty &&
                                  tasks.isEmpty &&
                                  !state.loading &&
                                  state.error == null)
                                Padding(
                                  padding: const EdgeInsets.all(32),
                                  child: Center(
                                    child: Text(
                                      tr(
                                        context,
                                        _query.isEmpty
                                            ? 'Архив пуст'
                                            : 'Ничего не найдено',
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ArchiveFilter extends StatelessWidget {
  const _ArchiveFilter({required this.label, required this.icon});
  final String label;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 44, maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.onSurface.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: colors.onSurfaceVariant),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
          const SizedBox(width: 5),
          Icon(
            LucideIcons.chevronDown,
            size: 13,
            color: colors.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _ArchiveChoiceSheet extends StatefulWidget {
  const _ArchiveChoiceSheet({
    required this.title,
    required this.people,
    required this.selected,
    this.multiple = true,
    this.searchable = true,
    this.id = 'assignee',
  });
  final String title, id;
  final bool multiple, searchable;
  final Map<String, String> people;
  final Set<String> selected;
  @override
  State<_ArchiveChoiceSheet> createState() => _ArchiveChoiceSheetState();
}

class _ArchiveChoiceSheetState extends State<_ArchiveChoiceSheet> {
  late final _selected = {...widget.selected};
  String _query = '';
  void _toggle(String id) => setState(() {
    if (!widget.multiple) {
      _selected
        ..clear()
        ..add(id);
    } else if (!_selected.add(id)) {
      _selected.remove(id);
    }
  });
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final people = widget.people.entries
        .where(
          (person) =>
              person.value.toLowerCase().contains(_query.trim().toLowerCase()),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(
        bottom:
            MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom,
      ),
      child: SizedBox(
        width: double.infinity,
        height: (MediaQuery.sizeOf(context).height * .7).clamp(
          240.0,
          widget.searchable ? 520.0 : 310.0,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'Закрыть'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (widget.searchable)
                TextField(
                  key: ValueKey('archive-${widget.id}-search'),
                  style: Theme.of(context).textTheme.bodyMedium,
                  decoration: InputDecoration(
                    hintText: tr(
                      context,
                      widget.multiple ? 'Поиск по имени' : 'Поиск',
                    ),
                    isDense: true,
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: people.isEmpty
                    ? Center(child: Text(tr(context, 'Ничего не найдено')))
                    : ListView(
                        children: [
                          if (widget.multiple)
                            ListTile(
                              contentPadding: const EdgeInsets.only(left: 4),
                              title: Text(
                                tr(context, 'Все исполнители'),
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              trailing: Checkbox(
                                value: _selected.isEmpty,
                                onChanged: (_) => setState(_selected.clear),
                              ),
                              onTap: () => setState(_selected.clear),
                            ),
                          for (final person in people)
                            ListTile(
                              contentPadding: const EdgeInsets.only(left: 4),
                              leading: CircleAvatar(
                                radius: 16,
                                backgroundColor: colors.onSurface.withValues(
                                  alpha: .06,
                                ),
                                child: Icon(
                                  widget.id == 'project'
                                      ? LucideIcons.folder
                                      : widget.id == 'sort'
                                      ? LucideIcons.arrowDownWideNarrow
                                      : LucideIcons.userRound,
                                  size: 17,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              title: Text(
                                person.value.isEmpty
                                    ? tr(context, 'Без имени')
                                    : person.value,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              trailing: widget.multiple
                                  ? Checkbox(
                                      value: _selected.contains(person.key),
                                      onChanged: (_) => _toggle(person.key),
                                    )
                                  : Icon(
                                      _selected.contains(person.key)
                                          ? LucideIcons.circleCheck
                                          : LucideIcons.circle,
                                      size: 21,
                                      color: _selected.contains(person.key)
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                    ),
                              onTap: () => _toggle(person.key),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: ValueKey('archive-${widget.id}-apply'),
                onPressed: () => Navigator.pop(context, _selected),
                child: Text(tr(context, 'Применить')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
