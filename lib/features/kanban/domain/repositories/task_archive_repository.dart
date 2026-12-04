import 'package:equatable/equatable.dart';
import '../../../projects/domain/entities/project_task_model.dart';
import '../../../tasks/domain/entities/kanban_column_model.dart';

class TaskArchiveData extends Equatable {
  const TaskArchiveData({
    required this.tasks,
    required this.columns,
    required this.activeColumns,
    this.updatedAt = const {},
  });
  final List<ProjectTaskModel> tasks;
  final Map<String, DateTime> updatedAt;
  final List<KanbanColumnModel> columns, activeColumns;
  @override
  List<Object?> get props => [tasks, columns, activeColumns, updatedAt];
}

abstract interface class TaskArchiveRepository {
  Future<TaskArchiveData> load(List<String> projectIds);
  Future<void> restoreTask(
    ProjectTaskModel task,
    List<KanbanColumnModel> activeColumns,
  );
  Future<void> restoreColumn(String id);
  Future<void> deleteTasks(List<String> ids);
  Future<void> deleteColumn(String id);
}
