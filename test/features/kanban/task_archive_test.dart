import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/core/di/service_locator.dart';
import 'package:jospar/features/kanban/data/repositories/task_archive_repository_impl.dart';
import 'package:jospar/features/kanban/domain/repositories/task_archive_repository.dart';
import 'package:jospar/features/kanban/presentation/cubit/task_archive_cubit.dart';
import 'package:jospar/features/kanban/presentation/screens/task_archive_screen.dart';
import 'package:jospar/features/projects/domain/entities/project_model.dart';

class _Api implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool failRestore = false, restored = false;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    Object data = {};
    var status = 200;
    if (options.method == 'GET' && options.path == 'project-tasks') {
      data = options.queryParameters['archived'] == true
          ? [
              if (!restored)
                {
                  'id': 'old',
                  'projectId': 'p',
                  'title': 'Архивная задача',
                  'displayId': 'P-1',
                  'assignees': [
                    {
                      'userId': 'u',
                      'user': {'id': 'u', 'name': 'Ерлан Муратов'},
                    },
                  ],
                  'status': 'OLD',
                  'archived': true,
                },
              {
                'id': 'foreign',
                'projectId': 'other',
                'title': 'Чужая',
                'archived': true,
              },
            ]
          : [
              {
                'id': 'orphan',
                'projectId': 'child',
                'title': 'В архивной колонке',
                'status': 'OLD',
              },
              {
                'id': 'active',
                'projectId': 'p',
                'title': 'Активная',
                'status': 'TODO',
              },
            ];
    } else if (options.method == 'GET' && options.path == 'kanban-columns') {
      data = options.queryParameters['archived'] == true
          ? [
              {
                'id': 'col-old',
                'projectId': 'child',
                'name': 'Старая колонка',
                'statusMap': 'OLD',
                'archivedAt': '2026-11-01T00:00:00Z',
              },
            ]
          : [
              {
                'id': 'col',
                'projectId': 'p',
                'name': 'Работа',
                'statusMap': 'TODO',
              },
            ];
    } else if (options.method == 'PATCH') {
      if (failRestore) {
        status = 403;
      } else {
        restored = true;
      }
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TaskArchiveRepositoryImpl repo(_Api api) => TaskArchiveRepositoryImpl(
    Dio(BaseOptions(baseUrl: 'https://example.test/'))..httpClientAdapter = api,
  );
  test(
    'web archive scopes tasks and columns, includes orphaned tasks, excludes active and foreign tasks',
    () async {
      final api = _Api();
      final data = await repo(api).load(['p', 'child']);
      expect(data.tasks.map((task) => task.id), ['old', 'orphan']);
      expect(data.columns.single.id, 'col-old');
      expect(
        api.requests.every(
          (request) => request.queryParameters['projectIds'] == 'p,child',
        ),
        isTrue,
      );
    },
  );
  test(
    'restoration clears archived and replaces a missing status with the first active column',
    () async {
      final api = _Api();
      final repository = repo(api);
      final data = await repository.load(['p', 'child']);
      await repository.restoreTask(data.tasks.first, data.activeColumns);
      expect(api.requests.last.path, 'project-tasks/old');
      expect(api.requests.last.data, {'archived': false, 'status': 'TODO'});
      await repository.restoreColumn('col-old');
      expect(api.requests.last.path, 'kanban-columns/col-old/unarchive');
    },
  );
  test(
    'rejected restore retains the task and retry refreshes the archive',
    () async {
      final api = _Api()..failRestore = true;
      final cubit = TaskArchiveCubit(repo(api), ['p', 'child']);
      addTearDown(cubit.close);
      await cubit.load();
      await cubit.restoreTask(cubit.state.data!.tasks.first);
      expect(cubit.state.error, isNotNull);
      expect(cubit.state.data!.tasks.first.id, 'old');
      api.failRestore = false;
      await cubit.restoreTask(cubit.state.data!.tasks.first);
      expect(cubit.state.error, isNull);
      expect(cubit.state.data!.tasks.any((task) => task.id == 'old'), isFalse);
    },
  );
  test(
    'column deletion first removes its nested tasks using the web batch endpoint',
    () async {
      final api = _Api();
      final cubit = TaskArchiveCubit(repo(api), ['p', 'child']);
      addTearDown(cubit.close);
      await cubit.load();
      await cubit.deleteColumn(cubit.state.data!.columns.single);
      final deletes = api.requests
          .where((request) => request.method == 'DELETE')
          .toList();
      expect(deletes.map((request) => request.path), [
        'project-tasks/batch',
        'kanban-columns/col-old',
      ]);
      expect(deletes.first.data, {
        'ids': ['orphan'],
      });
    },
  );
  testWidgets(
    'archive groups columns, searches tasks and hides deletion for ordinary users',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      sl.registerSingleton<TaskArchiveRepository>(repo(_Api()));
      addTearDown(() => sl.unregister<TaskArchiveRepository>());
      await tester.pumpWidget(
        const MaterialApp(
          home: TaskArchiveScreen(
            project: ProjectModel(
              id: 'p',
              name: 'Проект',
              code: 'P',
              workspaceId: 'w',
              start: null,
              end: null,
              children: [
                ProjectModel(
                  id: 'child',
                  name: 'Подпроект',
                  code: 'C',
                  workspaceId: 'w',
                  start: null,
                  end: null,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Старая колонка'), findsOneWidget);
      expect(find.text('Архивная задача'), findsOneWidget);
      expect(find.byTooltip('Удалить навсегда'), findsNothing);
      await tester.tap(find.byTooltip('Фильтр по проекту'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Все исполнители'), findsNothing);
      await tester.tap(find.byKey(const Key('archive-project-apply')));
      await tester.pumpAndSettle();
      final sort = find.byTooltip('Сортировка');
      await tester.ensureVisible(sort);
      await tester.tap(sort);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text('По названию'));
      await tester.tap(find.byKey(const Key('archive-sort-apply')));
      await tester.pumpAndSettle();
      expect(find.text('По названию'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Фильтр по исполнителям'));
      await tester.tap(find.byTooltip('Фильтр по исполнителям'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('archive-assignee-search')),
        'Ерлан',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ерлан Муратов'));
      await tester.tap(find.byKey(const Key('archive-assignee-apply')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Исполнители · 1'), findsOneWidget);
      expect(find.text('Старая колонка'), findsNothing);

      await tester.enterText(find.byType(TextField), 'P-1');
      await tester.pumpAndSettle();
      expect(find.text('Архивная задача'), findsOneWidget);
      expect(find.text('Старая колонка'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
