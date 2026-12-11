import 'package:jospar/features/projects/domain/entities/project_task_cover.dart';
import 'package:jospar/features/projects/domain/entities/project_task_detail_snapshot.dart';
import 'package:jospar/features/projects/domain/entities/project_task_model.dart';
import 'package:jospar/features/projects/data/models/project_task_dto.dart';
import 'package:jospar/features/projects/domain/entities/task_epic_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/features/kanban/data/models/card_view_settings.dart';
import 'package:jospar/features/kanban/presentation/widgets/task_card.dart';
import 'package:jospar/features/tasks/domain/entities/task_label_model.dart';

void main() {
  test(
    'settings round trip, tolerate unknown fields and keep new fields visible',
    () {
      final settings = const CardViewSettings()
          .toggle(CardField.id)
          .toggle(CardField.checklists);
      expect(CardViewSettings.fromJson(settings.toJson()), settings);
      expect(settings.shows(CardField.files), isTrue);
      expect(settings.toggle(CardField.id).shows(CardField.id), isTrue);
      expect(
        CardViewSettings.fromJson({
          'hidden': ['unknown'],
        }).hidden,
        isEmpty,
      );
    },
  );

  test('parses cover and resource counts and preserves them in copies', () {
    final task = ProjectTaskDto.fromJson({
      'detail': {
        'cover': {'type': 'color', 'color': '#123456'},
      },
      'resources': [
        {'id': 'r'},
      ],
    }).toEntity();
    expect(task.cover!.color, '#123456');
    expect(task.resourceCount, 1);
    expect(
      ProjectTaskDto.fromJson(
        ProjectTaskDto.fromEntity(task).toJson(),
      ).toEntity(),
      task,
    );
    expect(task.copyWith(title: 'Новое имя').resourceCount, 1);
  });

  testWidgets('card timing uses exact minutes and respects the task setting', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    Future<void> show(int? minutes, {bool enabled = true, int elapsedMs = 0}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TaskCard(
                task: ProjectTaskDto.fromJson({
                  'id': 't',
                  'est': 1,
                  'isTimingEnabled': enabled,
                  'timerElapsedMs': elapsedMs,
                  'detail': {'estimateMinutes': ?minutes},
                }).toEntity(),
              ),
            ),
          ),
        );
    await show(0, elapsedMs: 61000);
    expect(find.text('1 мин'), findsNothing);
    await show(null);
    expect(find.text('60 мин'), findsNothing);
    await show(30);
    expect(find.text('30 мин'), findsOneWidget);
    await show(1);
    expect(find.text('1 мин'), findsOneWidget);
    await show(30, enabled: false, elapsedMs: 61000);
    expect(find.text('30 мин'), findsNothing);
  });

  testWidgets('card elements hide independently, including personal labels', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    const task = ProjectTaskModel(
      id: 'internal',
      displayId: 'P-1',
      projectId: 'p',
      status: 'TODO',
      title: 'Название',
      checklistTotal: 2,
      checklistCompleted: 1,
      fileCount: 3,
      commentCount: 4,
      resourceCount: 2,
      estimate: 1,
      detail: ProjectTaskDetailSnapshot(
        unknownDetailFields: {'estimateMinutes': 60},
        cover: ProjectTaskCover(type: 'color', color: '#123456'),
      ),
      epics: [TaskEpicModel(id: 'e', name: 'Эпик')],
      labels: [
        TaskLabelModel(id: 'l', text: 'Общая'),
        TaskLabelModel(id: 'p', text: 'Личная', isPersonal: true),
      ],
    );
    Widget card(CardViewSettings settings) => MaterialApp(
      home: Scaffold(
        body: TaskCard(task: task, cardView: settings),
      ),
    );
    await tester.pumpWidget(card(const CardViewSettings()));
    expect(find.text('P-1'), findsOneWidget);
    expect(find.text('Общая'), findsOneWidget);
    expect(find.text('Личная'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('60 мин'), findsOneWidget);
    await tester.pumpWidget(
      card(const CardViewSettings(hidden: {CardField.labels})),
    );
    expect(find.text('Общая'), findsNothing);
    expect(find.text('Личная'), findsOneWidget);
    await tester.pumpWidget(
      card(CardViewSettings(hidden: CardField.values.toSet())),
    );
    for (final text in ['P-1', 'Эпик', 'Личная', '1/2', '60 мин']) {
      expect(find.text(text), findsNothing);
    }
    expect(find.text('Название'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
