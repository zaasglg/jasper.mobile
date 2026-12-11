import 'dart:convert';
import '../../domain/entities/inbox_attachment.dart';
import '../../domain/entities/inbox_voice_clip.dart';
import '../../domain/repositories/inbox_voice_repository.dart';
import '../../domain/repositories/inbox_attachments_repository.dart';
import '../../domain/entities/inbox_task_detail.dart';
import 'package:dio/dio.dart';

import '../../domain/exceptions/inbox_exception.dart';
import '../../domain/repositories/inbox_repository.dart';
import '../../domain/entities/inbox_task_model.dart';
import '../models/inbox_task_dto.dart';
import '../models/inbox_task_detail_dto.dart';

class InboxRepositoryImpl
    implements
        InboxRepository,
        InboxActionsRepository,
        InboxAttachmentsRepository,
        InboxVoiceRepository {
  InboxRepositoryImpl(this._dio);

  final Dio _dio;

  Future<void> _action(Future<dynamic> Function() request) async {
    try {
      await request();
    } on DioException catch (error) {
      throw InboxException(
        error.type == DioExceptionType.connectionError
            ? 'Нет подключения к интернету.'
            : 'Не удалось сохранить изменения задачи. Попробуйте ещё раз.',
      );
    }
  }

  final Set<String> _fileWrites = {};
  Map<String, dynamic> _object(dynamic value) {
    if (value is Map && value['data'] is Map) value = value['data'];
    if (value is! Map) {
      throw const InboxException('Сервер вернул некорректную задачу.');
    }
    return Map<String, dynamic>.from(value);
  }

  Map<String, dynamic> _detail(Map<String, dynamic> task) {
    dynamic detail = task['detail'];
    if (detail is String) detail = jsonDecode(detail);
    return detail is Map ? Map<String, dynamic>.from(detail) : {};
  }

  void _validate(List<InboxAttachment> files) {
    for (final file in files) {
      if (file.id.isEmpty ||
          file.name.isEmpty ||
          file.size <= 0 ||
          file.size > InboxAttachment.maxBytes ||
          !file.dataUrl.startsWith('data:')) {
        throw const InboxException('Выберите непустой файл размером до 10 МБ.');
      }
      try {
        final uri = UriData.parse(file.dataUrl);
        final length = uri.contentAsBytes().length;
        if (!uri.isBase64 ||
            length != file.size ||
            length > InboxAttachment.maxBytes) {
          throw const InboxException(
            'Данные вложения повреждены. Выберите файл заново.',
          );
        }
      } on FormatException {
        throw const InboxException(
          'Данные вложения повреждены. Выберите файл заново.',
        );
      }
    }
  }

  void _validateBody(Map<String, dynamic> body) {
    if (utf8.encode(jsonEncode(body)).length > 50 * 1024 * 1024) {
      throw const InboxException(
        'Слишком большой общий размер вложений. Уберите часть файлов.',
      );
    }
  }

  @override
  Future<void> createWithFiles(
    String title,
    List<InboxAttachment> files,
  ) async {
    _validate(files);
    final body = {
      'title': title.trim(),
      'detail': {'files': files.map((file) => file.toJson()).toList()},
    };
    _validateBody(body);
    await _action(() => _dio.post<dynamic>('inbox', data: body));
  }

  @override
  Future<InboxTaskModel> addFiles(String taskId, List<InboxAttachment> files) {
    _validate(files);
    return _changeFiles(taskId, add: files);
  }

  @override
  Future<InboxTaskModel> removeFile(String taskId, String fileId) =>
      _changeFiles(taskId, removeId: fileId);
  Future<InboxTaskModel> _changeFiles(
    String taskId, {
    List<InboxAttachment> add = const [],
    String? removeId,
  }) async {
    if (!_fileWrites.add(taskId)) {
      throw const InboxException('Вложения уже сохраняются.');
    }
    final path = 'inbox/${Uri.encodeComponent(taskId)}';
    try {
      final task = _object((await _dio.get<dynamic>(path)).data);
      final detail = _detail(task);
      final existing = detail['files'] is List
          ? List<dynamic>.from(detail['files'])
          : <dynamic>[];
      final ids = existing.whereType<Map>().map((file) => file['id']).toSet();
      final missing = add.where((file) => !ids.contains(file.id)).toList();
      if (removeId == null && missing.isEmpty) {
        return InboxTaskDto.fromJson(task).toEntity();
      }
      detail['files'] = [
        for (final file in existing)
          if (file is! Map || file['id'] != removeId) file,
        ...missing.map((file) => file.toJson()),
      ];
      final cover = detail['cover'];
      if (removeId != null &&
          cover is Map &&
          cover['type'] == 'image' &&
          cover['fileId'] == removeId) {
        detail['cover'] = null;
      }
      _validateBody({'detail': detail});
      try {
        final saved = _object(
          (await _dio.patch<dynamic>(path, data: {'detail': detail})).data,
        );
        return InboxTaskDto.fromJson(saved).toEntity();
      } on DioException {
        final fresh = _object((await _dio.get<dynamic>(path)).data);
        final freshDetail = _detail(fresh);
        final freshFiles = freshDetail['files'] is List
            ? freshDetail['files'] as List
            : const [];
        final freshIds = freshFiles
            .whereType<Map>()
            .map((file) => file['id'])
            .toSet();
        if (removeId != null
            ? !freshIds.contains(removeId)
            : add.every((file) => freshIds.contains(file.id))) {
          return InboxTaskDto.fromJson(fresh).toEntity();
        }
        rethrow;
      }
    } on DioException catch (error) {
      throw InboxException(
        error.response?.statusCode == 413
            ? 'Слишком большой общий размер вложений.'
            : 'Не удалось сохранить вложения. Проверьте подключение.',
      );
    } finally {
      _fileWrites.remove(taskId);
    }
  }

  @override
  Future<void> updateTask(String id, Map<String, dynamic> changes) => _action(
    () => _dio.patch<dynamic>(
      'inbox/${Uri.encodeComponent(id)}',
      data: {
        ...changes,
        if (changes['detail'] is InboxTaskDetail)
          'detail': InboxTaskDetailDto.fromEntity(
            changes['detail'] as InboxTaskDetail,
          ).toJson(),
      },
    ),
  );

  @override
  Future<void> deleteTask(String id) =>
      _action(() => _dio.delete<dynamic>('inbox/${Uri.encodeComponent(id)}'));

  @override
  Future<void> copyTask(InboxTaskModel task) => _action(
    () => _dio.post<dynamic>(
      'inbox',
      data: {
        'title': '${task.title} (копия)',
        'detail': InboxTaskDetailDto.fromEntity(task.detail).toJson(),
        if (task.start != null) 'start': task.start,
        if (task.end != null) 'end': task.end,
        'priority': task.priority,
      },
    ),
  );

  @override
  Future<void> moveTask(String id, String projectId) => _action(
    () => _dio.post<dynamic>(
      'inbox/${Uri.encodeComponent(id)}/move',
      data: {'projectId': projectId, 'status': 'TODO', 'position': 0},
    ),
  );

  @override
  Future<String> loadVoiceSource(String taskId, String fileId) async {
    final response = await _dio.get<dynamic>(
      'inbox/${Uri.encodeComponent(taskId)}',
    );
    final task = InboxTaskDto.fromJson(_object(response.data)).toEntity();
    final clip = task.voiceClips.where((clip) => clip.id == fileId).firstOrNull;
    if (clip != null && clip.dataUrl.isNotEmpty) return clip.dataUrl;
    throw const InboxException('Запись недоступна');
  }

  @override
  Future<void> createVoice(String title, InboxVoiceClip clip) async {
    try {
      await _dio.post<dynamic>(
        'inbox',
        data: {
          'title': title.trim(),
          'voice': {
            'id': clip.id,
            'content': clip.dataUrl,
            'durationSeconds': clip.durationSeconds,
          },
        },
      );
    } on DioException catch (error) {
      throw InboxException(_messageFor(error, creating: true));
    }
  }

  @override
  Future<String> transcribeVoice(
    String taskId,
    String fileId,
    String language,
  ) async {
    try {
      final response = await _dio.post<dynamic>(
        'inbox/${Uri.encodeComponent(taskId)}/voice/${Uri.encodeComponent(fileId)}/transcription',
        queryParameters: {'language': language},
        options: Options(receiveTimeout: const Duration(seconds: 190)),
      );
      final text = _object(response.data)['text'];
      if (text is String) return text;
    } on DioException catch (error) {
      throw InboxException(switch (error.response?.statusCode) {
        503 => 'Сервис расшифровки не настроен.',
        429 => 'Уже идёт расшифровка другой записи. Попробуйте чуть позже.',
        _ => 'Не удалось расшифровать запись. Попробуйте ещё раз.',
      });
    }
    throw const InboxException(
      'Не удалось расшифровать запись. Попробуйте ещё раз.',
    );
  }

  @override
  Future<void> createInbox({required String title}) async {
    try {
      await _dio.post<dynamic>(
        'inbox',
        data: <String, dynamic>{'title': title.trim()},
      );
    } on DioException catch (error) {
      throw InboxException(_messageFor(error, creating: true));
    } catch (_) {
      throw const InboxException('Не удалось создать задачу Инбокса.');
    }
  }

  @override
  Future<void> completeInboxTask({required String id}) async {
    try {
      await _dio.post<dynamic>('inbox/${Uri.encodeComponent(id)}/complete');
    } on DioException catch (error) {
      throw InboxException(_messageFor(error, completing: true));
    } catch (_) {
      throw const InboxException('Не удалось завершить задачу Инбокса.');
    }
  }

  @override
  Future<List<InboxTaskModel>> getInbox({
    bool archived = true,
    int sort = 1,
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        'inbox',
        queryParameters: <String, dynamic>{
          'archived': archived ? 1 : 0,
          'sort': sort,
        },
      );
      return _unwrapList(response.data)
          .whereType<Map>()
          .map(
            (item) => InboxTaskDto.fromJson(
              Map<String, dynamic>.from(item),
            ).toEntity(),
          )
          .where((task) => task.id.isNotEmpty && task.title.isNotEmpty)
          .toList(growable: false);
    } on DioException catch (error) {
      throw InboxException(_messageFor(error));
    } on InboxException {
      rethrow;
    } catch (_) {
      throw const InboxException('Не удалось загрузить задачи Инбокса.');
    }
  }

  List<dynamic> _unwrapList(dynamic data) {
    if (data is List) return data;
    if (data is Map) {
      final payload = Map<String, dynamic>.from(data);
      for (final key in const <String>[
        'data',
        'inbox',
        'tasks',
        'items',
        'rows',
        'results',
      ]) {
        final value = payload[key];
        if (value is List) return value;
        if (value is Map) {
          final nested = Map<String, dynamic>.from(value);
          for (final nestedKey in const <String>[
            'inbox',
            'tasks',
            'items',
            'rows',
            'results',
          ]) {
            final nestedValue = nested[nestedKey];
            if (nestedValue is List) return nestedValue;
          }
        }
      }
    }
    throw const InboxException('Сервер вернул некорректный список Инбокса.');
  }

  String _messageFor(
    DioException error, {
    bool creating = false,
    bool completing = false,
  }) {
    final fallback = completing
        ? 'Не удалось завершить задачу Инбокса.'
        : creating
        ? 'Не удалось создать задачу Инбокса.'
        : 'Не удалось загрузить задачи Инбокса.';
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return 'Сервер не отвечает. Попробуйте ещё раз.';
      case DioExceptionType.connectionError:
        return 'Нет подключения к интернету.';
      case DioExceptionType.badResponse:
        final code = error.response?.statusCode;
        if (code == 401 || code == 403) {
          return 'Сессия истекла. Войдите снова.';
        }
        return fallback;
      case DioExceptionType.cancel:
        return 'Запрос был отменён.';
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return creating || completing
            ? fallback
            : 'Не удалось подключиться к серверу.';
    }
  }
}
