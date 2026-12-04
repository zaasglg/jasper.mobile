import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The website also keeps read state locally; scope it to account and workspace.
class MentionsReadStorage {
  MentionsReadStorage(this.storage);
  Future<void> _writes = Future.value();
  final FlutterSecureStorage storage;
  String _key(String userId, String workspaceId) =>
      'mentions_read:${Uri.encodeComponent(userId)}:${Uri.encodeComponent(workspaceId)}';
  Future<Set<String>> load(String userId, String workspaceId) async {
    await _writes;
    return _load(userId, workspaceId);
  }

  Future<Set<String>> _load(String userId, String workspaceId) async {
    final raw = await storage.read(key: _key(userId, workspaceId));
    if (raw == null) return {};
    try {
      final value = jsonDecode(raw);
      return value is List ? value.whereType<String>().toSet() : {};
    } on FormatException {
      return {};
    }
  }

  Future<void> save(String userId, String workspaceId, Set<String> ids) {
    final operation = _writes.then((_) async {
      final previous = await _load(userId, workspaceId);
      final values = {...previous, ...ids}.toList()..sort();
      await storage.write(
        key: _key(userId, workspaceId),
        value: jsonEncode(values),
      );
    });
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }
}
