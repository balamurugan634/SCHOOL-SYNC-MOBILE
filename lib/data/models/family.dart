import '../json.dart';

/// One sign-in of the family (`GET /auth/family`): a student login the person can switch to.
class FamilyMember {
  const FamilyMember({required this.userId, required this.name, this.studentId, this.admissionNo, this.className, this.active = true, this.unread = 0});

  final String userId;
  final String? studentId;
  final String name;
  final String? admissionNo;

  /// "Grade 6 A", null when the student has no class.
  final String? className;

  /// False: the account is disabled and cannot be switched to.
  final bool active;

  /// Unread notifications of that account (the badge next to the child).
  final int unread;

  String get firstName {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty || parts.first.isEmpty ? name : parts.first;
  }

  factory FamilyMember.fromJson(Json j) => FamilyMember(
    userId: jStrOr(j['userId']),
    studentId: jStr(j['studentId']),
    name: jStrOr(j['name']),
    admissionNo: jStr(j['admissionNo']),
    className: jStr(j['className']),
    active: j['active'] as bool? ?? true,
    unread: jInt(j['unread']),
  );
}

/// The caller's family: every student login linked with the one signed in (the caller included).
class Family {
  const Family({this.currentUserId, this.members = const []});

  static const empty = Family();

  final String? currentUserId;
  final List<FamilyMember> members;

  /// The other children, not the one signed in.
  List<FamilyMember> get others => [for (final m in members) if (m.userId != currentUserId) m];

  /// More than one child: the switcher means something.
  bool get isFamily => members.length > 1;

  /// Another child has unread items (the dot on the avatar / Profile tab). A disabled account cannot be switched to, so it never counts.
  bool get othersUnread => others.any((m) => m.active && m.unread > 0);

  int get othersUnreadCount => others.where((m) => m.active).fold(0, (a, m) => a + m.unread);

  factory Family.fromJson(Json j) => Family(currentUserId: jStr(j['currentUserId']), members: jsonList(j['members']).map(FamilyMember.fromJson).toList(growable: false));
}
