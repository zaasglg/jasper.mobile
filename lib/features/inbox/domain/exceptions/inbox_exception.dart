/// Failure raised by the Inbox data layer with a user-readable [message].
class InboxException implements Exception {
  const InboxException(this.message);

  final String message;

  @override
  String toString() => message;
}
