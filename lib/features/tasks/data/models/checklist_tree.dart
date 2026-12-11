import 'task_detail_model.dart';

/// One level of nesting, as in the web client: parent -> child.
const defaultChecklistName = 'Чек-лист';

typedef ChecklistRow = ({
  TaskChecklistItemModel item,
  bool isChild,
  int childCount,
});

/// A deeper saved element moves up under its top parent.
List<TaskChecklistItemModel> limitNesting(List<TaskChecklistItemModel> items) {
  final byId = {for (final item in items) item.id: item};
  return [for (final item in items) _underTopParent(item, byId)];
}

TaskChecklistItemModel _underTopParent(
  TaskChecklistItemModel item,
  Map<String, TaskChecklistItemModel> byId,
) {
  final seen = {item.id};
  var top = byId[item.parentId];
  while (top != null &&
      byId.containsKey(top.parentId) &&
      !seen.contains(top.id)) {
    seen.add(top.id);
    top = byId[top.parentId];
  }
  return top == null || seen.contains(top.id) || top.id == item.parentId
      ? item
      : item.copyWith(parentId: top.id);
}

/// Parent id of an element that is shown as a child; broken links are roots.
String? _parentOf(
  TaskChecklistItemModel item,
  Map<String, TaskChecklistItemModel> byId,
) {
  final parent = byId[item.parentId];
  return parent == null || byId.containsKey(parent.parentId) ? null : parent.id;
}

Map<String?, List<TaskChecklistItemModel>> _groups(
  List<TaskChecklistItemModel> items,
) {
  final flat = limitNesting(items);
  final byId = {for (final item in flat) item.id: item};
  final groups = <String?, List<TaskChecklistItemModel>>{};
  for (final item in flat) {
    groups.putIfAbsent(_parentOf(item, byId), () => []).add(item);
  }
  return groups;
}

/// Display order: every parent followed by its children.
List<ChecklistRow> checklistRows(
  List<TaskChecklistItemModel> items, {
  Set<String> collapsed = const {},
}) {
  final groups = _groups(items);
  return [
    for (final item in groups[null] ?? const <TaskChecklistItemModel>[]) ...[
      (item: item, isChild: false, childCount: groups[item.id]?.length ?? 0),
      if (!collapsed.contains(item.id))
        for (final child in groups[item.id] ?? const <TaskChecklistItemModel>[])
          (item: child, isChild: true, childCount: 0),
    ],
  ];
}

List<TaskChecklistItemModel> removeItemTree(
  List<TaskChecklistItemModel> items,
  String itemId,
) {
  final removed = {
    itemId,
    for (final child in _groups(items)[itemId] ?? const []) child.id,
  };
  return items.where((item) => !removed.contains(item.id)).toList();
}

/// Swaps an element with its neighbour on the same level.
List<TaskChecklistItemModel> moveSibling(
  List<TaskChecklistItemModel> items,
  String itemId,
  int direction,
) {
  for (final siblings in _groups(items).values) {
    final index = siblings.indexWhere((item) => item.id == itemId);
    if (index < 0) continue;
    final target = index + direction;
    if (target < 0 || target >= siblings.length) return items;
    final otherId = siblings[target].id;
    final from = items.indexWhere((item) => item.id == itemId);
    final to = items.indexWhere((item) => item.id == otherId);
    return [...items]
      ..[from] = items[to]
      ..[to] = items[from];
  }
  return items;
}
