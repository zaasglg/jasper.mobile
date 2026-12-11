import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jospar/features/chat/data/models/chat_message_model.dart';
import 'package:jospar/features/chat/data/services/chat_media_payload.dart';
import 'package:jospar/features/chat/presentation/widgets/file_attachment_sheet.dart';
import 'package:jospar/features/chat/presentation/widgets/video_note_capture.dart';
import 'package:jospar/features/chat/presentation/widgets/video_note_message.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

final class _File extends PlatformFile {
  _File(this.name);
  @override
  final String name;
  @override
  Uri get uri => Uri.file('/tmp/$name');
  @override
  get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => 3;
  @override
  Future<int?> length() async => 3;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList([1, 2, 3]);
  @override
  Stream<Uint8List> readAsByteStream() =>
      Stream.value(Uint8List.fromList([1, 2, 3]));
}

class _PausedPreviewPlatform extends VideoPlayerPlatform {
  int playCalls = 0;
  int createCalls = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    createCalls++;
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 2),
      size: const Size(320, 240),
    ),
  );

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> play(int playerId) async => playCalls++;

  @override
  Future<void> dispose(int playerId) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(key: Key('paused-preview-frame'), color: Colors.black);
}

void main() {
  testWidgets('video note shows a paused frame with or without a native still', (
    tester,
  ) async {
    for (final thumbnailAvailable in [true, false]) {
      final originalPlatform = VideoPlayerPlatform.instance;
      final platform = _PausedPreviewPlatform();
      VideoPlayerPlatform.instance = platform;
      addTearDown(() => VideoPlayerPlatform.instance = originalPlatform);
      final dir = Directory.systemTemp.createTempSync(
        'video-note-preview-test-',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      const previews = MethodChannel('jospar/video_note_preview');
      var downloads = 0;
      var renders = 0;
      messenger.setMockMethodCallHandler(paths, (_) async => dir.path);
      messenger.setMockMethodCallHandler(previews, (call) async {
        expect(call.method, 'thumbnail');
        expect(File(call.arguments as String).existsSync(), isTrue);
        renders++;
        if (!thumbnailAvailable) return null;
        return base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGN4N9MFAAREAcz8inO2AAAAAElFTkSuQmCC',
        );
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(paths, null);
        messenger.setMockMethodCallHandler(previews, null);
        dir.deleteSync(recursive: true);
      });

      Widget message() => MaterialApp(
        home: Scaffold(
          body: VideoNotePlayer(
            id: 'paused-still-test-$thumbnailAvailable',
            loadThumbnail: true,
            loadBytes: (_) async {
              downloads++;
              return Uint8List.fromList([1, 2, 3]);
            },
          ),
        ),
      );

      await tester.pumpWidget(message());
      final still = thumbnailAvailable
          ? find.byType(Image)
          : find.byKey(const Key('paused-preview-frame'));
      for (var i = 0; i < 30 && still.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(downloads, 1);
      expect(renders, 1);
      expect(platform.createCalls, thumbnailAvailable ? 0 : 1);
      expect(still, findsOneWidget);
      expect(platform.playCalls, 0);
      if (thumbnailAvailable) {
        expect(find.byType(VideoPlayer), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(message());
        expect(still, findsOneWidget);
        expect(downloads, 1);
        expect(renders, 1);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('video note progress handles short clips and clamps the endpoint', () {
    const half = VideoPlayerValue(
      duration: Duration(milliseconds: 800),
      position: Duration(milliseconds: 400),
    );
    expect(videoNotePlaybackProgress(half), 0.5);
    expect(
      videoNotePlaybackProgress(
        half.copyWith(position: const Duration(seconds: 1)),
      ),
      1,
    );
    expect(videoNotePlaybackProgress(VideoPlayerValue.uninitialized()), 0);
  });

  test('recognizes stored video notes without inline attachment bytes', () {
    for (final mention in [null, '', 'attachment-stored']) {
      final message = ChatMessageModel.fromJson({
        'id': 'stored-video',
        'kind': 'TEXT',
        'text': '🎥 видео 5с',
        'mention': mention,
      });
      expect(message.kind, ChatMessageKind.videoMessage);
      expect(message.durationSeconds, 5);
      expect(message.attachmentDataUrl, isNull);
      expect(
        ChatMessageModel.fromJson(message.toJson()).kind,
        ChatMessageKind.videoMessage,
      );
    }
    expect(
      ChatMessageModel.fromJson({
        'kind': 'TEXT',
        'text': 'Обсудим видео 5с',
      }).kind,
      ChatMessageKind.text,
    );
  });

  test(
    'file and video payloads match the website format and round trip through message model',
    () {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final fileUrl = ChatMediaPayload.dataUrl('report.pdf', bytes);
      final file = ChatMessageModel.fromJson({
        'id': 'file',
        'kind': 'TEXT',
        'text': ChatMediaPayload.fileText('report.pdf', 3),
        'mention': fileUrl,
      });
      expect(file.isFile, isTrue);
      expect(file.fileName, 'report.pdf');
      expect(file.attachmentDataUrl, fileUrl);
      expect(
        ChatMessageModel.fromJson(file.toJson()).attachmentDataUrl,
        fileUrl,
      );
      expect(UriData.parse(fileUrl).contentAsBytes(), bytes);
      final video = ChatMessageModel.fromJson({
        'id': 'video',
        'kind': 'TEXT',
        'text': '📹 видео 10с',
        'mention': 'data:video/mp4;base64,${base64Encode(bytes)}',
        'duration': 10,
      });
      expect(video.kind, ChatMessageKind.videoMessage);
      expect(video.durationSeconds, 10);
      expect(
        video.copyWith(text: video.text).attachmentDataUrl,
        video.attachmentDataUrl,
      );
    },
  );
  test(
    'streaming file reads reject oversized files and empty payloads',
    () async {
      expect(
        () => ChatMediaPayload.dataUrl('empty.txt', Uint8List(0)),
        throwsFormatException,
      );
      await expectLater(
        ChatMediaPayload.readBytes(
          Stream.fromIterable([
            Uint8List(ChatMediaPayload.maxFileBytes),
            Uint8List(1),
          ]),
        ),
        throwsFormatException,
      );
    },
  );
  testWidgets('file retry does not send files already uploaded', (
    tester,
  ) async {
    final files = [_File('one.pdf'), _File('two.pdf')];
    final names = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FileAttachmentSheet(
            files: files,
            onSend: (text, url) async {
              names.add(text);
              if (text.contains('two.pdf')) return false;
              return true;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Отправить (2)'));
    await tester.pumpAndSettle();
    expect(find.text('one.pdf'), findsNothing);
    expect(find.text('two.pdf'), findsOneWidget);
    expect(names, hasLength(2));
    // Keep the sheet mounted after a second failure so the test can inspect retry state.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FileAttachmentSheet(
            files: files,
            onSend: (text, url) async {
              names.add(text);
              return false;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Отправить (1)'));
    await tester.pumpAndSettle();
    expect(names.last, contains('two.pdf'));
    expect(names.where((text) => text.contains('one.pdf')), hasLength(1));
  });
  testWidgets(
    'video note renders as a round playable message without base64 text',
    (tester) async {
      final message = ChatMessageModel.fromJson({
        'id': 'video',
        'kind': 'TEXT',
        'text': '📹 видео 10с',
        'duration': 10,
        // Stored responses do not include attachment bytes.
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: VideoNoteMessage(message: message)),
        ),
      );
      expect(find.byKey(const Key('video-note-video')), findsOneWidget);
      expect(find.byType(ClipOval), findsOneWidget);
      expect(find.textContaining('base64'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
