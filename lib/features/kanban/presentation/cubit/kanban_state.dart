import '../../../projects/domain/entities/project_task_model.dart';
import 'package:equatable/equatable.dart';

import '../../../tasks/domain/entities/kanban_column_model.dart';
import '../../domain/entities/project_task_filters.dart';
import '../../domain/utils/kanban_utils.dart';

extension KanbanTaskPin on ProjectTaskModel {
  bool get isPinnedInKanban =>
      detail?.unknownDetailFields['columnPinned'] == true;
}

enum KanbanStatus { initial, loading, success, failure }

class KanbanState extends Equatable {
  const KanbanState({
    this.status = KanbanStatus.initial,
    this.projectId = '',
    this.columns = const <KanbanColumnModel>[],
    this.tasks = const <ProjectTaskModel>[],
    this.translatedTitles = const {},
    this.search = '',
    this.priorityFilter,
    this.filters = const ProjectTaskFilters(),
    this.movingTaskIds = const <String>{},
    this.errorMessage,
    this.actionErrorMessage,
    this.actionRevision = 0,
    this.columnCopyDenied = false,
  });

  final KanbanStatus status;
  final String projectId;
  final List<KanbanColumnModel> columns;
  final List<ProjectTaskModel> tasks;
  final Map<String, String> translatedTitles;
  final String search;
  final String? priorityFilter;
  final ProjectTaskFilters filters;
  Set<String> get epicFilterIds => filters.epicIds;
  final Set<String> movingTaskIds;
  final String? errorMessage;
  final String? actionErrorMessage;
  final int actionRevision;
  final bool columnCopyDenied;

  List<ProjectTaskModel> tasksFor(KanbanColumnModel column, {String? userId}) {
    final now = DateTime.now();
    final query = search.trim().toLowerCase();
    final grouped = groupKanbanTasks(columns, tasks);
    final values =
        grouped[column.statusMap.toUpperCase()] ?? const <ProjectTaskModel>[];
    final visible = values
        .where(
          (task) =>
              (query.isEmpty ||
                  task.title.toLowerCase().contains(query) ||
                  task.displayId.toLowerCase().contains(query)) &&
              (priorityFilter == null ||
                  task.priority.toUpperCase() == priorityFilter) &&
              filters.matches(task, now, userId),
        )
        .toList(growable: false);
    return [
      ...visible.where((task) => task.isPinnedInKanban),
      ...visible.where((task) => !task.isPinnedInKanban),
    ];
  }

  bool exceedsWip(KanbanColumnModel column) {
    final limit = column.wip;
    return limit != null && tasksFor(column).length > limit;
  }

  KanbanState copyWith({
    KanbanStatus? status,
    String? projectId,
    List<KanbanColumnModel>? columns,
    List<ProjectTaskModel>? tasks,
    Map<String, String>? translatedTitles,
    String? search,
    ProjectTaskFilters? filters,
    String? priorityFilter,
    bool clearPriorityFilter = false,
    Set<String>? movingTaskIds,
    String? errorMessage,
    bool clearError = false,
    String? actionErrorMessage,
    bool clearActionError = false,
    int? actionRevision,
    bool? columnCopyDenied,
  }) {
    return KanbanState(
      columnCopyDenied: columnCopyDenied ?? this.columnCopyDenied,
      status: status ?? this.status,
      projectId: projectId ?? this.projectId,
      columns: columns ?? this.columns,
      tasks: tasks ?? this.tasks,
      translatedTitles: translatedTitles ?? this.translatedTitles,
      search: search ?? this.search,
      filters: filters ?? this.filters,
      priorityFilter: clearPriorityFilter
          ? null
          : priorityFilter ?? this.priorityFilter,
      movingTaskIds: movingTaskIds ?? this.movingTaskIds,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      actionErrorMessage: clearActionError
          ? null
          : actionErrorMessage ?? this.actionErrorMessage,
      actionRevision: actionRevision ?? this.actionRevision,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    status,
    projectId,
    columns,
    tasks,
    translatedTitles,
    search,
    priorityFilter,
    filters,
    movingTaskIds,
    errorMessage,
    actionErrorMessage,
    actionRevision,
    columnCopyDenied,
  ];
}
