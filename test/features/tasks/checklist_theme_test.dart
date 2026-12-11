import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/core/theme/app_theme.dart';
import 'package:jospar/features/tasks/data/models/task_detail_model.dart';
import 'package:jospar/features/tasks/presentation/widgets/task_checklists_editor.dart';

void main() {
  testWidgets('dark checklist and inline input retain dark surfaces', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: TaskChecklistsEditor(
              enabled: true,
              checklists: [
                TaskChecklistModel(
                  id: 'list',
                  name: 'Проверка',
                  items: [
                    TaskChecklistItemModel(id: 'a', text: 'Готово', done: true),
                    TaskChecklistItemModel(id: 'b', text: 'В работе'),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const colors = AppPalette(true);
    // Checklist names are storage only and are not shown.
    expect(find.text('Проверка'), findsNothing);
    final card = tester.widget<Container>(
      find.byKey(const Key('task-checklist-card')),
    );
    expect((card.decoration! as BoxDecoration).color, colors.subtleSurface);
    expect(tester.widget<Text>(find.text('В работе')).style!.color, colors.ink);
    final completed = tester.widget<Text>(find.text('Готово'));
    expect(completed.style!.color, colors.muted);
    expect(completed.style!.decoration, isNull);
    final checkbox = tester.widget<Checkbox>(find.byType(Checkbox).first);
    expect(checkbox.value, isTrue);
    expect(checkbox.shape, isA<CircleBorder>());

    await tester.tap(find.text('Добавить элемент'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration!.fillColor,
      colors.badgeSurface,
    );
    expect(tester.takeException(), isNull);
  });
}
