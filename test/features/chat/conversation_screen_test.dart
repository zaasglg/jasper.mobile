import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:jospar/core/storage/workspace_selection_storage.dart';
import 'package:jospar/features/storage/domain/entities/storage_enums.dart';
import 'package:jospar/features/storage/domain/entities/storage_scope.dart';
import 'package:jospar/core/di/service_locator.dart';
import 'package:jospar/features/profile/domain/repositories/profile_repository.dart';
import 'package:jospar/features/profile/domain/entities/user_profile.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/calls/presentation/call_cubit.dart';
import 'package:jospar/features/chat/data/models/chat_conversation_model.dart';
import 'package:jospar/features/chat/data/models/chat_message_model.dart';
import 'package:jospar/features/chat/domain/repositories/chat_repository.dart';
import 'package:jospar/features/chat/presentation/cubit/conversation_cubit.dart';
import 'package:jospar/features/chat/presentation/screens/conversation_screen.dart';
import 'package:jospar/features/chat/presentation/widgets/conversation_menu.dart';
import 'package:jospar/features/chat/presentation/widgets/video_note_capture.dart';
import 'package:jospar/core/widgets/user_avatar.dart';

void main() {
  testWidgets('chat camera opens quick recording with one tap', (tester) async {
    const chat = ChatConversationModel(
      id: 'peer',
      threadId: 'dm:me:peer',
      title: 'Собеседник',
      isChannel: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) =>
              ConversationCubit(_BlockChatRepository(), chat)..load(),
          child: const ConversationScreen(conversation: chat),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final camera = find.byKey(const Key('conversation-video-note'));
    final input = find.byKey(const Key('conversation-composer'));
    final capture = find.byType(VideoNoteCapture);
    await tester.enterText(input, 'Черновик');
    await tester.pump();
    expect(camera, findsNothing);
    expect(find.byKey(const Key('conversation-send')), findsOneWidget);
    await tester.enterText(input, '');
    await tester.pump();
    expect(find.byKey(const Key('voice-record')), findsOneWidget);

    await tester.tap(camera);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final recorder = tester.widget<VideoNoteCapture>(capture);
    expect(recorder.quickTap, isTrue);
    expect(recorder.sendOnStop, isTrue);
    expect(recorder.glassBackground, isTrue);
    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(dialog.backgroundColor, Colors.transparent);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(capture, findsNothing);
    expect(camera, findsOneWidget);
  });

  for (final (offset, action) in [
    (Offset.zero, VideoNoteHoldAction.release),
    (const Offset(-80, 0), VideoNoteHoldAction.cancel),
    (const Offset(0, -80), VideoNoteHoldAction.lock),
  ]) {
    testWidgets('chat camera hold forwards $action', (tester) async {
      const chat = ChatConversationModel(
        id: 'peer',
        threadId: 'dm:me:peer',
        title: 'Собеседник',
        isChannel: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider(
            create: (_) =>
                ConversationCubit(_BlockChatRepository(), chat)..load(),
            child: const ConversationScreen(conversation: chat),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('conversation-video-note'))),
      );
      await tester.pump(const Duration(milliseconds: 550));
      final capture = find.byType(VideoNoteCapture);
      expect(capture, findsOneWidget);
      final recorder = tester.widget<VideoNoteCapture>(capture);
      expect(recorder.sendOnStop, isTrue);
      final hold = recorder.holdAction!;
      expect(hold.value, VideoNoteHoldAction.holding);
      await gesture.moveBy(offset);
      await gesture.up();
      expect(hold.value, action);
      await tester.pump();
      if (action == VideoNoteHoldAction.lock) {
        expect(capture, findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
      }
      expect(capture, findsNothing);
    });
  }

  testWidgets('chat list row can block and unblock a direct contact', (
    tester,
  ) async {
    final repository = _BlockChatRepository();
    const chat = ChatConversationModel(
      id: 'peer',
      threadId: 'dm:me:peer',
      title: 'Собеседник',
      isChannel: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConversationMenuButton(
            conversation: chat,
            repository: repository,
            chats: const [chat],
            onOpen: () {},
            onChanged: () async {},
          ),
        ),
      ),
    );
    final menu = find.byTooltip('Действия: Собеседник');
    final block = find.text('Заблокировать контакт');
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(block);
    await tester.pumpAndSettle();
    expect(find.text('Заблокировать контакт?'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect((await repository.contactBlock('peer')).blockedByMe, isFalse);

    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(block);
    await tester.pumpAndSettle();
    await tester.tap(block);
    await tester.pumpAndSettle();
    expect((await repository.contactBlock('peer')).blockedByMe, isTrue);

    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Разблокировать контакт'));
    await tester.pumpAndSettle();
    expect((await repository.contactBlock('peer')).blockedByMe, isFalse);
  });

  testWidgets(
    'direct chat call buttons have matching tap targets and centers',
    (tester) async {
      tester.view.physicalSize = const Size(390, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      sl.registerSingleton<CallCubit>(_HeaderCallCubit());
      addTearDown(() => sl.unregister<CallCubit>());

      const chat = ChatConversationModel(
        id: 'peer',
        threadId: 'dm:me:peer',
        title: 'Собеседник',
        isChannel: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider(
            create: (_) =>
                ConversationCubit(_BlockChatRepository(), chat)..load(),
            child: const ConversationScreen(conversation: chat),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final audio = find.ancestor(
        of: find.byTooltip('Аудиозвонок'),
        matching: find.byType(IconButton),
      );
      final video = find.ancestor(
        of: find.byTooltip('Видеозвонок'),
        matching: find.byType(IconButton),
      );
      expect(tester.getSize(audio), tester.getSize(video));
      expect(tester.getSize(audio).width, greaterThanOrEqualTo(48));
      expect(tester.getCenter(audio).dy, tester.getCenter(video).dy);

      final audioIcon = find.descendant(of: audio, matching: find.byType(Icon));
      final videoIcon = find.descendant(of: video, matching: find.byType(Icon));
      expect(tester.getCenter(audioIcon).dy, tester.getCenter(videoIcon).dy);
      expect(
        tester.getSize(videoIcon).height,
        greaterThan(tester.getSize(audioIcon).height),
      );
    },
  );

  testWidgets('chat header opens contact details from the name and avatar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    sl.registerSingleton<CallCubit>(_HeaderCallCubit());
    addTearDown(() => sl.unregister<CallCubit>());

    const chat = ChatConversationModel(
      id: 'peer',
      threadId: 'dm:me:peer',
      title: 'Александра Константинова',
      isChannel: false,
      username: 'alex',
      email: 'alex@example.test',
      isOnline: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: BlocProvider(
          create: (_) =>
              ConversationCubit(_BlockChatRepository(), chat)..load(),
          child: const ConversationScreen(conversation: chat),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<AppBar>(find.byType(AppBar))
          .systemOverlayStyle
          ?.statusBarIconBrightness,
      Brightness.dark,
    );
    final header = find.byKey(const Key('conversation-contact-info'));
    final avatar = find.descendant(
      of: header,
      matching: find.byType(UserAvatar),
    );
    final name = find.descendant(of: header, matching: find.text(chat.title));
    for (final target in [name, avatar]) {
      await tester.tap(target);
      await tester.pumpAndSettle();
      final page = find.byKey(const Key('contact-info-page'));
      expect(page, findsOneWidget);
      expect(tester.getSize(page), const Size(320, 700));
      expect(find.byType(BottomSheet), findsNothing);
      final calls = find.byKey(const Key('contact-info-call-actions'));
      final menu = find.byKey(const Key('contact-info-menu'));
      expect(
        find.descendant(of: calls, matching: find.byType(IconButton)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: page, matching: find.text(chat.title)),
        findsOneWidget,
      );
      expect(find.text('@alex'), findsOneWidget);
      expect(find.text('alex@example.test'), findsOneWidget);
      expect(
        find.descendant(of: page, matching: find.text('в сети')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        menu,
        150,
        scrollable: find
            .descendant(of: page, matching: find.byType(Scrollable))
            .first,
      );
      expect(
        find.descendant(
          of: menu,
          matching: find.byKey(const Key('contact-info-storage')),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('mention-open-chat')), findsNothing);
      await tester.tap(find.byKey(const Key('contact-info-back')));
      await tester.pumpAndSettle();
      expect(page, findsNothing);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('contact page opens storage for the current conversation', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({
      'selected_workspace_id': 'workspace',
    });
    sl.registerSingleton<WorkspaceSelectionStorage>(
      const WorkspaceSelectionStorage(FlutterSecureStorage()),
    );
    addTearDown(() => sl.unregister<WorkspaceSelectionStorage>());
    const chat = ChatConversationModel(
      id: 'peer',
      threadId: 'dm:me:peer',
      title: 'Собеседник',
      isChannel: false,
    );
    StorageScope? scope;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => BlocProvider(
            create: (_) =>
                ConversationCubit(_BlockChatRepository(), chat)..load(),
            child: const ConversationScreen(conversation: chat),
          ),
        ),
        GoRoute(
          path: '/storage',
          builder: (_, state) {
            scope = state.extra! as StorageScope;
            return const Scaffold(body: Text('Кладовка переписки'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('conversation-contact-info')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-info-storage')));
    await tester.pumpAndSettle();

    expect(find.text('Кладовка переписки'), findsOneWidget);
    expect(find.byKey(const Key('contact-info-page')), findsNothing);
    expect(scope?.source, StorageSource.chat);
    expect(scope?.id, chat.threadId);
    expect(scope?.workspaceId, 'workspace');

    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('conversation-contact-info')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Поиск в переписке'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contact-info-page')), findsNothing);
    expect(find.byKey(const Key('conversation-search')), findsOneWidget);
  });

  testWidgets(
    'direct contact block in the more menu uses confirmation and restores the composer',
    (tester) async {
      const chat = ChatConversationModel(
        id: 'peer',
        threadId: 'dm:me:peer',
        title: 'Собеседник',
        isChannel: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider(
            create: (_) =>
                ConversationCubit(_BlockChatRepository(), chat)..load(),
            child: const ConversationScreen(conversation: chat),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Заблокировать контакт'), findsNothing);
      await tester.tap(find.byKey(const Key('conversation-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Заблокировать контакт'));
      await tester.pumpAndSettle();
      expect(find.text('Заблокировать контакт?'), findsOneWidget);
      await tester.tap(find.text('Заблокировать контакт'));
      await tester.pumpAndSettle();
      expect(find.text('Отправка сообщений недоступна'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('Разблокировать контакт'), findsNothing);
      await tester.tap(find.byKey(const Key('conversation-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Разблокировать контакт'));
      await tester.pumpAndSettle();
      expect(find.text('Отправка сообщений недоступна'), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    },
  );

  testWidgets(
    'compact bubbles group authors and search filters the conversation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      sl.registerSingleton<ProfileRepository>(_ProfileRepository());
      addTearDown(() => sl.unregister<ProfileRepository>());
      const chat = ChatConversationModel(
        id: 'channel',
        threadId: 'channel',
        title: 'Команда',
        isChannel: true,
      );
      final repository = _FakeChatRepository(
        messages: [
          ChatMessageModel(
            id: 'short',
            threadId: 'channel',
            authorId: 'me',
            authorName: 'Ердаулет',
            text: 'Да',
            createdAt: DateTime(2026, 10, 17, 12, 3),
          ),
          ChatMessageModel(
            id: 'long',
            threadId: 'channel',
            authorId: 'me',
            authorName: 'Ердаулет',
            text:
                'Сегодня проверим новую сборку приложения и отправку вложений',
            createdAt: DateTime(2026, 10, 17, 12, 2),
          ),
          ChatMessageModel(
            id: 'incoming2',
            threadId: 'channel',
            authorId: 'other',
            authorName: 'Алина',
            text: 'Хорошо',
            createdAt: DateTime(2026, 10, 17, 12, 1),
          ),
          ChatMessageModel(
            id: 'incoming1',
            threadId: 'channel',
            authorId: 'other',
            authorName: 'Алина',
            text: 'Привет',
            createdAt: DateTime(2026, 10, 17, 12),
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider(
            create: (_) => ConversationCubit(repository, chat)..load(),
            child: const ConversationScreen(conversation: chat),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final short = find.byKey(const Key('message-bubble-short'));
      final long = find.byKey(const Key('message-bubble-long'));
      expect(tester.getSize(short).width, lessThan(150));
      expect(
        tester.getSize(long).width,
        greaterThan(tester.getSize(short).width),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('message-row-short')),
          matching: find.byType(UserAvatar),
        ),
        findsNothing,
      );
      expect(find.text('Алина'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('message-row-incoming1')),
          matching: find.byType(UserAvatar),
        ),
        findsNothing,
      );
      expect(find.byType(ConversationSections), findsNothing);
      await tester.tap(find.byKey(const Key('conversation-more')));
      await tester.pumpAndSettle();
      expect(find.text('Кладовка'), findsOneWidget);
      Navigator.of(tester.element(find.text('Кладовка'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('conversation-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Поиск в переписке'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('conversation-search')),
        'СБОРКУ',
      );
      await tester.pumpAndSettle();
      expect(long, findsOneWidget);
      expect(short, findsNothing);
      await tester.tap(find.byTooltip('Закрыть поиск'));
      await tester.pumpAndSettle();
      expect(short, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders a shared task link as a board card inside the chat', (
    tester,
  ) async {
    const chat = ChatConversationModel(
      id: 'general',
      threadId: 'general',
      title: 'Общий',
      isChannel: true,
    );
    final repository = _FakeChatRepository(
      messages: [
        ChatMessageModel(
          id: 'task-message',
          threadId: 'general',
          authorId: 'user',
          authorName: 'Автор',
          text:
              '[ПР-96: Batyrkhan exam](https://jospar.me/tasks?view=kanban&taskId=task&project=project)',
          createdAt: DateTime(2026, 10, 5),
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => ConversationCubit(repository, chat)..load(),
          child: const ConversationScreen(conversation: chat),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('shared-task-task')), findsOneWidget);
    expect(find.text('ПР-96'), findsOneWidget);
    expect(find.text('Batyrkhan exam'), findsOneWidget);
    expect(find.textContaining('https://jospar.me/tasks'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('own messages align right and mentions open a user card', (
    tester,
  ) async {
    const conversation = ChatConversationModel(
      id: 'channel',
      threadId: 'channel',
      title: 'Общий',
      isChannel: true,
    );
    final repository = _FakeChatRepository(
      messages: [
        ChatMessageModel(
          id: 'other',
          threadId: 'channel',
          authorId: 'other',
          authorName: 'Данияр',
          text: 'Привет',
          createdAt: DateTime(2026, 10, 5, 12),
        ),
        ChatMessageModel(
          id: 'mine',
          threadId: 'channel',
          authorId: 'me',
          authorName: 'Ердаулет',
          text: '<p>@[Данияр] проверка связи</p>',
          createdAt: DateTime(2026, 10, 5, 13),
        ),
      ],
      people: const [
        ChatConversationModel(
          id: 'other',
          threadId: 'direct',
          title: 'Данияр',
          username: 'daniyar',
          email: 'daniyar@example.com',
          isOnline: true,
          isChannel: false,
        ),
      ],
    );
    sl.registerSingleton<ProfileRepository>(_ProfileRepository());
    sl.registerSingleton<ChatRepository>(repository);
    addTearDown(() async {
      await sl.unregister<ProfileRepository>();
      await sl.unregister<ChatRepository>();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => ConversationCubit(repository, conversation)..load(),
          child: const ConversationScreen(conversation: conversation),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final incoming = tester.getRect(
      find.byKey(const Key('message-bubble-other')),
    );
    final outgoing = tester.getRect(
      find.byKey(const Key('message-bubble-mine')),
    );
    expect(outgoing.right, greaterThan(incoming.right));
    expect(outgoing.left, greaterThan(incoming.left));
    expect(find.byType(ClipOval), findsWidgets);
    expect(
      find.textContaining('проверка связи', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('</p>', findRichText: true), findsNothing);
    await tester.tap(find.byKey(const Key('mention-mine-0')));
    await tester.pumpAndSettle();
    expect(find.text('Написать сообщение'), findsOneWidget);
    final action = find.byKey(const Key('mention-open-chat'));
    expect(tester.widget(action), isA<FilledButton>());
    expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    expect(find.text('@daniyar'), findsOneWidget);
    expect(find.text('daniyar@example.com'), findsOneWidget);
    expect(find.text('В сети'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final isChannel in [true, false]) {
    testWidgets(
      'opens ${isChannel ? 'channel' : 'direct chat'} at the newest message',
      (tester) async {
        tester.view.physicalSize = const Size(390, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final conversation = ChatConversationModel(
          id: 'chat',
          threadId: 'chat',
          title: 'Команда',
          isChannel: isChannel,
        );
        final messages = List.generate(
          40,
          (index) => ChatMessageModel(
            id: 'm$index',
            threadId: 'chat',
            authorId: 'user',
            authorName: 'Автор',
            text: 'Сообщение $index',
            createdAt: DateTime(2026, 10, 5, 12, index),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: BlocProvider(
              create: (_) => ConversationCubit(
                _FakeChatRepository(messages: messages.reversed.toList()),
                conversation,
              )..load(),
              child: ConversationScreen(conversation: conversation),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Сообщение 39'), findsOneWidget);
        expect(find.text('Сообщение 0'), findsNothing);
        expect(
          tester.getTopLeft(find.text('Сообщение 39')).dy,
          greaterThan(tester.getTopLeft(find.text('Сообщение 38')).dy),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('renders conversation and sends a message', (tester) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const conversation = ChatConversationModel(
      id: 'general',
      threadId: 'general',
      title: 'общий',
      isChannel: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) =>
              ConversationCubit(_FakeChatRepository(), conversation)..load(),
          child: const ConversationScreen(conversation: conversation),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('общий'), findsOneWidget);
    expect(find.text('Это начало канала #общий'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('conversation-composer')),
      'Новое сообщение',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('conversation-send')));
    await tester.pumpAndSettle();

    expect(find.text('Новое сообщение'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final marker in ['🎥', '📹', '🎥️']) {
    testWidgets('stored $marker video note renders as a player in the chat', (
      tester,
    ) async {
      const conversation = ChatConversationModel(
        id: 'general',
        threadId: 'general',
        title: 'general',
        isChannel: true,
      );
      final text = '$marker видео 5с';
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider(
            create: (_) => ConversationCubit(
              _FakeChatRepository(
                messages: [
                  ChatMessageModel.fromJson({
                    'id': 'stored-video',
                    'threadId': 'general',
                    'kind': 'TEXT',
                    'text': text,
                    'createdAt': '2026-10-20T08:42:00Z',
                  }),
                ],
              ),
              conversation,
            )..load(),
            child: const ConversationScreen(conversation: conversation),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('video-note-stored-video')), findsOneWidget);
      expect(find.text(text), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final mode in ['video', 'audio']) {
    testWidgets('renders compact $mode call message', (tester) async {
      const conversation = ChatConversationModel(
        id: 'general',
        threadId: 'general',
        title: 'general',
        isChannel: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider(
            create: (_) => ConversationCubit(
              _FakeChatRepository(
                messages: <ChatMessageModel>[
                  ChatMessageModel.fromJson(<String, dynamic>{
                    'id': 'call-1',
                    'threadId': 'general',
                    'authorName': 'RBV',
                    'createdAt': '2026-09-19T11:10:00Z',
                    'text':
                        '{"callId":"c1","mode":"$mode","status":"ended",'
                        '"title":"Конференция general","durationSec":23}',
                  }),
                ],
              ),
              conversation,
            )..load(),
            child: const ConversationScreen(conversation: conversation),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('call-message-call-1')), findsOneWidget);
      expect(
        find.text(mode == 'video' ? 'Видеозвонок' : 'Аудиозвонок'),
        findsOneWidget,
      );
      expect(find.text('23 сек.'), findsOneWidget);
      expect(find.textContaining('Конференция general'), findsNothing);
      expect(
        tester.getSize(find.byKey(const Key('call-message-call-1'))).width,
        lessThan(250),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('"callId"'), findsNothing);
    });
  }

  testWidgets('renders a file message as an attachment card', (tester) async {
    const conversation = ChatConversationModel(
      id: 'general',
      threadId: 'general',
      title: 'general',
      isChannel: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => ConversationCubit(
            _FakeChatRepository(
              messages: <ChatMessageModel>[
                ChatMessageModel.fromJson(const <String, dynamic>{
                  'id': 'file-1',
                  'threadId': 'general',
                  'authorName': 'RBV',
                  'createdAt': '2026-09-19T15:10:00Z',
                  'kind': 'TEXT',
                  'text':
                      'Проверьте документ\n\n📎 Текстовый документ.txt · 4 КБ',
                }),
              ],
            ),
            conversation,
          )..load(),
          child: const ConversationScreen(conversation: conversation),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('file-attachment-file-1')), findsOneWidget);
    expect(find.text('Текстовый документ.txt'), findsOneWidget);
    expect(find.text('4 КБ'), findsOneWidget);
    expect(find.text('Проверьте документ'), findsOneWidget);
    expect(find.text('📎 Текстовый документ.txt · 4 КБ'), findsNothing);
  });
}

class _FakeChatRepository implements ChatRepository {
  _FakeChatRepository({
    this.messages = const <ChatMessageModel>[],
    this.people = const <ChatConversationModel>[],
  });
  final List<ChatConversationModel> people;

  final List<ChatMessageModel> messages;

  @override
  Future<ChatConversationModel> createChannel({
    required String name,
    String? parentId,
  }) => throw UnimplementedError();

  @override
  Future<List<ChatConversationModel>> getConversations() async => people;

  @override
  Future<List<ChatMessageModel>> getMessages(String threadId) async => messages;

  @override
  Future<ChatMessageModel> sendMessage({
    required ChatConversationModel conversation,
    required String text,
    ChatMessageKind kind = ChatMessageKind.text,
    String? transcript,
    String? mention,
    int? duration,
  }) async => ChatMessageModel(
    id: 'message-1',
    threadId: conversation.threadId,
    authorId: 'me',
    authorName: 'Вы',
    text: text,
    createdAt: DateTime(2026),
  );
}

class _ProfileRepository implements ProfileRepository {
  @override
  Future<UserProfile> updateAvatar(String avatarUrl) async =>
      (await getCurrentUser()).copyWith(avatarUrl: avatarUrl);

  @override
  Future<UserProfile> getCurrentUser() async =>
      const UserProfile(id: 'me', name: 'Ердаулет', email: 'me@example.test');
}

class _BlockChatRepository extends _FakeChatRepository
    implements ContactBlockRepository {
  bool _blocked = false;

  @override
  Future<ContactBlockStatus> contactBlock(String peerId) async =>
      (blockedByMe: _blocked, canInteract: !_blocked);

  @override
  Future<ContactBlockStatus> setContactBlock(String peerId, bool blocked) {
    _blocked = blocked;
    return contactBlock(peerId);
  }

  @override
  Future<void> deleteMessageForEveryone(String messageId) async {}
}

class _HeaderCallCubit extends Fake implements CallCubit {}
