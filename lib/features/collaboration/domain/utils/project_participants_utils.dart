/// Roles the current project member may grant, based on [role].
List<String> assignableProjectRoles(String role) => switch (role) {
  'SUPER_ADMIN' => ['SUPER_ADMIN', 'ADMIN', 'EXECUTOR'],
  'ADMIN' => ['ADMIN', 'EXECUTOR'],
  _ => [],
};

/// Whether [value] is a plausible invitation email address.
bool isInvitationEmail(String value) {
  final email = value.trim();
  final parts = email.split('@');
  if (email.length > 254 || parts.length != 2 || parts.first.length > 64) {
    return false;
  }
  final local = parts.first;
  if (local.startsWith('.') || local.endsWith('.') || local.contains('..')) {
    return false;
  }
  return RegExp(r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+$").hasMatch(local) &&
      RegExp(
        r'^(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$',
      ).hasMatch(parts.last);
}
