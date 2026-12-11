import '../../features/tasks/presentation/cubit/task_details_state.dart';
import '../../features/chat/data/repositories/chat_repository_impl.dart';
import '../../features/kanban/presentation/screens/task_archive_screen.dart';
import '../../features/profile/presentation/cubit/profile_state.dart';
import '../../features/kanban/presentation/screens/task_move_screen.dart';
import '../../features/calls/domain/entities/call_room.dart';
import '../../features/calls/presentation/protocol/call_protocol_screen.dart';
import '../../features/projects/domain/entities/project_model.dart';
import '../../features/projects/domain/entities/project_task_model.dart';
import '../../features/projects/presentation/screens/project_epics_screen.dart';
import '../../features/collaboration/presentation/project_participants_screen.dart';
import '../../features/profile/presentation/cubit/profile_cubit.dart';
import '../../features/calls/presentation/call_screen.dart';
import 'package:flutter/widgets.dart';
import '../../features/tasks/presentation/screens/task_creation_screen.dart';
import '../../features/tasks/presentation/cubit/task_creation_cubit.dart';
import '../../features/storage/presentation/messenger_storage_screen.dart';
import '../../features/storage/domain/entities/storage_scope.dart';
import '../../features/storage/domain/entities/storage_item.dart';
import '../../features/storage/domain/entities/storage_summary.dart';
import '../../features/storage/presentation/storage_screen.dart';
import '../../features/storage/presentation/storage_file_screen.dart';
import '../../features/storage/presentation/storage_summary_screen.dart';
import '../../features/chat/presentation/screens/messenger_settings_screen.dart';
import '../../features/activity/data/activity_repository.dart';
import '../../features/activity/presentation/activity_screen.dart';
import '../../features/collaboration/domain/entities/space_kind.dart';
import '../../features/collaboration/presentation/space_management_screen.dart';
import '../../features/collaboration/presentation/archive_screen.dart';
import '../../features/assistant/presentation/cubit/assistant_cubit.dart';
import '../../features/assistant/presentation/screens/assistant_screen.dart';
import '../../features/planner/presentation/cubit/planner_cubit.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../auth/auth_session.dart';
import '../di/service_locator.dart';
import '../../features/auth/presentation/cubit/auth_cubit.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/splash/presentation/screens/splash_screen.dart';
import '../../features/shell/presentation/screens/main_shell.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/projects/presentation/screens/projects_screen.dart';
import '../../features/projects/presentation/screens/project_details_screen.dart';
import '../../features/chat/presentation/screens/chat_screen.dart';
import '../../features/chat/presentation/screens/conversation_screen.dart';
import '../../features/chat/data/models/chat_conversation_model.dart';
import '../../features/chat/domain/repositories/chat_repository.dart';
import '../../features/chat/presentation/cubit/chat_cubit.dart';
import '../../features/chat/presentation/cubit/conversation_cubit.dart';
import '../../features/inbox/presentation/screens/inbox_screen.dart';
import '../../features/inbox/presentation/screens/inbox_quick_add_screen.dart';
import '../../features/inbox/presentation/screens/inbox_task_details_screen.dart';
import '../../features/inbox/domain/entities/inbox_task_model.dart';
import '../../features/projects/presentation/cubit/projects_cubit.dart';
import '../storage/workspace_selection_storage.dart';
import '../../features/inbox/presentation/cubit/inbox_cubit.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/profile/presentation/widgets/profile_settings_sections.dart';
import '../../features/search/data/search_repository.dart';
import '../../features/search/presentation/search_cubit.dart';
import '../../features/search/presentation/search_screen.dart';
import '../../features/workspaces/presentation/cubit/workspace_cubit.dart';
import '../../features/workspaces/presentation/cubit/workspace_state.dart';
import '../../features/planner/presentation/screens/planner_screen.dart';
import '../../features/kanban/presentation/cubit/kanban_cubit.dart';
import '../../features/tasks/presentation/screens/task_details_screen.dart';
import '../../features/tasks/presentation/cubit/task_details_cubit.dart';
import '../../features/qr_login/presentation/cubit/qr_login_cubit.dart';
import '../../features/qr_login/presentation/cubit/qr_sessions_cubit.dart';
import '../../features/qr_login/presentation/screens/qr_login_screen.dart';
import '../../features/qr_login/presentation/screens/qr_sessions_screen.dart';

final appRouter = GoRouter(
  initialLocation: '/splash',
  refreshListenable: authSession,
  redirect: (context, state) {
    if (authSession.requiresLogin && state.matchedLocation != '/login') {
      return '/login';
    }
    return null;
  },
  routes: [
    GoRoute(
      path: '/call/protocol',
      builder: (context, state) => CallProtocolScreen(
        archiveRoom: state.extra is CallRoom ? state.extra as CallRoom : null,
      ),
    ),
    GoRoute(path: '/call', builder: (context, state) => const CallScreen()),
    GoRoute(
      path: '/messenger-storage',
      builder: (context, state) => BlocProvider(
        create: (_) => sl<ChatCubit>()..load(),
        child: const MessengerStorageScreen(),
      ),
    ),
    GoRoute(
      path: '/storage',
      redirect: (context, state) =>
          state.extra is StorageScope ? null : '/projects',
      builder: (context, state) =>
          StorageScreen(scope: state.extra! as StorageScope),
    ),
    GoRoute(
      path: '/storage-file',
      redirect: (context, state) =>
          state.extra is (StorageScope, StorageItem) ||
              state.extra is StorageFilePreview
          ? null
          : '/projects',
      builder: (context, state) {
        if (state.extra case final StorageFilePreview preview) {
          return StorageFileScreen(
            scope: preview.scope,
            item: preview.item,
            showActions: preview.showActions,
            storageCubit: preview.storageCubit,
          );
        }
        final args = state.extra! as (StorageScope, StorageItem);
        return StorageFileScreen(scope: args.$1, item: args.$2);
      },
    ),
    GoRoute(
      path: '/storage-summary',
      redirect: (context, state) =>
          state.extra is (StorageScope, StorageSummary) ? null : '/projects',
      builder: (context, state) {
        final args = state.extra! as (StorageScope, StorageSummary);
        return StorageSummaryScreen(scope: args.$1, summary: args.$2);
      },
    ),
    GoRoute(
      path: '/messenger-settings',
      builder: (context, state) => const MessengerSettingsScreen(),
    ),
    GoRoute(
      path: '/activity/:kind',
      builder: (context, state) => ActivityScreen(
        kind: ActivityKind.values.firstWhere(
          (e) => e.name == state.pathParameters['kind'],
          orElse: () => ActivityKind.notifications,
        ),
      ),
    ),
    GoRoute(
      path: '/activity/project/:projectId',
      redirect: (_, state) =>
          state.extra is ProjectModel ? null : '/activity/notifications',
      builder: (context, state) {
        final project = state.extra! as ProjectModel;
        final projectId = state.pathParameters['projectId']!;
        return MultiBlocProvider(
          providers: [
            BlocProvider<WorkspaceCubit>(
              create: (_) => sl<WorkspaceCubit>()..load(),
            ),
            BlocProvider<ProfileCubit>(
              create: (_) => sl<ProfileCubit>()..load(),
            ),
            BlocProvider<ProjectsCubit>(
              create: (_) =>
                  sl<ProjectsCubit>()..loadForWorkspace(project.workspaceId),
            ),
            BlocProvider<KanbanCubit>(
              create: (_) => sl<KanbanCubit>()..load(projectId),
            ),
          ],
          child: ProjectDetailsScreen(
            projectId: projectId,
            initialProject: project,
          ),
        );
      },
    ),
    GoRoute(
      path: '/projects/:id/participants',
      builder: (context, state) =>
          ProjectParticipantsScreen(id: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/projects/:id/epics',
      builder: (context, state) => ProjectEpicsScreen(
        projectId: state.pathParameters['id']!,
        boardCubit: state.extra is KanbanCubit
            ? state.extra! as KanbanCubit
            : null,
      ),
    ),
    GoRoute(
      path: '/manage/:kind/:id',
      builder: (context, state) {
        final kind = state.pathParameters['kind'] == 'projects'
            ? SpaceKind.project
            : SpaceKind.workspace;
        final screen = SpaceManagementScreen(
          kind: kind,
          id: state.pathParameters['id']!,
        );
        if (kind != SpaceKind.project) return screen;
        return MultiBlocProvider(
          providers: [
            BlocProvider<WorkspaceCubit>(
              create: (_) => sl<WorkspaceCubit>()..load(),
            ),
            BlocProvider<ProjectsCubit>(create: (_) => sl<ProjectsCubit>()),
          ],
          child: screen,
        );
      },
    ),
    GoRoute(
      path: '/archives/:kind',
      builder: (context, state) => ArchiveScreen(
        kind: state.pathParameters['kind'] == 'projects'
            ? SpaceKind.project
            : SpaceKind.workspace,
        workspaceId: state.uri.queryParameters['workspaceId'],
      ),
    ),
    GoRoute(path: '/splash', builder: (context, state) => const SplashScreen()),
    GoRoute(
      path: '/login',
      builder: (context, state) => BlocProvider<AuthCubit>(
        create: (_) => sl<AuthCubit>(),
        child: const LoginScreen(),
      ),
    ),
    GoRoute(
      path: '/assistant',
      builder: (context, state) => BlocProvider(
        create: (_) => sl<AssistantCubit>()
          ..currentProjectId = state.uri.queryParameters['projectId']
          ..currentProjectName = state.uri.queryParameters['projectName']
          ..initialize(),
        child: AssistantScreen(
          startVoice: state.uri.queryParameters['voice'] == 'true',
          startKeyboard: state.uri.queryParameters['keyboard'] == 'true',
          initialCommand: state.extra is String ? state.extra as String : null,
        ),
      ),
    ),
    GoRoute(
      path: '/profile',
      builder: (context, state) {
        final data = state.extra is ProfileNavigationData
            ? state.extra as ProfileNavigationData
            : null;
        if (data != null) return ProfileScreen(settings: data);
        return BlocProvider<WorkspaceCubit>(
          create: (_) => sl<WorkspaceCubit>()..load(),
          child: Builder(
            builder: (context) => ProfileScreen(
              settings: (
                workspace: context.read<WorkspaceCubit>(),
                voice: state.extra is VoiceSettingsController
                    ? state.extra as VoiceSettingsController
                    : null,
              ),
            ),
          ),
        );
      },
    ),
    GoRoute(
      path: '/qr-sessions',
      redirect: (context, state) =>
          state.extra is ({String name, String email}) ? null : '/profile',
      builder: (context, state) {
        final account = state.extra! as ({String name, String email});
        return BlocProvider<QrSessionsCubit>(
          create: (_) => sl<QrSessionsCubit>()..load(),
          child: QrSessionsScreen(
            accountName: account.name,
            email: account.email,
          ),
        );
      },
    ),
    GoRoute(
      path: '/qr-login',
      redirect: (context, state) =>
          state.extra is ({String name, String email}) ? null : '/profile',
      builder: (context, state) {
        final account = state.extra! as ({String name, String email});
        return BlocProvider<QrLoginCubit>(
          create: (_) => sl<QrLoginCubit>(),
          child: QrLoginScreen(accountName: account.name, email: account.email),
        );
      },
    ),
    GoRoute(
      path: '/tasks/new',
      builder: (context, state) => BlocProvider(
        create: (_) {
          final cubit = sl<TaskCreationCubit>();
          if (state.extra case final List<TaskCreationAttachment> files) {
            cubit.addInitialAttachments(files);
          }
          return cubit..initialize(
            workspaceId: state.uri.queryParameters['workspaceId'],
            projectId: state.uri.queryParameters['projectId'],
          );
        },
        child: const TaskCreationScreen(),
      ),
    ),
    GoRoute(
      path: '/projects/:projectId/task-archive',
      redirect: (_, state) => state.extra is ProjectModel ? null : '/projects',
      builder: (context, state) => BlocProvider(
        create: (_) => sl<ProfileCubit>()..load(),
        child: BlocBuilder<ProfileCubit, ProfileState>(
          builder: (_, profile) => TaskArchiveScreen(
            project: state.extra! as ProjectModel,
            canDelete:
                profile is ProfileLoaded &&
                ['ADMIN', 'SUPER_ADMIN'].contains(profile.profile.role),
          ),
        ),
      ),
    ),
    taskMoveRoute(),
    GoRoute(
      path: '/tasks/:taskId',
      builder: (context, state) {
        final taskId = state.pathParameters['taskId'] ?? '';
        final (task, board) = switch (state.extra) {
          (final ProjectTaskModel task, final KanbanCubit board) => (
            task,
            board,
          ),
          final ProjectTaskModel task => (task, null),
          _ => (null, null),
        };
        // Task details is a root route outside MainShell, so its shared
        // dashboard header needs its own workspace and profile providers.
        return MultiBlocProvider(
          providers: [
            BlocProvider<WorkspaceCubit>(
              create: (_) => sl<WorkspaceCubit>()..load(),
            ),
            BlocProvider<ProfileCubit>(
              create: (_) => sl<ProfileCubit>()..load(),
            ),
            BlocProvider<TaskDetailsCubit>(
              create: (_) =>
                  sl<TaskDetailsCubit>()..load(taskId, initialTask: task),
            ),
          ],
          child: BlocListener<TaskDetailsCubit, TaskDetailsState>(
            listenWhen: (previous, current) =>
                current.status == TaskDetailsStatus.success &&
                current.currentUser != null &&
                (previous.status != current.status ||
                    previous.currentUser?.id != current.currentUser?.id),
            listener: (_, details) async {
              try {
                await sl<ActivityRepository>().markTaskCommentsRead(
                  details.currentUser!.id,
                  taskId,
                  details.detail.comments.map((comment) => comment.id),
                );
              } catch (_) {}
            },
            child: TaskDetailsScreen(
              taskId: taskId,
              task: task,
              board: board,
              focusDiscussion: state.uri.queryParameters['reply'] == '1',
            ),
          ),
        );
      },
    ),
    GoRoute(
      path: '/inbox/quick-add',
      builder: (context, state) => BlocProvider<InboxCubit>(
        create: (_) => sl<InboxCubit>(),
        child: const InboxQuickAddScreen(),
      ),
    ),
    GoRoute(
      path: '/inbox/:taskId',
      builder: (context, state) => MultiBlocProvider(
        providers: [
          BlocProvider<WorkspaceCubit>(
            create: (_) => sl<WorkspaceCubit>()..load(),
          ),
          BlocProvider<ProfileCubit>(create: (_) => sl<ProfileCubit>()..load()),
          BlocProvider<ProjectsCubit>(
            create: (_) {
              final cubit = sl<ProjectsCubit>();
              sl<WorkspaceSelectionStorage>().read().then((id) {
                if (!cubit.isClosed && id != null) cubit.loadForWorkspace(id);
              });
              return cubit;
            },
          ),
          BlocProvider<InboxCubit>(create: (_) => sl<InboxCubit>()..load()),
        ],
        child: InboxTaskDetailsScreen(
          taskId: state.pathParameters['taskId']!,
          initialTask: state.extra is InboxTaskModel
              ? state.extra as InboxTaskModel
              : null,
        ),
      ),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        final branchCount = navigationShell.route.branches.length;
        final safeIndex = navigationShell.currentIndex.clamp(
          0,
          branchCount - 1,
        );

        return MainShell(
          currentIndex: safeIndex,
          onTap: (index) {
            if (index < 0 || index >= branchCount) return;
            navigationShell.goBranch(
              index,
              initialLocation: index == navigationShell.currentIndex,
            );
          },
          child: navigationShell,
        );
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/dashboard',
              builder: (context, state) => const DashboardScreen(),
              routes: [
                GoRoute(
                  path: 'search',
                  builder: (context, state) => BlocProvider(
                    create: (context) {
                      final workspace = context.read<WorkspaceCubit>().state;
                      return SearchCubit(
                        sl<SearchRepository>(),
                        workspace is WorkspaceLoaded
                            ? workspace.selected?.id ?? ''
                            : '',
                      );
                    },
                    child: const SearchScreen(),
                  ),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/projects',
              builder: (context, state) => const ProjectsScreen(),
              routes: <RouteBase>[
                GoRoute(
                  path: ':projectId',
                  builder: (context, state) {
                    final projectId = state.pathParameters['projectId'] ?? '';
                    return BlocProvider<KanbanCubit>(
                      key: ValueKey(projectId),
                      create: (_) => sl<KanbanCubit>()..load(projectId),
                      child: ProjectDetailsScreen(
                        projectId: projectId,
                        initialProject: state.extra is ProjectModel
                            ? state.extra! as ProjectModel
                            : null,
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/messenger',
              builder: (context, state) => BlocProvider<ChatCubit>(
                create: (_) => sl<ChatCubit>()..load(),
                child: const ChatScreen(),
              ),
              routes: <RouteBase>[
                GoRoute(
                  path: ':conversationId',
                  builder: (context, state) {
                    final fallbackId =
                        state.pathParameters['conversationId'] ?? '';
                    final conversation = state.extra is ChatConversationModel
                        ? state.extra! as ChatConversationModel
                        : ChatConversationModel(
                            id: fallbackId,
                            threadId: fallbackId,
                            title: 'Переписка',
                            isChannel: false,
                          );
                    final workspaceId =
                        state.uri.queryParameters['workspaceId'] ??
                        conversation.workspaceId;
                    Widget conversationPage(ChatRepository repository) =>
                        BlocProvider<ConversationCubit>(
                          create: (_) => ConversationCubit(
                            repository,
                            conversation,
                            resolveChannel:
                                state.extra is! ChatConversationModel &&
                                !fallbackId.startsWith('dm:'),
                          )..load(),
                          child: ConversationScreen(
                            conversation: conversation,
                            initialMessageId:
                                state.uri.queryParameters['messageId'],
                            focusComposer:
                                state.uri.queryParameters['reply'] == '1',
                          ),
                        );
                    if (workspaceId == null || workspaceId.isEmpty) {
                      return conversationPage(sl<ChatRepository>());
                    }
                    return RepositoryProvider<ChatRepositoryImpl>(
                      create: (_) =>
                          sl<ChatRepositoryImpl>(param1: workspaceId),
                      dispose: (repository) => repository.dispose(),
                      child: Builder(
                        builder: (context) => conversationPage(
                          context.read<ChatRepositoryImpl>(),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/inbox',
              builder: (context, state) => BlocProvider<InboxCubit>(
                create: (_) => sl<InboxCubit>()..load(),
                child: InboxScreen(
                  composeRequest: state.uri.queryParameters['compose'],
                ),
              ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/planner',
              builder: (context, state) => BlocProvider(
                create: (_) => sl<PlannerCubit>(),
                child: const PlannerScreen(),
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);
