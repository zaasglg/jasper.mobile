import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/tasks/data/models/task_detail_model.dart';

void main() {
  test('collects web comment attachments without duplicating task files', () {
    final detail = TaskDetailModel.fromJson({
      'files': [
        {
          'id': 'file',
          'name': 'photo.png',
          'dataUrl': 'https://files.example/photo?first#orbita-r2=ref',
        },
      ],
      'comments': [
        {
          'id': 'comment',
          'text': '',
          'author': 'Author',
          'files': [
            {
              'name': 'photo.png',
              'dataUrl': 'https://files.example/photo?second#orbita-r2=ref',
            },
            {
              'name': 'document.pdf',
              'type': 'application/pdf',
              'size': '1,5 MB',
              'dataUrl': 'data:application/pdf;base64,SGk=',
            },
          ],
        },
      ],
    });
    expect(detail.comments.single.files, hasLength(2));
    expect(detail.filesWithCommentAttachments.map((file) => file.name), [
      'photo.png',
      'document.pdf',
    ]);
    final document = detail.filesWithCommentAttachments.last;
    expect(document.id, 'cfile__comment__1');
    expect(document.size, 1572864);
    expect(document.uploadedByName, 'Author');
    expect(detail.toJson()['files'], hasLength(1));
  });

  test('clearing checklist metadata overrides raw server values', () {
    final item = TaskChecklistItemModel.fromJson({
      'id': 'one',
      'text': 'Пункт',
      'dueDate': '2026-10-17',
      'assigneeIds': ['user'],
      'custom': 'keep',
    });
    final cleared = item.copyWith(dueDate: null, assigneeIds: []).toJson();
    expect(cleared['dueDate'], isNull);
    expect(cleared['assigneeIds'], isEmpty);
    expect(cleared['custom'], 'keep');
    expect(item.copyWith(text: 'Новое').dueDate, item.dueDate);
    final list = TaskChecklistModel.fromJson({
      'id': 'list',
      'name': 'Список',
      'sections': [
        {'id': 'section', 'name': 'Раздел'},
      ],
    });
    expect(list.copyWith(sections: []).toJson()['sections'], isEmpty);
  });

  test('parses task detail, resources, comments, and checklist progress', () {
    final payload = TaskDetailsPayload.fromJson(<String, dynamic>{
      'id': 'task-1',
      'displayId': 'OPB-42',
      'projectId': 'project-1',
      'title': 'Новая задача',
      'status': 'TODO',
      'resources': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'resource-1',
          'name': 'Бюджет',
          'planValue': '1000',
          'factValue': '500',
          'order': 0,
        },
      ],
      'detail': <String, dynamic>{
        'description': 'Описание',
        'cover': <String, dynamic>{'type': 'color', 'color': '#fff'},
        'estimateMinutes': 90,
        'comments': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'comment-1',
            'author': 'Данияр',
            'text': 'Привет',
            'reactions': <Map<String, dynamic>>[
              <String, dynamic>{'emoji': '👍', 'count': 1},
            ],
          },
        ],
        'checklists': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'checklist-1',
            'name': 'Релиз',
            'items': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'one', 'text': 'Готово', 'done': true},
              <String, dynamic>{'id': 'two', 'text': 'Тест', 'done': false},
            ],
          },
        ],
      },
    });

    expect(payload.task.displayId, 'OPB-42');
    expect(payload.resources.single.ratio, 0.5);
    expect(payload.detail.description, 'Описание');
    expect(payload.detail.estimateMinutes, 90);
    expect(payload.detail.comments.single.author, 'Данияр');
    expect(payload.detail.checklistCompleted, 1);
    expect(payload.detail.checklistTotal, 2);
    expect(payload.detail.checklistProgress, 0.5);

    final serialized = payload.detail.toJson();
    expect(serialized['cover'], isA<Map<Object?, Object?>>());
    final comments = serialized['comments']! as List<dynamic>;
    expect((comments.single as Map<String, dynamic>)['reactions'], isNotNull);
  });

  test('filters soft-deleted comments and supports legacy checklist', () {
    final detail = TaskDetailModel.fromJson(<String, dynamic>{
      'comments': <Map<String, dynamic>>[
        <String, dynamic>{'id': 'active', 'author': 'A', 'text': 'Visible'},
        <String, dynamic>{
          'id': 'deleted',
          'author': 'B',
          'text': 'Hidden',
          'deletedAt': '2026-09-04T10:00:00Z',
        },
      ],
      'checklist': <Map<String, dynamic>>[
        <String, dynamic>{'id': 'legacy', 'text': 'Old', 'done': false},
      ],
    });

    expect(detail.comments.map((comment) => comment.id), <String>['active']);
    expect(detail.checklists.single.name, 'Чек-лист');
    expect(detail.checklistTotal, 1);
  });
}
