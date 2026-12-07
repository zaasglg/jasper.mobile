import 'package:dio/dio.dart';
import 'package:pdfx/pdfx.dart';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../data/models/task_detail_model.dart';

class TaskAttachmentThumbnail extends StatefulWidget {
  const TaskAttachmentThumbnail({
    super.key,
    required this.file,
    required this.fallback,
    this.cacheWidth = 420,
  });

  final TaskFileModel file;
  final Widget fallback;
  final int cacheWidth;

  @override
  State<TaskAttachmentThumbnail> createState() =>
      _TaskAttachmentThumbnailState();
}

class _TaskAttachmentThumbnailState extends State<TaskAttachmentThumbnail> {
  late Uint8List? _bytes = _decode(widget.file.dataUrl);

  @override
  void didUpdateWidget(covariant TaskAttachmentThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.dataUrl != widget.file.dataUrl) {
      _bytes = _decode(widget.file.dataUrl);
    }
  }

  Uint8List? _decode(String? source) {
    if (source?.trimLeft().startsWith('data:') != true) return null;
    try {
      return UriData.parse(source!.trim()).contentAsBytes();
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final source = Uri.tryParse(file.dataUrl?.trim() ?? '');
    final svg =
        file.type == 'image/svg+xml' ||
        file.name.toLowerCase().endsWith('.svg') ||
        source?.data?.mimeType == 'image/svg+xml';
    final bytes = _bytes;
    if (bytes != null) {
      return svg
          ? SvgPicture.memory(
              bytes,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => widget.fallback,
            )
          : Image.memory(
              bytes,
              fit: BoxFit.cover,
              cacheWidth: widget.cacheWidth,
              errorBuilder: (_, _, _) => widget.fallback,
            );
    }
    if (source == null ||
        !source.hasAuthority ||
        (source.scheme != 'https' && source.scheme != 'http')) {
      return widget.fallback;
    }
    final url = source.removeFragment().toString();
    return svg
        ? SvgPicture.network(
            url,
            fit: BoxFit.cover,
            placeholderBuilder: (_) => widget.fallback,
            errorBuilder: (_, _, _) => widget.fallback,
          )
        : CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            memCacheWidth: widget.cacheWidth,
            placeholder: (_, _) => widget.fallback,
            errorWidget: (_, _, _) => widget.fallback,
          );
  }
}

class TaskPdfThumbnail extends StatefulWidget {
  const TaskPdfThumbnail({
    super.key,
    required this.source,
    required this.fallback,
  });

  final String source;
  final Widget fallback;

  @override
  State<TaskPdfThumbnail> createState() => _TaskPdfThumbnailState();
}

class _TaskPdfThumbnailState extends State<TaskPdfThumbnail> {
  final _cancel = CancelToken();
  late final _thumbnail = _renderFirstPage();

  Future<Uint8List?> _renderFirstPage() async {
    final source = widget.source;
    final uri = Uri.tryParse(source);
    final Uint8List bytes;
    if (source.startsWith('data:')) {
      bytes = UriData.parse(source).contentAsBytes();
    } else if (uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      final client = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
      try {
        final result = await client.get<Uint8List>(
          uri.removeFragment().toString(),
          options: Options(responseType: ResponseType.bytes),
          cancelToken: _cancel,
        );
        if (result.data == null || result.data!.isEmpty) return null;
        bytes = result.data!;
      } finally {
        client.close();
      }
    } else {
      return null;
    }
    if (!mounted) return null;
    final document = await PdfDocument.openData(bytes);
    try {
      if (!mounted || document.pagesCount == 0) return null;
      final page = await document.getPage(1);
      try {
        const width = 384.0;
        final image = await page.render(
          width: width,
          height: (width * page.height / page.width).clamp(1.0, 768.0),
          backgroundColor: '#FFFFFF',
        );
        return image?.bytes;
      } finally {
        await page.close();
      }
    } finally {
      await document.close();
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _thumbnail,
    builder: (context, snapshot) {
      final bytes = snapshot.data;
      return bytes == null
          ? widget.fallback
          : Image.memory(
              bytes,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (_, _, _) => widget.fallback,
            );
    },
  );
}
