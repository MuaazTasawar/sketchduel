/// Form rules. They mirror backend/app/models/user.py; the server has the last word.
abstract final class Validators {
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final _username = RegExp(r'^[A-Za-z0-9_]+$');

  static String? email(String? value) =>
      _email.hasMatch((value ?? '').trim()) ? null : 'Enter a valid email';

  static String? username(String? value) {
    final name = (value ?? '').trim();
    if (name.length < 3 || name.length > 20) return 'Use 3 to 20 characters';
    if (!_username.hasMatch(name)) return 'Only letters, digits and _';
    return null;
  }

  static String? newPassword(String? value) {
    final length = (value ?? '').length;
    if (length < 8) return 'Use at least 8 characters';
    if (length > 72) return 'Use at most 72 characters';
    return null;
  }

  /// When logging in, only check that there is something: older passwords may be shorter.
  static String? existingPassword(String? value) =>
      (value ?? '').isEmpty ? 'Enter your password' : null;
}
