import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:jospar/features/storage/presentation/storage_file_screen.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:file_picker/file_picker.dart';
import 'package:jospar/features/chat/data/repositories/chat_repository_impl.dart';
import 'package:jospar/features/chat/domain/repositories/chat_repository.dart';
import 'package:jospar/core/storage/workspace_selection_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:jospar/features/tasks/presentation/cubit/task_creation_cubit.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart'
    show FlutterSecureStorage;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/core/di/service_locator.dart';
import 'package:jospar/core/widgets/app_preference_segments.dart';
import 'package:jospar/features/storage/domain/entities/storage_enums.dart';
import 'package:jospar/features/storage/data/storage_repository_impl.dart';
import 'package:jospar/features/storage/domain/storage_repository.dart';
import 'package:jospar/features/storage/presentation/storage_screen.dart';
import 'storage_test.dart' show Adapter, chat, project;

void main() {
  testWidgets(
    'chat storage uses preference segments on a narrow screen',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        (_) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          null,
        ),
      );
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FlutterSecureStorage.setMockInitialValues({});
      var fileLoads = 0;
      var summaryLoads = 0;
      final dio = Dio()
        ..httpClientAdapter = Adapter((request) {
          if (request.path == 'users/me') return {'id': 'u'};
          if (request.path == 'video/thread-summaries') {
            summaryLoads++;
            return {'items': [], 'total': 0};
          }
          fileLoads++;
          return [
            {
              'id': 'photo',
              'text': '📎 Фото.png · 1 КБ',
              'user': {'id': 'alex', 'name': 'Александра'},
            },
            {
              'id': 'doc',
              'text': '📎 Доклад.pdf · 1 КБ',
              'user': {'id': 'tim', 'name': 'Тимур'},
            },
            {'id': 'link', 'text': 'https://example.com'},
          ];
        });
      addTearDown(dio.close);
      sl.registerSingleton<StorageRepository>(
        StorageRepositoryImpl(dio, const FlutterSecureStorage()),
      );
      addTearDown(() => sl.reset());

      await tester.pumpWidget(
        const MaterialApp(home: StorageScreen(scope: chat)),
      );
      await tester.pumpAndSettle();
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.floatingActionButton, isNotNull);
      expect(find.byTooltip('Добавить файл').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Обновить'), findsNothing);
      final tabs = find.byKey(const Key('chat-storage-tabs'));
      final segments = find.descendant(
        of: tabs,
        matching: find.byType(AppPreferenceSegments<StorageCategory>),
      );
      expect(segments, findsOneWidget);
      expect(
        tester
            .widget<AppPreferenceSegments<StorageCategory>>(segments)
            .options
            .values,
        ['Медиа', 'Документы', 'Ссылки', 'Избранное', 'Резюме встреч'],
      );
      expect(find.text('Фото.png'), findsOneWidget);
      final native = find.byType(LiquidGlassSegmentedControl);
      if (native.evaluate().isNotEmpty) {
        final control = tester.widget<LiquidGlassSegmentedControl>(native);
        expect(control.segments, hasLength(5));
        control.onChanged!(1);
      } else {
        await tester.ensureVisible(find.text('Документы'));
        await tester.tap(find.text('Документы'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Доклад.pdf'), findsOneWidget);
      expect(find.text('Фото.png'), findsNothing);

      await tester.tap(find.byTooltip('Списком'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Доклад.pdf'), findsOneWidget);

      await tester.tap(find.byTooltip('Фильтр по автору'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Александра'));
      await tester.pumpAndSettle();
      expect(find.text('Здесь пока нет файлов'), findsOneWidget);
      final refresh = find.byKey(const Key('storage-pull-to-refresh'));
      await tester.drag(refresh, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(fileLoads, 2);

      if (native.evaluate().isNotEmpty) {
        expect(
          tester.widget<LiquidGlassSegmentedControl>(native).selectedIndex,
          1,
        );
        tester.widget<LiquidGlassSegmentedControl>(native).onChanged!(4);
      } else {
        final summaries = find.text('Резюме встреч');
        await tester.ensureVisible(summaries);
        await tester.pumpAndSettle();
        expect(summaries.hitTestable(), findsOneWidget);
        await tester.tap(summaries);
      }
      await tester.pumpAndSettle();
      expect(summaryLoads, 1);
      await tester.drag(refresh, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(summaryLoads, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'tapping a project image opens preview using the original attachment',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      const image = {'id': 'img', 'name': 'Фото.png'};
      final dio = Dio()
        ..httpClientAdapter = Adapter((request) {
          final task = {
            'id': 'task',
            'detail': {
              'files': [image],
            },
          };
          if (request.path == 'users/me') return {'id': 'u'};
          if (request.path == 'project-tasks/task') {
            return {
              ...task,
              'detail': {
                'files': [
                  {
                    ...image,
                    'dataUrl':
                        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
                  },
                ],
              },
            };
          }
          return [task];
        });
      addTearDown(dio.close);
      sl.registerSingleton<StorageRepository>(
        StorageRepositoryImpl(dio, const FlutterSecureStorage()),
      );
      addTearDown(() => sl.reset());
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const StorageScreen(scope: project),
          ),
          GoRoute(
            path: '/storage-file',
            builder: (_, state) {
              final preview = state.extra as StorageFilePreview;
              return StorageFileScreen(
                scope: preview.scope,
                item: preview.item,
                showActions: preview.showActions,
                storageCubit: preview.storageCubit,
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(LucideIcons.image));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(StorageFileScreen), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
    },
  );

  testWidgets('project tabs use native iOS segments and switch file category', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        null,
      ),
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final dio = Dio()
      ..httpClientAdapter = Adapter((request) {
        if (request.path == 'users/me') return {'id': 'u'};
        return [
          {
            'id': 't',
            'detail': {
              'files': [
                {'id': 'file', 'name': 'Доклад.pdf'},
              ],
            },
          },
        ];
      });
    addTearDown(dio.close);
    sl.registerSingleton<StorageRepository>(
      StorageRepositoryImpl(dio, const FlutterSecureStorage()),
    );
    addTearDown(() => sl.reset());
    await tester.pumpWidget(
      const MaterialApp(home: StorageScreen(scope: project)),
    );
    await tester.pumpAndSettle();
    final control = find.byType(LiquidGlassSegmentedControl);
    final tabs = tester.widget<LiquidGlassSegmentedControl>(control);
    expect(tabs.segments.map((segment) => segment.label), [
      'Медиа',
      'Документы',
      'Ссылки',
      'Избранное',
    ]);
    expect(find.text('Доклад.pdf'), findsNothing);
    tabs.onChanged!(1);
    await tester.pumpAndSettle();
    expect(find.text('Доклад.pdf'), findsOneWidget);
    expect(
      tester.widget<LiquidGlassSegmentedControl>(control).selectedIndex,
      1,
    );
    tester.view.physicalSize = const Size(320, 720);
    await tester.pumpAndSettle();
    expect(control, findsNothing);
    expect(find.text('Доклад.pdf'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets(
    'selection favorites both files and opens one task with both attachments',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      FlutterSecureStorage.setMockInitialValues({});
      final adapter = Adapter((request) {
        if (request.path == 'users/me') return {'id': 'u'};
        if (request.queryParameters['archived'] == 'true') return [];
        return [
          {
            'id': 'task',
            'detail': {
              'files': [
                {
                  'id': 'a',
                  'name': 'Первый.txt',
                  'dataUrl': 'data:text/plain;base64,QQ==',
                },
                {
                  'id': 'b',
                  'name': 'Второй.txt',
                  'dataUrl': 'data:text/plain;base64,Qg==',
                },
              ],
            },
          },
        ];
      });
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      sl.registerSingleton<StorageRepository>(
        StorageRepositoryImpl(dio, const FlutterSecureStorage()),
      );
      addTearDown(() => sl.reset());
      List<TaskCreationAttachment>? draft;
      Uri? destination;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const StorageScreen(scope: project),
          ),
          GoRoute(
            path: '/storage-file',
            builder: (_, state) {
              final preview = state.extra as StorageFilePreview;
              return StorageFileScreen(
                scope: preview.scope,
                item: preview.item,
                showActions: preview.showActions,
                storageCubit: preview.storageCubit,
              );
            },
          ),
          GoRoute(
            path: '/tasks/new',
            builder: (_, state) {
              draft = state.extra as List<TaskCreationAttachment>;
              destination = state.uri;
              return const Scaffold(body: Text('Новая задача'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Документы'));
      await tester.pumpAndSettle();
      final actions = find.byTooltip('Действия с файлом');
      final button = tester.getRect(actions.first);
      expect(button.width, closeTo(44, .01));
      expect(button.height, closeTo(44, .01));
      await tester.tapAt(button.centerLeft + const Offset(5, 0));
      await tester.pumpAndSettle();
      expect(find.text('Создать задачу'), findsOneWidget);
      expect(find.text('Переслать в мессенджер'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Первый.txt'));
      await tester.pumpAndSettle();
      expect(find.byType(StorageFileScreen), findsOneWidget);
      await tester.tap(actions);
      await tester.pumpAndSettle();
      for (final label in [
        'В избранное',
        'Скачать',
        'Переслать в мессенджер',
        'Создать задачу',
        'Открыть задачу',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Просмотреть'), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Сохранить на устройство'), findsOneWidget);
      await tester.tap(find.byTooltip('В избранное'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      expect(find.byType(StorageFileScreen), findsOneWidget);
      await tester.tap(actions);
      await tester.pumpAndSettle();
      expect(find.text('Убрать из избранного'), findsOneWidget);
      await tester.tap(find.text('Убрать из избранного'));
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();

      Future<void> selectBoth() async {
        await tester.tap(find.byTooltip('Выбрать файлы'));
        await tester.pumpAndSettle();
        for (final name in ['Первый.txt', 'Второй.txt']) {
          await tester.tap(find.text(name));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byTooltip('Действия с файлами'));
        await tester.pumpAndSettle();
      }

      await selectBoth();
      await tester.tap(find.text('В избранное'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Избранное'));
      await tester.pumpAndSettle();
      expect(find.text('Первый.txt'), findsOneWidget);
      expect(find.text('Второй.txt'), findsOneWidget);
      final stars = find.byIcon(Icons.star_rounded);
      expect(stars, findsNWidgets(2));
      expect(tester.widget<Icon>(stars.first).color, Colors.amber.shade800);
      await tester.tap(find.byTooltip('Списком'));
      await tester.pumpAndSettle();
      expect(stars, findsNWidgets(2));
      await tester.tap(find.byTooltip('Плиткой'));
      await tester.pumpAndSettle();

      final sent = <String>[];
      final chatDio = Dio()
        ..httpClientAdapter = Adapter((request) {
          return switch (request.path) {
            'channels' => [
              {'id': 'channel', 'name': 'Команда'},
            ],
            'users/me' => {'id': 'u'},
            'messages/unread-per-thread' => {'counts': {}},
            'messages' => () {
              expect(request.data['workspaceId'], project.workspaceId);
              expect(request.data['threadId'], 'channel');
              sent.add(
                UriData.parse(
                  request.data['mention'] as String,
                ).contentAsString(),
              );
              return {'id': 'message-${sent.length}'};
            }(),
            _ => [],
          };
        });
      addTearDown(chatDio.close);
      sl.registerSingleton<OpenWorkspaceChat>((workspaceId) {
        expect(workspaceId, project.workspaceId);
        final chat = ChatRepositoryImpl(
          chatDio,
          const WorkspaceSelectionStorage(FlutterSecureStorage()),
          workspaceId: workspaceId,
        );
        return (chat, chat.dispose);
      });
      await selectBoth();
      await tester.tap(find.text('Переслать в мессенджер'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('forward-target-channel')));
      await tester.pumpAndSettle();
      expect(sent, ['A', 'B']);
      expect(
        find.byKey(const ValueKey('forward-target-channel')),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Действия с файлами'));
      await tester.pumpAndSettle();
      expect(find.text('Скачать'), findsOneWidget);
      expect(find.text('Переслать в мессенджер'), findsOneWidget);
      final picker = _SavePicker();
      final originalPicker = FilePickerPlatform.instance;
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = originalPicker);
      await tester.tap(find.text('Скачать'));
      await tester.pumpAndSettle();
      expect(picker.saved, {
        'Первый.txt': [65],
        'Второй.txt': [66],
      });
      await tester.tap(find.byTooltip('Действия с файлами'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Создать задачу'));
      await tester.pumpAndSettle();
      expect(find.text('Новая задача'), findsOneWidget);
      expect(destination?.queryParameters, {
        'workspaceId': project.workspaceId,
        'projectId': project.id,
      });
      expect(draft?.map((file) => file.name), ['Первый.txt', 'Второй.txt']);
      expect(
        draft?.map((file) => UriData.parse(file.dataUrl).contentAsString()),
        ['A', 'B'],
      );
    },
  );

  testWidgets('tabs, search and view mode operate on loaded project files', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = Adapter((r) {
      if (r.path == 'users/me') return {'id': 'u'};
      if (r.queryParameters['archived'] == 'true') return [];
      return [
        {
          'id': 'task',
          'detail': {
            'files': [
              {'id': 'a', 'name': 'Школа.png', 'size': 1000},
              {'id': 'b', 'name': 'Смета.pdf', 'size': 3000},
              {'id': 'c', 'name': 'Отчёт.txt', 'size': 1500},
            ],
            'description': 'https://example.com',
          },
        },
      ];
    });
    sl.registerSingleton<StorageRepository>(
      StorageRepositoryImpl(
        Dio()..httpClientAdapter = adapter,
        const FlutterSecureStorage(),
      ),
    );
    addTearDown(() => sl.reset());
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: const Color(0xFF715BE8)),
        home: const StorageScreen(scope: project),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Обновить'), findsNothing);
    expect(find.byTooltip('Выбрать файлы'), findsOneWidget);
    expect(find.text('Школа.png'), findsOneWidget);
    expect(find.text('Смета.pdf'), findsNothing);
    await tester.tap(find.text('Документы'));
    await tester.pumpAndSettle();
    expect(find.text('Смета.pdf'), findsOneWidget);
    await tester.tap(find.byTooltip('Списком'));
    await tester.pumpAndSettle();
    final rows = find.byType(ListTile);
    expect(rows, findsNWidgets(2));
    final first = tester.getRect(rows.first);
    final next = tester.getRect(rows.last);
    expect(first.height, greaterThanOrEqualTo(60));
    expect(next.top - first.bottom, greaterThanOrEqualTo(4));
    expect(first.left, greaterThan(0));
    await tester.enterText(find.byType(TextField), 'нет такого файла');
    await tester.pumpAndSettle();
    expect(find.text('Здесь пока нет файлов'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _SavePicker extends FilePickerPlatform {
  final saved = <String, Uint8List>{};

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved[fileName] = bytes;
    return Uri.file('/files/$fileName');
  }
}
