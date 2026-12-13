import '../data/models.dart';
import '../engine/household.dart';
import 'shell.dart';

class ChecklistItem {
  const ChecklistItem(this.title, this.why, this.done, this.section);
  final String title;
  final String why;
  final bool done;
  final Section section;
}

/// What is still needed for a complete picture, judged from the records
/// themselves so a question already answered is never raised again.
List<ChecklistItem> checklist(HouseholdData data) {
  final earners = data.earners;
  return [
    ChecklistItem('Add household members', 'Everything else belongs to someone.',
        data.members.isNotEmpty, Section.household),
    ChecklistItem(
        'Complete income for every earner',
        'Needed for take-home pay and the monthly surplus.',
        earners.isNotEmpty &&
            earners.every(
                (m) => data.incomes.any((i) => i.memberId == m.id)),
        Section.household),
    ChecklistItem(
        'Add regular bills',
        'Housing, utilities, insurance and loans.',
        data.recurring.isNotEmpty,
        Section.spending),
    ChecklistItem(
        'Estimate everyday spending',
        'Groceries and other costs that vary.',
        data.budgets.isNotEmpty,
        Section.spending),
    ChecklistItem('Add accounts and debts', 'Needed for net worth.',
        data.accounts.isNotEmpty, Section.wealth),
    ChecklistItem('Set a goal', 'See what to put aside and by when.',
        data.goals.isNotEmpty, Section.goals),
  ];
}
