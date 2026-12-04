import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/localization/app_translations.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../inbox/presentation/cubit/inbox_cubit.dart';
import '../../../inbox/presentation/cubit/inbox_state.dart';
import '../../../projects/domain/entities/project_task_model.dart';

Future<void> showProjectTaskInboxSheet(
  BuildContext context,
  ProjectTaskModel task,
) async {
  final added = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => BlocProvider(
      create: (_) => sl<InboxCubit>(),
      child: _ProjectTaskInboxSheet(task: task),
    ),
  );
  if (added == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      appSnackBar(
        context: context,
        tone: AppSnackBarTone.success,
        content: Text(tr(context, 'Задача добавлена в Inbox')),
      ),
    );
  }
}

class _ProjectTaskInboxSheet extends StatelessWidget {
  const _ProjectTaskInboxSheet({required this.task});
  final ProjectTaskModel task;

  @override
  Widget build(BuildContext context) => BlocBuilder<InboxCubit, InboxState>(
    builder: (context, state) => PopScope(
      canPop: !state.isCreating,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, 'Добавить в Inbox'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'Назад'),
                    onPressed: state.isCreating
                        ? null
                        : () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(task.title, maxLines: 3, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              Text(
                tr(
                  context,
                  'В Inbox будет создана отдельная задача. Исходная останется в проекте.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (state.creationErrorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    state.creationErrorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('project-task-inbox-confirm'),
                onPressed: state.isCreating
                    ? null
                    : () async {
                        final success = await context.read<InboxCubit>().create(
                          task.title,
                        );
                        if (success && context.mounted) {
                          Navigator.pop(context, true);
                        }
                      },
                child: Text(
                  tr(context, state.isCreating ? 'Добавление…' : 'Добавить'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
