import 'package:jospar/features/dashboard/presentation/widgets/dashboard_task_map.dart';
import 'package:jospar/features/dashboard/presentation/widgets/dashboard_team_widget.dart';
import 'package:jospar/features/projects/domain/entities/project_model.dart';
import 'package:jospar/features/dashboard/domain/entities/dashboard_widget_options.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:jospar/core/widgets/app_widget_heading.dart';
import 'package:jospar/features/dashboard/domain/entities/dashboard_widget_slot.dart';
import 'package:jospar/features/dashboard/presentation/cubit/dashboard_layout_cubit.dart';
import 'package:jospar/features/dashboard/presentation/widgets/dashboard_widget_panel.dart';
import 'package:jospar/features/dashboard/presentation/widgets/dashboard_collapsible_widget.dart';
import 'package:jospar/features/dashboard/presentation/widgets/dashboard_expandable_content.dart';
import 'package:jospar/features/dashboard/presentation/widgets/dashboard_widget_skeleton.dart';
import 'dashboard_layout_test.dart' show FakeDashboardRepository;

void main() {
  const project = ProjectModel(
    id: 'p',
    code: 'P',
    name: 'Школа',
    workspaceId: 'w',
    start: null,
    end: null,
  );
  testWidgets('map scopes tasks and groups shared coordinates', (tester) async {
    final cubit = DashboardLayoutCubit(_MapData());
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: DashboardWidgetPanel(
              slot: const DashboardWidgetSlot(
                id: 'task-map',
                instanceId: 'task-map',
                options: DashboardWidgetOptions(projectIds: ['p']),
              ),
              projects: [
                project,
                project.copyWith(id: 'other'),
              ],
              workspaceId: 'w',
              userId: 'u',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('На карте: 2 · Без координат: 1'), findsOneWidget);
    final map = tester.widget<DashboardTaskMap>(find.byType(DashboardTaskMap));
    expect(map.tasks, [('first', '2 · Адрес', 0.0, 76.0)]);
    map.onOpenTask!('first');
    await tester.pumpAndSettle();
    expect(find.text('Первая задача'), findsOneWidget);
    expect(find.text('Вторая задача'), findsOneWidget);
  });

  testWidgets('team count stays beside its title when collapsed', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardCollapsibleWidget(
            title: 'Команда',
            icon: Icons.people,
            child: DashboardTeamWidget(
              people: const [
                {'id': 'a', 'name': 'Алия'},
                {'id': 'b', 'name': 'Иван'},
              ],
              tasks: const [],
              projects: const [],
              onOpenTask: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final badge = find.byKey(const Key('team-member-count'));
    expect(find.text('2 чел.'), findsOneWidget);
    expect(
      tester.getCenter(badge).dy,
      closeTo(tester.getCenter(find.text('Команда')).dy, 1),
    );
    expect(
      tester.getTopLeft(badge).dx,
      greaterThan(tester.getTopRight(find.text('Команда')).dx),
    );
    await tester.tap(find.text('Команда'));
    await tester.pumpAndSettle();
    expect(find.text('2 чел.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('regular widget toggles from the full heading', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DashboardCollapsibleWidget(
            title: 'Команда',
            icon: Icons.people,
            child: Column(
              children: [
                AppWidgetHeading(icon: Icons.people, title: 'Команда'),
                Text('Содержимое команды'),
              ],
            ),
          ),
        ),
      ),
    );
    final heading = find.byKey(const Key('dashboard_widget_collapse'));
    final bounds = tester.getRect(heading);
    await tester.tapAt(Offset(bounds.center.dx, bounds.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('Содержимое команды'), findsNothing);
    await tester.tap(find.text('Команда'));
    await tester.pumpAndSettle();
    expect(find.text('Содержимое команды'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI recommendations toggle by tapping the full heading', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DashboardCollapsibleWidget(
            title: 'AI рекомендации',
            icon: Icons.auto_awesome,
            child: Column(
              children: [
                AppWidgetHeading(
                  icon: Icons.auto_awesome,
                  iconAsset: 'assets/images/JBee.svg',
                  title: 'AI рекомендации',
                  titleFontWeight: FontWeight.w600,
                  fullWidthToggle: true,
                ),
                SizedBox(height: 200),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Скрыть'), findsNothing);
    expect(find.text('Показать'), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('AI рекомендации')).style?.fontWeight,
      FontWeight.w600,
    );
    expect(
      tester
          .widget<Material>(
            find.byKey(const Key('dashboard_widget_heading_surface')),
          )
          .color,
      Colors.transparent,
    );
    final expandedHeaderHeight = tester
        .getSize(find.byKey(const Key('dashboard_widget_heading_surface')))
        .height;
    final expandedTitleOffset =
        tester.getTopLeft(find.text('AI рекомендации')) -
        tester.getTopLeft(
          find.byKey(const Key('dashboard_widget_heading_surface')),
        );
    final expandedWidgetHeight = tester
        .getSize(find.byKey(const Key('dashboard_widget_size_animation')))
        .height;

    await tester.tap(find.byKey(const Key('dashboard_widget_collapse')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));

    final animatingHeight = tester
        .getSize(find.byKey(const Key('dashboard_widget_size_animation')))
        .height;
    expect(animatingHeight, lessThan(expandedWidgetHeight));
    expect(animatingHeight, greaterThan(expandedHeaderHeight));

    await tester.pumpAndSettle();

    expect(find.text('Скрыть'), findsNothing);
    expect(find.text('Показать'), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('AI рекомендации')).style?.fontWeight,
      FontWeight.w600,
    );
    expect(
      tester
          .getSize(find.byKey(const Key('dashboard_widget_heading_surface')))
          .height,
      expandedHeaderHeight,
    );
    expect(
      tester.getTopLeft(find.text('AI рекомендации')) -
          tester.getTopLeft(
            find.byKey(const Key('dashboard_widget_heading_surface')),
          ),
      expandedTitleOffset,
    );
    expect(tester.takeException(), isNull);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('scrolling back preserves loaded cards on ${platform.name}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final cubit = DashboardLayoutCubit(_Data());
      addTearDown(cubit.close);
      await cubit.configure('u', 'w');
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            body: BlocProvider.value(
              value: cubit,
              child: ListView.builder(
                controller: scroll,
                itemCount: 12,
                itemBuilder: (context, index) => index == 0
                    ? const DashboardCollapsibleWidget(
                        title: 'Общие данные',
                        icon: Icons.dashboard,
                        child: DashboardExpandableContent(
                          child: DashboardWidgetPanel(
                            slot: DashboardWidgetSlot(
                              id: 'kpi-group',
                              instanceId: 'kpi',
                            ),
                            expandContent: true,
                            projects: [project],
                            workspaceId: 'w',
                            userId: 'u',
                          ),
                        ),
                      )
                    : SizedBox(height: 400, child: Text('Card $index')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final panel = find.byType(DashboardWidgetPanel);
      final initialState = tester.state(panel);
      final initialHeight = tester.getSize(panel).height;
      for (var pass = 0; pass < 3; pass++) {
        scroll.jumpTo(2800);
        await tester.pumpAndSettle();
        expect(find.text('Card 7').hitTestable(), findsOneWidget);
        scroll.jumpTo(0);
        // Inspect the first returning frame, before cached futures can settle.
        await tester.pump();
        expect(tester.state(panel), same(initialState));
        expect(find.byType(DashboardWidgetSkeleton), findsNothing);
        expect(tester.getSize(panel).height, initialHeight);
        expect(scroll.offset, 0);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('dashboard_widget_collapse')));
      await tester.pumpAndSettle();
      final collapsedHeight = tester
          .getSize(find.byType(DashboardCollapsibleWidget))
          .height;
      scroll.jumpTo(2800);
      await tester.pumpAndSettle();
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dashboard_widget_expand')), findsOneWidget);
      expect(
        tester.getSize(find.byType(DashboardCollapsibleWidget)).height,
        collapsedHeight,
      );
      await tester.tap(find.byKey(const Key('dashboard_widget_expand')));
      await tester.pumpAndSettle();
      expect(tester.state(panel), same(initialState));
      expect(tester.getSize(panel).height, initialHeight);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(initialState.mounted, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  Future<void> panel(
    WidgetTester tester,
    DashboardWidgetSlot slot, {
    bool expandContent = false,
    bool completedRecommendations = false,
  }) async {
    final cubit = DashboardLayoutCubit(
      _Data()
        ..recommendations = slot.id == 'daily-motivation'
        ..completedRecommendations = completedRecommendations,
    );
    addTearDown(cubit.close);
    await cubit.configure('u', 'w');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  DashboardWidgetPanel(
                    expandContent: expandContent,
                    slot: slot,
                    projects: const [project],
                    workspaceId: 'w',
                    userId: 'u',
                  ),
                  if (expandContent) const SizedBox(height: 1000),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('swiping inside expanded recommendations scrolls dashboard', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await panel(
      tester,
      const DashboardWidgetSlot(id: 'daily-motivation', instanceId: 'ai'),
      expandContent: true,
    );
    final before = tester.getTopLeft(find.byType(DashboardWidgetPanel)).dy;
    await tester.drag(
      find.textContaining('с истёкшим сроком'),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(DashboardWidgetPanel)).dy,
      lessThan(before),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'returning from a task refreshes dashboard data without recreating the panel',
    (tester) async {
      final repository = _Data();
      final cubit = DashboardLayoutCubit(repository);
      await cubit.configure('u', 'w');
      addTearDown(cubit.close);
      final router = GoRouter(
        initialLocation: '/dashboard',
        routes: [
          GoRoute(
            path: '/dashboard',
            builder: (_, _) => BlocProvider.value(
              value: cubit,
              child: Scaffold(
                body: BlocBuilder<DashboardLayoutCubit, DashboardLayoutState>(
                  builder: (context, state) => DashboardWidgetPanel(
                    revision: state.revision,
                    slot: const DashboardWidgetSlot(
                      id: 'tasks-summary',
                      instanceId: 's',
                      options: DashboardWidgetOptions(mode: 'epic'),
                    ),
                    projects: const [project],
                    workspaceId: 'w',
                    userId: 'u',
                  ),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/tasks/:id',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => context.pop(),
                child: const Text('Назад к дашборду'),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(repository.taskLoads, 1);
      await tester.tap(find.text('Строительство'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Согласовать план'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Назад к дашборду'));
      await tester.pumpAndSettle();
      expect(repository.taskLoads, 2);
      expect(find.byType(DashboardWidgetPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('KPI counts completed and overdue workspace tasks', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await panel(
      tester,
      const DashboardWidgetSlot(id: 'kpi-group', instanceId: 'kpi'),
    );
    expect(find.text('всего задач'), findsOneWidget);
    expect(find.text('Общие данные'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Просрочено'), findsOneWidget);
    await tester.ensureVisible(find.text('Просрочено'));
    await tester.tap(find.text('Просрочено'));
    await tester.pumpAndSettle();
    expect(find.text('Задачи · Просрочено'), findsOneWidget);
    expect(find.text('1 проект · 1 задача'), findsOneWidget);
    expect(find.text('Согласовать план'), findsOneWidget);
    expect(find.text('Подготовить схему'), findsNothing);
    await tester.tap(find.byIcon(LucideIcons.x));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Фильтр проектов'));
    await tester.tap(find.byTooltip('Фильтр проектов'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dashboard-option-p')));
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(find.text('Все проекты'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('scrum respects saved epic mode and project filter', (
    tester,
  ) async {
    await panel(
      tester,
      const DashboardWidgetSlot(
        id: 'tasks-summary',
        instanceId: 's',
        options: DashboardWidgetOptions(mode: 'epic', projectIds: ['p']),
      ),
    );
    expect(find.text('Строительство'), findsOneWidget);
    expect(find.text('Без эпика'), findsNothing);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('1 из 2 выполнено'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('resources pair plan and fact rows using website metric ids', (
    tester,
  ) async {
    await panel(
      tester,
      const DashboardWidgetSlot(
        id: 'resource',
        instanceId: 'r',
        options: DashboardWidgetOptions(
          resourceProjectId: 'p',
          resourceModeByProject: {'p': 'selected'},
          resourceNamesByProject: {
            'p': ['["Бюджет","Расход"]'],
          },
        ),
      ),
    );
    expect(find.text('Бюджет / Расход'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    final progress = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(progress.value, .5);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'AI renders teammate overdue recommendations instead of a quote',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await panel(
        tester,
        const DashboardWidgetSlot(id: 'daily-motivation', instanceId: 'ai'),
      );
      expect(find.text('AI рекомендации'), findsOneWidget);
      expect(
        find.textContaining('с истёкшим сроком', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('Алия', findRichText: true), findsOneWidget);
      expect(find.text('«Начните с главного»'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'completed progress tasks never create overdue AI recommendations',
    (tester) async {
      await panel(
        tester,
        const DashboardWidgetSlot(
          id: 'daily-motivation',
          instanceId: 'done-ai',
        ),
        completedRecommendations: true,
      );
      expect(find.text('Нет рекомендаций'), findsOneWidget);
      expect(find.textContaining('с истёкшим сроком'), findsNothing);
    },
  );
  testWidgets(
    'mentions obey saved project filter and tolerate malformed dates',
    (tester) async {
      await panel(
        tester,
        const DashboardWidgetSlot(
          id: 'mentions',
          instanceId: 'm',
          options: DashboardWidgetOptions(projectIds: ['p']),
        ),
      );
      expect(find.text('Проверить смету'), findsOneWidget);
      expect(find.text('Другой проект'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('team uses membership and shows task load', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await panel(tester, const DashboardWidgetSlot(id: 'team', instanceId: 't'));
    expect(find.text('Алия'), findsOneWidget);
    expect(find.text('2 задачи'), findsOneWidget);
    expect(find.text('1 проект'), findsOneWidget);
    await tester.tap(find.text('Все проекты'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Школа'));
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(find.text('Проекты: 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Список'));
    await tester.pumpAndSettle();
    expect(find.text('Участник'), findsOneWidget);
    expect(find.text('Проср.'), findsOneWidget);
    await tester.tap(find.byTooltip('Эффективность'));
    await tester.pumpAndSettle();
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('1 из 2 завершено'), findsOneWidget);
    await tester.tap(find.text('Алия'));
    await tester.pumpAndSettle();
    expect(find.text('Задачи · Алия'), findsOneWidget);
    expect(find.text('Согласовать план'), findsOneWidget);
    expect(find.text('Подготовить схему'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Data extends FakeDashboardRepository {
  bool recommendations = false;
  bool completedRecommendations = false;
  int taskLoads = 0;
  @override
  Future<List<Map<String, dynamic>>> tasks(
    String workspaceId,
    List<String> projectIds,
  ) async {
    taskLoads++;
    return [
      if (recommendations)
        for (var i = 0; i < 2; i++)
          {
            'id': 'overdue-$i',
            'progress': completedRecommendations ? 100 : 0,
            'projectId': 'p',
            'status': 'TODO',
            'end': '2020-01-01',
            'assignees': [
              {'userId': 'v'},
            ],
          },
      {
        'id': 'one',
        'projectId': 'p',
        'title': 'Согласовать план',
        'end': '2020-01-01',
        'status': 'PROGRESS',
        'progress': 50,
        'assignees': [
          {'userId': 'u'},
        ],
        'epics': [
          {
            'epicId': 'e',
            'epic': {'name': 'Строительство'},
          },
        ],
        'resources': [
          {'name': 'Бюджет', 'planValue': '100', 'factValue': '0', 'order': 0},
          {'name': 'Расход', 'planValue': '0', 'factValue': '50', 'order': 1},
        ],
      },
      {
        'id': 'two',
        'projectId': 'p',
        'title': 'Подготовить схему',
        'status': 'DONE',
        'progress': 100,
        'assignees': [
          {'userId': 'u'},
        ],
      },
    ];
  }

  @override
  Future<dynamic> widgetData(String workspaceId, String kind) async =>
      switch (kind) {
        'scrum-metadata' => {
          'columns': [
            {
              'projectId': 'p',
              'name': 'В работе',
              'statusMap': 'PROGRESS',
              'color': '#6D5FE0',
            },
            {
              'projectId': 'p',
              'name': 'Готово',
              'statusMap': 'DONE',
              'color': '#10B981',
            },
          ],
          'epics': [
            {
              'id': 'e',
              'projectId': 'p',
              'name': 'Строительство',
              'color': '#6D5FE0',
            },
          ],
        },
        'recommendation-users' => {
          'currentUser': {'id': 'u', 'role': 'ADMIN'},
          'users': [
            {'id': 'u', 'name': 'Я'},
            {'id': 'v', 'name': 'Алия'},
          ],
        },
        'daily-motivation' => {
          'quote': {'text': 'Начните с главного', 'author': 'Рабочий фокус'},
          'focusTask': {'id': 'one', 'title': 'Согласовать план'},
          'stats': {'inProgressCount': 1, 'overdueCount': 1},
        },
        'team' => [
          {
            'userId': 'u',
            'user': {'id': 'u', 'name': 'Алия'},
          },
        ],
        'mentions' => [
          {
            'id': 'one',
            'projectId': 'p',
            'text': '<p>Проверить смету</p>',
            'createdAt': 'bad',
          },
          {'id': 'two', 'projectId': 'other', 'text': 'Другой проект'},
        ],
        _ => [],
      };
}

class _MapData extends FakeDashboardRepository {
  @override
  Future<List<Map<String, dynamic>>> tasks(
    String workspaceId,
    List<String> projectIds,
  ) async {
    const detail = {
      'location': {'address': 'Адрес', 'latitude': 0, 'longitude': 76},
    };
    return [
      {
        'id': 'first',
        'projectId': 'p',
        'title': 'Первая задача',
        'detail': detail,
      },
      {
        'id': 'second',
        'projectId': 'p',
        'title': 'Вторая задача',
        'detail': detail,
      },
      {'id': 'missing', 'projectId': 'p', 'title': 'Без адреса'},
      {
        'id': 'foreign',
        'projectId': 'other',
        'title': 'Другой проект',
        'detail': detail,
      },
    ];
  }
}
