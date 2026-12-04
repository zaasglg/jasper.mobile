import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/service_locator.dart';
import '../../../projects/domain/entities/project_model.dart';
import '../../../projects/domain/entities/project_task_model.dart';
import '../../domain/repositories/task_move_repository.dart';
import '../../domain/repositories/kanban_repository.dart';
import '../cubit/kanban_cubit.dart';
import '../cubit/kanban_state.dart';
import '../widgets/task_move_sheet.dart';

class TaskMoveArguments {
  const TaskMoveArguments({
    required this.project,
    required this.task,
    required this.cubit,
  });
  final ProjectModel project;
  final ProjectTaskModel task;
  final KanbanCubit cubit;
}

GoRoute taskMoveRoute() => GoRoute(
  path: '/tasks/move',
  redirect: (_, state) => state.extra is TaskMoveArguments ? null : '/projects',
  builder: (_, state) =>
      TaskMoveScreen(arguments: state.extra! as TaskMoveArguments),
);

class TaskMoveScreen extends StatelessWidget {
  const TaskMoveScreen({super.key, required this.arguments});
  final TaskMoveArguments arguments;

  @override
  Widget build(BuildContext context) {
    final cubit = arguments.cubit;
    return Scaffold(
      body: BlocProvider.value(
        value: cubit,
        child: BlocBuilder<KanbanCubit, KanbanState>(
          builder: (_, state) => TaskMoveSheet(
            project: arguments.project,
            state: state,
            task: arguments.task,
            repository: sl.isRegistered<TaskMoveRepository>()
                ? sl<TaskMoveRepository>()
                : null,
            onMove: (target) async {
              if (cubit.isClosed ||
                  cubit.state.projectId != arguments.project.id) {
                return false;
              }
              final moved = target.projectId == arguments.project.id
                  ? await cubit.moveTask(
                      arguments.task,
                      target.status,
                      target.position ?? 0,
                    )
                  : await cubit.transferTask(arguments.task, target);
              if (!moved) {
                throw KanbanException(
                  cubit.state.actionErrorMessage ??
                      'Не удалось переместить задачу. Попробуйте ещё раз.',
                );
              }
              return true;
            },
          ),
        ),
      ),
    );
  }
}
