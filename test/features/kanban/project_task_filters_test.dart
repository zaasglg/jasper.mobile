import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/kanban/domain/entities/project_task_filters.dart';
import 'package:jospar/features/kanban/presentation/cubit/kanban_state.dart';
import 'package:jospar/features/projects/data/models/project_task_dto.dart';
import 'package:jospar/features/tasks/domain/entities/kanban_column_model.dart';

void main() {
  final now = DateTime.utc(2026, 1, 2);
  final dto = ProjectTaskDto.fromJson({
    'id': 'task',
    'projectId': 'project',
    'status': 'TODO',
    'title': 'Report',
    'end': '2026-01-01T23:59:59Z',
    'createdBy': {'id': 'author', 'name': 'Aida'},
    'assignees': [
      {'userId': 'member', 'name': 'Marat'},
    ],
    'epics': [
      {'id': 'epic', 'name': 'Launch'},
    ],
    'detail': {
      'labels': [
        {'id': 'shared', 'text': 'Shared', 'color': '#111111'},
      ],
      'checklists': [
        {
          'sections': [
            {
              'items': [
                {
                  'assigneeIds': ['checklist-member'],
                },
              ],
            },
          ],
        },
      ],
      'personalLabels': {
        'me': [
          {'id': 'mine', 'text': 'Mine', 'color': '#222222'},
        ],
        'other': [
          {'id': 'other', 'text': 'Private', 'color': '#333333'},
        ],
      },
    },
  });
  final task = dto.toEntity();

  test('board DTO preserves the creator name and id', () {
    expect(task.creator?.name, 'Aida');
    expect(task.copyWith(title: 'Updated').creator?.userId, 'author');
    expect(
      ProjectTaskDto.fromJson(
        ProjectTaskDto.fromEntity(task).toJson(),
      ).toEntity(),
      task,
    );
    expect(
      ProjectTaskDto.fromJson({'createdById': 'legacy'}).creator?.userId,
      'legacy',
    );
  });

  test(
    'filters combine groups, match any selected member, and respect owner',
    () {
      const filters = ProjectTaskFilters(
        overdue: true,
        completion: TaskCompletionFilter.undone,
        assigneeIds: {'member', 'another'},
        creatorIds: {'author'},
        epicIds: {'epic'},
        labelColors: {'#111111'},
        personalLabelColors: {'#222222'},
      );
      expect(filters.matches(task, now, 'me'), isTrue);
      expect(filters.matches(task, now, 'other'), isFalse);
      expect(filters.matches(task, now, null), isFalse);
      expect(filters.matches(task.copyWith(progress: 100), now, 'me'), isFalse);
      expect(
        filters.copyWith(noDeadline: true).matches(task, now, 'me'),
        isFalse,
      );
      expect(
        filters.copyWith(noAssignees: true).matches(task, now, 'me'),
        isFalse,
      );
      expect(filters.copyWith(noEpic: true).matches(task, now, 'me'), isFalse);
      expect(
        const ProjectTaskFilters(noDeadline: true).matches(task, now, 'me'),
        isFalse,
      );
      expect(ProjectTaskFilters.personalLabels(task, 'me').single.text, 'Mine');
    },
  );

  test('participants can match a checklist section assignment', () {
    const filters = ProjectTaskFilters(assigneeIds: {'checklist-member'});
    expect(filters.matches(task, now, null), isTrue);
  });

  test(
    'board search composes with completion using progress, not the column',
    () {
      const column = KanbanColumnModel(
        id: 'todo',
        name: 'Todo',
        statusMap: 'TODO',
        order: 0,
      );
      final state = KanbanState(
        columns: const [column],
        tasks: [
          task,
          task.copyWith(id: 'done', title: 'Report completed', progress: 100),
        ],
        search: 'report',
        filters: const ProjectTaskFilters(
          completion: TaskCompletionFilter.done,
        ),
      );
      expect(state.tasksFor(column).single.id, 'done');
      expect(state.copyWith(search: 'missing').tasksFor(column), isEmpty);
    },
  );
}
