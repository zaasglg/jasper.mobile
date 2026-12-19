import 'package:jospar/core/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:jospar/features/chat/data/models/chat_message_preview_model.dart';
import 'package:jospar/features/dashboard/presentation/widgets/dashboard_app_bar.dart';
import 'package:jospar/features/profile/presentation/cubit/profile_cubit.dart';
import 'package:jospar/features/profile/presentation/cubit/profile_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jospar/features/chat/data/models/chat_conversation_model.dart';
import 'package:jospar/features/chat/data/models/chat_message_model.dart';
import 'package:jospar/features/chat/domain/repositories/chat_repository.dart';
import 'package:jospar/features/chat/presentation/cubit/chat_cubit.dart';
import 'package:jospar/features/chat/presentation/screens/chat_screen.dart';
import 'package:jospar/features/workspaces/domain/entities/workspace_model.dart';
import 'package:jospar/features/workspaces/presentation/cubit/workspace_cubit.dart';
import 'package:jospar/features/workspaces/presentation/cubit/workspace_state.dart';

void main() {
  testWidgets('dashboard header icons follow the dark palette', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MultiBlocProvider(
          providers: [
            BlocProvider<WorkspaceCubit>(create: (_) => _Workspace()),
            BlocProvider<ProfileCubit>(create: (_) => _Profile()),
          ],
          child: const Scaffold(appBar: DashboardAppBar()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final icon in [LucideIcons.search, LucideIcons.bell]) {
      final widget = tester.widget<Icon>(find.byIcon(icon));
      expect(widget.color, const AppPalette(true).ink);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'channel creation uses the chosen workspace and clears a foreign parent',
    (tester) async {
      final unscoped = _FakeChatRepository();
      final scoped = _FakeChatRepository();
      final opened = <String>[];
      final cubit = ChatCubit(
        unscoped,
        openWorkspaceChat: (id) {
          opened.add(id);
          return (scoped, () async {});
        },
      );
      final workspace = _Workspace();
      addTearDown(cubit.close);
      addTearDown(workspace.close);
      await cubit.load();
      await tester.pumpWidget(
        MaterialApp(
          home: MultiBlocProvider(
            providers: [
              BlocProvider<ChatCubit>.value(value: cubit),
              BlocProvider<WorkspaceCubit>.value(value: workspace),
              BlocProvider<ProfileCubit>(create: (_) => _Profile()),
            ],
            child: const ChatScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Добавить канал'));
      await tester.pumpAndSettle();
      final workspaceField = find.byKey(const Key('channel-workspace-field'));
      final submit = find.byKey(const Key('create-channel-button'));
      await tester.enterText(
        find.byKey(const Key('channel-name-field')),
        'Новости',
      );
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);

      await tester.tap(workspaceField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Цифровизация').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('channel-parent-w')));
      await tester.pumpAndSettle();
      expect(find.text('# Команда продаж'), findsNothing);
      expect(find.text('# Дизайн продукта'), findsNothing);
      await tester.tap(find.text('# общий').last);
      await tester.pumpAndSettle();

      await tester.tap(workspaceField);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Отдел проектирования и разработки продуктов').last,
      );
      await tester.pumpAndSettle();
      final parent = find.byKey(const ValueKey('channel-parent-w2'));
      expect(
        find.descendant(of: parent, matching: find.text('Без вложенности')),
        findsOneWidget,
      );
      final createdState = cubit.stream.firstWhere(
        (state) =>
            state is ChatLoaded &&
            state.conversations.any((item) => item.id == 'created'),
      );
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(opened, ['w2']);
      expect(unscoped.created, isEmpty);
      expect(scoped.created, [('Новости', null)]);
      final created = (await createdState as ChatLoaded).conversations
          .singleWhere((item) => item.id == 'created');
      expect(created.workspaceId, 'w2');
      expect(find.byKey(const Key('channel-workspace-field')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders Telegram-style folders and filters conversations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    ChatConversationModel? opened;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => MultiBlocProvider(
            providers: [
              BlocProvider<ChatCubit>(
                create: (_) => ChatCubit(_FakeChatRepository())..load(),
              ),
              BlocProvider<WorkspaceCubit>(create: (_) => _Workspace()),
              BlocProvider<ProfileCubit>(create: (_) => _Profile()),
            ],
            child: const ChatScreen(),
          ),
        ),
        GoRoute(
          path: '/messenger/:id',
          builder: (_, state) {
            opened = state.extra as ChatConversationModel;
            return const Scaffold(body: Text('Открытая переписка'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.byType(DashboardAppBar), findsOneWidget);
    expect(find.byKey(const Key('dashboard-ai-icon')), findsOneWidget);
    expect(find.text('Цифровизация'), findsWidgets);
    final channelWorkspace = find.byKey(
      const ValueKey('messenger-workspace-w'),
    );
    final workspace =
        tester.element(find.byType(ChatScreen)).read<WorkspaceCubit>()
            as _Workspace;
    workspace.selectOnlyFirst();
    await tester.pumpAndSettle();
    expect(channelWorkspace, findsNothing);
    expect(find.text('общий'), findsOneWidget);
    expect(find.text('Команда продаж'), findsNothing);
    workspace.selectBoth();
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: channelWorkspace,
        matching: find.text('Цифровизация'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('channel-workspace-1')), findsNothing);
    final salesHeader = find.byKey(const ValueKey('messenger-workspace-w2'));
    expect(
      tester.getTopLeft(channelWorkspace).dy,
      lessThan(tester.getTopLeft(find.text('#общий')).dy),
    );
    expect(
      tester.getTopLeft(find.text('#общий')).dy,
      lessThan(tester.getTopLeft(salesHeader).dy),
    );
    expect(
      tester.getTopLeft(salesHeader).dy,
      lessThan(tester.getTopLeft(find.text('#Команда продаж')).dy),
    );
    expect(find.text('JOSPAR.ME'), findsNothing);
    expect(find.byKey(const Key('messenger-search')), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byKey(const Key('messenger-folder-calls')), findsOneWidget);
    expect(find.text('Новый коллега'), findsNothing);
    final allTab = find.byKey(const Key('messenger-folder-all'));
    final participantsTab = find.byKey(
      const Key('messenger-folder-participants'),
    );
    expect(find.byKey(const Key('messenger-folder-channels')), findsNothing);
    expect(find.byKey(const Key('messenger-folder-people')), findsNothing);
    expect(
      tester.getTopLeft(participantsTab).dx,
      greaterThan(tester.getTopLeft(allTab).dx),
    );
    await tester.tap(participantsTab);
    await tester.pumpAndSettle();
    expect(find.text('Новый коллега'), findsOneWidget);
    expect(find.text('Анна Садыкова'), findsOneWidget);
    expect(find.text('#общий'), findsNothing);
    expect(find.text('Добавить канал'), findsNothing);
    final pages = find.byKey(const Key('messenger-pages'));
    await tester.drag(pages, const Offset(-240, 0));
    await tester.pumpAndSettle();
    final callsTab = find.byKey(const Key('messenger-folder-calls'));
    expect(
      tester
          .widget<Semantics>(
            find
                .ancestor(
                  of: callsTab,
                  matching: find.byWidgetPredicate(
                    (widget) =>
                        widget is Semantics &&
                        widget.properties.selected == true,
                  ),
                )
                .first,
          )
          .properties
          .selected,
      isTrue,
    );
    await tester.drag(pages, const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(find.text('Новый коллега'), findsOneWidget);
    await tester.drag(pages, const Offset(240, 0));
    await tester.pumpAndSettle();

    expect(find.text('Каналы'), findsOneWidget);
    expect(find.text('#общий'), findsOneWidget);
    expect(find.text('#Дизайн продукта'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('channel-expand-1')));
    await tester.pumpAndSettle();
    expect(find.text('#Дизайн продукта'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('#Дизайн продукта')).dy,
      lessThan(tester.getTopLeft(salesHeader).dy),
    );
    await tester.tap(channelWorkspace);
    await tester.pumpAndSettle();
    expect(find.text('#общий'), findsNothing);
    expect(find.text('#Дизайн продукта'), findsNothing);
    expect(find.text('#Команда продаж'), findsOneWidget);

    await tester.tap(salesHeader);
    await tester.pumpAndSettle();
    expect(find.text('#Команда продаж'), findsNothing);
    await tester.tap(channelWorkspace);
    await tester.pumpAndSettle();
    expect(find.text('#Дизайн продукта'), findsOneWidget);
    expect(find.text('#Команда продаж'), findsNothing);
    await tester.ensureVisible(salesHeader);
    await tester.tap(salesHeader);
    await tester.pumpAndSettle();
    expect(find.text('#Команда продаж'), findsOneWidget);

    final chatContext = tester.element(find.byType(ChatScreen));
    await chatContext.read<ChatCubit>().load(silent: true);
    await tester.pumpAndSettle();
    expect(find.text('#Дизайн продукта'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('channel-expand-1')));
    await tester.pumpAndSettle();
    expect(find.text('#Дизайн продукта'), findsNothing);
    expect(find.text('Анна: План на сегодня согласован'), findsOneWidget);
    final salesWorkspace = tester.widget<Text>(
      find.descendant(
        of: salesHeader,
        matching: find.text('Отдел проектирования и разработки продуктов'),
      ),
    );
    expect(salesWorkspace.data, 'Отдел проектирования и разработки продуктов');
    expect(salesWorkspace.overflow, TextOverflow.ellipsis);
    final list = find.byKey(const Key('messenger-list'));
    final scrollable = find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first;
    tester.state<ScrollableState>(scrollable).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('messenger-section-channels')), findsOneWidget);
    await tester.tap(find.byKey(const Key('messenger-section-channels')));
    await tester.pumpAndSettle();
    expect(find.text('#общий'), findsNothing);
    expect(find.text('Личные сообщения'), findsOneWidget);
    await tester.tap(find.byKey(const Key('messenger-section-channels')));
    await tester.pumpAndSettle();
    expect(find.text('#общий'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('messenger-folder-all')));
    await tester.tap(find.byKey(const Key('messenger-folder-all')));
    await tester.pumpAndSettle();
    expect(find.text('Анна Садыкова'), findsOneWidget);
    expect(find.byKey(const Key('forwarded-preview-anna')), findsOneWidget);
    expect(find.text('Вы: translation'), findsOneWidget);
    expect(find.text('Вы: ↪ translation'), findsNothing);
    expect(find.byKey(const Key('messenger-tools')), findsNothing);
    expect(find.byTooltip('Действия мессенджера'), findsNothing);

    final sales = find.text('#Команда продаж');
    await tester.ensureVisible(sales);
    await tester.tap(sales);
    await tester.pumpAndSettle();
    expect(find.text('Открытая переписка'), findsOneWidget);
    expect(opened?.id, 'sales');
    expect(opened?.workspaceId, 'w2');

    router.pop();
    await tester.pumpAndSettle();
    final expand = find.byKey(const ValueKey('channel-expand-1'));
    await tester.ensureVisible(expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    final subchannel = find.text('#Дизайн продукта');
    await tester.ensureVisible(subchannel);
    await tester.tap(subchannel);
    await tester.pumpAndSettle();
    expect(opened?.id, 'design');
    expect(opened?.workspaceId, 'w');

    expect(tester.takeException(), isNull);
  });
}

class _Workspace extends Cubit<WorkspaceState> implements WorkspaceCubit {
  _Workspace()
    : super(
        const WorkspaceLoaded(
          workspaces: [
            WorkspaceModel(id: 'w', name: 'Цифровизация'),
            WorkspaceModel(
              id: 'w2',
              name: 'Отдел проектирования и разработки продуктов',
            ),
          ],
          selectedIds: {'w', 'w2'},
          selected: WorkspaceModel(id: 'w', name: 'Цифровизация'),
        ),
      );

  void selectOnlyFirst() =>
      emit((state as WorkspaceLoaded).copyWith(selectedIds: {'w'}));

  void selectBoth() =>
      emit((state as WorkspaceLoaded).copyWith(selectedIds: {'w', 'w2'}));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeChatRepository implements ChatRepository {
  final created = <(String, String?)>[];
  @override
  Future<ChatConversationModel> createChannel({
    required String name,
    String? parentId,
  }) async {
    created.add((name, parentId));
    return ChatConversationModel(
      id: 'created',
      threadId: 'created',
      title: name,
      isChannel: true,
      parentId: parentId,
    );
  }

  @override
  Future<List<ChatConversationModel>> getConversations() async => const [
    ChatConversationModel(
      id: '1',
      threadId: '1',
      title: 'общий',
      workspaceId: 'w',
      isChannel: true,
    ),
    ChatConversationModel(
      id: 'design',
      threadId: 'design',
      title: 'Дизайн продукта',
      isChannel: true,
      parentId: '1',
    ),
    ChatConversationModel(
      id: 'sales',
      threadId: 'sales',
      title: 'Команда продаж',
      workspaceId: 'w2',
      isChannel: true,
      lastMessage: ChatMessagePreviewModel(
        text: 'План на сегодня согласован',
        authorName: 'Анна',
      ),
      unreadCount: 7,
    ),
    ChatConversationModel(
      id: 'new',
      threadId: 'dm:new',
      title: 'Новый коллега',
      isChannel: false,
    ),
    ChatConversationModel(
      id: 'anna',
      threadId: 'anna',
      title: 'Анна Садыкова',
      isChannel: false,
      hasThread: true,
      isOnline: true,
      unreadCount: 2,
      lastMessage: ChatMessagePreviewModel(text: '↪ translation', isOwn: true),
    ),
  ];

  @override
  Future<List<ChatMessageModel>> getMessages(String threadId) async => const [];

  @override
  Future<ChatMessageModel> sendMessage({
    required ChatConversationModel conversation,
    required String text,
    ChatMessageKind kind = ChatMessageKind.text,
    String? transcript,
    String? mention,
    int? duration,
  }) => throw UnimplementedError();
}

class _Profile extends Cubit<ProfileState> implements ProfileCubit {
  _Profile() : super(const ProfileInitial());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
