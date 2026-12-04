import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/features/chat/data/models/chat_conversation_model.dart';
import 'package:jospar/features/chat/presentation/widgets/forward_message_sheet.dart';
import 'package:jospar/features/kanban/presentation/widgets/task_share_sheet.dart';
import 'package:jospar/features/projects/domain/entities/project_task_model.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('task sharing offers messenger and external destinations', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTaskShareSheet(
                context,
                const ProjectTaskModel(
                  id: 'task',
                  projectId: 'project',
                  title: 'Задача',
                  status: 'TODO',
                ),
              ),
              child: const Text('Поделиться'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Поделиться'));
    await tester.pumpAndSettle();
    expect(find.text('В мессенджере Jospar'), findsOneWidget);
    expect(find.text('В другом приложении'), findsOneWidget);
  });

  testWidgets('messenger sharing keeps picker open on failure and retries', (
    tester,
  ) async {
    const target = ChatConversationModel(
      id: 'person',
      threadId: 'dm:me:person',
      title: 'Получатель',
      isChannel: false,
    );
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => ForwardMessageSheet.share(
                  loadTargets: () async => [target],
                  onSend: (selected) async {
                    expect(selected, target);
                    attempts++;
                    if (attempts == 1) throw Exception('offline');
                    return true;
                  },
                ),
              ),
              child: const Text('Открыть'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Получатель'));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось переслать сообщение'), findsOneWidget);
    await tester.tap(find.text('Получатель'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byType(ForwardMessageSheet), findsNothing);
  });
}
