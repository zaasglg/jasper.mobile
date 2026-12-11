import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/inbox/domain/entities/inbox_task_model.dart';
import 'package:jospar/features/inbox/domain/entities/inbox_voice_clip.dart';
import 'package:jospar/features/inbox/domain/repositories/inbox_repository.dart';
import 'package:jospar/features/inbox/domain/repositories/inbox_voice_repository.dart';
import 'package:jospar/features/inbox/presentation/cubit/inbox_cubit.dart';
import 'package:jospar/features/inbox/presentation/widgets/inbox_voice_note.dart';

void main() {
  testWidgets(
    'voice note transcribes only on request in the selected language',
    (tester) async {
      final repository = _VoiceRepository();
      final cubit = InboxCubit(repository);
      addTearDown(cubit.close);
      await tester.pumpWidget(
        BlocProvider.value(
          value: cubit,
          child: const MaterialApp(
            home: Scaffold(
              body: InboxVoiceNote(
                taskId: 'task-1',
                clip: InboxVoiceClip(
                  id: 'voice-1',
                  dataUrl: 'data:audio/mp4;base64,AAAADGZ0eXA=',
                  durationSeconds: 12,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Расшифровать'));
      await tester.pumpAndSettle();
      expect(repository.requests, isEmpty);
      await tester.tap(find.text('Русский'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Қазақша').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Расшифровать'));
      await tester.pumpAndSettle();

      expect(repository.requests, [('task-1', 'voice-1', 'kk')]);
      expect(find.text('Сәлем'), findsOneWidget);
      expect(find.text('Копировать текст'), findsOneWidget);
    },
  );
}

class _VoiceRepository implements InboxRepository, InboxVoiceRepository {
  final requests = <(String, String, String)>[];

  @override
  Future<String> transcribeVoice(
    String taskId,
    String fileId,
    String language,
  ) async {
    requests.add((taskId, fileId, language));
    return 'Сәлем';
  }

  @override
  Future<String> loadVoiceSource(String taskId, String fileId) async => '';

  @override
  Future<void> createVoice(String title, InboxVoiceClip clip) async {}

  @override
  Future<void> completeInboxTask({required String id}) async {}

  @override
  Future<void> createInbox({required String title}) async {}

  @override
  Future<List<InboxTaskModel>> getInbox({
    bool archived = true,
    int sort = 1,
  }) async => [];
}
