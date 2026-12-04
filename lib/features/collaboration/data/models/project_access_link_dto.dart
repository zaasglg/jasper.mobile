import '../../domain/collaboration_repository.dart';
import '../../domain/entities/project_access_link.dart';

class ProjectAccessLinkDto {
  const ProjectAccessLinkDto({required this.url, required this.role});

  final String url;
  final String role;

  factory ProjectAccessLinkDto.fromJson(Map<String, dynamic> json) {
    final url = json['url'] as String;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw const CollaborationException('Сервер вернул некорректную ссылку.');
    }
    return ProjectAccessLinkDto(url: url, role: json['role'] as String);
  }

  ProjectAccessLink toEntity() => ProjectAccessLink(url: url, role: role);
}
