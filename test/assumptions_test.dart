/// The figures the app plans with: reviewing them, keeping their history,
/// and warning when they are behind.
library;

import 'package:budget_plan/core/dates.dart';
import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/engine/assumptions.dart';
import 'package:budget_plan/engine/planning.dart';
import 'package:budget_plan/engine/portfolio.dart';
import 'package:budget_plan/engine/rules.dart';
import 'package:budget_plan/engine/tax_tables.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Assumption find(Iterable<Assumption> all, String key) =>
    all.firstWhere((a) => a.key == key);

void main() {
  group('the catalogue', () {
    test('covers the figures that go out of date', () {
      final keys = [for (final s in assumptionCatalogue()) s.key];
      expect(
          keys,
          containsAll([
            'federal_brackets',
            'ontario_brackets',
            'federal_basic_amount',
            'cpp_ympe',
            'cpp_yampe',
            'oas_monthly',
            'oas_recovery_threshold',
            'rrsp_limit',
            'tfsa_limit',
            'cesg_lifetime',
            'rrif_factors',
            'inflation',
            'return',
            'volatility',
          ]));
      expect(keys.toSet().length, keys.length, reason: 'keys are unique');
    });

    test('ships the same figures the engine uses', () {
      final all = assumptionCatalogue();
      final table = TaxTable.forYear(assumptionsPublishedYear);
      expect(find2(all, 'cpp_ympe').defaultValue, table.ympe);
      expect(find2(all, 'tfsa_limit').defaultValue, table.tfsaLimit);
      expect(find2(all, 'oas_monthly').defaultValue, oasMonthlyAt65Cents);
      expect(find2(all, 'oas_recovery_threshold').defaultValue,
          oasRecoveryThresholdFor(assumptionsPublishedYear));
      expect(find2(all, 'inflation').defaultValue, inflationBps);
    });

    test('says which figures an entry here actually changes', () {
      final all = assumptionCatalogue();
      final applied = [
        for (final s in all)
          if (s.appliesToCalculations) s.key
      ];
      expect(applied, ['inflation', 'return', 'volatility']);
      // Everything else must say where it comes from, so a household can
      // check it without the app looking anything up.
      for (final s in all) {
        expect(s.source, isNotEmpty, reason: s.key);
        expect(s.affects, isNotEmpty, reason: s.key);
      }
    });
  });

  group('reviewing', () {
    test('defaults are shown as never checked and due', () async {
      final store = await memoryStore();
      final all = assumptionsFor(store.data);
      final oas = find(all, 'oas_monthly');
      expect(oas.valueCents, oasMonthlyAt65Cents);
      expect(oas.status, AssumptionStatus.unverified);
      expect(oas.reviewedOn, isNull);
      expect(oas.dueOn(store.today), isTrue,
          reason: 'nothing has been checked on this device yet');
      expect(oas.edited, isFalse);
      await store.close();
    });

    test('a review records the date, source and next review', () async {
      final store = await memoryStore();
      await store.reviewAssumption(
        'oas_monthly',
        valueCents: 80000,
        effectiveYear: 2028,
        source: 'Service Canada, January 2028 payment table',
        status: AssumptionStatus.verified,
      );
      final a = find(assumptionsFor(store.data), 'oas_monthly');
      expect(a.valueCents, 80000);
      expect(a.effectiveYear, 2028);
      expect(a.status, AssumptionStatus.verified);
      expect(a.source, contains('Service Canada'));
      expect(isoDate(a.reviewedOn!), isoDate(store.today));
      expect(a.nextReviewOn, addMonths(store.today, defaultReviewMonths));
      expect(a.dueOn(store.today), isFalse, reason: 'just reviewed');
      expect(a.edited, isTrue);
      await store.close();
    });

    test('an acknowledged reminder does not come back until it is due',
        () async {
      final store = await memoryStore();
      final before = dueForReview(assumptionsFor(store.data), store.today);
      expect(before, isNotEmpty);
      for (final a in before) {
        await store.reviewAssumption(a.key, status: a.status);
      }
      expect(dueForReview(assumptionsFor(store.data), store.today), isEmpty);

      // A year later it is due again.
      final later = addMonths(store.today, defaultReviewMonths);
      expect(dueForReview(assumptionsFor(store.data), later), isNotEmpty);
      await store.close();
    });

    test('acknowledging does not claim the figure was verified', () async {
      final store = await memoryStore();
      await store.reviewAssumption('tfsa_limit',
          status: AssumptionStatus.unverified);
      final a = find(assumptionsFor(store.data), 'tfsa_limit');
      expect(a.status, AssumptionStatus.unverified);
      expect(a.dueOn(store.today), isFalse);
      await store.close();
    });

    test('postponing puts it off without recording a check', () async {
      final store = await memoryStore();
      await store.postponeAssumption('tfsa_limit');
      final a = find(assumptionsFor(store.data), 'tfsa_limit');
      expect(a.reviewedOn, isNull, reason: 'nobody checked anything');
      expect(a.dueOn(store.today), isFalse);
      expect(a.dueOn(addMonths(store.today, 2)), isTrue);
      await store.close();
    });

    test('the review interval can be changed', () async {
      final store = await memoryStore();
      await store.setSetting('assumption_review_months', '6');
      await store.reviewAssumption('tfsa_limit',
          status: AssumptionStatus.verified);
      final a = find(assumptionsFor(store.data), 'tfsa_limit');
      expect(a.nextReviewOn, addMonths(store.today, 6));
      await store.close();
    });

    test('every change keeps what the figure was before', () async {
      final store = await memoryStore();
      await store.reviewAssumption('tfsa_limit',
          valueCents: 750000, status: AssumptionStatus.verified);
      await store.reviewAssumption('tfsa_limit',
          valueCents: 800000,
          effectiveYear: 2028,
          status: AssumptionStatus.verified);
      await store.reviewAssumption('tfsa_limit', valueCents: 850000);

      final history = await store.assumptionHistory('tfsa_limit');
      expect(history, hasLength(2), reason: 'one row per change before now');
      expect(history.first['value_cents'], 800000, reason: 'newest first');
      expect(history.last['value_cents'], 750000);
      expect(find(assumptionsFor(store.data), 'tfsa_limit').valueCents, 850000);
      await store.close();
    });
  });

  group('warnings', () {
    test('a figure recorded against a built-in table is not used silently',
        () async {
      final store = await memoryStore();
      await store.reviewAssumption('oas_recovery_threshold',
          valueCents: 10000000,
          effectiveYear: 2028,
          status: AssumptionStatus.verified);
      final a = find(assumptionsFor(store.data), 'oas_recovery_threshold');
      expect(a.recordedButNotUsed, isTrue);
      expect(a.problems(store.today, 2028).first,
          contains('still plans with the one built into it'));
      await store.close();
    });

    test('a planning assumption is used, so it is not warned about', () async {
      final store = await memoryStore();
      await store.reviewAssumption('inflation',
          valueCents: 250, status: AssumptionStatus.verified);
      final a = find(assumptionsFor(store.data), 'inflation');
      expect(a.edited, isTrue);
      expect(a.recordedButNotUsed, isFalse);
      expect(a.problems(store.today, store.today.year), isEmpty);
      expect(store.data.assumed('inflation', inflationBps), 250);
      await store.close();
    });

    test('a figure for an older year is reported as behind', () async {
      final store = await memoryStore();
      await store.reviewAssumption('tfsa_limit',
          effectiveYear: 2027, status: AssumptionStatus.verified);
      final a = find(assumptionsFor(store.data), 'tfsa_limit');
      expect(a.behindFor(2027), isFalse);
      expect(a.behindFor(2029), isTrue);
      expect(a.problems(store.today, 2029).join(),
          contains('using the 2027 figure for 2029'));
      await store.close();
    });

    test('needing review puts figures that are behind first', () async {
      final store = await memoryStore();
      final all = assumptionsFor(store.data);
      final order = needingReview(all, store.today, 2030);
      expect(order.first.behindFor(2030), isTrue);
      await store.close();
    });
  });

  group('a tax year with no published table', () {
    test('is named rather than passed off as current', () {
      expect(TaxTable.isPublishedFor(2026), isTrue);
      expect(TaxTable.isPublishedFor(TaxTable.latestPublishedYear), isTrue);
      expect(TaxTable.borrowedNoteFor(2027), isNull);

      final future = TaxTable.borrowedNoteFor(TaxTable.latestPublishedYear + 2);
      expect(future, isNotNull);
      expect(future, contains('${TaxTable.latestPublishedYear}'));
      expect(future, contains('probably overstated'));

      final old = TaxTable.borrowedNoteFor(2019);
      expect(old, contains('earliest'));
    });

    test('the plan says so beside its figures', () async {
      final store = await memoryStore();
      await seed(store);
      final plan = Planning(store.data,
          today: DateTime(TaxTable.latestPublishedYear + 2, 3, 1));
      expect(plan.staleFigures.join(), contains('brackets and credits'));
      expect(plan.assumptions.join(), contains('brackets and credits'),
          reason: 'the warning travels with the assumptions people see');
      await store.close();
    });

    test('a year with its own table warns about nothing', () async {
      final store = await memoryStore();
      await seed(store);
      final plan = Planning(store.data, today: DateTime(2027, 3, 1));
      expect(
          plan.staleFigures.where((w) => w.contains('brackets')), isEmpty);
      await store.close();
    });
  });

  test('older databases gain the assumption tables and keep their records',
      () async {
    final store = await memoryStore();
    await seed(store);
    await store.reviewAssumption('tfsa_limit',
        valueCents: 750000, status: AssumptionStatus.verified);
    final text = await store.exportBackup();
    await store.close();

    final restored = await memoryStore();
    await restored.restoreBackup(text);
    expect(restored.data.accounts, isNotEmpty,
        reason: 'the records came back');
    expect(schemaVersion, greaterThanOrEqualTo(15));
    await restored.close();
  });
}

AssumptionSpec find2(Iterable<AssumptionSpec> all, String key) =>
    all.firstWhere((s) => s.key == key);
