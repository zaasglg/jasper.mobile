import 'dart:convert';
import 'chat_interaction_models.dart';

import 'package:equatable/equatable.dart';

enum ChatMessageKind { text, audio, videoMessage, file, poll, call, unknown }

class ChatMessageModel extends Equatable {
  const ChatMessageModel({
    required this.id,
    required this.threadId,
    required this.authorId,
    required this.authorName,
    required this.text,
    required this.createdAt,
    this.authorAvatarUrl,
    this.kind = ChatMessageKind.text,
    this.durationSeconds,
    this.transcript,
    this.taskRef,
    this.callTitle,
    this.callMode,
    this.callStatus,
    this.fileName,
    this.mimeType,
    this.fileSize,
    this.attachmentDataUrl,
    this.favorited = false,
    this.pinned = false,
    this.reactions = const [],
    this.clientId,
    this.deliveryStatus = 'sent',
  });

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    final authorValue = json['author'] ?? json['sender'] ?? json['user'];
    final author = authorValue is Map
        ? Map<String, dynamic>.from(authorValue)
        : const <String, dynamic>{};
    final rawText = (json['text'] ?? json['content'] ?? json['message'] ?? '')
        .toString();
    final callPayload = _callPayload(rawText);
    final attachmentValue = json['attachment'] ?? json['file'];
    final attachment = attachmentValue is Map
        ? Map<String, dynamic>.from(attachmentValue)
        : const <String, dynamic>{};
    final mediaData = _optionalText(
      json['mention'] ?? attachment['dataUrl'] ?? json['attachmentDataUrl'],
    );
    // List and send responses can omit the attachment body. The legacy video
    // marker identifies notes whose bytes are loaded via /attachment.
    final kind = _parseKind(json['kind'] ?? json['type'], callPayload, rawText);
    return ChatMessageModel(
      clientId: json['clientId'] as String?,
      deliveryStatus: json['deliveryStatus'] as String? ?? 'sent',
      favorited: json['favorited'] == true,
      pinned: json['pinned'] == true,
      reactions: (json['reactions'] as List? ?? [])
          .whereType<Map>()
          .map((e) => ChatReaction.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.emoji.isNotEmpty && e.count > 0)
          .toList(),
      id: json['id']?.toString() ?? '',
      threadId: (json['threadId'] ?? json['thread_id'] ?? '').toString(),
      authorId:
          (json['authorId'] ??
                  json['senderId'] ??
                  json['userId'] ??
                  author['id'] ??
                  '')
              .toString(),
      authorName:
          (author['name'] ??
                  json['authorName'] ??
                  json['senderName'] ??
                  'Пользователь')
              .toString(),
      text: rawText,
      createdAt:
          DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'] ?? '').toString(),
          )?.toLocal() ??
          DateTime.now(),
      authorAvatarUrl:
          (author['avatarUrl'] ??
                  author['avatar_url'] ??
                  author['avatar'] ??
                  json['authorAvatarUrl'] ??
                  json['author_avatar_url'])
              ?.toString(),
      kind: kind,
      attachmentDataUrl: mediaData?.startsWith('data:') == true
          ? mediaData
          : null,
      durationSeconds: _parseInt(
        json['duration'] ??
            callPayload?['durationSec'] ??
            (kind == ChatMessageKind.videoMessage
                ? RegExp(r'(\d+)\s*[сs]').firstMatch(rawText)?.group(1)
                : null),
      ),
      transcript: _optionalText(json['transcript']),
      taskRef: _optionalText(json['taskRef'] ?? json['task_ref']),
      callTitle: _optionalText(callPayload?['title']),
      callMode: _optionalText(callPayload?['mode']),
      callStatus: _optionalText(callPayload?['status']),
      fileName: _optionalText(
        json['fileName'] ??
            json['filename'] ??
            json['originalName'] ??
            attachment['fileName'] ??
            attachment['name'] ??
            (kind == ChatMessageKind.file ? _fileNameFromText(rawText) : null),
      ),
      mimeType: _optionalText(
        json['mimeType'] ??
            json['contentType'] ??
            attachment['mimeType'] ??
            attachment['contentType'],
      ),
      fileSize: _optionalText(
        json['fileSize'] ??
            json['size'] ??
            attachment['size'] ??
            (kind == ChatMessageKind.file
                ? _fileLine.firstMatch(rawText)?.group(2)
                : null),
      ),
    );
  }

  final bool favorited, pinned;
  final List<ChatReaction> reactions;
  ({String author, String excerpt, String body})? get quote {
    final match = RegExp(
      r'^↩ @(.+?): «([\s\S]*?)»\n\n([\s\S]*)$',
    ).firstMatch(text);
    return match == null
        ? null
        : (author: match[1]!, excerpt: match[2]!, body: match[3]!);
  }

  bool get canCopyText =>
      kind == ChatMessageKind.text &&
      attachmentDataUrl == null &&
      text.trim().isNotEmpty;

  bool get canEditText => canCopyText;

  bool get canForward => !isCall && kind != ChatMessageKind.unknown;

  String get preview => isCall
      ? callHeading
      : fileName ??
            (kind == ChatMessageKind.audio
                ? 'Голосовое сообщение'
                : kind == ChatMessageKind.videoMessage
                ? 'Видеосообщение'
                : quote?.body ?? text);
  final String id;
  final String? clientId;
  final String deliveryStatus;
  bool get isPending =>
      deliveryStatus == 'sending' || deliveryStatus == 'failed';
  final String threadId;
  final String authorId;
  final String authorName;
  final String text;
  final DateTime createdAt;
  final String? authorAvatarUrl;
  final ChatMessageKind kind;
  final int? durationSeconds;
  final String? transcript;
  final String? taskRef;
  final String? callTitle;
  final String? callMode;
  final String? callStatus;
  final String? fileName;
  final String? mimeType;
  final String? fileSize;
  final String? attachmentDataUrl;

  bool get isCall => kind == ChatMessageKind.call;
  bool get isFile => kind == ChatMessageKind.file;

  bool get isImageAttachment {
    if (!isFile) return false;
    if (mimeType?.toLowerCase().startsWith('image/') == true) return true;
    final extension = (fileName ?? '').toLowerCase().split('.').last;
    return const <String>{
      'png',
      'jpg',
      'jpeg',
      'gif',
      'webp',
      'bmp',
      'heic',
    }.contains(extension);
  }

  static final _fileLine = RegExp(r'(?:^|\n\n)📎 (.+?) · ([^\n]+)$');

  String get attachmentCaption {
    if (!isFile) return '';
    final match = _fileLine.firstMatch(text);
    return match == null ? '' : text.substring(0, match.start).trim();
  }

  String get attachmentLabel {
    final cleanText = text.replaceFirst(RegExp(r'^\s*📎\s*'), '').trim();
    return fileName ?? (cleanText.isEmpty ? 'Файл' : cleanText);
  }

  String get callHeading {
    final video = callMode?.toLowerCase() == 'video';
    final ended = callStatus?.toLowerCase() == 'ended';
    if (video && ended) return 'Видеозвонок завершён';
    if (video) return 'Видеозвонок';
    if (ended) return 'Звонок завершён';
    return 'Звонок';
  }

  String? get formattedDuration {
    final value = durationSeconds;
    if (value == null || value <= 0) return null;
    if (value >= 3600) {
      final hours = value ~/ 3600;
      final minutes = (value % 3600) ~/ 60;
      final seconds = value % 60;
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    final minutes = value ~/ 60;
    final seconds = value % 60;
    return minutes == 0
        ? '$seconds сек.'
        : '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String get initials => authorName
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .take(2)
      .map((word) => word[0])
      .join()
      .toUpperCase();

  Map<String, dynamic> toJson() => <String, dynamic>{
    'clientId': clientId,
    'deliveryStatus': deliveryStatus,
    'favorited': favorited,
    'pinned': pinned,
    'reactions': reactions.map((e) => e.toJson()).toList(),
    'id': id,
    'threadId': threadId,
    'authorId': authorId,
    'authorName': authorName,
    'text': text,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'authorAvatarUrl': authorAvatarUrl,
    'kind': kind.name,
    if (durationSeconds != null) 'duration': durationSeconds,
    if (transcript != null) 'transcript': transcript,
    if (taskRef != null) 'taskRef': taskRef,
    if (fileName != null) 'fileName': fileName,
    if (mimeType != null) 'mimeType': mimeType,
    if (fileSize != null) 'fileSize': fileSize,
    if (attachmentDataUrl != null) 'attachmentDataUrl': attachmentDataUrl,
  };

  ChatMessageModel copyWith({
    String? deliveryStatus,
    String? id,
    String? text,
    bool? favorited,
    bool? pinned,
    List<ChatReaction>? reactions,
  }) => ChatMessageModel(
    clientId: clientId,
    deliveryStatus: deliveryStatus ?? this.deliveryStatus,
    favorited: favorited ?? this.favorited,
    pinned: pinned ?? this.pinned,
    reactions: reactions ?? this.reactions,
    id: id ?? this.id,
    threadId: threadId,
    authorId: authorId,
    authorName: authorName,
    text: text ?? this.text,
    createdAt: createdAt,
    authorAvatarUrl: authorAvatarUrl,
    kind: kind,
    durationSeconds: durationSeconds,
    transcript: transcript,
    taskRef: taskRef,
    callTitle: callTitle,
    callMode: callMode,
    callStatus: callStatus,
    fileName: fileName,
    mimeType: mimeType,
    fileSize: fileSize,
    attachmentDataUrl: attachmentDataUrl,
  );

  static ChatMessageKind _parseKind(
    dynamic value,
    Map<String, dynamic>? call,
    String text,
  ) {
    if (call != null) return ChatMessageKind.call;
    if (RegExp(
      r'^\s*(?:📹|🎥)\uFE0F?\s*видео\s+\d+\s*[сs]\s*$',
      caseSensitive: false,
    ).hasMatch(text)) {
      return ChatMessageKind.videoMessage;
    }
    if (text.trimLeft().startsWith('📎') || _fileLine.hasMatch(text)) {
      return ChatMessageKind.file;
    }
    return switch (value?.toString().toUpperCase()) {
      null || '' || 'TEXT' => ChatMessageKind.text,
      'AUDIO' => ChatMessageKind.audio,
      'VIDEO_MSG' ||
      'VIDEOMESSAGE' ||
      'VIDEO_MESSAGE' => ChatMessageKind.videoMessage,
      'FILE' => ChatMessageKind.file,
      'POLL' => ChatMessageKind.poll,
      'CALL' => ChatMessageKind.call,
      _ => ChatMessageKind.unknown,
    };
  }

  static String? _fileNameFromText(String text) {
    final name = _fileLine.firstMatch(text)?.group(1);
    if (name != null) return name;
    final clean = text.replaceFirst(RegExp(r'^\s*📎\s*'), '').trim();
    if (clean.isEmpty) return null;
    final separator = clean.indexOf(' · ');
    return (separator < 0 ? clean : clean.substring(0, separator)).trim();
  }

  static Map<String, dynamic>? _callPayload(String text) {
    final value = text.trim();
    if (!value.startsWith('{') || !value.endsWith('}')) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map) return null;
      final payload = Map<String, dynamic>.from(decoded);
      return payload.containsKey('callId') || payload.containsKey('mode')
          ? payload
          : null;
    } catch (_) {
      return null;
    }
  }

  static String? _optionalText(dynamic value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static int? _parseInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  @override
  List<Object?> get props => [
    clientId,
    deliveryStatus,
    favorited,
    pinned,
    reactions,
    id,
    threadId,
    authorId,
    authorName,
    text,
    createdAt,
    authorAvatarUrl,
    kind,
    durationSeconds,
    transcript,
    taskRef,
    callTitle,
    callMode,
    callStatus,
    fileName,
    mimeType,
    fileSize,
    attachmentDataUrl,
  ];
}
