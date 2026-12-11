import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:jospar/features/chat/presentation/widgets/video_note_capture.dart';

void main() {
  for (final mode in ['tap', 'locked', 'interrupted', 'success', 'discard']) {
    testWidgets('video ($mode) sends or discards as requested', (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'jospar-video-test-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/recording.mp4')
        ..writeAsBytesSync([1, 2, 3]);
      final messenger = tester.binding.defaultBinaryMessenger;
      const camera = MethodChannel('plugins.flutter.io/camera');
      var starts = 0;
      var stops = 0;
      final switchedCameras = <String>[];
      messenger.setMockMethodCallHandler(camera, (call) async {
        switch (call.method) {
          case 'availableCameras':
            return [
              {'name': 'front', 'lensFacing': 'front', 'sensorOrientation': 90},
              {'name': 'rear', 'lensFacing': 'back', 'sensorOrientation': 90},
            ];
          case 'create':
            return {'cameraId': 1};
          case 'initialize':
            await messenger.handlePlatformMessage(
              'flutter.io/cameraPlugin/camera1',
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall('initialized', {
                  'previewWidth': 640.0,
                  'previewHeight': 480.0,
                  'focusMode': 'auto',
                  'focusPointSupported': false,
                  'exposureMode': 'auto',
                  'exposurePointSupported': false,
                }),
              ),
              (_) {},
            );
            return <String, Object?>{};
          case 'startVideoRecording':
            starts++;
            return null;
          case 'setDescriptionWhileRecording':
            switchedCameras.add(call.arguments['cameraName'] as String);
            if (switchedCameras.length == 1) {
              throw PlatformException(code: 'switchFailed');
            }
            return null;
          case 'stopVideoRecording':
            stops++;
            return file.path;
          case 'dispose':
            return null;
          default:
            throw MissingPluginException(call.method);
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(camera, null));

      final attempts = <(String, int)>[];
      var closed = false;
      final hold = ValueNotifier(VideoNoteHoldAction.holding);
      addTearDown(hold.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => closed
                ? const SizedBox()
                : VideoNoteCapture(
                    quickTap: mode != 'locked',
                    sendOnStop: true,
                    glassBackground: true,
                    holdAction: mode == 'locked' ? hold : null,
                    onClose: () => setState(() => closed = true),
                    onSend: (path, seconds) async {
                      attempts.add((path, seconds));
                      return mode == 'success' || attempts.length == 2;
                    },
                  ),
          ),
        ),
      );
      await tester.pump();
      expect(starts, 1);
      final ring = find.byKey(const Key('video-note-recording-progress'));
      expect(
        find.descendant(
          of: ring,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(find.byTooltip('Закрыть').hitTestable(), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Видеозаметка')).style?.color,
        Colors.white,
      );
      if (mode == 'discard') {
        final discard = find.byTooltip('Удалить запись');
        final send = find.byTooltip('Отправить');
        expect(
          tester.getCenter(discard).dx,
          greaterThan(tester.getCenter(send).dx),
        );
        await tester.tap(discard);
        for (var i = 0; i < 20 && !closed; i++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(file.existsSync(), isFalse);
        expect(stops, 1);
        expect(closed, isTrue);
        expect(attempts, isEmpty);
        return;
      }
      if (mode == 'success') {
        final flip = find.byTooltip('Переключить камеру');
        await tester.tap(flip);
        await tester.pump();
        expect(find.text('Не удалось переключить камеру.'), findsOneWidget);
        await tester.tap(flip);
        await tester.pump();
        await tester.tap(flip);
        await tester.pump();
        expect(switchedCameras, ['rear', 'rear', 'front']);
        expect(starts, 1);
        expect(stops, 0);
      }
      if (mode == 'interrupted') {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      } else {
        if (mode == 'locked') {
          hold.value = VideoNoteHoldAction.lock;
          await tester.pump();
          expect(find.text('Запись зафиксирована'), findsOneWidget);
        }
        final sendIcon = find.byTooltip('Отправить');
        expect(
          find.descendant(
            of: sendIcon,
            matching: find.byIcon(LucideIcons.sendHorizontal),
          ),
          findsOneWidget,
        );
        await tester.tap(sendIcon);
      }
      await tester.pump();
      expect(stops, 1);
      final send = find.widgetWithText(FilledButton, 'Отправить');
      if (mode == 'interrupted') {
        expect(attempts, isEmpty);
        await tester.tap(send);
        await tester.pump();
      }
      expect(attempts, [(file.path, 1)]);
      if (mode == 'success') {
        expect(find.byType(VideoNoteCapture), findsNothing);
      } else {
        expect(closed, isFalse);
        expect(find.textContaining('повторите отправку'), findsOneWidget);
        expect(find.byTooltip('Удалить запись').hitTestable(), findsOneWidget);
        await tester.tap(send);
        await tester.pump();
        expect(attempts, [(file.path, 1), (file.path, 1)]);
      }
      expect(closed, isTrue);
      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox());
      });
    });
  }
}
