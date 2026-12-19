import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:jospar/core/network/api_constants.dart';

const projectCoverPresets = {
  'aurora': 'Северное сияние',
  'dunes': 'Песчаные дюны',
  'forest': 'Туманный лес',
  'city': 'Ночной город',
};

const _legacyProjectCoverIds = {'mountains', 'orbit', 'sprout', 'sunrise'};

String projectPresetUrl(String id) => '/project-covers/$id.webp';

class ProjectCoverImage extends StatelessWidget {
  const ProjectCoverImage({super.key, required this.url, this.tint});

  final String url;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    Widget? image;
    final preset = [
      ...projectCoverPresets.keys,
      ..._legacyProjectCoverIds,
    ].any((id) => projectPresetUrl(id) == url);
    if (preset) {
      image = Image.asset('assets$url', fit: BoxFit.cover);
    } else if (url.startsWith('data:image/')) {
      final data = Uri.tryParse(url)?.data;
      if (data != null && data.isBase64) {
        try {
          image = Image.memory(
            data.contentAsBytes(),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          );
        } on FormatException {
          return const SizedBox.shrink();
        }
      }
    } else {
      final uri = Uri.tryParse(url);
      if (uri != null && (uri.scheme == 'https' || url.startsWith('/'))) {
        final resolved = ApiConstants.origin.resolveUri(uri).removeFragment();
        if (resolved.scheme == 'https') {
          image = CachedNetworkImage(
            imageUrl: resolved.toString(),
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => const SizedBox.shrink(),
          );
        }
      }
    }
    if (image == null) return const SizedBox.shrink();
    final overlay = tint;
    return ExcludeSemantics(
      child: overlay == null
          ? image
          : ColorFiltered(
              colorFilter: ColorFilter.mode(overlay, BlendMode.srcATop),
              child: image,
            ),
    );
  }
}
