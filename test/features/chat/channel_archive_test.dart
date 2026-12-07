import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/core/storage/workspace_selection_storage.dart';
import 'package:jospar/features/calls/data/call_events.dart';
import 'package:jospar/features/chat/data/chat_list_changes.dart';
import 'package:jospar/features/chat/data/models/chat_conversation_model.dart';
import 'package:jospar/features/chat/data/models/chat_message_model.dart';
import 'package:jospar/features/chat/data/repositories/chat_repository_impl.dart';
import 'package:jospar/features/chat/domain/repositories/chat_repository.dart';
import 'package:jospar/features/chat/presentation/cubit/chat_cubit.dart';
import 'package:jospar/features/chat/presentation/cubit/conversation_cubit.dart';
import 'package:jospar/features/chat/presentation/screens/conversation_screen.dart';
import 'package:jospar/features/chat/presentation/widgets/conversation_menu.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  test(
    'archive operations send empty PATCH requests in the channel workspace',
    () async {
      final requests = <RequestOptions>[];
      var archived = false;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              if (request.method == 'PATCH') {
                archived = request.path.endsWith('/archive');
                handler.resolve(
                  Response(
                    requestOptions: request,
                    data: _row(archived: archived),
                  ),
                );
                return;
              }
              handler.resolve(
                Response(
                  requestOptions: request,
                  data: archived == request.path.endsWith('/archived')
                      ? [_row(archived: archived)]
                      : [],
                ),
              );
            },
          ),
        );
      final repository = ChatRepositoryImpl(dio, const _Workspace());
      final channel = (await repository.getChannels(archived: false)).single;
      await repository.setChannelArchived(channel, true);
      final archivedChannel = (await repository.getChannels(
        archived: true,
      )).single;
      expect(archivedChannel.isReadOnly, isTrue);
      expect(archivedChannel.canChangeArchive, isTrue);
      await repository.setChannelArchived(archivedChannel, false);
      expect(await repository.getChannels(archived: true), isEmpty);
      expect(requests.map((request) => request.path), [
        'channels',
        'channels/channel/archive',
        'channels/archived',
        'channels/channel/restore',
        'channels/archived',
      ]);
      for (final request in requests) {
        expect(request.headers['X-Workspace-Id'], 'workspace');
        if (request.method == 'PATCH') {
          expect(request.data, isNull);
        } else {
          expect(request.queryParameters['workspaceId'], 'workspace');
        }
      }
    },
  );

  test(
    'archive errors preserve conflict codes and localizable messages',
    () async {
      final dio = Dio();
      final repository = ChatRepositoryImpl(dio, const _Workspace());
      final channel = ChatConversationModel.fromChannelJson(_row());
      for (final (status, code, message) in [
        (
          409,
          'CHANNEL_CALL_ACTIVE',
          'Дождитесь окончания звонка и попробуйте снова.',
        ),
        (
          409,
          'CHANNEL_PARENT_ARCHIVED',
          'Сначала восстановите родительский канал.',
        ),
        (409, 'CHANNEL_ARCHIVED', 'Канал в архиве. Доступно только чтение.'),
        (
          403,
          'CHANNEL_ARCHIVE_FORBIDDEN',
          'Недостаточно прав для этого действия.',
        ),
      ]) {
        dio.interceptors.clear();
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              handler.reject(
                DioException.badResponse(
                  statusCode: status,
                  requestOptions: request,
                  response: Response(
                    requestOptions: request,
                    statusCode: status,
                    data: {'message': code},
                  ),
                ),
              );
            },
          ),
        );
        await expectLater(
          repository.setChannelArchived(channel, true),
          throwsA(
            isA<ChatException>()
                .having(
                  (error) => error.code,
                  'code',
                  status == 409 ? code : null,
                )
                .having((error) => error.message, 'message', message),
          ),
        );
      }
    },
  );

  test('workspace invalidation drops a late archive snapshot', () async {
    final repository = _Repo();
    final cubit = ChatCubit(repository);
    addTearDown(cubit.close);
    final old = Completer<List<ChatConversationModel>>();
    repository.archiveRead = old.future;
    final oldLoad = cubit.load();
    cubit.invalidate();
    repository.archiveRead = Future.value([]);
    await cubit.load();
    old.complete([ChatConversationModel.fromChannelJson(_row(archived: true))]);
    await oldLoad;
    expect((cubit.state as ChatLoaded).archived, isEmpty);
  });

  test(
    'direct link resolves an archived channel before opening its history',
    () async {
      final repository = _Repo()..archived = true;
      const unresolved = ChatConversationModel(
        id: 'channel',
        threadId: 'channel',
        title: 'Переписка',
        isChannel: false,
      );
      final cubit = ConversationCubit(
        repository,
        unresolved,
        resolveChannel: true,
      );
      addTearDown(cubit.close);
      await cubit.load();
      expect(cubit.conversation.title, 'Команда');
      expect(cubit.conversation.isArchived, isTrue);
      expect(cubit.state.messages.single.text, 'История');
      expect(await cubit.send('Новое сообщение'), isFalse);
    },
  );

  testWidgets(
    'SSE changes an open channel in place and restore enables writing',
    (tester) async {
      final repository = _Repo();
      final channel = ChatConversationModel.fromChannelJson(_row());
      final cubit = ConversationCubit(repository, channel);
      final list = ChatCubit(repository);
      list.setAutoRefresh(true);
      final events = StreamController<List<int>>();
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              handler.resolve(
                Response(
                  requestOptions: request,
                  data: ResponseBody(
                    events.stream.map(Uint8List.fromList),
                    200,
                  ),
                ),
              );
            },
          ),
        );
      final stream = CallEvents(
        dio,
        () {},
        onChannelsChange: notifyChannelArchiveChanges,
      );
      addTearDown(() async {
        stream.stop();
        await events.close();
        await cubit.close();
        await list.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: cubit,
            child: ConversationScreen(conversation: channel),
          ),
        ),
      );
      stream.start();
      await tester.pumpAndSettle();
      expect(find.text('История'), findsOneWidget);
      expect(find.text('Только чтение'), findsNothing);
      repository.archived = true;
      events.add(utf8.encode('event: change\ndata: {"topic":"channels"}\n\n'));
      await tester.pumpAndSettle();
      expect(find.text('История'), findsOneWidget);
      expect(find.text('Только чтение'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect((list.state as ChatLoaded).conversations, isEmpty);
      expect((list.state as ChatLoaded).archived.single.id, 'channel');
      repository.archived = false;
      events.add(utf8.encode('event: ready\ndata: {}\n\n'));
      await tester.pumpAndSettle();
      expect(find.text('История'), findsOneWidget);
      expect(find.text('Только чтение'), findsNothing);
      expect((list.state as ChatLoaded).conversations.single.id, 'channel');
      await tester.pumpWidget(const SizedBox.shrink());
      list.setAutoRefresh(false);
      stream.stop();
    },
  );

  test(
    'a write conflict immediately makes the open channel read-only',
    () async {
      final repository = _Repo();
      final cubit = ConversationCubit(
        repository,
        ChatConversationModel.fromChannelJson(_row()),
      );
      addTearDown(cubit.close);
      await cubit.load();
      repository.archived = true;
      repository.archiveRead = Completer<List<ChatConversationModel>>().future;
      expect(await cubit.send('Позднее сообщение'), isFalse);
      expect(cubit.canWrite, isFalse);
      expect(cubit.state.messages.single.text, 'История');
      expect(cubit.state.error, 'Канал в архиве. Доступно только чтение.');
    },
  );

  testWidgets('archive action stays disabled until the server succeeds', (
    tester,
  ) async {
    final repository = _Repo()..archiveWrite = Completer<void>();
    final channel = ChatConversationModel.fromChannelJson(_row());
    var refreshes = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConversationMenuButton(
            conversation: channel,
            repository: repository,
            chats: [channel],
            onChanged: () async {
              refreshes++;
            },
          ),
        ),
      ),
    );

    final menu = find.byTooltip('Действия: Команда');
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Архивировать'));
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Архивировать'), findsNothing);
    expect(repository.archiveWrites, 1);
    expect(repository.archived, isFalse);
    expect(refreshes, 0);

    repository.archiveWrite!.complete();
    await tester.pumpAndSettle();
    expect(repository.archived, isTrue);
    expect(refreshes, 1);
  });

  testWidgets(
    'menu follows permissions, system flag and parent archive status',
    (tester) async {
      final repository = _Repo();
      for (final (row, parentArchived, label) in [
        (_row(), false, 'Архивировать'),
        (_row(archived: true), false, 'Восстановить'),
        (_row(archived: true, canManage: false), false, null),
        (_row(archived: true), true, null),
        (_row(isSystem: true), false, null),
        ({..._row(), 'isChannel': false, 'title': 'Команда'}, false, null),
      ]) {
        final channel = row['isChannel'] == false
            ? ChatConversationModel.fromJson(row)
            : ChatConversationModel.fromChannelJson(row);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ConversationMenuButton(
                conversation: channel,
                repository: repository,
                chats: const [],
                onChanged: () async {},
                onOpen: () {},
                parentArchived: parentArchived,
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('Действия: Команда'));
        await tester.pumpAndSettle();
        for (final action in ['Архивировать', 'Восстановить']) {
          expect(
            find.text(action),
            action == label ? findsOneWidget : findsNothing,
          );
        }
        Navigator.of(
          tester.element(
            find.byTooltip('Действия: Команда', skipOffstage: false),
          ),
        ).pop();
        await tester.pumpAndSettle();
      }
    },
  );
}

Map<String, dynamic> _row({
  bool archived = false,
  bool canManage = true,
  bool isSystem = false,
}) => {
  'id': 'channel',
  'name': 'Команда',
  'workspaceId': 'workspace',
  'archivedAt': archived ? '2026-12-04T10:00:00Z' : null,
  'canManage': canManage,
  'canWrite': !archived,
  'isSystem': isSystem,
};

class _Workspace extends WorkspaceSelectionStorage {
  const _Workspace() : super(const FlutterSecureStorage());

  @override
  Future<String?> read() async => 'workspace';

  @override
  Future<List<String>?> readScope() async => null;
}

class _Repo implements ChatRepository, ChannelArchiveRepository {
  bool archived = false;
  int archiveWrites = 0;
  Completer<void>? archiveWrite;
  Future<List<ChatConversationModel>>? archiveRead;

  @override
  Future<List<ChatConversationModel>> getChannels({
    required bool archived,
  }) async {
    if (archived && archiveRead != null) return archiveRead!;
    return archived == this.archived
        ? [ChatConversationModel.fromChannelJson(_row(archived: archived))]
        : [];
  }

  @override
  Future<List<ChatConversationModel>> getConversations() =>
      getChannels(archived: false);

  @override
  Future<List<ChatMessageModel>> getMessages(String threadId) async => [
    ChatMessageModel(
      id: 'message',
      threadId: threadId,
      authorId: 'author',
      authorName: 'Участник',
      text: 'История',
      createdAt: DateTime(2026, 12, 4),
    ),
  ];

  @override
  Future<void> setChannelArchived(
    ChatConversationModel channel,
    bool archived,
  ) async {
    archiveWrites++;
    await archiveWrite?.future;
    this.archived = archived;
  }

  @override
  Future<ChatMessageModel> sendMessage({
    required ChatConversationModel conversation,
    required String text,
    ChatMessageKind kind = ChatMessageKind.text,
    String? transcript,
    String? mention,
    int? duration,
  }) async => throw const ChatException(
    'Канал в архиве. Доступно только чтение.',
    code: 'CHANNEL_ARCHIVED',
  );

  @override
  Future<ChatConversationModel> createChannel({
    required String name,
    String? parentId,
  }) => throw UnimplementedError();
}
