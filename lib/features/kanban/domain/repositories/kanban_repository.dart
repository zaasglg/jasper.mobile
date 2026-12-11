import '../../../projects/domain/entities/project_task_model.dart';
import '../../data/models/task_translation.dart';
import '../../../tasks/domain/entities/kanban_column_model.dart';
import '../entities/kanban_board_data.dart';

abstract interface class KanbanRepository {
  /// Loads every task page. [take] is the batch size, not a total limit.
  Future<KanbanBoardData> loadBoard(
    String projectId, {
    String? search,
    int take = 100,
    int skip = 0,
  });

  void cancelPendingLoads();

  Future<ProjectTaskModel> createTask({
    required String projectId,
    required String title,
    required String status,
    required String priority,
    List<String> epicIds = const [],
  });

  Future<void> updateCompletion(
    String taskId, {
    required int progress,
    String? status,
  });

  Future<void> moveTask({
    required String taskId,
    required String projectId,
    required String status,
    required int position,
  });

  Future<KanbanColumnModel> createColumn({
    required String projectId,
    required String name,
    required int order,
    int? wip,
  });

  Future<KanbanColumnModel> updateColumn({
    required String columnId,
    required String name,
    int? wip,
    String? color,
  });

  Future<void> reorderColumns(String projectId, List<String> ids);
  Future<void> archiveTask(String taskId);
  Future<void> deleteTask(String taskId);
  Future<ProjectTaskModel> duplicateTask(String taskId);
  Future<ProjectTaskModel> updateCover(
    String taskId,
    Map<String, dynamic>? cover,
  );
  Future<TaskTranslation> translateTask(
    String taskId,
    String workspaceId,
    String language,
  );
  Future<ProjectTaskModel> applyTranslation(
    String taskId,
    TaskTranslation translation,
  );
  Future<void> archiveColumn(String columnId);
  Future<void> deleteColumn(String columnId);
}

abstract interface class KanbanCardMetadataRepository {
  Future<ProjectTaskModel> updateCardMetadata(
    String taskId,
    Map<String, dynamic> patch,
  );
  Future<bool> readTaskSubscription(String taskId);
  Future<bool> toggleTaskSubscription(String taskId, {bool? subscribe});
}

abstract interface class KanbanColumnCopyRepository {
  Future<KanbanColumnModel> copyColumn({
    required String columnId,
    required String name,
  });
}

class KanbanColumnCopyException extends KanbanException {
  const KanbanColumnCopyException(
    super.message, {
    super.statusCode,
    this.uncertain = false,
  });
  final bool uncertain;
}

class TaskCreationUncertainException extends KanbanException {
  const TaskCreationUncertainException()
    : super(
        'Не удалось подтвердить создание задачи. Проверьте список перед повтором.',
      );
}

class KanbanException implements Exception {
  const KanbanException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}
