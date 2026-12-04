import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/inbox/presentation/shared_inbox_import.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reads a shared file and acknowledges its batch separately', (
    tester,
  ) async {
    final temporary = Directory.systemTemp.createTempSync('jospar-share-test');
    addTearDown(() => temporary.deleteSync(recursive: true));
    final file = File('${temporary.path}/sample.pdf')
      ..writeAsStringSync('%PDF-1.7');
    const channel = MethodChannel('jospar/shared_imports');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'next') {
        return {
          'id': 'batch',
          'text': 'Проверить документ',
          'files': [
            {'id': 'file', 'name': 'sample.pdf', 'path': file.path},
          ],
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final shared = (await SharedInboxImport.next())!;
    expect(shared.text, 'Проверить документ');
    final attachments = await tester.runAsync(shared.readFiles);
    final attachment = attachments!.single;
    expect(attachment.type, 'application/pdf');
    expect(UriData.parse(attachment.dataUrl).contentAsString(), '%PDF-1.7');
    expect(calls.map((call) => call.method), ['next']);
    await shared.remove();
    expect(calls.last.method, 'remove');
    expect(calls.last.arguments, 'batch');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
