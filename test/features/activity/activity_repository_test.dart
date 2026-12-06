import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/core/storage/workspace_selection_storage.dart';
import 'package:jospar/features/activity/data/activity_repository.dart';
import 'package:jospar/features/dashboard/data/mentions_read_storage.dart';
import 'package:jospar/features/profile/data/repositories/profile_repository_impl.dart';
import 'package:jospar/features/workspaces/data/repositories/workspace_repository_impl.dart';

void main() {
  test('call events show a heading rather than their transport JSON', () {
    for (final mode in ['audio', 'video']) {
      final payload = jsonEncode({
        'callId': 'call',
        'mode': mode,
        'status': 'ended',
        'createdById': 'user',
        'title': 'Private <b>&quot;call metadata&quot;</b>',
      });
      for (final nested in [false, true]) {
        final message = {'threadId': 'dm:a:b', 'kind': 'CALL', 'text': payload};
        final entry = ActivityEntry.fromJson({
          'id': 'event',
          if (nested) 'message': message else ...message,
        });
        expect(
          entry.text,
          mode == 'video' ? 'Видеозвонок завершён' : 'Звонок завершён',
        );
        expect(entry.threadId, 'dm:a:b');
        expect(entry.text, isNot(contains('callId')));
        expect(entry.text, isNot(contains('createdById')));
      }
    }
  });

  test('legacy calls and malformed typed calls do not leak raw payloads', () {
    expect(
      ActivityEntry.fromJson({
        'text': jsonEncode({
          'callId': 'legacy',
          'mode': 'video',
          'status': 'ended',
        }),
      }).text,
      'Видеозвонок завершён',
    );
    expect(
      ActivityEntry.fromJson({'kind': 'CALL', 'text': '{broken payload'}).text,
      'Звонок',
    );
  });

  test('ordinary JSON and quoted user text remain readable user content', () {
    for (final text in [
      '{"answer":42}',
      '↩ @Автор: «Видеозвонок завершён»\n\nПривет',
      '<p>Привет</p>',
    ]) {
      final entry = ActivityEntry.fromJson({'text': text});
      expect(entry.text, text == '<p>Привет</p>' ? 'Привет' : text);
    }
  });
  setUp(
    () => FlutterSecureStorage.setMockInitialValues({
      'selected_workspace_id': 'w',
    }),
  );
  test(
    'mentions and reactions preserve the correct task and thread targets',
    () async {
      final adapter = _ActivityAdapter();
      final repo = ActivityRepository(
        Dio()..httpClientAdapter = adapter,
        const WorkspaceSelectionStorage(FlutterSecureStorage()),
      );
      final entries = await repo.load(ActivityKind.mentions);
      expect(entries.map((e) => e.id), ['reaction:r', 'mention:t:m']);
      expect(entries.first.threadId, 'dm:u:v');
      expect(entries.last.taskId, 't');
      expect(entries.last.text, 'Название & текст');
    },
  );
  test(
    'saved messages use a paginated favorites endpoint without scanning unrelated threads',
    () async {
      final adapter = _ActivityAdapter();
      final repo = ActivityRepository(
        Dio()..httpClientAdapter = adapter,
        const WorkspaceSelectionStorage(FlutterSecureStorage()),
      );
      final entries = await repo.load(ActivityKind.saved);
      expect(entries.map((e) => e.id), ['a', 'b']);
      expect(
        adapter.requests.every((e) => e.path == 'messages/favorites'),
        true,
      );
      expect(adapter.requests.last.queryParameters['cursor'], 'older');
      expect(adapter.requests.last.queryParameters['workspaceId'], 'w');
    },
  );
  test(
    'notifications keep workspace scope and synchronize task comment reads',
    () async {
      final adapter = _ActivityAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final storage = MentionsReadStorage(const FlutterSecureStorage());
      final repository = ActivityRepository(
        dio,
        const WorkspaceSelectionStorage(FlutterSecureStorage()),
        workspaces: WorkspaceRepositoryImpl(dio),
        profile: ProfileRepositoryImpl(dio),
        readStorage: storage,
      );

      final initial = await repository.load(ActivityKind.notifications);
      final blocked = initial.singleWhere((entry) => entry.id == 'block-note');
      expect(blocked.text, 'Автор заблокировал(а) вас в мессенджере');
      expect(blocked.workspaceId, 'w');
      expect(blocked.isRead, isFalse);
      final mentions = initial
          .where((item) => item.id == 'mention:t:m')
          .toList();
      expect(mentions.map((entry) => entry.workspaceName), ['First', 'Second']);
      expect(mentions.every((entry) => entry.projectName == 'Project'), isTrue);
      expect(mentions.every((entry) => !entry.isRead), isTrue);
      expect(
        adapter.requests
            .where((request) => request.path == 'dashboard/mentions')
            .map((request) => request.headers['X-Workspace-Id']),
        ['w', 'w2'],
      );

      final reaction = initial.firstWhere((entry) => entry.id == 'reaction:r');
      await Future.wait([
        repository.markRead(reaction),
        repository.markTaskCommentsRead('u', 't', ['m']),
      ]);
      final reloaded = await repository.load(ActivityKind.notifications);
      expect(
        reloaded
            .where((entry) => entry.id == 'mention:t:m')
            .every((entry) => entry.isRead),
        isTrue,
      );
      expect(
        reloaded
            .where((entry) => entry.id == 'reaction:r' && entry.isRead)
            .single
            .workspaceId,
        'w',
      );
      adapter.userId = 'another-user';
      final other = await repository.load(ActivityKind.notifications);
      expect(
        other
            .where((entry) => entry.id == 'mention:t:m')
            .every((entry) => !entry.isRead),
        isTrue,
      );
    },
  );

  test('notification direct messages respect server unread counts', () async {
    final adapter = _ActivityAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final repo = ActivityRepository(
      dio,
      const WorkspaceSelectionStorage(FlutterSecureStorage()),
      profile: ProfileRepositoryImpl(dio),
    );
    final entries = await repo.load(ActivityKind.notifications);
    expect(entries.where((entry) => entry.text == 'Мой ответ'), isEmpty);
    expect(
      entries.singleWhere((e) => e.text == 'Непрочитанное').isRead,
      isFalse,
    );
    expect(entries.singleWhere((e) => e.text == 'Прочитанное').isRead, isTrue);
  });
}

class _ActivityAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  String userId = 'u';
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final Object data = switch (options.path) {
      'workspaces' => [
        {'id': 'w', 'name': 'First'},
        {'id': 'w2', 'name': 'Second'},
      ],
      'users/me' => {'id': userId, 'name': 'User'},
      'activity-log' => [
        if (options.queryParameters['workspaceId'] == 'w')
          {
            'id': 'block-note',
            'description': 'Автор заблокировал(а) вас в мессенджере',
            'metadata': {'notificationKind': 'messenger.contactBlocked'},
          },
        {
          'id': 'other-note',
          'metadata': {'notificationKind': 'task.updated'},
        },
      ],
      'dashboard/mentions' => [
        {
          'id': 't:m',
          'taskId': 't',
          'projectId': 'p',
          'projectName': 'Project',
          'text': '<p>Название &amp; текст</p>',
          'createdAt': '2026-10-29',
          'user': {'name': 'Автор'},
        },
      ],
      'dashboard/reactions' => [
        {
          'id': 'r',
          'emoji': '👍',
          'createdAt': '2026-10-30',
          'message': {'threadId': 'dm:u:v', 'text': 'Текст'},
        },
      ],
      'messages/favorites' => {
        'data': [
          {
            'id': options.queryParameters['cursor'] == null ? 'a' : 'b',
            'text': 'Сообщение',
            'threadId': 'channel',
          },
        ],
        'nextCursor': options.queryParameters['cursor'] == null
            ? 'older'
            : null,
      },
      'messages/threads' => [
        {'threadId': 'dm:u:v', 'text': 'Непрочитанное'},
        {'threadId': 'dm:u:x', 'text': 'Прочитанное'},
        {
          'threadId': 'dm:u:y',
          'text': 'Мой ответ',
          'user': {'id': 'u'},
        },
      ],
      'messages/unread-per-thread' => {
        'counts': {'dm:u:v': 2, 'dm:u:x': 0, 'dm:u:y': 1},
      },
      _ => [],
    };
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
