import 'package:jospar/features/projects/domain/entities/project_model.dart';
import 'package:jospar/features/projects/domain/entities/create_project_request.dart';
import 'package:jospar/features/projects/domain/entities/project_task_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jospar/features/dashboard/presentation/widgets/dashboard_projects_card.dart';
import 'package:jospar/features/projects/domain/repositories/project_repository.dart';
import 'package:jospar/features/projects/domain/repositories/project_task_repository.dart';
import 'package:jospar/features/projects/presentation/cubit/projects_cubit.dart';

void main() {
  testWidgets('shows four projects with their progress', (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final cubit = ProjectsCubit(
      _ProjectRepository(
        List<ProjectModel>.generate(
          5,
          (index) => ProjectModel(
            id: 'project-$index',
            code: 'P$index',
            name: 'Проект $index',
            workspaceId: 'workspace',
            start: null,
            end: null,
            progress: index * 10,
          ),
        ),
      ),
      taskRepository: const _TaskRepository(<ProjectTaskModel>[
        ProjectTaskModel(
          id: 'task-1',
          projectId: 'project-3',
          status: 'DONE',
          progress: 100,
        ),
        ProjectTaskModel(
          id: 'task-2',
          projectId: 'project-3',
          status: 'IN_PROGRESS',
          progress: 40,
        ),
      ]),
    );
    await cubit.loadForWorkspace('workspace');
    addTearDown(cubit.close);

    await tester.pumpWidget(
      BlocProvider<ProjectsCubit>.value(
        value: cubit,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: DashboardProjectsCard()),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('dashboard-projects-card')), findsOneWidget);
    expect(find.text('Проекты'), findsOneWidget);
    expect(find.text('Задачи'), findsOneWidget);
    expect(find.text('Проект 0'), findsOneWidget);
    expect(find.text('Проект 3'), findsOneWidget);
    expect(find.text('Проект 4'), findsNothing);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('opens the selected project from the dashboard', (tester) async {
    const project = ProjectModel(
      id: 'project-42',
      code: 'P42',
      name: 'Прогон',
      workspaceId: 'workspace',
      start: null,
      end: null,
    );
    final cubit = ProjectsCubit(
      const _ProjectRepository(<ProjectModel>[project]),
    );
    await cubit.loadForWorkspace('workspace');
    addTearDown(cubit.close);

    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: <RouteBase>[
        GoRoute(
          path: '/dashboard',
          builder: (_, _) => BlocProvider<ProjectsCubit>.value(
            value: cubit,
            child: const Scaffold(body: DashboardProjectsCard()),
          ),
        ),
        GoRoute(
          path: '/projects/:projectId',
          builder: (_, state) => Scaffold(
            body: Text('Открыт ${state.pathParameters['projectId']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.byKey(const Key('dashboard-project-project-42')));
    await tester.pumpAndSettle();

    expect(find.text('Открыт project-42'), findsOneWidget);
  });
}

class _TaskRepository implements ProjectTaskRepository {
  const _TaskRepository(this.tasks);

  final List<ProjectTaskModel> tasks;

  @override
  Future<List<ProjectTaskModel>> getTasksForProjectIds(
    List<String> projectIds,
  ) async => tasks;
}

class _ProjectRepository implements ProjectRepository {
  @override
  Future<void> setPinned(String id, bool pinned) async {}
  @override
  Future<void> archiveProject(String id) async {}

  @override
  Future<void> moveProject(
    String id, {
    required String workspaceId,
    String? parentId,
    String? anchorId,
    required String placement,
  }) async {}

  const _ProjectRepository(this.projects);

  final List<ProjectModel> projects;

  @override
  Future<List<ProjectModel>> getProjects() async => projects;

  @override
  Future<ProjectModel> createProject(CreateProjectRequest request) {
    throw UnimplementedError();
  }
}
