import 'package:jospar/features/inbox/presentation/widgets/inbox_files_section.dart';
import 'package:jospar/features/inbox/data/models/inbox_task_dto.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/features/inbox/data/repositories/inbox_repository_impl.dart';
import 'package:jospar/features/inbox/domain/exceptions/inbox_exception.dart';
import 'package:jospar/features/inbox/domain/entities/inbox_attachment.dart';
import 'package:jospar/features/inbox/presentation/cubit/inbox_cubit.dart';
import 'package:jospar/features/inbox/presentation/screens/inbox_screen.dart';

const attachment = InboxAttachment(
  id: 'new-file',
  name: 'report.pdf',
  size: 3,
  type: 'application/pdf',
  dataUrl: 'data:application/pdf;base64,YWJj',
);

class _Api implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool fail = false, timeoutAfterSave = false;
  Map<String, dynamic> task = {
    'id': 'task',
    'title': 'Документы',
    'detail': {
      'description': 'Сохранить описание',
      'files': [
        {
          'id': 'old-file',
          'name': 'old.pdf',
          'size': 3,
          'type': 'application/pdf',
          'dataUrl': 'data:application/pdf;base64,YWJj',
        },
      ],
      'cover': {'type': 'image', 'fileId': 'old-file'},
      'checklists': [
        {'id': 'check', 'title': 'Проверить'},
      ],
      'history': [
        {'text': 'Создана'},
      ],
    },
  };
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    var status = 200;
    if (options.method == 'PATCH' || options.method == 'POST') {
      if (fail) {
        status = 500;
      } else if (options.data is Map) {
        task = {...task, ...Map<String, dynamic>.from(options.data as Map)};
        if (timeoutAfterSave) {
          timeoutAfterSave = false;
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.receiveTimeout,
          );
        }
      }
    }
    return ResponseBody.fromString(
      jsonEncode(
        options.path == 'inbox' && options.method == 'GET' ? [task] : task,
      ),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  InboxRepositoryImpl repository(_Api api) => InboxRepositoryImpl(
    Dio(BaseOptions(baseUrl: 'https://example.test/'))..httpClientAdapter = api,
  );
  test(
    'append reads latest detail and preserves files, checklist, cover and history',
    () async {
      final api = _Api();
      final repo = repository(api);
      final task = await repo.addFiles('task', [attachment]);
      expect(api.requests.map((request) => request.method), ['GET', 'PATCH']);
      final detail = api.task['detail'] as Map;
      expect((detail['files'] as List).map((file) => file['id']), [
        'old-file',
        'new-file',
      ]);
      expect(detail['description'], 'Сохранить описание');
      expect(detail['checklists'], [
        {'id': 'check', 'title': 'Проверить'},
      ]);
      expect(detail['history'], [
        {'text': 'Создана'},
      ]);
      expect(detail['cover'], {'type': 'image', 'fileId': 'old-file'});
      expect(task.detail.unknownDetailFields['files'], detail['files']);
      await repo.addFiles('task', [attachment]);
      expect(
        api.requests.where((request) => request.method == 'PATCH').length,
        1,
      );
    },
  );
  test('removal clears matching cover and preserves other detail', () async {
    final api = _Api();
    final repo = repository(api);
    await repo.removeFile('task', 'old-file');
    expect(api.task['detail']['files'], isEmpty);
    expect(api.task['detail']['cover'], isNull);
    expect(api.task['detail']['description'], 'Сохранить описание');
  });
  test(
    'ambiguous save is reconciled by file id without a duplicate PATCH',
    () async {
      final api = _Api()..timeoutAfterSave = true;
      final result = await repository(api).addFiles('task', [attachment]);
      expect(result.detail.unknownDetailFields['files'], hasLength(2));
      expect(api.requests.map((request) => request.method), [
        'GET',
        'PATCH',
        'GET',
      ]);
    },
  );
  test('rejected saves keep data and retry appends only once', () async {
    final api = _Api()..fail = true;
    final repo = repository(api);
    await expectLater(
      repo.addFiles('task', [attachment]),
      throwsA(isA<InboxException>()),
    );
    expect(api.task['detail']['files'], hasLength(1));
    api.fail = false;
    await repo.addFiles('task', [attachment]);
    expect(api.task['detail']['files'], hasLength(2));
  });
  test(
    'creation sends JSON detail.files, retains draft on failure and clears it after success',
    () async {
      final api = _Api()..fail = true;
      final cubit = InboxCubit(repository(api));
      addTearDown(cubit.close);
      cubit.addDraftFiles([attachment]);
      expect(await cubit.create('Документы'), isFalse);
      expect(cubit.state.draftFiles, [attachment]);
      api.fail = false;
      expect(await cubit.create('Документы'), isTrue);
      final post = api.requests.lastWhere(
        (request) => request.method == 'POST',
      );
      expect(post.data, {
        'title': 'Документы',
        'detail': {
          'files': [attachment.toJson()],
        },
      });
      expect(cubit.state.draftFiles, isEmpty);
    },
  );
  test(
    'files larger than ten MiB are rejected before network requests',
    () async {
      final api = _Api();
      await expectLater(
        repository(api).createWithFiles('Тест', [
          attachment.copyWith(size: InboxAttachment.maxBytes + 1),
        ]),
        throwsA(isA<InboxException>()),
      );
      expect(api.requests, isEmpty);
    },
  );
  testWidgets('draft files are removable and sent with the quick task', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _Api();
    final cubit = InboxCubit(repository(api));
    addTearDown(cubit.close);
    await tester.runAsync(cubit.load);
    cubit.addDraftFiles([attachment]);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: const MaterialApp(home: InboxScreen(showAppBar: false)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('report.pdf'), findsNothing);
    expect(
      tester
          .widget<Badge>(find.byKey(const Key('inbox-attachment-count')))
          .isLabelVisible,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('inbox-attach-file')));
    await tester.pumpAndSettle();
    expect(find.text('report.pdf'), findsOneWidget);
    await tester.tap(find.byTooltip('Убрать вложение'));
    await tester.pumpAndSettle();
    expect(cubit.state.draftFiles, isEmpty);
    await tester.tap(find.byKey(const Key('inbox-draft-files-close')));
    await tester.pumpAndSettle();
    cubit.addDraftFiles([attachment]);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('inbox-task-input')),
      'С файлом',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('inbox-add-task')));
    await tester.pumpAndSettle();
    expect(
      api.requests
          .lastWhere((request) => request.method == 'POST')
          .data['detail']['files'],
      [attachment.toJson()],
    );
    expect(find.text('report.pdf'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'file section keeps long filenames and removal in one compact row',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final task = InboxTaskDto.fromJson({
        'id': 'task',
        'title': 'Документы',
        'detail': {
          'files': [
            attachment
                .copyWith(
                  name: 'file-example_очень-длинное-название-документа.pdf',
                )
                .toJson(),
          ],
        },
      }).toEntity();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: InboxFilesSection(task: task)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('file-example_очень-длинное-название-документа.pdf'),
        findsOneWidget,
      );
      expect(find.byTooltip('Удалить вложение'), findsOneWidget);
      expect(find.textContaining('Удалить:'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'paperclip invokes attachment selection without changing the task title',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final controller = TextEditingController(text: 'Текст задачи');
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      var picks = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuickTaskComposer(
              controller: controller,
              focusNode: focus,
              isSubmitting: false,
              onChanged: (_) {},
              onAdd: () async {},
              onAttach: () => picks++,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('inbox-attach-file')));
      expect(picks, 1);
      expect(controller.text, 'Текст задачи');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
