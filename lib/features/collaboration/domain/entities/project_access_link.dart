import 'package:equatable/equatable.dart';

/// Public invitation link of a project with the role it grants.
class ProjectAccessLink extends Equatable {
  const ProjectAccessLink({required this.url, required this.role});

  final String url;
  final String role;

  ProjectAccessLink copyWith({String? url, String? role}) =>
      ProjectAccessLink(url: url ?? this.url, role: role ?? this.role);

  @override
  List<Object?> get props => [url, role];
}
