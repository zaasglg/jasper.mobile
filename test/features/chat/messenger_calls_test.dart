import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/chat/data/models/chat_conversation_model.dart';
import 'package:jospar/features/chat/data/models/chat_message_model.dart';
import 'package:jospar/features/chat/domain/repositories/chat_repository.dart';
import 'package:jospar/features/chat/presentation/cubit/messenger_calls_cubit.dart';
import 'package:jospar/features/chat/presentation/widgets/messenger_calls_tab.dart';

const person = ChatConversationModel(
  id: 'p',
  threadId: 'dm:p',
  title: 'Анна',
  isChannel: false,
  hasThread: true,
);
const channel = ChatConversationModel(
  id: 'c',
  threadId: 'c',
  title: 'Общий',
  isChannel: true,
);
ChatMessageModel message(String id, int day, {bool call = true}) =>
    ChatMessageModel(
      id: id,
      threadId: 'c',
      authorId: 'p',
      authorName: 'Анна',
      text: 'Сообщение',
      createdAt: DateTime(2026, 11, day),
      kind: call ? ChatMessageKind.call : ChatMessageKind.text,
      callMode: 'video',
      callStatus: 'ended',
      durationSeconds: 65,
    );

class Repository implements ChatRepository {
  bool fail = false;
  final requests = <String>[];
  @override
  Future<List<ChatMessageModel>> getMessages(String threadId) async {
    requests.add(threadId);
    if (fail) throw const ChatException('offline');
    return threadId == 'c'
        ? [message('old', 1), message('text', 3, call: false)]
        : [message('new', 2)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'loads calls once per thread, excludes text and sorts newest first',
    () async {
      final repository = Repository();
      final cubit = MessengerCallsCubit(repository, [
        person,
        channel,
        person,
        const ChatConversationModel(
          id: 'new',
          threadId: 'dm:new',
          title: 'Новый',
          isChannel: false,
        ),
      ]);
      await cubit.load();
      expect(repository.requests, ['dm:p', 'c']);
      expect(cubit.state.status, MessengerCallsStatus.success);
      expect(cubit.state.calls.map((entry) => entry.message.id), [
        'new',
        'old',
      ]);
      await cubit.close();
    },
  );
  test('reports load failure and recovers on retry', () async {
    final repository = Repository()..fail = true;
    final cubit = MessengerCallsCubit(repository, [person]);
    await cubit.load();
    expect(cubit.state.status, MessengerCallsStatus.failure);
    repository.fail = false;
    await cubit.load();
    expect(cubit.state.status, MessengerCallsStatus.success);
    await cubit.close();
  });
  testWidgets('calls show duration, filter and open the source chat', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repository = Repository();
    ChatConversationModel? opened;
    Widget app(String query) => MaterialApp(
      home: Scaffold(
        body: MessengerCallsTab(
          repository: repository,
          conversations: const [person, channel],
          query: query,
          onOpen: (value) => opened = value,
        ),
      ),
    );
    await tester.pumpWidget(app('Анна'));
    await tester.pumpAndSettle();
    expect(find.text('Анна'), findsOneWidget);
    expect(find.text('Общий'), findsNothing);
    expect(find.textContaining('1:05'), findsOneWidget);
    await tester.tap(find.text('Анна'));
    expect(opened, person);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(app('нет совпадений'));
    await tester.pumpAndSettle();
    expect(find.text('Ничего не найдено'), findsOneWidget);
  });
}
