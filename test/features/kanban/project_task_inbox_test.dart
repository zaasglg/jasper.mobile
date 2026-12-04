import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/core/di/service_locator.dart';
import 'package:jospar/features/inbox/domain/entities/inbox_task_model.dart';
import 'package:jospar/features/inbox/domain/exceptions/inbox_exception.dart';
import 'package:jospar/features/inbox/domain/repositories/inbox_repository.dart';
import 'package:jospar/features/inbox/presentation/cubit/inbox_cubit.dart';
import 'package:jospar/features/kanban/presentation/widgets/project_task_inbox_sheet.dart';
import 'package:jospar/features/projects/domain/entities/project_task_model.dart';

class _Repository implements InboxRepository {
  bool fail = false;
  final titles = <String>[];
  @override
  Future<List<InboxTaskModel>> getInbox({
    bool archived = true,
    int sort = 1,
  }) async => [];
  @override
  Future<void> createInbox({required String title}) async {
    if (fail) throw const InboxException('Нет подключения к интернету.');
    titles.add(title);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'Inbox addition requires confirmation, reports failure and retries',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final repository = _Repository()..fail = true;
      sl.registerFactory<InboxCubit>(() => InboxCubit(repository));
      addTearDown(() => sl.unregister<InboxCubit>());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showProjectTaskInboxSheet(
                  context,
                  const ProjectTaskModel(
                    id: 't',
                    title: 'Задача проекта',
                    projectId: 'p',
                    status: 'TODO',
                  ),
                ),
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      expect(repository.titles, isEmpty);
      await tester.tap(find.byKey(const Key('project-task-inbox-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Нет подключения к интернету.'), findsOneWidget);
      repository.fail = false;
      await tester.tap(find.byKey(const Key('project-task-inbox-confirm')));
      await tester.pumpAndSettle();
      expect(repository.titles, ['Задача проекта']);
      expect(find.byKey(const Key('project-task-inbox-confirm')), findsNothing);
      expect(find.text('Задача добавлена в Inbox'), findsOneWidget);
    },
  );
}
