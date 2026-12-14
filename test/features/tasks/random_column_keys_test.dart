import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/kanban/domain/utils/kanban_utils.dart';
import 'package:jospar/features/tasks/data/models/kanban_column_dto.dart';
import 'package:jospar/features/tasks/domain/utils/task_column_label.dart';

/// New boards use random column keys that carry no meaning.
void main() {
  final columns = [
    for (final (key, name) in [
      ('COL_08ECC333756C', 'Backlog'),
      ('COL_6EE5982D5DB2', 'Готово'),
    ])
      KanbanColumnDto.fromJson({
        'id': key,
        'name': name,
        'statusMap': key,
        'projectId': 'p',
      }).toEntity(),
  ];

  test('shows the column name for a random key', () {
    expect(
      taskColumnLabel('COL_6EE5982D5DB2', columns: columns),
      'Готово',
    );
  });

  test('never shows the key of a column that is gone', () {
    expect(
      taskColumnLabel('COL_ADD469784132', columns: columns),
      'Колонка недоступна',
    );
    expect(
      taskColumnLabel('COL_ADD469784132', name: 'COL_ADD469784132'),
      'Колонка недоступна',
    );
  });

  test('groups board tasks under random keys', () {
    expect(groupKanbanTasks(columns, const []).keys, [
      'COL_08ECC333756C',
      'COL_6EE5982D5DB2',
    ]);
  });
}
