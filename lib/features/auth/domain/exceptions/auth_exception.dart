/// Failure raised by the auth data layer with a user-readable [message].
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}
