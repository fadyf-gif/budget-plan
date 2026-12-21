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
| 1 | v4 | Joint owners, archive everywhere, safe delete, several estimates per category, full insurance records, vehicle and property details, debt and bill links, one list of obligations | Done |
| 2 | | Equity per property and vehicle, net worth groups | Done |
| 3 | v5 | Income types and dates, life events | Done |
| 4 | v6 | Several supporters per dependant, rules enforced by triggers | Done |
| 5 | v7 | Annual RRSP/TFSA review and prompts | Done |
| 6 | v8 | RESP beneficiaries (individual and family), funding, withdrawals | Done |
| 7 | | Compact comparison when creating a short-term goal | Done |
| 8 | v9 | Contribution confirmations as transfers, reversal | Done |
| 9 | v10 | Salary deposit account per earner | Done |
| 10 | | PIN lock with secure storage | Done |
| 11 | | Integration review, builds, report | |

Rules: migrations only add or copy, never drop data; a copy of the old database
file is kept before upgrading; older backups stay restorable.

## Stage 1 results

Passed in run 49277274267 (commit 89cce00): analyze with no issues, 70 tests
and 13 screen renders, Android APK build and emulator test, Windows build.

Changed: `lib/data/{database,models,store}.dart`,
`lib/engine/{household,planning,protection}.dart`,
`lib/screens/{goals,household,spending,wealth}.dart`, `lib/screens/advisor/tax.dart`,
`lib/ui/{adviser_editors,editors,forms,widgets}.dart`,
`test/multiple_entries_test.dart` (new), `test/store_test.dart`.

Behaviour changes to mention in the final report:
- A debt's minimum payment now counts in cash flow when no bill covers it.
- A person or account with history is archived, not deleted.

Open: screens have only been checked by automated layout tests, not by eye.
"Details" of a record is its card plus its change history.

## Stage 2 results

Passed in run 49397649514: analyze with no issues, 72 tests and 13 screen
renders, Android APK build and emulator test, Windows build.

Changed: `lib/engine/household.dart` (`netWorthBreakdown`, `assetSummary`),
`lib/ui/breakdown.dart` (new), `lib/screens/{overview,wealth}.dart`,
`lib/ui/editors.dart`, `test/equity_test.dart` (new).

## Stage 3 results

Passed in run 49400281246: analyze with no issues, all tests and screen
renders, Android APK build and emulator test, Windows build.

Changed: `lib/data/{database,models,store}.dart` (schema 5),
`lib/engine/{household,planning,protection}.dart`, `lib/screens/household.dart`,
`lib/ui/editors.dart`, `test/life_events_test.dart` (new).

Limits to report: a leave changes the current monthly rate, so tax during a
partial year is approximate; EI amounts and eligibility are never assumed.

## Stage 4 results

Passed in run 49402687103: analyze with no issues, all tests and screen
renders, Android APK build and emulator test, Windows build.

Changed: `lib/data/{database,models,store}.dart` (schema 6),
`lib/engine/household.dart`, `lib/screens/household.dart`,
`lib/ui/editors.dart`, `test/dependants_test.dart` (new).

## Stage 5 results

Passed in run 49448604537: analyze with no issues, 90 tests and 13 screen
renders, Android APK build and emulator test, Windows build.

Changed: `lib/data/{database,models,store}.dart` (schema 7),
`lib/engine/{registered_prompts (new),registered_room,planning,household}.dart`,
`lib/ui/{adviser_editors,prompts (new)}.dart`,
`lib/screens/{overview,advisor/tax}.dart`,
`test/registered_update_test.dart` (new), `test/advisor_journey_test.dart`.

## Stage 6 results

Schema 8. Run 49450019029: analyze clean, 96 tests + 13 screen renders, Android and Windows builds passed.

Changed: `lib/data/{database,models,store}.dart`,
`lib/engine/{resp_funding (new),household,planning}.dart`,
`lib/ui/{editors,adviser_editors}.dart`,
`lib/screens/{wealth,advisor/commitments}.dart`,
`test/resp_plans_test.dart` (new).

Decisions to report: only "has a SIN" is stored, not the number; a family
plan shares contributions equally between its children.

## Stage 7 results

Run 49450722061 passed. `lib/engine/alternatives.dart`, `lib/ui/alternatives_dialog.dart`,
`test/goal_alternatives_test.dart`. Popup after creating a short-term goal; also under
"Other uses of this amount". Missing data is explained, nothing assumed.

## Stage 8 results

Schema 9 (`contributions` table, plan_start columns). Run 49491966429: analyze clean,
109 tests + 13 screen renders, Android APK and emulator test, Windows build passed.

Changed: `lib/data/{database,models,store}.dart`,
`lib/engine/{contribution_plan (new),household}.dart`,
`lib/ui/{contribution_tracker (new),editors}.dart`,
`lib/screens/{goals,wealth}.dart`, `test/contributions_test.dart` (new).

Behaviour: a confirmation adds a transfer (not spending, net worth unchanged), adds to goal
savings, and records TFSA/RRSP/RESP year figures once. An existing transfer in the interval can
be used instead of a new one. Undo adds an opposite transfer and keeps both on record; the
interval can then be confirmed again. Transactions behind confirmations cannot be edited or
deleted; goals with contribution history are archived, not deleted. Future intervals are not
listed. Custom schedules and payroll-deducted accounts are not tracked.

## Stage 9 results

Schema 10. Run 49494185092: analyze clean, 115 tests + 13 screen renders, Android and Windows builds passed.
`accounts.salary_member_id/salary_income_id` with unique indexes (one account per earner and per job),
chequing-only and job-owner triggers; marking an account moves the mark; deposits are never counted as pay.

## Stage 10 results

No schema change. Run 49541311480: analyze clean, 125 tests + 13 screen renders, Android APK and emulator test,
Windows build passed. `lib/services/{passcode,privacy}.dart`, `lib/ui/lock_screen.dart`, `test/passcode_test.dart`,
`tool/prepare_platforms.py` (Android minSdk 23 and a FLAG_SECURE channel in the generated runner).

Limits, stated honestly: only a salted PBKDF2 hash is kept, in platform secure storage; the database file is not
encrypted; 4 digits are guessable, so mistakes are slowed (30 s doubling after 5). Forgotten passcode: remove it after a
24-hour wait, data kept. Hiding from screenshots and recent apps is Android only (checked by build, not on a device);
on Windows the app covers its own content when it loses focus. Not done: storing a child's SIN (only "has a SIN" is kept).

## Brief 4: recurring transactions and HBP tracking (branch redesign/recurring)

Schema v11 (occurrences; recurring direction/cancelled/track_from; reversible entries) and v12 (hbp_plans,
hbp_repayments with designation limits). Both additive, backed up as `.v10-backup` / `.v11-backup`.

Recurring: income and expense schedules (all frequencies, pause/resume, cancel, end dates). Schedules set to
"Ask me to confirm each time" generate every due date once (unique per schedule and date), however long the app was
closed. A launch/resume prompt, a dashboard banner and one review screen (overdue income, overdue expenses, due today,
postponed) let each item be confirmed with the actual amount, date and account, skipped, postponed or its schedule
edited. Nothing changes a balance until confirmed. Confirmed items are normal transactions: editing amount, date or
account corrects balances by the difference (balances are derived). "Reverse" keeps the record, removes its effect and
returns the scheduled item to review. Payments to a debt account are recorded as transfers.

HBP: plans per person in the RRSP area; first repayment year (second year after, or fifth year for withdrawals 2022 to
2028, CRA-confirmed override allowed), 15-year period, yearly minimum = balance over years left, 60-day window, shortfall
tracked as income inclusion (not a cash expense, reduces balance), CRA figures override and reconcile, optional monthly
savings target. Repayments exist only when the household designates part of an existing RRSP contribution; designated
amounts are excluded from deductible RRSP contributions, cannot exceed the contribution, and block deleting/shrinking it.

Results: run 49664834642 on redesign/recurring: analyze clean, 148 tests + 13 screen renders, Android APK + emulator
test and Windows build passed.

Limits: reminders are in-app (launch, resume, dashboard); no OS notifications (would need a new plugin). Recurring income
schedules confirm real receipts only; planning still uses Incomes. No widget test of the review screen yet (engine and
store are tested; the integration test covers the schedule form). CRA's page gives the deferral window as 2022 to 2028 in
its text but 2026 in one example; verify with your CRA statement and use the override.

## Brief 5: comprehensive planning suite (branch redesign/planning-suite, from redesign/recurring)

Audit against the eight areas. Already built: financial management, recurring transactions, HBP, mortgage and debt
analysis, CPP/OAS/RRSP/TFSA/RESP/FHSA, OAS recovery tax, retirement stress tests, ranked recommendations with working,
backup/restore, PIN lock, CSV/PDF export. Genuine gaps, in build order:

| Stage | Gap | State |
|---|---|---|
| A | Monte Carlo retirement simulation (sequence risk, success rate, spending for a target success rate) | Done |
| B | Investment risk analytics: volatility, drawdown, fee drag, imported return history | |
| C | Tax: capital gains and non-registered tax, RRIF minimums, withdrawal order, other provinces | |
| D | Insurance gap analysis (income replacement) and estate estimate | |
| E | Recommendation action tracking | |
| F | Encrypted backups | |
| G | Plain-language interpretation of results and a full planning report | |

There is no local Flutter or pub.dev access; CI is the test oracle, as in earlier briefs.

### Stage A results

`lib/engine/monte_carlo.dart` (new), `lib/engine/retirement.dart` (optional per-year return path and tax hook; the
deterministic path is unchanged and its existing tests still pass), `lib/screens/advisor/monte_carlo_panel.dart` (new,
runs in an isolate), `test/monte_carlo_test.dart` (new, 11 tests). CI run 49826347306: analyze clean, all tests,
Windows build passed.

Model: lognormal yearly returns whose median growth is the planning return, independent between years, fixed inflation,
volatility 15% (equity) and 5% (fixed income), correlation 20%, all editable constants in `monte_carlo.dart` and not
published forecasts. 3,000 runs, seeded. The same random numbers are reused across spending levels, so success always
falls as spending rises. Retirement tax inside the simulation uses a $250-grid interpolation of the exact payroll tax
(tested within $10).

Limits: no fat tails or clustered bad years, so tail results are optimistic; inflation is not random; no survivor,
longevity or health-cost risk. Screens checked by layout tests only.

## Sessions

### 2026-12-13
- Stage 0 done.

### 2026-12-14
- Stages 1 to 8 done.

## Next action

Stage 11 summary delivered in docs/EXPANSION_REPORT.md; open the pull request. Nothing else pending.

## Known errors

None known. Screens are checked by automated layout tests only, not by hand on a tablet.

## Brief 5, stages B-G (branch redesign/planning-suite, schema v13)

| Stage | Delivered | Where |
|---|---|---|
| A | Monte Carlo retirement simulation (seeded, bands, success rate, sustainable spending) | engine/monte_carlo.dart, monte_carlo_panel.dart |
| B | Investment risk: return-series statistics, risk ranges, fee drag | engine/risk.dart, risk_view.dart |
| C | Tax planning: RRIF minimums, 50% capital-gains inclusion, withdrawal-order comparison | engine/tax_planning.dart, tax_plan_view.dart |
| D | Estate: Ontario probate tax, liquidity, document checklist | engine/estate.dart, estate_view.dart |
| E | Action tracking (schema v13, `actions` table, backup included) | engine/actions.dart, actions_view.dart |
| F | Passphrase-encrypted backups (AES-256-GCM, PBKDF2-SHA256 200k) | services/backup_crypto.dart |
| G | Plain-language report and AI-ready brief built only from engine output | engine/report.dart, Advisor summary buttons |

### Known limits
Ontario tax tables only; no dividends or foreign income; Monte Carlo uses
lognormal returns, fixed volatility, no random inflation; no built-in historical
data (user supplies returns); database file not encrypted, only backups;
no live AI call (the brief is text to paste into an assistant); debt payoff
strategies (avalanche/snowball) not built as a separate tool; screens checked by
layout tests, not on a device.

## Final QA pass (brief 6)

Defects found and fixed, each with a regression test:

1. **Bracket-fill withdrawal** used only the federal first bracket ($58,523). It now uses the lower of federal and Ontario ($53,891 in 2026).
2. **RRIF minimum** began at age 72; it now begins at 71 (the factor for age 71 on January 1 of the first year after conversion).
3. **OAS recovery threshold** was one fixed 2026 figure for all years; now by year (2026 $95,323, 2027 $97,801).
4. **HBP withdrawal limit** was not checked; now $60,000 (from 2024) or $35,000 before, enforced in the form.
5. **RRSP recommendation** could appear while a shortfall, short emergency fund or costly debt existed; it now waits for those, and shows TFSA room and its assumptions.
6. **Recommendation order** relied on an unstable sort inside a severity level; now deterministic.

Checked and found correct (no change): CESG rates and room, CPP/OAS adjustment rates, 2027 federal brackets, TFSA/RRSP limits, 2027 YMPE/YAMPE, payroll tax on non-taxable income, income start/end dates, double-confirmation guard, undo, backup round trip.

Not verified or not done: see the limitations in docs/TAX_SOURCES.md. No manual device testing, emulator launch test, or large-dataset performance run was possible in this environment; CI runs layout and journey tests only.

## Accuracy audit (brief 7)

- **OAS recovery.** CRA treats the repayment as a deduction in finding taxable income (line 23500) and also as tax payable. The brief asked for the opposite; the existing "tax on income less repayment, plus repayment" is the CRA treatment and was kept. One real defect was found and fixed: `capitalGainTax` ignored the deduction, so tax on a gain that triggered recovery was overstated. Independent reference: `tool/oas_reference.py` (uses `tool/tax_reference.py`), eight cases across 2026 and 2027, plus a gain case.
- **Two-person retirement.** New `engine/couple.dart`: each person has their own RRSP, TFSA, non-registered account, CPP and start age, OAS and start age, workplace pension, pay, retirement age and age at death. Tax and OAS recovery are per person. Survivors inherit accounts tax-free; spending drops to an editable share; a workplace pension continues at an editable share. Pension splitting is optional and chosen by lowest combined tax. The Tax planning view now uses it.
- **Stress tests.** Added three bad years right after retiring, and living five years longer.
- **Database security.** See `docs/DATA_SECURITY.md`. The working database is still not encrypted; Android system backup is now off.

## Brief 8: financial accuracy, retirement modelling, security, onboarding

Done:
* Pension splitting limited to eligible income (workplace pension any age, RRIF from 65, never RRSP/CPP/OAS), 50 % cap, optional, best amount searched. Tests in `couple_test.dart`.
* Spousal rollover and survivor assumptions are explicit and editable (RRSP/RRIF, TFSA successor, non-registered), with a final-return tax line per person. See `docs/SURVIVOR_AND_SPLITTING.md`.
* New `RRIF` account kind; RRIF conversion age per person.
* Tax validation record: `docs/TAX_VALIDATION.md`.
* Monte Carlo: optional volatility clustering and inflation variability (off by default in the engine so earlier results do not move; on/variable choices persisted by the panel), 5,000 runs in the panel, deterministic seed. Tests for clustering, tails, reproducibility.
* Onboarding: ten steps with a Review step and saved progress; goals proposed from the profile (`goal_suggestions.dart`), saved only when the household acts, kept when they edit, and updated only while untouched. Schema v14 with upgrade test.
* Data security assessment extended (`docs/DATA_SECURITY.md`).

Not done, and why:
* Database encryption at rest. It needs SQLCipher on Android and Windows and a tested migration; neither can be run here, so it was not attempted. The database is not encrypted by the app.
* Age and pension credits, dividends, provinces other than Ontario, CPP survivor benefits.
* No run on a device, emulator or Windows PC; screens are checked by layout and render tests only.

## Brief 9: database encryption at rest

The working database is now encrypted on Android and on Windows.

* SQLCipher 4.21.0 community, bundled by the `sqlite3` package's build hook
  (`source: sqlcipher`), the same library on both platforms. The Android-only
  `sqflite` plugin was dropped, because it uses the system SQLite, which has
  no encryption; every platform opens through `sqflite_common_ffi`.
* 256-bit random key in platform secure storage (Android Keystore, Windows
  DPAPI). Never hardcoded, never beside the database, never logged, and kept
  out of driver error messages.
* The app asks for `PRAGMA cipher_version` on an in-memory database before
  touching any file, and refuses to start if a build ever loads plain SQLite,
  which would silently ignore the key.
* An existing unencrypted database is converted through a verified copy:
  row counts recorded, safety copy taken, `sqlcipher_export`, schema version
  carried over by hand, reopened and counted again, then swapped. Interrupted
  attempts roll back. Pre-upgrade copies from earlier releases are converted
  too.
* A missing key stops the app with an explanation and leaves the file
  untouched; it never creates an empty database over the records.
* Evidence: `tool/encryption_evidence.py` makes Python's plain sqlite3 try to
  read a database the tests wrote, and the build fails unless it is refused;
  `integration_test/app_test.dart` repeats the file checks and the conversion
  on a real Android device and on Windows.

Full detail and the limitations are in `docs/DATA_SECURITY.md`.

## Brief 10: closing the remaining gaps

Audit findings and what was done about them are in the final report. The code
changes:

* **Financial assumptions register** (`lib/engine/assumptions.dart`, schema
  v15): every tax, benefit and market figure the engines use, with its value,
  the year it applies to, what it affects, its source, a status, the date it
  was last checked on this device, its next review date, and a full history
  of changes. See `docs/ASSUMPTIONS.md`.
* **Review reminders** on the dashboard and on the assumptions screen, with
  record-a-review, acknowledge and postpone, and a 6/12/24-month interval. An
  acknowledged reminder stays away until its next date.
* **Stale-data protection**: `TaxTable.borrowedNoteFor` names any year that
  has no published table in this build and says which way the error runs, and
  `Planning.staleFigures` carries that and every overdue or superseded figure
  beside the numbers people read. A figure the household recorded that the app
  cannot yet use is warned about rather than silently ignored.
* **Planning assumptions are wired through**: inflation, long-term return and
  share volatility are read from the register, so editing one changes
  projections, goal funding and the Monte Carlo spread. Statutory figures stay
  in the validated tables and are review-only, which is stated on screen and
  in the docs.
* **Offline enforcement** (`test/offline_test.dart`): fails if a package that
  can open a connection is added, or if any file under `lib/` mentions an
  HTTP client, socket, web socket or address lookup.
* **Independent Monte Carlo reference** (`tool/monte_carlo_reference.py`): the
  return process and ruin rate cross-checked against a separate Python
  implementation with its own random numbers.

## Brief 11: visual redesign

A luxury identity applied through the shared widgets rather than screen by
screen, so every page changed at once and none of them drifted apart. Full
specification in `docs/DESIGN.md`.

* **Meridian palette** (deep navy, warm cream, forest green, champagne), the
  new default. The three earlier palettes still work and are still selectable.
* **Typography**: one scale, tabular figures for money, letterspaced eyebrow
  labels.
* **Components** (`lib/ui/premium.dart`, `lib/ui/motion.dart`): counting
  figures, progress tracks, the dashboard introduction, the single deep
  feature card, headline figures, staggered entrances, desktop hover.
* **Dashboard** now opens with where the household stands — net worth, the
  two figures that qualify it, and an honest line about what it rests on —
  then the one recommendation most worth acting on in the app's single deep
  card, then everything else.
* **Charts**: an area under the first series, a left-to-right draw-on with the
  axes drawn in full first, rounded joins, an end-point marker, bars that fill.
* **Motion**: nothing loops, nothing delays a figure, reduced motion is
  honoured by showing the finished state at once.

No calculation, database, encryption or backup file was touched, and no
dependency was added.

## Brief 12: remediation of the remaining financial gaps

Audit first, then three defects fixed. Nothing was rebuilt: the tax engine,
retirement engine, survivor model, Monte Carlo, assumptions register,
encryption and backups were all inspected, found correct, and left alone.

**Fixed**

1. **The age amount and pension income amount were never claimed.** Every
   retiree's tax was overstated. Both are now applied in `PayrollEngine`
   (CRA lines 30100 and 31400), with eligibility: the age amount from 65,
   reduced by 15% of net income above the threshold; the pension amount on a
   workplace pension at any age and on RRIF payments from 65, never on CPP,
   OAS or ordinary RRSP withdrawals. Split pension income carries its
   eligibility to the spouse who receives it. Validated against new cases in
   `tool/tax_reference.py`.
   *Consequence:* the best pension split in the reference couple moved from
   $18,000 to the full $30,000 half, because each spouse now claims credits
   of their own. Combined tax fell from $5,708.50 to $2,791.74.
2. **The Canada Child Benefit could be recorded but never estimated.** A
   family's cash flow silently omitted it. `lib/engine/benefits.dart`
   estimates it from the children and family net income already recorded, and
   the adviser raises it when nothing is recorded. Validated against
   `tool/ccb_reference.py` (11 cases). The recorded figure always wins; the
   estimate is labelled as one.
3. **Indexed figures looked like published ones.** Schema v16 adds the
   status "Indexed estimate", and the figures this build indexed itself now
   carry it.

**Deliberately left alone** (verified, not rebuilt): brackets and credits,
CPP/EI, RRSP/RRIF conversion and minimums, CPP/OAS timing, OAS recovery,
capital gains with cost base and loss carry-forward, pension splitting,
spousal rollover and final returns, mortgage, RESP/CESG, Monte Carlo,
withdrawal-strategy comparison, the assumptions register, SQLCipher
encryption, backups and cross-device restore, offline enforcement.

**Still missing, and said so**: dividend and interest taxation on
non-registered accounts; CPP survivor benefits; the Ontario age amount
(no published figure could be sourced); provinces other than Ontario.

## Brief 13: fixes from the first real test

Six things the household hit on first use, all of them entry-flow or
modelling problems rather than arithmetic.

1. **Several of the same kind could not be recorded.** A category chip edited
   the entry that existed instead of adding another, so two car payments or
   three policies had to be summed into one. The chip now always starts a new
   entry and shows how many are recorded; changing one is done by tapping it
   in the list underneath.
2. **The mortgage was entered in three places** — balance on the account,
   payment as a bill, terms on another screen. Saving a mortgage account now
   goes straight into its terms, and the housing step shows the payment read
   back from them instead of asking for it again.
3. **A mortgage goal was treated as a savings pot.** It now has its own card
   and its own arithmetic: progress is principal repaid, the target is what
   was borrowed, and the projection is the amortization rather than a sum
   accumulating at a rate of return (`PayoffPlan`, `HouseholdData.payoffFor`).
4. **The same contribution was entered up to three times.** An adopted goal
   now carries the account it saves into, the account it is funded from and
   its monthly frequency, so a RESP contribution recorded on the account
   reaches the goal and its tracker. The adviser's what-if says what is
   already recorded, so it reads as a change on top rather than the same
   question again.
5. **The bills total left out everyday spending.** The week, month and year
   figures now count obligations plus the everyday estimates, and the monthly
   card says how it splits.
6. **Deductions could not be tied to one job.** Schema v17 lets a payroll
   deduction, and an RRSP taken from pay, name the income it comes off, so
   someone with two jobs is modelled correctly. Left unset, behaviour is
   exactly as before.
