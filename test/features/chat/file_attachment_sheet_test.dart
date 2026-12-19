import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/chat/presentation/widgets/file_attachment_sheet.dart';

void main() {
  testWidgets(
    'comment goes with the first attachment only, including retries',
    (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FileAttachmentSheet(
              files: [
                for (final name in ['notes.txt', 'photo.png']) _File(name),
              ],
              onSend: (text, _) async {
                sent.add(text);
                return sent.length != 2;
              },
            ),
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('attachment-caption')),
        '  Смотри  ',
      );
      await tester.tap(find.text('Отправить (2)'));
      await tester.pumpAndSettle();
      expect(sent, ['Смотри\n\n📎 notes.txt · 1 КБ', '📎 photo.png · 1 КБ']);
      expect(find.byKey(const Key('attachment-caption')), findsNothing);
      await tester.tap(find.text('Отправить (1)'));
      await tester.pumpAndSettle();
      expect(sent.last, '📎 photo.png · 1 КБ');
      expect(sent, hasLength(3));
    },
  );
}

final class _File extends PlatformFile {
  _File(this.name);
  @override
  final String name;
  @override
  int lengthSync() => 1;
  @override
  Future<int> length() async => 1;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList([1]);
  @override
  Stream<Uint8List> readAsByteStream() => Stream.fromFuture(readAsBytes());
  @override
  Uri get uri => Uri.file(name);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
