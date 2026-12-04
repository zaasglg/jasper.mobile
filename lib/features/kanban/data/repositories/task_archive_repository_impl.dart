import 'package:dio/dio.dart';
import '../../../projects/data/models/project_task_dto.dart';
import '../../../projects/domain/entities/project_task_model.dart';
import '../../../tasks/data/models/kanban_column_dto.dart';
import '../../../tasks/domain/entities/kanban_column_model.dart';
import '../../domain/repositories/task_archive_repository.dart';
import '../../domain/repositories/kanban_repository.dart';

typedef _ArchiveTasks = ({
  List<ProjectTaskModel> tasks,
  Map<String, DateTime> updatedAt,
});

class TaskArchiveRepositoryImpl implements TaskArchiveRepository {
  const TaskArchiveRepositoryImpl(this.dio);
  final Dio dio;
  List<dynamic> _rows(dynamic data) {
    if (data is List) return data;
    if (data is Map) {
      for (final key in ['data', 'items', 'tasks', 'columns']) {
        if (data[key] is List || data[key] is Map) return _rows(data[key]);
      }
    }
    throw const KanbanException('Сервер вернул некорректный архив.');
  }

  Future<T> _request<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on DioException {
      throw const KanbanException(
        'Не удалось обновить архив. Проверьте подключение и права доступа.',
      );
    }
  }

  Future<_ArchiveTasks> _tasks(List<String> ids, bool archived) async {
    final all = <String, ProjectTaskModel>{};
    final updated = <String, DateTime>{};
    for (var skip = 0; ; skip += 100) {
      final rows = _rows(
        (await dio.get<dynamic>(
          'project-tasks',
          queryParameters: {
            'projectIds': ids.join(','),
            'archived': archived,
            'take': 100,
            'skip': skip,
          },
        )).data,
      );
      var added = false;
      for (final row in rows.whereType<Map>()) {
        final task = ProjectTaskDto.fromJson(
          Map<String, dynamic>.from(row),
        ).toEntity();
        if (task.id.isNotEmpty && ids.contains(task.projectId)) {
          if (!all.containsKey(task.id)) added = true;
          all[task.id] = task;
          final date = DateTime.tryParse(row['updatedAt']?.toString() ?? '');
          if (date != null) updated[task.id] = date;
        }
      }
      if (rows.length < 100) break;
      if (!added) {
        throw const KanbanException(
          'Не удалось загрузить следующую страницу архива.',
        );
      }
    }
    return (tasks: all.values.toList(), updatedAt: updated);
  }

  Future<List<KanbanColumnModel>> _columns(
    List<String> ids,
    bool archived,
  ) async {
    final rows = _rows(
      (await dio.get<dynamic>(
        'kanban-columns',
        queryParameters: {'projectIds': ids.join(','), 'archived': archived},
      )).data,
    );
    return rows
        .whereType<Map>()
        .map(
          (row) => KanbanColumnDto.fromJson({
            ...Map<String, dynamic>.from(row),
            'archived': row['archived'] == true || row['archivedAt'] != null,
          }).toEntity(),
        )
        .where(
          (column) =>
              ids.contains(column.projectId) && column.archived == archived,
        )
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
  }

  @override
  Future<TaskArchiveData> load(List<String> projectIds) => _request(() async {
    final results = await Future.wait<Object>([
      _tasks(projectIds, true),
      _tasks(projectIds, false),
      _columns(projectIds, true),
      _columns(projectIds, false),
    ]);
    final active = results[3] as List<KanbanColumnModel>;
    final archived = results[0] as _ArchiveTasks;
    final current = results[1] as _ArchiveTasks;
    final orphans = current.tasks.where(
      (task) => !active.any(
        (column) =>
            column.projectId == task.projectId &&
            column.statusMap == task.status,
      ),
    );
    return TaskArchiveData(
      tasks: {
        for (final task in [...archived.tasks, ...orphans]) task.id: task,
      }.values.toList(),
      columns: results[2] as List<KanbanColumnModel>,
      activeColumns: active,
      updatedAt: {...archived.updatedAt, ...current.updatedAt},
    );
  });
  @override
  Future<void> restoreTask(
    ProjectTaskModel task,
    List<KanbanColumnModel> activeColumns,
  ) => _request(() async {
    final columns = activeColumns
        .where((column) => column.projectId == task.projectId)
        .toList();
    if (columns.isEmpty) {
      throw const KanbanException('Сначала восстановите колонку проекта.');
    }
    await dio.patch<dynamic>(
      'project-tasks/${Uri.encodeComponent(task.id)}',
      data: {
        'archived': false,
        if (!columns.any((column) => column.statusMap == task.status))
          'status': columns.first.statusMap,
      },
    );
  });
  @override
  Future<void> restoreColumn(String id) => _request(() async {
    await dio.patch<dynamic>(
      'kanban-columns/${Uri.encodeComponent(id)}/unarchive',
    );
  });
  @override
  Future<void> deleteTasks(List<String> ids) => _request(() async {
    if (ids.isNotEmpty) {
      await dio.delete<dynamic>('project-tasks/batch', data: {'ids': ids});
    }
  });
  @override
  Future<void> deleteColumn(String id) => _request(() async {
    await dio.delete<dynamic>('kanban-columns/${Uri.encodeComponent(id)}');
  });
}
