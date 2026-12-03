import '../../data/models/me.dart';

/// The three working areas of the Expense claims screen.
enum ClaimsTab {
  mine('My claims'),
  approve('To approve'),
  pay('To pay');

  const ClaimsTab(this.label);
  final String label;

  /// The `?tab=` value of the route (`/claims?tab=approve`).
  static ClaimsTab? parse(String? v) {
    for (final t in ClaimsTab.values) {
      if (t.name == v) return t;
    }
    return null;
  }
}

/// What the signed-in person may do with expense claims (UI gating only: the API enforces every call).
///
/// Every staff role holds `claims:create` / `claims:view` at `own`; approvers hold `claims:approve` at `school`, accounts `claims:pay` at
/// `school` (each together with `claims:view` at `school`, which is what opens the queue). Students and parents hold none of these.
class ClaimsAccess {
  const ClaimsAccess({this.canRaise = false, this.canViewOwn = false, this.canApprove = false, this.canPay = false});

  /// May raise claims of their own.
  final bool canRaise;

  /// May see their own claims.
  final bool canViewOwn;

  /// May decide other people's claims (the "To approve" tab).
  final bool canApprove;

  /// May pay approved claims (the "To pay" tab).
  final bool canPay;

  static const none = ClaimsAccess();

  /// Nothing at all: the screen explains there is no access.
  bool get any => canViewOwn || canApprove || canPay;

  /// The tabs this person gets, in order.
  List<ClaimsTab> get tabs => [if (canViewOwn) ClaimsTab.mine, if (canApprove) ClaimsTab.approve, if (canPay) ClaimsTab.pay];

  static ClaimsAccess of(Me? me) {
    if (me == null) return none;
    bool school(String key) => me.scopeOf(key) == PermissionScope.school;
    final viewSchool = school('claims:view');
    return ClaimsAccess(
      canRaise: me.can('claims:create'),
      canViewOwn: me.canAny(const ['claims:view', 'claims:create']),
      canApprove: school('claims:approve') && viewSchool,
      canPay: school('claims:pay') && viewSchool,
    );
  }
}
