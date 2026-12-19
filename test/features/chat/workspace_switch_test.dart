import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/core/storage/workspace_selection_storage.dart';
import 'package:jospar/features/chat/data/repositories/chat_repository_impl.dart';
import 'package:jospar/features/chat/presentation/cubit/chat_cubit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'creating a channel sends the chosen workspace in body and header',
    () async {
      final storage = WorkspaceSelectionStorage(const FlutterSecureStorage());
      storage.stageSelection('first', scope: ['first', 'second']);
      final requests = <RequestOptions>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              handler.resolve(
                Response(
                  requestOptions: request,
                  data: {
                    'id': 'new-channel',
                    'name': 'News',
                    'workspaceId': 'second',
                  },
                ),
              );
            },
          ),
        );
      final repository = ChatRepositoryImpl(
        dio,
        storage,
        workspaceId: 'second',
      );
      addTearDown(repository.dispose);
      addTearDown(dio.close);

      final result = await repository.createChannel(name: 'News');
      final request = requests.single;
      expect(request.path, 'channels');
      expect(request.method, 'POST');
      expect(request.headers['X-Workspace-Id'], 'second');
      expect(request.data['workspaceId'], 'second');
      expect(result.workspaceId, 'second');
      expect(await storage.read(), 'first');
    },
  );

  test(
    'a workspace switch replaces channels and ignores the old response',
    () async {
      final storage = WorkspaceSelectionStorage(const FlutterSecureStorage());
      storage.stageSelection('first');
      final dio = Dio();
      final oldRequestStarted = Completer<void>();
      final releaseOldRequest = Completer<void>();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) async {
            final workspaceId = request.queryParameters['workspaceId'];
            final data = switch (request.path) {
              'channels' =>
                request.queryParameters['archived'] == true
                    ? []
                    : [
                        {
                          'id': 'channel-$workspaceId',
                          'name': 'Channel $workspaceId',
                        },
                      ],
              'users/me' => {'id': 'me'},
              'messages/direct' => [
                {
                  'threadId': 'dm:me:peer',
                  'peer': {'id': 'peer', 'name': 'Peer'},
                },
              ],
              _ => [],
            };
            if (request.path == 'channels' &&
                workspaceId == 'first' &&
                !request.queryParameters.containsKey('archived')) {
              oldRequestStarted.complete();
              await releaseOldRequest.future;
            }
            handler.resolve(Response(requestOptions: request, data: data));
          },
        ),
      );
      final repository = ChatRepositoryImpl(dio, storage);
      final cubit = ChatCubit(repository, workspaceSelection: storage);
      addTearDown(() async {
        await cubit.close();
        await repository.dispose();
        dio.close();
      });

      final initialLoad = cubit.load();
      await oldRequestStarted.future;
      final switched = cubit.stream.firstWhere((state) => state is ChatLoaded);
      storage.stageSelection('second');
      expect(cubit.state, isA<ChatLoading>());
      final loaded = await switched as ChatLoaded;
      expect(loaded.conversations.map((item) => item.id), [
        'channel-second',
        'peer',
      ]);
      releaseOldRequest.complete();
      await initialLoad;
      expect(cubit.state, loaded);
    },
  );

  for (final scope in [
    ['first', 'second'],
    <String>[],
  ]) {
    test(
      'loads selected channels and their archives with one DM list ($scope)',
      () async {
        final storage = WorkspaceSelectionStorage(const FlutterSecureStorage());
        storage.stageSelection('first', scope: scope);
        final dio = Dio();
        var directRequests = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              final workspaceId = request.queryParameters['workspaceId'];
              if (request.path == 'messages/direct') directRequests++;
              final data = switch (request.path) {
                'workspaces' => [
                  {'id': 'first'},
                  {'id': 'second'},
                  {'id': 'restricted', 'canUseMessenger': false},
                ],
                'channels' || 'channels/archived' => [
                  {'id': '${request.path}-$workspaceId', 'name': 'General'},
                ],
                'users/me' => {'id': 'me'},
                'messages/direct' => [
                  {
                    'threadId': 'dm:me:peer',
                    'peer': {'id': 'peer', 'name': 'Peer'},
                  },
                ],
                _ => [],
              };
              handler.resolve(Response(requestOptions: request, data: data));
            },
          ),
        );
        final repository = ChatRepositoryImpl(dio, storage);
        addTearDown(repository.dispose);
        addTearDown(dio.close);

        final conversations = await repository.getConversations();
        expect(
          conversations
              .where((item) => item.isChannel)
              .map((item) => item.workspaceId),
          ['first', 'second'],
        );
        expect(
          conversations.where((item) => !item.isChannel).single.id,
          'peer',
        );
        expect(directRequests, 1);
        final archived = await repository.getChannels(archived: true);
        expect(archived.map((item) => item.workspaceId), ['first', 'second']);
      },
    );
  }
}
