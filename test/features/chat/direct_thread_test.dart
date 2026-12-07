import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/core/storage/workspace_selection_storage.dart';
import 'package:jospar/features/chat/data/models/chat_conversation_model.dart';
import 'package:jospar/features/chat/data/repositories/chat_repository_impl.dart';

class _Workspace extends WorkspaceSelectionStorage {
  const _Workspace() : super(const FlutterSecureStorage());

  @override
  Future<String?> read() async => 'workspace';

  @override
  Future<List<String>?> readScope() async => null;
}

void main() {
  test('direct thread participants use the same sorted order as the web', () {
    for (final ids in [
      ['z', 'a'],
      ['a', 'z'],
    ]) {
      final chat = ChatConversationModel.fromUserJson({
        'id': ids[1],
        'name': 'Peer',
      }, currentUserId: ids[0]);
      expect(chat.threadId, 'dm:a:z');
    }
  });

  test('delete hides a DM server-side while clear keeps it visible', () async {
    final dio = Dio();
    final repository = ChatRepositoryImpl(dio, const _Workspace());
    addTearDown(repository.dispose);
    addTearDown(dio.close);
    final writes = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (r, h) {
          writes.add(r);
          h.resolve(Response(requestOptions: r, data: {'success': true}));
        },
      ),
    );
    await repository.clearConversation('dm:a:b');
    await repository.deleteConversation('dm:a:b');
    expect(
      writes.map((r) => r.path),
      everyElement('messages/direct/dm%3Aa%3Ab/preference'),
    );
    expect(writes.map((r) => r.method), everyElement('PATCH'));
    expect(writes.first.data, {'action': 'clear'});
    expect(writes.last.data, {'action': 'hide'});
    await expectLater(
      repository.deleteConversation('channel'),
      throwsA(isA<Exception>()),
    );
    expect(writes.length, 2);
  });

  for (final existing in [false, true]) {
    test(
      'loads ${existing ? "existing" : "new"} direct chat with a valid thread',
      () async {
        final dio = Dio();
        addTearDown(dio.close);
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final data = <String, dynamic>{
                'channels': <dynamic>[],
                'users/me': {'id': 'z'},
                'users/direct-message-candidates': [
                  {'id': 'a', 'name': 'Peer'},
                ],
                'messages/threads': [],
                'messages/direct': existing
                    ? [
                        {
                          'threadId': 'dm:a:z',
                          'unreadCount': 3,
                          'peer': {'id': 'a', 'name': 'Peer'},
                        },
                      ]
                    : <dynamic>[],
                'messages/direct/dm%3Aa%3Az/history': {'data': <dynamic>[]},
              };
              if (options.path.endsWith('/history')) {
                expect(options.queryParameters, isNot(contains('workspaceId')));
              }
              handler.resolve(
                Response(requestOptions: options, data: data[options.path]),
              );
            },
          ),
        );
        final repository = ChatRepositoryImpl(dio, const _Workspace());
        final chat = (await repository.getConversations()).single;
        expect(chat.id, 'a');
        expect(chat.threadId, 'dm:a:z');
        expect(chat.unreadCount, existing ? 3 : 0);
        expect(await repository.getMessages(chat.threadId), isEmpty);
      },
    );
  }
}
