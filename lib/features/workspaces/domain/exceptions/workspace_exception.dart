/// Failure raised by the workspace data layer with a user-readable [message].
class WorkspaceException implements Exception {
  const WorkspaceException(this.message);

  final String message;

  @override
  String toString() => message;
}
