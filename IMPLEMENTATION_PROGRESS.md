# Implementation progress: feature expansion

Read this first in any new session, then check `git status` and the latest
commit, and continue from **Next action**. A stage is complete only when its
tests have passed in GitHub Actions.

- Branch: `redesign/expansion`, from `redesign/advisor` (PR #2, which builds on
  PR #1). Neither is merged.
- There is no local Flutter. Push the branch and read the "Flutter CI" run:
  analyze and tests first, then Android (APK and emulator test) and Windows.

## Stage 0: audit (done)

**Architecture.** `lib/data` (SQLite schema 3, typed row views, `Store` with
audit log, backup and restore), `lib/engine` (all calculations, integer cents),
`lib/screens`, `lib/ui`. Platform folders are generated in CI and adjusted by
`tool/prepare_platforms.py`.

**Already there.** Many accounts, debts, incomes, bills, goals and members can
be stored; mortgage analysis; RRSP/TFSA positions; RESP yearly ledger; advisor.

**Gaps found.**
- One estimate per everyday category (`budgets.category` is unique).
- Insurance has three kinds, no premium, dates or beneficiary.
- Vehicles and properties have no details and no link to their loans.
- One owner per account; one supporter per dependant.
- Only accounts and bills can be archived.
- Deleting a member or account cascades into incomes and transactions.

**Calculation conflicts to fix.**
1. One "Mortgage" bill suppresses the payment of *every* mortgage profile.
2. One debt bill suppresses the minimum payment of *every* other debt.
3. Bills, mortgage payments and debt minimums are assembled separately in
   `HouseholdData.cashFlow`, `plannedByCategory` and `Planning`; they need one
   source so premiums and payments are counted once.
4. Stage 3: every income total must respect start and end dates, and
   non-taxable benefits must bypass payroll estimates.
5. Stage 8: a confirmed TFSA, RRSP or RESP contribution must also update the
   room and grant records, once.

## Plan

| Stage | Database | Main work | State |
|---|---|---|---|
| 0 | | Audit and plan | Done |
| 1 | v4 | Joint owners, archive everywhere, safe delete, several estimates per category, full insurance records, vehicle and property details, debt and bill links, one list of obligations | In progress |
| 2 | | Equity per property and vehicle, net worth groups | |
| 3 | v5 | Income types and dates, life events | |
| 4 | v5 | Several supporters per dependant, rules enforced by triggers | |
| 5 | v6 | Annual RRSP/TFSA review and prompts | |
| 6 | v6 | RESP beneficiaries (individual and family), goals, withdrawals | |
| 7 | | Compact comparison when creating a short-term goal | |
| 8 | v7 | Contribution confirmations as transfers, reversal | |
| 9 | v7 | Salary deposit account per earner | |
| 10 | | PIN lock with secure storage | |
| 11 | | Integration review, builds, report | |

Rules: migrations only add or copy, never drop data; a copy of the old database
file is kept before upgrading; older backups stay restorable.

## Sessions

### 2026-12-13
- Stage 0 done.

## Next action

Stage 1: schema version 4 in `lib/data/database.dart`, then models, store,
obligations, screens and `test/multiple_entries_test.dart`.

## Known errors

None.
