/// Failure raised by the project data layer with a user-readable [message].
class ProjectException implements Exception {
  const ProjectException(this.message);

  final String message;

  @override
  String toString() => message;
}
