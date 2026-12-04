import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../projects/domain/entities/project_task_model.dart';
import '../../../tasks/domain/entities/kanban_column_model.dart';
import '../../../tasks/data/services/task_changes.dart';
import '../../domain/repositories/task_archive_repository.dart';
import '../../domain/repositories/kanban_repository.dart';

class TaskArchiveState extends Equatable {
  const TaskArchiveState({
    this.data,
    this.loading = true,
    this.busyId,
    this.error,
  });
  final TaskArchiveData? data;
  final bool loading;
  final String? busyId, error;
  @override
  List<Object?> get props => [data, loading, busyId, error];
}

class TaskArchiveCubit extends Cubit<TaskArchiveState> {
  TaskArchiveCubit(this.repository, this.projectIds)
    : super(const TaskArchiveState());
  final TaskArchiveRepository repository;
  final List<String> projectIds;
  String message(Object error) => error is KanbanException
      ? error.message
      : 'Не удалось загрузить архив. Повторите попытку.';
  Future<void> load() async {
    if (state.busyId != null || isClosed) return;
    emit(TaskArchiveState(data: state.data));
    try {
      final data = await repository.load(projectIds);
      if (!isClosed) emit(TaskArchiveState(data: data, loading: false));
    } catch (error) {
      if (!isClosed) {
        emit(
          TaskArchiveState(
            data: state.data,
            loading: false,
            error: message(error),
          ),
        );
      }
    }
  }

  Future<void> _act(String id, Future<void> Function() operation) async {
    if (state.busyId != null || state.loading || isClosed) return;
    emit(TaskArchiveState(data: state.data, loading: false, busyId: id));
    try {
      await operation();
      notifyTaskChanges();
      if (isClosed) return;
      emit(TaskArchiveState(data: state.data, loading: false));
      await load();
    } catch (error) {
      if (!isClosed) {
        emit(
          TaskArchiveState(
            data: state.data,
            loading: false,
            error: message(error),
          ),
        );
      }
    }
  }

  Future<void> restoreTask(ProjectTaskModel task) => _act(
    task.id,
    () => repository.restoreTask(task, state.data!.activeColumns),
  );
  Future<void> restoreColumn(KanbanColumnModel column) =>
      _act('column:${column.id}', () => repository.restoreColumn(column.id));
  Future<void> deleteTask(ProjectTaskModel task) =>
      _act(task.id, () => repository.deleteTasks([task.id]));
  Future<void> deleteColumn(KanbanColumnModel column) =>
      _act('column:${column.id}', () async {
        final tasks = state.data!.tasks
            .where(
              (task) =>
                  task.projectId == column.projectId &&
                  task.status == column.statusMap,
            )
            .map((task) => task.id)
            .toList();
        await repository.deleteTasks(tasks);
        await repository.deleteColumn(column.id);
      });
}
