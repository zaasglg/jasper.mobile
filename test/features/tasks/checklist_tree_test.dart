import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/tasks/data/models/task_detail_model.dart';

TaskChecklistItemModel _item(String id, [String? parentId]) =>
    TaskChecklistItemModel(id: id, text: id, parentId: parentId);

List<String> _rows(
  List<TaskChecklistItemModel> items, [
  Set<String> collapsed = const {},
]) => [
  for (final row in checklistRows(items, collapsed: collapsed))
    '${row.isChild ? '-' : ''}${row.item.id}',
];

void main() {
  test('parentId survives parsing and saving, and is omitted for roots', () {
    final child = TaskChecklistItemModel.fromJson(const {
      'id': 'b',
      'text': 'B',
      'parentId': 'a',
    });
    expect(child.parentId, 'a');
    expect(child.toJson()['parentId'], 'a');
    expect(child.copyWith(done: true).parentId, 'a');
    expect(
      child.copyWith(parentId: null).toJson().containsKey('parentId'),
      isFalse,
    );
    expect(_item('a').toJson().containsKey('parentId'), isFalse);
  });

  test('saved data deeper than one level moves under the top parent', () {
    final detail = TaskDetailModel.fromJson(const {
      'checklists': [
        {
          'id': 'list',
          'name': 'Старый',
          'items': [
            {'id': 'a', 'text': 'A'},
            {'id': 'b', 'text': 'B', 'parentId': 'a'},
            {'id': 'c', 'text': 'C', 'parentId': 'b'},
          ],
          'sections': [
            {
              'id': 's',
              'name': 'Раздел',
              'items': [
                {'id': 'd', 'text': 'D'},
                {'id': 'e', 'text': 'E', 'parentId': 'd'},
                {'id': 'f', 'text': 'F', 'parentId': 'e'},
              ],
            },
          ],
        },
      ],
    });
    final list = detail.checklists.single;
    expect(list.items.last.parentId, 'a');
    expect(list.sections.single.items.last.parentId, 'd');
  });

  test('children follow their parent, broken links become top level', () {
    final items = [
      _item('a'),
      _item('b'),
      _item('a1', 'a'),
      _item('orphan', 'gone'),
      _item('x', 'y'),
      _item('y', 'x'),
    ];
    expect(_rows(items), ['a', '-a1', 'b', 'orphan', 'x', 'y']);
    expect(_rows(items, {'a'}), ['a', 'b', 'orphan', 'x', 'y']);
    expect(checklistRows(items).first.childCount, 1);
  });

  test('removing a parent removes its children', () {
    final items = [_item('a'), _item('a1', 'a'), _item('b')];
    expect(removeItemTree(items, 'a').map((item) => item.id), ['b']);
    expect(removeItemTree(items, 'a1').map((item) => item.id), ['a', 'b']);
  });

  test('moving reorders only siblings', () {
    final items = [_item('a'), _item('a1', 'a'), _item('b'), _item('a2', 'a')];
    expect(_rows(moveSibling(items, 'b', -1)), ['b', 'a', '-a1', '-a2']);
    expect(_rows(moveSibling(items, 'a2', -1)), ['a', '-a2', '-a1', 'b']);
    expect(moveSibling(items, 'a1', -1), items);
  });
}
