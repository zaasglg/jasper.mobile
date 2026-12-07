import 'dart:io';
import 'package:flutter/services.dart';
import 'package:jospar/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jospar/core/di/service_locator.dart';
import 'package:jospar/features/collaboration/domain/entities/managed_space.dart';
import 'package:jospar/features/collaboration/domain/entities/space_member.dart';
import 'package:jospar/features/collaboration/domain/entities/space_kind.dart';
import 'package:jospar/features/collaboration/domain/collaboration_repository.dart';
import 'package:jospar/features/collaboration/presentation/space_management_screen.dart';
import 'package:jospar/features/projects/presentation/widgets/project_cover_image.dart';

class _Repository implements CollaborationRepository {
  _Repository({this.parentId, this.coverUrl});
  final String? coverUrl;
  final String? parentId;
  Map<String, dynamic>? saved;
  @override
  Future<ManagedSpace> getSpace(SpaceKind kind, String id) async =>
      ManagedSpace(
        id: 'p',
        name: 'Мой проект',
        code: 'PR',
        parentId: parentId,
        coverUrl: coverUrl,
      );
  @override
  Future<List<SpaceMember>> members(SpaceKind kind, String id) async => [];
  @override
  Future<void> updateSpace(
    SpaceKind kind,
    String id,
    Map<String, dynamic> changes,
  ) async {
    saved = changes;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const previewFont = String.fromEnvironment('SETTINGS_PREVIEW_FONT');
  setUpAll(() async {
    if (previewFont.isEmpty) return;
    final bytes = ByteData.sublistView(await File(previewFont).readAsBytes());
    for (final family in [
      'Ahem',
      'Roboto',
      'Inter',
      'Inter_regular',
      'Inter_400',
      'Inter_500',
      'Inter_600',
      'Inter_700',
    ]) {
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    }
    await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(
          rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
        ))
        .load();
  });

  testWidgets('subproject settings hide creation of nested projects', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    sl.registerSingleton<CollaborationRepository>(
      _Repository(parentId: 'root'),
    );
    addTearDown(() => sl.unregister<CollaborationRepository>());
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: const SpaceManagementScreen(kind: SpaceKind.project, id: 'p'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Управление'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('create_subproject_action')), findsNothing);
    expect(find.text('Структура'), findsNothing);
  });

  testWidgets(
    'project settings omit dates and save other fields at narrow width',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      tester.view.reset();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = _Repository(coverUrl: '/project-covers/orbit.webp');
      sl.registerSingleton<CollaborationRepository>(repository);
      addTearDown(() => sl.unregister<CollaborationRepository>());
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          home: const SpaceManagementScreen(kind: SpaceKind.project, id: 'p'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Начало проекта'), findsNothing);
      expect(find.text('Окончание проекта'), findsNothing);
      await tester.enterText(
        find.byKey(const Key('project_settings_name')),
        'Новый проект',
      );
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).at(1))
            .focusNode
            .hasFocus,
        isTrue,
      );
      await tester.enterText(
        find.byKey(const Key('project_settings_description')),
        'Описание проекта',
      );
      await tester.pumpAndSettle();
      final remove = find.text('Убрать обложку');
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      final save = find.byKey(const Key('project_settings_save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repository.saved?['name'], 'Новый проект');
      expect(repository.saved?['description'], 'Описание проекта');
      expect(repository.saved?.containsKey('cover'), true);
      expect(repository.saved?['cover'], isNull);
      expect(repository.saved?.containsKey('start'), false);
      expect(repository.saved?.containsKey('end'), false);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('project settings visual layout', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    sl.registerSingleton<CollaborationRepository>(_Repository());
    addTearDown(() => sl.unregister<CollaborationRepository>());
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light.copyWith(platform: TargetPlatform.iOS),
        home: const SpaceManagementScreen(kind: SpaceKind.project, id: 'p'),
      ),
    );
    final context = tester.element(find.byType(SpaceManagementScreen));
    await tester.runAsync(
      () => Future.wait([
        for (final preset in projectCoverPresets.keys)
          precacheImage(
            AssetImage('assets${projectPresetUrl(preset)}'),
            context,
          ),
      ]),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/project_settings.png'),
    );
  }, skip: previewFont.isEmpty);
}
