/// What needs attention in each person's RRSP and TFSA records.
library;

import '../core/money.dart';
import '../data/models.dart';
import 'household.dart';
import 'registered_room.dart';
import 'rules.dart';

/// A TFSA withdrawal at least this large is worth a reminder.
const largeTfsaWithdrawalCents = 500000;

enum PromptKind {
  newYear,
  missingFigures,
  reconcile,
  overContribution,
  withdrawal,
  overPlanned,
}

class RegisteredPrompt {
  const RegisteredPrompt(this.kind, this.member, this.year, this.title,
      this.detail);
  final PromptKind kind;
  final Member member;

  /// The tax year the prompt is about.
  final int year;
  final String title;
  final String detail;

  bool get urgent => kind == PromptKind.overContribution;
}

List<RegisteredPrompt> registeredPrompts(HouseholdData data, DateTime today) {
  final year = today.year;
  final result = <RegisteredPrompt>[];
  for (final m in data.members) {
    if (m.role == MemberRole.dependant) continue;
    final accounts =
        data.openAccounts.where((a) => a.ownerId == m.id).toList();
    bool has(AccountKind kind) => accounts.any((a) => a.kind == kind);
    final positions = data.positions.where((p) => p.memberId == m.id);
    final tfsaMoves =
        data.tfsaMoves.where((x) => x.memberId == m.id).toList();
    final rrspMoves = data.rrspMoves.where((x) => x.memberId == m.id);
    final rrsp = has(AccountKind.rrsp) ||
        rrspMoves.isNotEmpty ||
        positions.any((p) => p.rrspLimitCents != null);
    final tfsa = has(AccountKind.tfsa) ||
        tfsaMoves.isNotEmpty ||
        positions.any((p) => p.tfsaRoomCents != null);
    if (!rrsp && !tfsa) continue;
    void add(PromptKind kind, String title, String detail, [int? about]) =>
        result.add(RegisteredPrompt(
            kind, m, about ?? year, '${m.name}: $title', detail));

    final current = data.position(m.id, year);
    if (current == null) {
      final early = today.month <= 4;
      add(
          early ? PromptKind.newYear : PromptKind.missingFigures,
          early ? 'update the $year figures' : '$year figures are missing',
          'Enter the RRSP limit from the Notice of Assessment and the TFSA room from CRA My Account.');
    } else {
      final missing = [
        if (rrsp && current.rrspLimitCents == null) 'RRSP deduction limit',
        if (tfsa &&
            current.tfsaRoomCents == null &&
            !positions.any((p) => p.tfsaHistoryComplete))
          'TFSA room',
      ];
      if (missing.isNotEmpty && today.month > 4) {
        add(PromptKind.missingFigures, '$year figures are incomplete',
            'Still missing: ${missing.join(' and ')}.');
      }
    }

    final last = data.position(m.id, year - 1);
    final lastPaid = [
      last?.rrspContributedCents ?? 0,
      data.rrspRecorded(m.id, year - 1),
    ].reduce((a, b) => a > b ? a : b);
    if (rrsp && lastPaid > 0 && last?.rrspDeductedCents == null) {
      add(
          PromptKind.reconcile,
          'record the ${year - 1} RRSP deduction',
          'You contributed ${formatMoney(lastPaid)}. Enter what was deducted on the ${year - 1} return so the rest is carried forward.',
          year - 1);
    }

    final position = rrspPosition(current,
        recordedCents: data.rrspRecorded(m.id, year));
    if (position != null && position.roomCents < 0) {
      final over = -position.roomCents;
      add(
          PromptKind.overContribution,
          'RRSP contributions are over the limit',
          position.penalizedExcessCents > 0
              ? '${formatMoney(over)} over; the amount above the ${formatMoney(rrspExcessAllowanceCents)} allowance is taxed 1% a month. Check with the CRA.'
              : '${formatMoney(over)} over, within the ${formatMoney(rrspExcessAllowanceCents)} allowance. Do not contribute more.');
    }
    final room = tfsaRoom(
        year: year,
        moves: tfsaMoves,
        positions: positions,
        birthYear: m.birthYear);
    if (room.roomCents != null && room.roomCents! < 0) {
      add(
          PromptKind.overContribution,
          'TFSA may be over-contributed',
          '${formatMoney(-room.roomCents!)} over ${room.confirmed ? 'the CRA figure' : 'the estimate'}. An excess is taxed 1% a month.');
    }

    final withdrawn = tfsaYear(year, tfsaMoves).withdrawn;
    if (withdrawn >= largeTfsaWithdrawalCents) {
      add(PromptKind.withdrawal, 'TFSA withdrawal of ${formatMoney(withdrawn)}',
          'It can be put back without using other room only from January 1, ${year + 1}.');
    }

    final planned = accounts
        .where((a) => a.kind == AccountKind.tfsa)
        .fold<int>(0, (s, a) => s + a.annualContributionCents);
    if (room.roomCents != null &&
        room.roomCents! >= 0 &&
        planned > room.roomCents!) {
      add(PromptKind.overPlanned, 'planned TFSA saving exceeds the room',
          'Regular contributions add up to ${formatMoney(planned)} a year; ${formatMoney(room.roomCents!)} of room is left.');
    }
  }
  return result;
}
