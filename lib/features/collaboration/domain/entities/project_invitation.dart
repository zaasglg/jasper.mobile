import 'package:equatable/equatable.dart';

/// A pending invite for a project member, identified by email.
class ProjectInvitation extends Equatable {
  const ProjectInvitation(this.email, this.role);

  final String email;
  final String role;

  ProjectInvitation copyWith({String? email, String? role}) =>
      ProjectInvitation(email ?? this.email, role ?? this.role);

  @override
  List<Object?> get props => [email, role];
}
