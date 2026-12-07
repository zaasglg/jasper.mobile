import 'package:jospar/core/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:jospar/features/chat/data/models/chat_message_preview_model.dart';
import 'package:jospar/features/dashboard/presentation/widgets/dashboard_app_bar.dart';
import 'package:jospar/features/profile/presentation/cubit/profile_cubit.dart';
import 'package:jospar/features/profile/presentation/cubit/profile_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('renders Telegram-style folders and filters conversations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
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
    );
    await tester.pumpAndSettle();

    expect(find.byType(DashboardAppBar), findsOneWidget);
    expect(find.byKey(const Key('dashboard-ai-icon')), findsOneWidget);
    expect(find.text('Цифровизация'), findsWidgets);
    final channelWorkspace = find.byKey(const ValueKey('channel-workspace-1'));
    final workspace =
        tester.element(find.byType(ChatScreen)).read<WorkspaceCubit>()
            as _Workspace;
    workspace.selectOnlyFirst();
    await tester.pumpAndSettle();
    expect(channelWorkspace, findsNothing);
    workspace.selectBoth();
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(channelWorkspace).data, 'Цифровизация');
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
    expect(find.text('общий'), findsNothing);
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
    expect(find.text('общий'), findsOneWidget);
    expect(find.text('Дизайн продукта'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('channel-expand-1')));
    await tester.pumpAndSettle();
    expect(find.text('Дизайн продукта'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('channel-workspace-design')),
      findsOneWidget,
    );
    final chatContext = tester.element(find.byType(ChatScreen));
    await chatContext.read<ChatCubit>().load(silent: true);
    await tester.pumpAndSettle();
    expect(find.text('Дизайн продукта'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('channel-expand-1')));
    await tester.pumpAndSettle();
    expect(find.text('Дизайн продукта'), findsNothing);
    expect(find.text('Анна: План на сегодня согласован'), findsOneWidget);
    final salesWorkspace = tester.widget<Text>(
      find.byKey(const ValueKey('channel-workspace-sales')),
    );
    expect(salesWorkspace.data, 'Отдел проектирования и разработки продуктов');
    expect(salesWorkspace.overflow, TextOverflow.ellipsis);
    expect(find.byKey(const Key('messenger-section-channels')), findsOneWidget);
    await tester.tap(find.byKey(const Key('messenger-section-channels')));
    await tester.pumpAndSettle();
    expect(find.text('общий'), findsNothing);
    expect(find.text('Личные сообщения'), findsOneWidget);
    await tester.tap(find.byKey(const Key('messenger-section-channels')));
    await tester.pumpAndSettle();
    expect(find.text('общий'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('messenger-folder-all')));
    await tester.tap(find.byKey(const Key('messenger-folder-all')));
    await tester.pumpAndSettle();
    expect(find.text('Анна Садыкова'), findsOneWidget);
    expect(find.byKey(const Key('forwarded-preview-anna')), findsOneWidget);
    expect(find.text('Вы: translation'), findsOneWidget);
    expect(find.text('Вы: ↪ translation'), findsNothing);
    expect(find.byKey(const Key('messenger-tools')), findsNothing);
    expect(find.byTooltip('Действия мессенджера'), findsNothing);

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
  @override
  Future<ChatConversationModel> createChannel({
    required String name,
    String? parentId,
  }) async => ChatConversationModel(
    id: 'created',
    threadId: 'created',
    title: name,
    isChannel: true,
    parentId: parentId,
  );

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
      workspaceId: 'w',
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
