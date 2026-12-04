import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/core/storage/workspace_selection_storage.dart';
import 'package:jospar/features/chat/data/models/chat_conversation_model.dart';
import 'package:jospar/features/chat/data/repositories/chat_repository_impl.dart';
import 'package:jospar/features/chat/domain/repositories/chat_repository.dart';

class _Workspace extends WorkspaceSelectionStorage {
  const _Workspace() : super(const FlutterSecureStorage());

  @override
  Future<String?> read() async => 'workspace';
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body, {this.contentType = 'application/json'});

  final int status;
  final String body;
  final String contentType;
  RequestOptions? posted;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == 'users/me') {
      return ResponseBody.fromString(
        '{"id":"sender"}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    posted = options;
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }
}

final _conversation = const ChatConversationModel(
  id: 'channel',
  threadId: 'thread',
  title: 'Канал',
  isChannel: true,
);

ChatRepositoryImpl _repository(_Adapter adapter) => ChatRepositoryImpl(
  Dio(BaseOptions(sendTimeout: const Duration(seconds: 15)))
    ..httpClientAdapter = adapter,
  const _Workspace(),
);

Future<ChatException> _failure(_Adapter adapter, {String? mention}) async {
  try {
    await _repository(
      adapter,
    ).sendMessage(conversation: _conversation, text: 'файл', mention: mention);
  } on ChatException catch (error) {
    return error;
  }
  fail('Expected ChatException');
}

void main() {
  test('media sends use the extended send timeout', () async {
    final adapter = _Adapter(201, '{"id":"message","text":"файл"}');
    await _repository(adapter).sendMessage(
      conversation: _conversation,
      text: 'файл',
      mention: 'data:image/png;base64,AA==',
    );
    expect(adapter.posted?.sendTimeout, const Duration(minutes: 2));
    expect(adapter.posted?.receiveTimeout, const Duration(minutes: 2));
  });

  test('plain text keeps the default send timeout', () async {
    final adapter = _Adapter(201, '{"id":"message","text":"привет"}');
    await _repository(
      adapter,
    ).sendMessage(conversation: _conversation, text: 'привет');
    expect(adapter.posted?.sendTimeout, const Duration(seconds: 15));
  });

  test('payload too large explains the file is too big', () async {
    // A proxy rejects the body with HTML/plain text, not a JSON DTO error.
    final adapter = _Adapter(
      413,
      '<html>413 Request Entity Too Large</html>',
      contentType: 'text/html',
    );
    final error = await _failure(
      adapter,
      mention: 'data:image/png;base64,AA==',
    );
    expect(error.message, contains('слишком большой'));
  });

  test('server errors and expired sessions are reported explicitly', () async {
    expect(
      (await _failure(
        _Adapter(500, 'Internal Server Error', contentType: 'text/plain'),
      )).message,
      'Не удалось связаться с сервером. Попробуйте ещё раз.',
    );
    expect(
      (await _failure(_Adapter(401, '', contentType: 'text/plain'))).message,
      'Войдите в аккаунт повторно.',
    );
    expect(
      (await _failure(
        _Adapter(403, 'Forbidden', contentType: 'text/plain'),
      )).message,
      'Недостаточно прав для этого действия.',
    );
  });

  test('validation messages keep the server wording', () async {
    final error = await _failure(
      _Adapter(400, '{"message":["text should not be empty"]}'),
    );
    expect(error.message, 'text should not be empty');
  });
}
