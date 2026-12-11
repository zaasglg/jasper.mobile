import 'package:jospar/core/router/app_router.dart';
import 'package:jospar/core/storage/workspace_selection_storage.dart';
import 'package:jospar/features/projects/presentation/cubit/projects_cubit.dart';
import 'package:jospar/features/projects/domain/repositories/project_repository.dart';
import 'package:jospar/features/projects/presentation/screens/project_details_screen.dart';
import 'package:jospar/features/workspaces/presentation/cubit/workspace_cubit.dart';
import 'package:jospar/features/workspaces/domain/repositories/workspace_repository.dart';
import 'package:jospar/features/profile/presentation/cubit/profile_cubit.dart';
import 'package:jospar/features/profile/domain/repositories/profile_repository.dart';
import 'package:jospar/features/kanban/presentation/cubit/kanban_cubit.dart';
import 'package:jospar/features/kanban/domain/repositories/kanban_repository.dart';
import 'package:jospar/features/kanban/domain/entities/kanban_board_data.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:jospar/core/theme/app_theme.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jospar/core/di/service_locator.dart';
import 'package:jospar/features/activity/data/activity_repository.dart';
import 'package:jospar/features/activity/presentation/activity_screen.dart';

class _Repository implements ActivityRepository {
  _Repository(this.items);
  final List<ActivityEntry> items;
  @override
  Future<List<ActivityEntry>> load(ActivityKind kind) async => [
    for (final item in items)
      item.copyWith(isRead: item.isRead || opened.contains(item.id)),
  ];
  final opened = <String>{};
  @override
  Future<void> markRead(ActivityEntry entry) async {
    opened.add(entry.id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => sl.reset());

  testWidgets('opens the project board above notifications and returns', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    sl.registerSingleton<ActivityRepository>(
      _Repository([
        const ActivityEntry(
          id: 'project-notification',
          title: 'Новое событие',
          text: 'Задача обновлена',
          projectId: 'project-1',
          projectName: 'Проект из уведомления',
        ),
      ]),
    );
    sl.registerFactory(() => ProjectsCubit(_Projects()));
    sl.registerFactory(() => ProfileCubit(_Profile()));
    sl.registerFactory(
      () => WorkspaceCubit(
        repository: _Workspaces(),
        selectionStorage: _Selection(),
      ),
    );
    final board = _Board();
    sl.registerFactory(() => KanbanCubit(board));

    appRouter.go('/activity/notifications');
    await tester.pumpWidget(MaterialApp.router(routerConfig: appRouter));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Проект из уведомления'));
    await tester.pumpAndSettle();

    expect(find.byType(ProjectDetailsScreen), findsOneWidget);
    expect(board.loaded, ['project-1']);
    expect(find.byType(ActivityScreen), findsNothing);
    expect(tester.takeException(), isNull);
    appRouter.pop();
    await tester.pumpAndSettle();
    expect(find.byType(ActivityScreen), findsOneWidget);
    expect(find.byType(ProjectDetailsScreen), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final dark in [false, true]) {
    testWidgets('notifications remain readable and open tasks, dark: $dark', (
      tester,
    ) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      sl.registerSingleton<ActivityRepository>(
        _Repository([
          ActivityEntry(
            id: 'reaction:1',
            title: '👍 · Удалённый пользователь',
            text: 'Текст сообщения с реакцией',
            taskId: 'task',
            createdAt: DateTime(2025, 1, 2),
          ),
          ActivityEntry.fromJson({
            'id': 'call-event',
            'user': {'name': 'Автор звонка'},
            'threadId': 'dm:a:b',
            'kind': 'CALL',
            'text':
                '{"callId":"call","mode":"audio","status":"ended","createdById":"author"}',
          }),
          const ActivityEntry(
            id: 'mention:2',
            title: 'Автор с длинным именем',
            text: '@[Анна] ждёт вас в обсуждении',
          ),
        ]),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                const ActivityScreen(kind: ActivityKind.notifications),
          ),
          GoRoute(
            path: '/tasks/:id',
            builder: (_, _) => const Scaffold(body: Text('Task opened')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          theme: dark ? AppTheme.dark : AppTheme.light,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Реакция на сообщение'), findsOneWidget);
      expect(find.text('Звонок завершён'), findsOneWidget);
      expect(find.textContaining('callId'), findsNothing);
      expect(find.textContaining('createdById'), findsNothing);
      expect(find.text('Удалённый пользователь'), findsOneWidget);
      expect(find.text('👍 · Удалённый пользователь'), findsNothing);
      expect(find.text('02.01.2025'), findsOneWidget);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        AppPalette(dark).canvas,
      );
      expect(
        tester.widget<Text>(find.text('Последние события')).style!.color,
        AppPalette(dark).muted,
      );
      expect(tester.takeException(), isNull);
      final list = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.text('Упомянули вас'),
        120,
        scrollable: list,
      );
      expect(find.text('Упомянули вас'), findsOneWidget);
      expect(find.text('@Анна ждёт вас в обсуждении'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Текст сообщения с реакцией'),
        -120,
        scrollable: list,
      );
      await tester.tap(find.text('Текст сообщения с реакцией'));
      await tester.pumpAndSettle();
      expect(find.text('Task opened'), findsOneWidget);
    });
  }
  testWidgets('unread filter, source links and reply track the opened entry', (
    tester,
  ) async {
    final repository = _Repository([
      const ActivityEntry(
        id: 'mention:task:comment',
        title: 'Автор',
        text: 'Проверь задачу',
        taskId: 'task',
        workspaceId: 'workspace',
        workspaceName: 'Команда',
        projectId: 'project',
        projectName: 'Проект',
      ),
      const ActivityEntry(
        id: 'mention:read',
        title: 'Автор',
        text: 'Уже открыто',
        isRead: true,
      ),
    ]);
    sl.registerSingleton<ActivityRepository>(repository);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const ActivityScreen(kind: ActivityKind.notifications),
        ),
        GoRoute(
          path: '/manage/workspaces/:id',
          builder: (_, state) =>
              Scaffold(body: Text('Workspace ${state.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/activity/project/:id',
          builder: (_, state) =>
              Scaffold(body: Text('Project ${state.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/tasks/:id',
          builder: (_, state) => Scaffold(
            body: Text('Reply ${state.uri.queryParameters['reply']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Непрочитанные'));
    await tester.pumpAndSettle();
    expect(find.text('Уже открыто'), findsNothing);
    for (final (label, destination) in [
      ('Команда', 'Workspace workspace'),
      ('Проект', 'Project project'),
    ]) {
      expect(find.widgetWithText(TextButton, label), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(destination), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
    }
    expect(repository.opened, isEmpty);
    await tester.tap(find.text('Ответить'));
    await tester.pumpAndSettle();
    expect(find.text('Reply 1'), findsOneWidget);
    expect(repository.opened, {'mention:task:comment'});
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Нет непрочитанных уведомлений'), findsOneWidget);
    await tester.tap(find.text('Все'));
    await tester.pumpAndSettle();
    expect(find.text('Проверь задачу'), findsOneWidget);
    expect(find.text('Прочитано'), findsNWidgets(2));
  });

  testWidgets('native iOS segments switch the notification filter', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        null,
      ),
    );
    sl.registerSingleton<ActivityRepository>(
      _Repository([
        const ActivityEntry(
          id: 'read',
          title: 'Автор',
          text: 'Прочитанное событие',
          isRead: true,
        ),
      ]),
    );
    await tester.pumpWidget(
      const MaterialApp(home: ActivityScreen(kind: ActivityKind.notifications)),
    );
    await tester.pumpAndSettle();
    final tabs = find.byType(LiquidGlassSegmentedControl);
    expect(tester.widget<LiquidGlassSegmentedControl>(tabs).selectedIndex, 0);
    expect(find.text('Прочитанное событие'), findsOneWidget);
    tester.widget<LiquidGlassSegmentedControl>(tabs).onChanged!(1);
    await tester.pumpAndSettle();
    expect(tester.widget<LiquidGlassSegmentedControl>(tabs).selectedIndex, 1);
    expect(find.text('Нет непрочитанных уведомлений'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('notifications show an empty state without fabricated events', (
    tester,
  ) async {
    sl.registerSingleton<ActivityRepository>(_Repository([]));
    await tester.pumpWidget(
      const MaterialApp(home: ActivityScreen(kind: ActivityKind.notifications)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Новых уведомлений пока нет'), findsOneWidget);
    expect(find.text('Последние события'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _Projects implements ProjectRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Profile implements ProfileRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Workspaces implements WorkspaceRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Selection implements WorkspaceSelectionStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Board implements KanbanRepository {
  final loaded = <String>[];
  @override
  Future<KanbanBoardData> loadBoard(
    String projectId, {
    String? search,
    int take = 100,
    int skip = 0,
  }) async {
    loaded.add(projectId);
    return const KanbanBoardData(columns: [], tasks: []);
  }

  @override
  void cancelPendingLoads() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
