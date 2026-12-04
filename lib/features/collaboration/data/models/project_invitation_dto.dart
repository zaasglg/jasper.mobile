import '../../domain/entities/project_invitation.dart';

class ProjectInvitationDto {
  const ProjectInvitationDto({required this.email, required this.role});

  final String email;
  final String role;

  factory ProjectInvitationDto.fromJson(Map<String, dynamic> json) =>
      ProjectInvitationDto(
        email: json['email'] as String,
        role: json['role'] as String,
      );

  ProjectInvitation toEntity() => ProjectInvitation(email, role);
}
