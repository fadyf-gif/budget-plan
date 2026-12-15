/// What one RESP is expected to receive in a year, by source.
library;

import 'dart:math' as math;

import '../data/models.dart';
import 'household.dart';
import 'rules.dart';

class RespFunding {
  const RespFunding({
    required this.account,
    required this.children,
    required this.personalCents,
    required this.basicCents,
    required this.basicIsOwnFigure,
    required this.additionalCents,
    required this.note,
  });

  final Account account;
  final List<Member> children;

  /// The household's own contributions.
  final int personalCents;

  /// Basic grant; null when it cannot be estimated.
  final int? basicCents;

  /// True when the household entered the grant figure.
  final bool basicIsOwnFigure;

  /// Income-tested additional grant; null without a family income figure.
  final int? additionalCents;
  final String note;

  /// Contributions and grants together. Grants are not the household's money
  /// to contribute and are shown apart.
  int get totalCents =>
      personalCents + (basicCents ?? 0) + (additionalCents ?? 0);
}

RespFunding respFunding(HouseholdData data, Account account, int year) {
  final children = data.beneficiariesOf(account);
  final grant = data.grantFor(account, year);
  final own = account.expectedGrantCents;
  final income = data.intSetting('family_net_income_cents');
  int? additional;
  if (income != null && own == null) {
    final rate = additionalCesgRateBps(income, year);
    additional = 0;
    for (final child in children) {
      final born = child.birthYear;
      if (born == null || year - born > 15) continue;
      final total = data.respYearlyFor(child.id);
      if (total == 0) continue;
      final whole = math.min(total, cesgAdditionalOnCents) * rate ~/ 10000;
      final mine =
          data.respShare(account, child.id, account.annualContributionCents);
      additional = additional! + whole * mine ~/ total;
    }
  }
  return RespFunding(
    account: account,
    children: children,
    personalCents: account.annualContributionCents,
    basicCents: own ?? grant.cents,
    basicIsOwnFigure: own != null,
    additionalCents: additional,
    note: own != null ? 'Grant figure as you entered it.' : grant.note,
  );
}
