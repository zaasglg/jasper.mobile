import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jospar/features/projects/presentation/widgets/project_cover_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:jospar/features/projects/presentation/widgets/project_cover_picker.dart';

class _Gallery extends ImagePickerPlatform {
  _Gallery(this.file);
  final XFile file;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    expect(source, ImageSource.gallery);
    return file;
  }
}

void main() {
  testWidgets('new cover presets are bundled, selectable and previewable', (
    tester,
  ) async {
    final selection = ValueNotifier<String?>('orbit');
    addTearDown(selection.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: selection,
            builder: (context, value, child) => ProjectCoverPicker(
              url: value == null ? null : projectPresetUrl(value),
              onPicking: (_) {},
              onChanged: (id) => selection.value = id,
              enabled: true,
              expandedPresets: true,
            ),
          ),
        ),
      ),
    );
    for (final name in ['Горы', 'Космос', 'Росток', 'Рассвет']) {
      expect(find.byTooltip(name), findsNothing);
    }
    expect(
      tester
          .widget<Image>(
            find.descendant(
              of: find.byWidgetPredicate(
                (widget) =>
                    widget is ProjectCoverImage &&
                    widget.url == projectPresetUrl('orbit'),
              ),
              matching: find.byType(Image),
            ),
          )
          .image,
      isA<AssetImage>(),
    );
    for (final id in ['aurora', 'dunes', 'forest', 'city']) {
      final path = projectPresetUrl(id);
      final bytes = await tester.runAsync(() => rootBundle.load('assets$path'));
      expect(bytes!.lengthInBytes, greaterThan(1000));
      final option = find.byTooltip(projectCoverPresets[id]!);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(selection.value, id);
      final button = find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == projectCoverPresets[id],
      );
      expect(tester.widget<IconButton>(button).isSelected, isTrue);
    }
  });

  testWidgets('gallery image becomes a WebP data URL and releases save', (
    tester,
  ) async {
    final bytes = base64Decode(
      'UklGRhwAAABXRUJQVlA4TA8AAAAvAAAAAAdQwIj+ByKi/wEA',
    );
    final initial = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _Gallery(
      XFile.fromData(bytes, name: 'photo.webp'),
    );
    addTearDown(() => ImagePickerPlatform.instance = initial);
    final busy = <bool>[];
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProjectCoverPicker(
            url: null,
            onChanged: (value) => selected = value,
            onPicking: busy.add,
            enabled: true,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Загрузить обложку'));
    await tester.pumpAndSettle();
    expect(selected, 'data:image/webp;base64,${base64Encode(bytes)}');
    expect(busy, [true, false]);
  });
}
