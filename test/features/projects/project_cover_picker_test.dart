import 'dart:convert';

import 'package:flutter/material.dart';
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
