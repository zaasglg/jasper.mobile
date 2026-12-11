import '../../domain/entities/task_resource_model.dart';
export '../../domain/entities/task_resource_model.dart';
import 'checklist_tree.dart';
export 'checklist_tree.dart';
import '../../../projects/domain/entities/project_task_model.dart';
import '../../../projects/data/models/project_task_dto.dart';
import 'task_label_dto.dart';
import 'package:equatable/equatable.dart';

import '../../domain/entities/task_label_model.dart';

const _unchangedChecklistValue = Object();

class TaskDetailsPayload extends Equatable {
  const TaskDetailsPayload({
    required this.task,
    required this.detail,
    this.resources = const <TaskResourceModel>[],
  });

  factory TaskDetailsPayload.fromJson(Map<String, dynamic> json) {
    final rawDetail = json['detail'];
    return TaskDetailsPayload(
      task: ProjectTaskDto.fromJson(json).toEntity(),
      detail: rawDetail is Map
          ? TaskDetailModel.fromJson(Map<String, dynamic>.from(rawDetail))
          : const TaskDetailModel(),
      resources: _modelList(json['resources'], TaskResourceModel.fromJson),
    );
  }

  final ProjectTaskModel task;
  final TaskDetailModel detail;
  final List<TaskResourceModel> resources;

  TaskDetailsPayload copyWith({
    ProjectTaskModel? task,
    TaskDetailModel? detail,
    List<TaskResourceModel>? resources,
  }) {
    return TaskDetailsPayload(
      task: task ?? this.task,
      detail: detail ?? this.detail,
      resources: resources ?? this.resources,
    );
  }

  @override
  List<Object?> get props => <Object?>[task, detail, resources];
}

class TaskDetailModel extends Equatable {
  const TaskDetailModel({
    this.description = '',
    this.checklists = const <TaskChecklistModel>[],
    this.comments = const <TaskCommentModel>[],
    this.files = const <TaskFileModel>[],
    this.labels = const <TaskLabelModel>[],
    this.estimateMinutes,
    this.raw = const <String, Object?>{},
  });

  factory TaskDetailModel.fromJson(Map<String, dynamic> json) {
    final rawChecklists = json['checklists'];
    final legacyChecklist = json['checklist'];
    final checklists = rawChecklists is List
        ? _modelList(rawChecklists, TaskChecklistModel.fromJson)
        : legacyChecklist is List
        ? <TaskChecklistModel>[
            TaskChecklistModel(
              id: 'legacy-checklist',
              name: 'Чек-лист',
              items: limitNesting(
                _modelList(legacyChecklist, TaskChecklistItemModel.fromJson),
              ),
            ),
          ]
        : const <TaskChecklistModel>[];

    return TaskDetailModel(
      description: json['description']?.toString() ?? '',
      checklists: checklists,
      comments: _modelList(
        json['comments'],
        TaskCommentModel.fromJson,
      ).where((comment) => !comment.isDeleted).toList(growable: false),
      files: _modelList(json['files'], TaskFileModel.fromJson),
      labels: _modelList(
        json['labels'],
        (json) => TaskLabelDto.fromJson(json).toEntity(),
      ),
      estimateMinutes: json['estimateMinutes'] is num
          ? (json['estimateMinutes'] as num).round()
          : int.tryParse(json['estimateMinutes']?.toString() ?? ''),
      raw: Map<String, Object?>.from(json),
    );
  }

  final String description;
  final List<TaskChecklistModel> checklists;
  final List<TaskCommentModel> comments;
  final List<TaskFileModel> files;
  final List<TaskLabelModel> labels;
  final int? estimateMinutes;
  final Map<String, Object?> raw;

  List<TaskFileModel> get filesWithCommentAttachments {
    final seen = files.map((file) => file._attachmentIdentity).toSet();
    return [
      ...files,
      for (final comment in comments)
        if (!comment.isDeleted)
          for (final file in comment.files)
            if (file.type != 'task-link' && seen.add(file._attachmentIdentity))
              file.copyWith(
                uploadedByName: file.uploadedByName ?? comment.author,
                uploadedAt: file.uploadedAt ?? DateTime.tryParse(comment.time),
              ),
    ];
  }

  int get checklistTotal =>
      checklists.fold<int>(0, (total, checklist) => total + checklist.total);

  int get checklistCompleted => checklists.fold<int>(
    0,
    (total, checklist) => total + checklist.completed,
  );

  double get checklistProgress =>
      checklistTotal == 0 ? 0 : checklistCompleted / checklistTotal;

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...raw,
    'description': description,
    'checklists': checklists
        .map((item) => item.toJson())
        .toList(growable: false),
    'comments': comments.map((item) => item.toJson()).toList(growable: false),
    'files': files.map((item) => item.toJson()).toList(growable: false),
    'labels': labels
        .map((item) => TaskLabelDto.fromEntity(item).toJson())
        .toList(growable: false),
    if (estimateMinutes != null) 'estimateMinutes': estimateMinutes,
  };

  TaskDetailModel copyWith({
    String? description,
    List<TaskChecklistModel>? checklists,
    List<TaskCommentModel>? comments,
    List<TaskFileModel>? files,
    List<TaskLabelModel>? labels,
    int? estimateMinutes,
    Map<String, Object?>? raw,
  }) {
    return TaskDetailModel(
      description: description ?? this.description,
      checklists: checklists ?? this.checklists,
      comments: comments ?? this.comments,
      files: files ?? this.files,
      labels: labels ?? this.labels,
      estimateMinutes: estimateMinutes ?? this.estimateMinutes,
      raw: raw ?? this.raw,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    description,
    checklists,
    comments,
    files,
    labels,
    estimateMinutes,
    raw,
  ];
}

class TaskChecklistModel extends Equatable {
  const TaskChecklistModel({
    required this.id,
    required this.name,
    this.items = const <TaskChecklistItemModel>[],
    this.sections = const <TaskChecklistSectionModel>[],
    this.raw = const <String, Object?>{},
  });

  factory TaskChecklistModel.fromJson(Map<String, dynamic> json) {
    return TaskChecklistModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Чек-лист',
      items: limitNesting(
        _modelList(json['items'], TaskChecklistItemModel.fromJson),
      ),
      sections: _modelList(
        json['sections'],
        TaskChecklistSectionModel.fromJson,
      ),
      raw: Map<String, Object?>.from(json),
    );
  }

  final String id;
  final String name;
  final List<TaskChecklistItemModel> items;
  final List<TaskChecklistSectionModel> sections;
  final Map<String, Object?> raw;

  Iterable<TaskChecklistItemModel> get allItems sync* {
    yield* items;
    for (final section in sections) {
      yield* section.items;
    }
  }

  int get total => allItems.length;
  int get completed => allItems.where((item) => item.done).length;
  double get progress => total == 0 ? 0 : completed / total;

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...raw,
    'id': id,
    'name': name,
    'items': items.map((item) => item.toJson()).toList(growable: false),
    'sections': sections.map((item) => item.toJson()).toList(growable: false),
  };

  TaskChecklistModel copyWith({
    String? id,
    String? name,
    List<TaskChecklistItemModel>? items,
    List<TaskChecklistSectionModel>? sections,
    Map<String, Object?>? raw,
  }) {
    return TaskChecklistModel(
      id: id ?? this.id,
      name: name ?? this.name,
      items: items ?? this.items,
      sections: sections ?? this.sections,
      raw: raw ?? this.raw,
    );
  }

  @override
  List<Object?> get props => <Object?>[id, name, items, sections, raw];
}

class TaskChecklistSectionModel extends Equatable {
  const TaskChecklistSectionModel({
    required this.id,
    required this.name,
    this.items = const <TaskChecklistItemModel>[],
    this.raw = const <String, Object?>{},
  });

  factory TaskChecklistSectionModel.fromJson(Map<String, dynamic> json) {
    return TaskChecklistSectionModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Раздел',
      items: limitNesting(
        _modelList(json['items'], TaskChecklistItemModel.fromJson),
      ),
      raw: Map<String, Object?>.from(json),
    );
  }

  final String id;
  final String name;
  final List<TaskChecklistItemModel> items;
  final Map<String, Object?> raw;

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...raw,
    'id': id,
    'name': name,
    'items': items.map((item) => item.toJson()).toList(growable: false),
  };

  TaskChecklistSectionModel copyWith({
    String? id,
    String? name,
    List<TaskChecklistItemModel>? items,
    Map<String, Object?>? raw,
  }) {
    return TaskChecklistSectionModel(
      id: id ?? this.id,
      name: name ?? this.name,
      items: items ?? this.items,
      raw: raw ?? this.raw,
    );
  }

  @override
  List<Object?> get props => <Object?>[id, name, items, raw];
}

class TaskChecklistItemModel extends Equatable {
  const TaskChecklistItemModel({
    required this.id,
    required this.text,
    this.done = false,
    this.dueDate,
    this.assigneeIds = const <String>[],
    this.parentId,
    this.raw = const <String, Object?>{},
  });

  factory TaskChecklistItemModel.fromJson(Map<String, dynamic> json) {
    return TaskChecklistItemModel(
      id: json['id']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      done: json['done'] == true,
      dueDate: _parseDate(json['dueDate']),
      assigneeIds: _stringList(json['assigneeIds']),
      parentId: json['parentId'] == json['id']
          ? null
          : _optionalString(json['parentId']),
      raw: Map<String, Object?>.from(json),
    );
  }

  final String id;
  final String text;
  final bool done;
  final DateTime? dueDate;
  final List<String> assigneeIds;
  final String? parentId;
  final Map<String, Object?> raw;

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...Map.of(raw)..remove('parentId'),
    if (parentId != null) 'parentId': parentId,
    'id': id,
    'text': text,
    'done': done,
    'dueDate': dueDate?.toIso8601String(),
    'assigneeIds': assigneeIds,
  };

  TaskChecklistItemModel copyWith({
    String? id,
    String? text,
    bool? done,
    Object? dueDate = _unchangedChecklistValue,
    List<String>? assigneeIds,
    Object? parentId = _unchangedChecklistValue,
    Map<String, Object?>? raw,
  }) {
    return TaskChecklistItemModel(
      id: id ?? this.id,
      text: text ?? this.text,
      done: done ?? this.done,
      dueDate: identical(dueDate, _unchangedChecklistValue)
          ? this.dueDate
          : dueDate as DateTime?,
      assigneeIds: assigneeIds ?? this.assigneeIds,
      parentId: identical(parentId, _unchangedChecklistValue)
          ? this.parentId
          : parentId as String?,
      raw: raw ?? this.raw,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    id,
    text,
    done,
    dueDate,
    assigneeIds,
    parentId,
    raw,
  ];
}

class TaskCommentModel extends Equatable {
  const TaskCommentModel({
    required this.id,
    required this.author,
    required this.text,
    this.authorId,
    this.time = '',
    this.isPinned = false,
    this.deletedAt,
    this.raw = const <String, Object?>{},
  });

  factory TaskCommentModel.fromJson(Map<String, dynamic> json) {
    return TaskCommentModel(
      id: json['id']?.toString() ?? '',
      author: json['author']?.toString() ?? 'Пользователь',
      authorId: _optionalString(json['authorId']),
      time: json['time']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      isPinned:
          json['isPinned'] == true ||
          json['is_pinned'] == true ||
          json['pinnedAt'] != null ||
          json['pinned_at'] != null,
      deletedAt: _parseDate(json['deletedAt'] ?? json['deleted_at']),
      raw: Map<String, Object?>.from(json),
    );
  }

  final String id;
  final String author;
  final String? authorId;
  final String time;
  final String text;
  final bool isPinned;
  final DateTime? deletedAt;
  final Map<String, Object?> raw;

  List<TaskFileModel> get files =>
      _modelList(raw['files'], TaskFileModel.fromJson)
          .asMap()
          .entries
          .map(
            (entry) => entry.value.copyWith(id: 'cfile__${id}__${entry.key}'),
          )
          .toList();

  bool get isEdited => raw['edited'] == true;

  bool withinActionWindow(DateTime now) {
    final sentAt = DateTime.tryParse(time);
    if (sentAt == null || sentAt.isAfter(now)) return false;
    return now.difference(sentAt) < const Duration(hours: 1) &&
        !isDeleted &&
        raw['call'] == null &&
        raw['audioDataUrl'] == null &&
        !text.startsWith('[[audio:');
  }

  List<Map<String, Object?>> get reactions => _modelList(
    raw['reactions'],
    (value) => Map<String, Object?>.from(value),
  ).where((reaction) => reaction['emoji'] is String).toList();

  bool get isDeleted => deletedAt != null;

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...raw,
    'id': id,
    'author': author,
    if (authorId != null) 'authorId': authorId,
    'time': time,
    'text': text,
    if (isPinned) 'isPinned': true,
    if (deletedAt != null) 'deletedAt': deletedAt!.toIso8601String(),
  };

  TaskCommentModel copyWith({
    String? id,
    String? author,
    String? authorId,
    String? time,
    String? text,
    bool? isPinned,
    DateTime? deletedAt,
    Map<String, Object?>? raw,
  }) {
    return TaskCommentModel(
      id: id ?? this.id,
      author: author ?? this.author,
      authorId: authorId ?? this.authorId,
      time: time ?? this.time,
      text: text ?? this.text,
      isPinned: isPinned ?? this.isPinned,
      deletedAt: deletedAt ?? this.deletedAt,
      raw: raw ?? this.raw,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    id,
    author,
    authorId,
    time,
    text,
    isPinned,
    deletedAt,
    raw,
  ];
}

class TaskFileModel extends Equatable {
  const TaskFileModel({
    required this.id,
    required this.name,
    this.size = 0,
    this.type = '',
    this.dataUrl,
    this.uploadedByName,
    this.uploadedAt,
    this.raw = const <String, Object?>{},
  });

  factory TaskFileModel.fromJson(Map<String, dynamic> json) {
    return TaskFileModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      size: _parseFileSize(json['size']),
      type: json['type']?.toString() ?? '',
      dataUrl: _optionalString(json['dataUrl']) ?? _optionalString(json['url']),
      uploadedByName: _optionalString(json['uploadedByName']),
      uploadedAt: _parseDate(json['uploadedAt']),
      raw: Map<String, Object?>.from(json),
    );
  }

  final String id;
  final String name;
  final int size;
  final String type;
  final String? dataUrl;
  final String? uploadedByName;
  final DateTime? uploadedAt;
  final Map<String, Object?> raw;

  (String, Object) get _attachmentIdentity {
    final source = dataUrl;
    if (source == null) return (name, size);
    final referenceAt = source.indexOf('#orbita-r2=');
    return (name, referenceAt >= 0 ? source.substring(referenceAt) : source);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    ...raw,
    'id': id,
    'name': name,
    'size': size,
    'type': type,
    if (dataUrl != null) 'dataUrl': dataUrl,
    if (uploadedByName != null) 'uploadedByName': uploadedByName,
    if (uploadedAt != null) 'uploadedAt': uploadedAt!.toIso8601String(),
  };

  TaskFileModel copyWith({
    String? id,
    String? name,
    int? size,
    String? type,
    String? dataUrl,
    String? uploadedByName,
    DateTime? uploadedAt,
    Map<String, Object?>? raw,
  }) {
    return TaskFileModel(
      id: id ?? this.id,
      name: name ?? this.name,
      size: size ?? this.size,
      type: type ?? this.type,
      dataUrl: dataUrl ?? this.dataUrl,
      uploadedByName: uploadedByName ?? this.uploadedByName,
      uploadedAt: uploadedAt ?? this.uploadedAt,
      raw: raw ?? this.raw,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    id,
    name,
    size,
    type,
    dataUrl,
    uploadedByName,
    uploadedAt,
    raw,
  ];
}

class TaskHistoryEntryModel extends Equatable {
  const TaskHistoryEntryModel({
    required this.id,
    required this.type,
    required this.createdAt,
    this.actorName,
    this.fromValue,
    this.toValue,
    this.subjectName,
  });

  factory TaskHistoryEntryModel.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['meta'];
    final meta = rawMeta is Map
        ? Map<String, dynamic>.from(rawMeta)
        : const <String, dynamic>{};
    return TaskHistoryEntryModel(
      id: json['id']?.toString() ?? '',
      type: json['type']?.toString() ?? 'task_updated',
      actorName: _optionalString(json['actorName']),
      createdAt:
          _parseDate(json['createdAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      fromValue: _optionalString(meta['from'] ?? meta['old_value']),
      toValue: _optionalString(meta['to'] ?? meta['new_value']),
      subjectName: _optionalString(meta['name'] ?? meta['label']),
    );
  }

  final String id;
  final String type;
  final String? actorName;
  final DateTime createdAt;
  final String? fromValue;
  final String? toValue;
  final String? subjectName;

  TaskHistoryEntryModel copyWith({
    String? id,
    String? type,
    String? actorName,
    DateTime? createdAt,
    String? fromValue,
    String? toValue,
    String? subjectName,
  }) {
    return TaskHistoryEntryModel(
      id: id ?? this.id,
      type: type ?? this.type,
      actorName: actorName ?? this.actorName,
      createdAt: createdAt ?? this.createdAt,
      fromValue: fromValue ?? this.fromValue,
      toValue: toValue ?? this.toValue,
      subjectName: subjectName ?? this.subjectName,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    id,
    type,
    actorName,
    createdAt,
    fromValue,
    toValue,
    subjectName,
  ];
}

List<T> _modelList<T>(
  dynamic value,
  T Function(Map<String, dynamic>) fromJson,
) {
  if (value is! List) return <T>[];
  return value
      .whereType<Map>()
      .map((item) => fromJson(Map<String, dynamic>.from(item)))
      .toList(growable: false);
}

List<String> _stringList(dynamic value) {
  if (value is! List) return const <String>[];
  return value.map((item) => item.toString()).toList(growable: false);
}

String? _optionalString(dynamic value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}

int _parseFileSize(dynamic value) {
  if (value is num) return _parseInt(value);
  final match = RegExp(
    r'^([\d]+(?:[.,]\d+)?)\s*([a-zа-я]+)?$',
    caseSensitive: false,
  ).firstMatch(value?.toString().trim() ?? '');
  if (match == null) return 0;
  final amount = double.tryParse(match[1]!.replaceAll(',', '.'));
  if (amount == null || !amount.isFinite) return 0;
  final scale = switch (match[2]?.toLowerCase()) {
    'kb' || 'kib' || 'кб' => 1024,
    'mb' || 'mib' || 'мб' => 1024 * 1024,
    'gb' || 'gib' || 'гб' => 1024 * 1024 * 1024,
    _ => 1,
  };
  final bytes = amount * scale;
  return bytes.isFinite ? bytes.round() : 0;
}

int _parseInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
