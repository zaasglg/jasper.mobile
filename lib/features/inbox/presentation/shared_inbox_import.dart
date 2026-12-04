import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';

import '../domain/entities/inbox_attachment.dart';

class SharedInboxImport {
  const SharedInboxImport._(this.id, this.text, this._files);

  static const _channel = MethodChannel('jospar/shared_imports');

  final String id;
  final String text;
  final List<Map<Object?, Object?>> _files;

  static Future<SharedInboxImport?> next() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return null;
    final value = await _channel.invokeMapMethod<Object?, Object?>('next');
    if (value == null) return null;
    return SharedInboxImport._(
      value['id'] as String,
      value['text'] as String,
      (value['files'] as List).cast<Map<Object?, Object?>>(),
    );
  }

  Future<List<InboxAttachment>> readFiles() async {
    final attachments = <InboxAttachment>[];
    for (final entry in _files) {
      final name = entry['name'] as String;
      final file = File(entry['path'] as String);
      final size = await file.length();
      if (size < 1 || size > InboxAttachment.maxBytes) {
        throw const FormatException('Invalid shared file size');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length != size) {
        throw const FormatException('Shared file changed during import');
      }
      final type =
          lookupMimeType(name, headerBytes: bytes) ??
          'application/octet-stream';
      attachments.add(
        InboxAttachment(
          id: entry['id'] as String,
          name: name,
          size: bytes.length,
          type: type,
          dataUrl: UriData.fromBytes(bytes, mimeType: type).toString(),
        ),
      );
    }
    return attachments;
  }

  Future<void> remove() => _channel.invokeMethod<void>('remove', id);
}
