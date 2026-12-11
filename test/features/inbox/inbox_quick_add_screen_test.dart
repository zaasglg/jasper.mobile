import 'dart:io';

import 'package:flutter/services.dart';
import 'package:jospar/features/inbox/domain/entities/inbox_voice_clip.dart';
import 'package:jospar/features/inbox/domain/repositories/inbox_voice_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/inbox/domain/entities/inbox_task_model.dart';
import 'package:jospar/features/inbox/domain/repositories/inbox_repository.dart';
import 'package:jospar/features/inbox/presentation/cubit/inbox_cubit.dart';
import 'package:jospar/features/inbox/presentation/screens/inbox_quick_add_screen.dart';

void main() {
  testWidgets('quick add records, pauses and saves a voice note', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('inbox-test-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final messenger = tester.binding.defaultBinaryMessenger;
    const recorder = MethodChannel('com.llfbandit.record/messages');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final calls = <String>[];
    late File recording;
    MethodChannel? recorderEvents;
    messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
    messenger.setMockMethodCallHandler(recorder, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'create':
          final id = call.arguments['recorderId'];
          final events = MethodChannel('com.llfbandit.record/events/$id');
          recorderEvents = events;
          messenger.setMockMethodCallHandler(events, (_) async => null);
        case 'hasPermission':
          return true;
        case 'start':
          recording = File(call.arguments['path'] as String);
          recording.writeAsBytesSync([0, 0, 0, 12, 102, 116, 121, 112]);
        case 'stop':
          return recording.path;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(recorder, null);
      if (recorderEvents case final events?) {
        messenger.setMockMethodCallHandler(events, null);
      }
    });

    final repository = _FakeInboxRepository();
    final cubit = InboxCubit(repository);
    addTearDown(cubit.close);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: const MaterialApp(home: InboxQuickAddScreen()),
      ),
    );
    await tester.tap(find.text('Голосовая заметка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать запись'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пауза'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Продолжить запись'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Остановить запись'));
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump();
        if (find.text('Сохранить запись').evaluate().isNotEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(find.text('Сохранить запись'), findsOneWidget);
    await tester.tap(find.text('Сохранить запись'));
    await tester.pumpAndSettle();

    expect(calls, containsAllInOrder(['start', 'pause', 'resume', 'stop']));
    expect(repository.voiceTitles, ['Голосовая заметка']);
    expect(
      repository.clips.single.dataUrl,
      'data:audio/mp4;base64,AAAADGZ0eXA=',
    );
    expect(
      repository.clips.single.id,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(recording.existsSync(), isFalse);
    expect(find.text('Сохранить запись'), findsNothing);
  });

  testWidgets('overlay closes after successful save', (tester) async {
    final repository = _FakeInboxRepository();
    final cubit = InboxCubit(repository);
    addTearDown(cubit.close);
    var closed = false;
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          home: InboxQuickAddScreen(
            overlay: true,
            onClose: () => closed = true,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Из виджета');
    await tester.pump();
    await tester.tap(find.byKey(const Key('inbox-quick-add-submit')));
    await tester.pumpAndSettle();
    expect(repository.createdTitles, ['Из виджета']);
    expect(closed, isTrue);
  });
  testWidgets('quick add creates an inbox task and stays ready for another', (
    tester,
  ) async {
    final repository = _FakeInboxRepository();
    final cubit = InboxCubit(repository);
    addTearDown(cubit.close);

    await tester.pumpWidget(
      BlocProvider<InboxCubit>.value(
        value: cubit,
        child: const MaterialApp(home: InboxQuickAddScreen()),
      ),
    );
    await tester.pump();

    final input = find.byKey(const Key('inbox-quick-add-input'));
    expect(tester.widget<TextField>(input).autofocus, isTrue);

    await tester.enterText(input, 'Позвонить клиенту');
    await tester.pump();
    await tester.tap(find.byKey(const Key('inbox-quick-add-submit')));
    await tester.pumpAndSettle();

    expect(repository.createdTitles, <String>['Позвонить клиенту']);
    expect(find.text('Задача добавлена в Инбокс'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller?.text, isEmpty);
  });
}

class _FakeInboxRepository implements InboxRepository, InboxVoiceRepository {
  final clips = <InboxVoiceClip>[];
  final voiceTitles = <String>[];

  @override
  Future<String> loadVoiceSource(String taskId, String fileId) async => '';

  @override
  Future<void> createVoice(String title, InboxVoiceClip clip) async {
    voiceTitles.add(title);
    clips.add(clip);
  }

  @override
  Future<String> transcribeVoice(
    String taskId,
    String fileId,
    String language,
  ) async => '';

  final List<String> createdTitles = <String>[];

  @override
  Future<void> completeInboxTask({required String id}) async {}

  @override
  Future<void> createInbox({required String title}) async {
    createdTitles.add(title);
  }

  @override
  Future<List<InboxTaskModel>> getInbox({
    bool archived = true,
    int sort = 1,
  }) async => createdTitles
      .map((title) => InboxTaskModel(id: title, title: title))
      .toList(growable: false);
}
