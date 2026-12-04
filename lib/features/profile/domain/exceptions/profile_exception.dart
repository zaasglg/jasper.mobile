/// Failure raised by the profile data layer with a user-readable [message].
class ProfileException implements Exception {
  const ProfileException(this.message);

  final String message;

  @override
  String toString() => message;
}
