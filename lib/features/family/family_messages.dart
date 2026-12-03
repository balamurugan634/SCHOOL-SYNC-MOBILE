import '../../core/network/app_exception.dart';

class FamilyFailure {
  const FamilyFailure(this.message, {this.title, this.lockedFor});
  final String message;
  final String? title;

  /// Set when the account is locked, so the sheet can say for how long.
  final Duration? lockedFor;
}

/// Friendly texts for "Add another child", "Remove" and "switch", mapped from the API's stable codes.
///
/// A wrong username and a wrong password are the SAME answer (the API says 401 `INVALID_CREDENTIALS` for both), and so is the text:
/// the sheet never tells whether a username exists.
FamilyFailure describeFamilyFailure(Object error) {
  final ex = AppException.from(error);
  switch (ex.code) {
    case 'INVALID_CREDENTIALS':
      return const FamilyFailure('Those details did not work. Check the username and password of the other child and try again.', title: 'Could not add this child');
    case 'ACCOUNT_LOCKED':
      final secs = ex.retryAfter?.inSeconds ?? (ex.extra['retryAfterSeconds'] as num?)?.toInt();
      return FamilyFailure(
        secs == null ? 'Too many wrong attempts, so adding a child is paused for a while. Please try again later.' : 'Too many wrong attempts, so adding a child is paused. Please try again in ${_wait(secs)}.',
        title: 'Please wait',
        lockedFor: secs == null ? null : Duration(seconds: secs),
      );
    case 'RATE_LIMITED':
      return const FamilyFailure('Too many attempts in a short time. Please wait a minute and try again.', title: 'Slow down');
    case 'ALREADY_LINKED_ELSEWHERE':
      return const FamilyFailure('That login already belongs to another family. Ask the school office to join them.', title: 'Already linked');
    case 'FAMILY_FULL':
      return const FamilyFailure('A family can have at most 10 logins. Remove one before adding another.', title: 'Family is full');
    case 'FAMILY_SELF_LINK':
      return const FamilyFailure('That is the login you are signed in with. Enter the details of your other child.', title: 'Same login');
    case 'FAMILY_STUDENTS_ONLY':
      return const FamilyFailure('Only a student login can be added to your children.', title: 'Student logins only');
    case 'NO_STUDENT_PROFILE':
      return const FamilyFailure('That login is not linked to a student record. Ask the school office.', title: 'Could not add this child');
    case 'ACCOUNT_DISABLED':
      return const FamilyFailure('This login has been disabled. Please contact the school office.', title: 'Login disabled');
    case 'NOT_IN_FAMILY':
      return const FamilyFailure('That child is no longer part of your family. The list has been refreshed.', title: 'Could not switch');
    case 'SUBSCRIPTION_EXPIRED':
      return const FamilyFailure('This school\'s subscription has ended, so changes are disabled. Please contact the school office.', title: 'School subscription ended');
  }
  switch (ex.kind) {
    case ErrorKind.network:
    case ErrorKind.timeout:
      return const FamilyFailure('We could not reach your school\'s server. Check your internet connection and try again.', title: 'You seem to be offline');
    case ErrorKind.rateLimited:
      return const FamilyFailure('Too many attempts in a short time. Please wait a minute and try again.', title: 'Slow down');
    case ErrorKind.server:
      return const FamilyFailure('The school\'s server is having trouble. Please try again in a few minutes.', title: 'Server problem');
    case ErrorKind.validation:
      return FamilyFailure(ex.displayMessage, title: 'Check the details');
    default:
      return FamilyFailure(ex.displayMessage, title: 'Something went wrong');
  }
}

String _wait(int secs) {
  if (secs < 90) return '$secs seconds';
  final m = (secs / 60).ceil();
  return '$m minutes';
}
