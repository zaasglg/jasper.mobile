import 'package:equatable/equatable.dart';

import '../../../projects/domain/entities/project_task_model.dart';
import '../../../tasks/domain/entities/task_label_model.dart';

enum TaskCompletionFilter { all, done, undone }

class ProjectTaskFilters extends Equatable {
  const ProjectTaskFilters({
    this.overdue = false,
    this.noDeadline = false,
    this.noAssignees = false,
    this.noEpic = false,
    this.completion = TaskCompletionFilter.all,
    this.assigneeIds = const {},
    this.epicIds = const {},
    this.creatorIds = const {},
    this.labelColors = const {},
    this.personalLabelColors = const {},
  });

  final bool overdue, noDeadline, noAssignees, noEpic;
  final TaskCompletionFilter completion;
  final Set<String> assigneeIds, epicIds, creatorIds;
  final Set<String> labelColors, personalLabelColors;

  bool get isActive => this != const ProjectTaskFilters();

  bool matches(ProjectTaskModel task, DateTime now, String? userId) {
    final end = task.end;
    if (overdue && (end == null || !end.isBefore(now) || task.isDone)) {
      return false;
    }
    if (noDeadline && end != null) return false;
    if (noAssignees && task.assignees.isNotEmpty) return false;
    if (noEpic && task.epics.isNotEmpty) return false;
    if (completion == TaskCompletionFilter.done && !task.isDone) return false;
    if (completion == TaskCompletionFilter.undone && task.isDone) return false;

    return (assigneeIds.isEmpty || _matchesAssignee(task)) &&
        (creatorIds.isEmpty || creatorIds.contains(task.creator?.userId)) &&
        (epicIds.isEmpty ||
            task.epics.any((epic) => epicIds.contains(epic.id))) &&
        (labelColors.isEmpty ||
            task.labels.any(
              (label) => !label.isPersonal && labelColors.contains(label.color),
            )) &&
        (personalLabelColors.isEmpty ||
            personalLabels(
              task,
              userId,
            ).any((label) => personalLabelColors.contains(label.color)));
  }

  bool _matchesAssignee(ProjectTaskModel task) {
    if (task.assignees.any((person) => assigneeIds.contains(person.userId))) {
      return true;
    }
    final detail = task.detail?.unknownDetailFields;
    if (detail == null) return false;

    bool matchesItems(Object? items) =>
        items is List &&
        items.whereType<Map>().any((item) {
          final ids = item['assigneeIds'];
          return ids is List && ids.any(assigneeIds.contains);
        });

    if (matchesItems(detail['checklist'])) return true;
    final checklists = detail['checklists'];
    return checklists is List &&
        checklists.whereType<Map>().any((checklist) {
          if (matchesItems(checklist['items'])) return true;
          final sections = checklist['sections'];
          return sections is List &&
              sections.whereType<Map>().any(
                (section) => matchesItems(section['items']),
              );
        });
  }

  static List<TaskLabelModel> personalLabels(
    ProjectTaskModel task,
    String? userId,
  ) {
    if (userId == null || userId.isEmpty) return const [];
    return task.detail?.personalLabelsByUser[userId] ?? const [];
  }

  ProjectTaskFilters copyWith({
    bool? overdue,
    bool? noDeadline,
    bool? noAssignees,
    bool? noEpic,
    TaskCompletionFilter? completion,
    Set<String>? assigneeIds,
    Set<String>? epicIds,
    Set<String>? creatorIds,
    Set<String>? labelColors,
    Set<String>? personalLabelColors,
  }) => ProjectTaskFilters(
    overdue: overdue ?? this.overdue,
    noDeadline: noDeadline ?? this.noDeadline,
    noAssignees: noAssignees ?? this.noAssignees,
    noEpic: noEpic ?? this.noEpic,
    completion: completion ?? this.completion,
    assigneeIds: assigneeIds == null
        ? this.assigneeIds
        : Set.unmodifiable(assigneeIds),
    epicIds: epicIds == null ? this.epicIds : Set.unmodifiable(epicIds),
    creatorIds: creatorIds == null
        ? this.creatorIds
        : Set.unmodifiable(creatorIds),
    labelColors: labelColors == null
        ? this.labelColors
        : Set.unmodifiable(labelColors),
    personalLabelColors: personalLabelColors == null
        ? this.personalLabelColors
        : Set.unmodifiable(personalLabelColors),
  );

  @override
  List<Object?> get props => [
    overdue,
    noDeadline,
    noAssignees,
    noEpic,
    completion,
    assigneeIds,
    epicIds,
    creatorIds,
    labelColors,
    personalLabelColors,
  ];
}
