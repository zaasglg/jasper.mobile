import '../../profile/domain/entities/user_profile.dart';
import '../../workspaces/domain/entities/workspace_model.dart';
import '../../../core/auth/auth_session.dart';
import '../../dashboard/data/mentions_read_storage.dart';
import '../../profile/domain/repositories/profile_repository.dart';
import '../../workspaces/domain/repositories/workspace_repository.dart';
import 'dart:convert';
import '../../chat/data/models/chat_message_model.dart';
import 'package:dio/dio.dart';
import 'package:equatable/equatable.dart';
import '../../../core/storage/workspace_selection_storage.dart';
import '../../../core/utils/html_text.dart';

enum ActivityKind { notifications, discussions, mentions, saved }

class ActivityEntry extends Equatable {
  const ActivityEntry({
    required this.id,
    required this.text,
    required this.title,
    this.threadId,
    this.taskId,
    this.createdAt,
    this.authorId,
    this.avatarUrl,
    this.workspaceId,
    this.workspaceName,
    this.projectId,
    this.projectName,
    this.messageId,
    this.isRead = false,
  });
  final String id, text, title;
  final String? threadId, taskId;
  final String? authorId, avatarUrl;
  final DateTime? createdAt;
  final String? workspaceId, workspaceName, projectId, projectName, messageId;
  final bool isRead;
  factory ActivityEntry.fromJson(
    Map<String, dynamic> json, {
    bool includeProjectInTitle = true,
  }) {
    final nested = json['message'];
    final message = nested is Map ? Map<String, dynamic>.from(nested) : json;
    final user = json['user'];
    final channel = message['channel'];
    final rawText = message['text']?.toString() ?? '';
    final plainText = htmlToPlainText(rawText);
    // Thread heads, mentions and reactions share the messenger call contract.
    // Parse only preview fields so unrelated message metadata cannot break the list.
    final preview = ChatMessageModel.fromJson({
      'text': rawText,
      'kind': message['kind'] ?? message['type'],
    });
    var callEvent =
        (message['kind'] ?? message['type'])?.toString().toUpperCase() ==
        'CALL';
    if (!callEvent && rawText.trimLeft().startsWith('{')) {
      try {
        final payload = jsonDecode(rawText);
        callEvent =
            payload is Map &&
            payload['callId'] is String &&
            (payload['callId'] as String).trim().isNotEmpty;
      } on FormatException {
        // A user's partial JSON remains text unless the message is typed CALL.
      }
    }
    return ActivityEntry(
      id: json['id']?.toString() ?? message['threadId']?.toString() ?? '',
      title: [
        json['emoji'],
        user is Map ? user['name'] : null,
        if (channel is Map)
          channel['name']
        else if (includeProjectInTitle)
          json['projectName'],
      ].whereType<String>().join(' · '),
      workspaceId: json['workspaceId']?.toString(),
      workspaceName: json['workspaceName']?.toString(),
      projectId: json['projectId']?.toString(),
      projectName: json['projectName']?.toString(),
      messageId: (nested is Map ? nested['id'] : json['messageId'])?.toString(),
      isRead: json['isRead'] == true,
      authorId: user is Map ? user['id']?.toString() : null,
      avatarUrl: user is Map
          ? (user['avatarUrl'] ?? user['avatar'])?.toString()
          : null,
      text: callEvent && preview.isCall ? preview.callHeading : plainText,
      threadId: message['threadId']?.toString(),
      taskId: json['taskId']?.toString(),
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
    );
  }
  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'title': title,
    'threadId': threadId,
    'taskId': taskId,
    'createdAt': createdAt?.toIso8601String(),
    'authorId': authorId,
    'avatarUrl': avatarUrl,
    'workspaceId': workspaceId,
    'workspaceName': workspaceName,
    'projectId': projectId,
    'projectName': projectName,
    'messageId': messageId,
    'isRead': isRead,
  };
  ActivityEntry copyWith({
    String? id,
    String? text,
    String? title,
    String? threadId,
    String? taskId,
    DateTime? createdAt,
    String? authorId,
    String? avatarUrl,
    bool? isRead,
  }) => ActivityEntry(
    id: id ?? this.id,
    text: text ?? this.text,
    title: title ?? this.title,
    threadId: threadId ?? this.threadId,
    taskId: taskId ?? this.taskId,
    createdAt: createdAt ?? this.createdAt,
    authorId: authorId ?? this.authorId,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    workspaceId: workspaceId,
    workspaceName: workspaceName,
    projectId: projectId,
    projectName: projectName,
    messageId: messageId,
    isRead: isRead ?? this.isRead,
  );
  @override
  List<Object?> get props => [
    id,
    text,
    title,
    threadId,
    taskId,
    createdAt,
    authorId,
    avatarUrl,
    workspaceId,
    workspaceName,
    projectId,
    projectName,
    messageId,
    isRead,
  ];
}

class ActivityRepository {
  const ActivityRepository(
    this.dio,
    this.selection, {
    this.workspaces,
    this.profile,
    this.readStorage,
  });
  final WorkspaceRepository? workspaces;
  final ProfileRepository? profile;
  final MentionsReadStorage? readStorage;

  Future<void> markRead(ActivityEntry entry) async {
    final workspaceId = entry.workspaceId;
    final storage = readStorage;
    if (workspaceId == null || storage == null) return;
    final generation = authSession.generation;
    final user = await profile?.getCurrentUser();
    if (user == null || generation != authSession.generation) return;
    await storage.save(user.id, workspaceId, {entry.id});
  }

  Future<void> markTaskCommentsRead(
    String userId,
    String taskId,
    Iterable<String> commentIds,
  ) async {
    final ids = {
      for (final id in commentIds.where((id) => id.isNotEmpty))
        'mention:$taskId:$id',
    };
    if (ids.isNotEmpty) await readStorage?.save(userId, '', ids);
  }

  final Dio dio;
  final WorkspaceSelectionStorage selection;
  List<Map<String, dynamic>> _items(dynamic data) {
    if (data is Map) {
      for (final key in ['data', 'items', 'messages', 'threads']) {
        if (data[key] is List || data[key] is Map) return _items(data[key]);
      }
    }
    if (data is! List) {
      throw const FormatException('Некорректный ответ сервера');
    }
    return data
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<List<Map<String, dynamic>>?> _saved(
    Map<String, dynamic> params,
  ) async {
    final items = <Map<String, dynamic>>[];
    String? cursor;
    final seen = <String>{};
    try {
      do {
        final response = await dio.get<dynamic>(
          'messages/favorites',
          queryParameters: {...params, 'take': 100, 'cursor': ?cursor},
        );
        items.addAll(_items(response.data));
        final raw = response.data;
        cursor = raw is Map ? raw['nextCursor']?.toString() : null;
        if (cursor != null && !seen.add(cursor)) {
          throw const FormatException('Не удалось загрузить продолжение.');
        }
      } while (cursor != null && cursor.isNotEmpty);
      return items;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404 && items.isEmpty) return null;
      rethrow;
    }
  }

  Future<List<ActivityEntry>> load(ActivityKind kind) async {
    final workspaceId = await selection.read();
    if (kind != ActivityKind.notifications) {
      return workspaceId == null ? [] : _loadWorkspace(kind, workspaceId);
    }
    final generation = authSession.generation;
    final (available, user) = await (
      workspaces?.getWorkspaces() ?? Future<List<WorkspaceModel>?>.value(),
      profile?.getCurrentUser() ?? Future<UserProfile?>.value(),
    ).wait;
    if (generation != authSession.generation) return [];
    final taskReads = user == null
        ? const <String>{}
        : await readStorage?.load(user.id, '') ?? const <String>{};
    final batches = await Future.wait([
      if (available == null) ...[
        if (workspaceId != null)
          _loadWorkspace(
            kind,
            workspaceId,
            userId: user?.id,
            taskReads: taskReads,
          ),
      ] else
        for (final workspace in available)
          _loadWorkspace(
            kind,
            workspace.id,
            workspaceName: available.length > 1 ? workspace.name : null,
            userId: user?.id,
            taskReads: taskReads,
          ),
    ]);
    return generation == authSession.generation
        ? _sort(batches.expand((entries) => entries).toList())
        : [];
  }

  Future<List<ActivityEntry>> _loadWorkspace(
    ActivityKind kind,
    String workspaceId, {
    String? workspaceName,
    String? userId,
    Set<String> taskReads = const {},
  }) async {
    final params = {'workspaceId': workspaceId};
    final options = Options(headers: {'X-Workspace-Id': workspaceId});
    final read = userId == null
        ? const <String>{}
        : await readStorage?.load(userId, workspaceId) ?? const <String>{};
    final items = <Map<String, dynamic>>[];
    if (kind == ActivityKind.saved) {
      final saved = await _saved(params);
      if (saved != null) return saved.map(ActivityEntry.fromJson).toList();
    }

    if (kind == ActivityKind.notifications) {
      try {
        final response = await dio.get<dynamic>(
          'activity-log',
          queryParameters: {...params, 'feed': 'notifications', 'limit': 50},
          options: options,
        );
        for (final item in _items(response.data)) {
          final metadata = item['metadata'];
          if (metadata is Map &&
              metadata['notificationKind'] == 'messenger.contactBlocked') {
            items.add({...item, 'text': item['description']});
          }
        }
      } on DioException catch (error) {
        final status = error.response?.statusCode;
        if (status != 403 && status != 404) rethrow;
      }
    }
    if (kind == ActivityKind.notifications || kind == ActivityKind.mentions) {
      final result = await Future.wait([
        dio.get<dynamic>(
          'dashboard/mentions',
          queryParameters: params,
          options: options,
        ),
        dio.get<dynamic>(
          'dashboard/reactions',
          queryParameters: params,
          options: options,
        ),
      ]);
      for (var i = 0; i < result.length; i++) {
        items.addAll(
          _items(result[i].data).map(
            (item) => {
              ...item,
              'id': '${i == 0 ? 'mention' : 'reaction'}:${item['id']}',
              if (i == 0 && item['taskId'] == null) 'messageId': item['id'],
            },
          ),
        );
      }
    }
    if (kind == ActivityKind.discussions ||
        kind == ActivityKind.notifications ||
        kind == ActivityKind.saved) {
      List<Map<String, dynamic>> threads;
      try {
        threads = _items(
          (await dio.get<dynamic>(
            'messages/threads',
            queryParameters: params,
            options: options,
          )).data,
        );
      } on DioException catch (error) {
        if (kind != ActivityKind.notifications ||
            error.response?.statusCode != 403) {
          rethrow;
        }
        threads = [];
      }
      if (kind == ActivityKind.notifications && threads.isNotEmpty) {
        final result = await dio.post<dynamic>(
          'messages/unread-per-thread',
          options: options,
          data: {
            ...params,
            'threads': [
              for (final thread in threads)
                {'threadId': thread['threadId'], 'since': 0},
            ],
          },
        );
        final raw = result.data;
        final counts = raw is Map ? raw['counts'] : null;
        if (counts is Map) {
          for (final thread in threads) {
            thread['unreadCount'] = counts[thread['threadId']] ?? 0;
          }
        }
      }
      if (kind == ActivityKind.saved) {
        // The web stores favourites on each message, rather than in a separate list endpoint.
        for (final thread in threads) {
          final threadId = thread['threadId']?.toString();
          if (threadId == null) continue;
          String? cursor;
          final seen = <String>{};
          do {
            final response = await dio.get<dynamic>(
              'messages',
              queryParameters: {
                ...params,
                'threadId': threadId,
                'take': 100,
                'direction': 'backward',
                'cursor': ?cursor,
              },
            );
            items.addAll(
              _items(response.data)
                  .where((e) => e['favorited'] == true)
                  .map((e) => {...e, 'threadId': threadId}),
            );
            final raw = response.data;
            cursor = raw is Map ? raw['nextCursor']?.toString() : null;
            if (cursor != null && !seen.add(cursor)) {
              throw const FormatException(
                'Не удалось загрузить продолжение сообщений.',
              );
            }
          } while (cursor != null && cursor.isNotEmpty);
        }
      } else {
        for (final thread in threads) {
          if (kind == ActivityKind.discussions) {
            items.add(thread);
            continue;
          }
          if (thread['threadId']?.toString().startsWith('dm:') != true) {
            continue;
          }
          final unread = (thread['unreadCount'] as num? ?? 0) > 0;
          final author = thread['user'];
          if (userId != null && author is Map && author['id'] == userId) {
            continue;
          }
          items.add({
            ...thread,
            'id': 'dm:${thread['threadId']}:${thread['createdAt'] ?? ''}',
            'isRead': !unread,
          });
        }
      }
    }
    return _sort([
      for (final item in items)
        ActivityEntry.fromJson({
          ...item,
          if (kind == ActivityKind.notifications) ...{
            'workspaceId': workspaceId,
            'workspaceName': workspaceName,
            'isRead':
                item['isRead'] == true ||
                read.contains(item['id']) ||
                taskReads.contains(item['id']),
          },
        }, includeProjectInTitle: kind != ActivityKind.notifications),
    ]);
  }

  List<ActivityEntry> _sort(List<ActivityEntry> entries) {
    entries.sort(
      (a, b) => (b.createdAt ?? DateTime(1970)).compareTo(
        a.createdAt ?? DateTime(1970),
      ),
    );
    return entries;
  }
}
