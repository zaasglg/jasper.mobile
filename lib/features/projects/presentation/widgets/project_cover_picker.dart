import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:jospar/core/localization/app_translations.dart';
import 'package:mime/mime.dart';

import 'project_cover_image.dart';

class ProjectCoverPicker extends StatefulWidget {
  const ProjectCoverPicker({
    super.key,
    required this.url,
    required this.onChanged,
    required this.onPicking,
    required this.enabled,
  });

  final String? url;
  final ValueChanged<String?> onChanged;
  final ValueChanged<bool> onPicking;
  final bool enabled;

  @override
  State<ProjectCoverPicker> createState() => _ProjectCoverPickerState();
}

class _ProjectCoverPickerState extends State<ProjectCoverPicker> {
  static const _maxBytes = 2 * 1024 * 1024;
  static const _mimeTypes = {'image/png', 'image/jpeg', 'image/webp'};
  String? _error;
  bool _picking = false;

  Future<void> _pick() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    widget.onPicking(true);
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (image == null || !mounted) return;
      if (await image.length() > _maxBytes) {
        if (mounted) {
          setState(
            () => _error = 'Выберите изображение PNG, JPEG или WebP до 2 МБ',
          );
        }
        return;
      }
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      final mime = lookupMimeType('', headerBytes: bytes);
      if (!_mimeTypes.contains(mime) || bytes.length > _maxBytes) {
        setState(
          () => _error = 'Выберите изображение PNG, JPEG или WebP до 2 МБ',
        );
        return;
      }
      widget.onChanged('data:$mime;base64,${base64Encode(bytes)}');
    } catch (_) {
      if (mounted) setState(() => _error = 'Не удалось загрузить обложку');
    } finally {
      if (mounted) {
        setState(() => _picking = false);
        widget.onPicking(false);
      }
    }
  }

  void _choose(String? value) {
    setState(() => _error = null);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = widget.enabled && !_picking;
    final url = widget.url;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, 'Обложка'),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        if (url != null)
          SizedBox(
            width: double.infinity,
            height: 66,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: colors.surfaceContainerHighest,
                child: ProjectCoverImage(url: url),
              ),
            ),
          ),
        Wrap(
          spacing: 4,
          children: [
            for (final preset in projectCoverPresets.entries)
              IconButton(
                isSelected: url == projectPresetUrl(preset.key),
                tooltip: tr(context, preset.value),
                onPressed: enabled ? () => _choose(preset.key) : null,
                icon: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: SizedBox.square(
                    dimension: 28,
                    child: ProjectCoverImage(url: projectPresetUrl(preset.key)),
                  ),
                ),
                style: IconButton.styleFrom(
                  backgroundColor: url == projectPresetUrl(preset.key)
                      ? colors.primaryContainer
                      : null,
                ),
              ),
          ],
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: enabled ? _pick : null,
              child: Text(tr(context, 'Загрузить обложку')),
            ),
            if (url != null)
              TextButton(
                onPressed: enabled ? () => _choose(null) : null,
                child: Text(tr(context, 'Убрать обложку')),
              ),
          ],
        ),
        if (_error case final error?)
          Text(tr(context, error), style: TextStyle(color: colors.error)),
      ],
    );
  }
}

String? projectCoverPreview(String? value) =>
    projectCoverPresets.containsKey(value) ? projectPresetUrl(value!) : value;
