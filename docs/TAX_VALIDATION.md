# Tax validation suite

What this is: a record of how the tax engine is checked, what each check
compares, and where the checks stop. It is evidence that the code applies the
rules it claims to apply. It is **not** a certification and no case was run
through CRA's own calculator (PDOC) or reviewed by an accountant: the build
environment cannot reach those tools.

## Method

* **Reference**: `tool/tax_reference.py` (and `tool/oas_reference.py`) are a
  separate Python implementation of the 2026 and 2027 federal and Ontario
  formulas, written from the published tables in `docs/TAX_SOURCES.md`, not
  copied from the Dart code.
* **Comparison**: the Dart tests hold the reference output (cents) and fail if
  the engine differs by more than the stated tolerance. They run on every push
  in GitHub Actions.
* Amounts below are cents; "fed / Ont" exclude CPP, CPP2 and EI unless shown.

## Cases

| # | Situation | Reference (fed / Ont, cents) | Checked by | Tolerance | Result |
|---|---|---|---|---|---|
| 1 | Single, employment $90,000, 2026 | 1,125,160 / 578,196 (CPP 423,045, CPP2 41,600, EI 112,307) | `payroll_test` | 5 cents | Pass |
| 2 | Same with $10,000 RRSP deduction | 920,160 / 486,696 | `payroll_test` | 5 cents | Pass |
| 3 | Employment $150,000, 2026 | 2,530,214 / 1,460,845 | `payroll_test` | 5 cents | Pass |
| 4 | Employment $40,000, 2027 | 263,568 / 166,120 (CPP 209,875, EI 65,600) | `payroll_test` | 5 cents | Pass |
| 5 | Retiree, pension $40,000 + CPP $12,000 + OAS $8,000 = $60,000 other income, 2026 | combined fed + Ont 941,724 | `couple_test` ("tax on one person matches the independent reference") | 15 cents | Pass |
| 6 | Retiree with only $18,000 income (reference: fed 21,672 / Ont 0, no age or pension credit applied) | 21,672 / 0 | reference only, not asserted in Dart | – | Not tested |
| 7 | Couple, unequal incomes | each person taxed separately; no income shared unless splitting is chosen | `couple_test` (separate-person tests) | exact | Pass |
| 8 | Employment with CPP/CPP2/EI | rates, maximums and YAMPE per year | `payroll_test` | 5 cents | Pass |
| 9 | RRSP withdrawal | taxed as ordinary income, never split | `couple_test` | exact | Pass |
| 10 | RRIF minimum (factor × January balance, from 71) | CRA factor table | `tax_planning_test` | exact | Pass |
| 11 | CPP/OAS timing adjustments (−0.6 %/mo, +0.7 %/mo, +0.6 %/mo) | canada.ca | `planning_test`, `docs/FINANCIAL_ACCURACY.md` | exact | Pass |
| 12 | OAS recovery 2026/2027 (threshold, 15 %, deducted and added) | `oas_reference.py`, 8 cases | `tax_planning_test` | cents | Pass |
| 13 | Capital gain, 50 % inclusion, loss carry-forward, gain triggering OAS recovery | reference | `tax_planning_test` | cents | Pass |
| 14 | Pension splitting (eligibility, 50 % cap, never raises combined tax) | reference grid, 60k pension vs 0: best move 18,000 → combined 570,850 | `couple_test` | ±30 | Pass |
| 16 | Age amount and pension income amount, 7 cases incl. phase-out and the 65 boundary | `tool/tax_reference.py` `calc_with_credits` | `payroll_test` | 5 cents | Pass |
| 17 | Canada Child Benefit, 11 cases incl. both income ranges, shared custody and phase-out | `tool/ccb_reference.py` | `benefits_test` | $1 | Pass |
| 15 | Survivor / rollover (final return, TFSA, non-registered gain) | hand-worked rules, see `docs/SURVIVOR_AND_SPLITTING.md` | `couple_test` | exact | Pass |

"Pass" means the test exists and the last CI run was green; the exact CI
results are in the final report for this release.

## Discrepancies found and how they were resolved

| Finding | Resolution |
|---|---|
| Capital-gain tax ignored the OAS-recovery deduction | Fixed in `capitalGainTax`; regression test added. |
| Bracket-fill used the federal first bracket even when Ontario's is lower | Now the lower of the two (`lowestBracketTopCents`). |
| RRIF minimum began at 72 | Begins the year after the account is opened at 71 (`rrifFirstMinimumAge`). |
| OAS threshold fixed for all years | Now by year (2026 $95,323, 2027 $97,801). |
| A brief said OAS recovery must not reduce taxable income | CRA line 23500 deducts it and line 42200 adds it to tax; the existing treatment was kept (confirmed by the owner). |
| Pension-split test assumed a 50/50 split is best | Ontario tax reduction made ~$18,000 better than $30,000 in that case; test corrected to the reference. **Once the age and pension credits were added the optimum moved back to the full 50/50 half ($30,000), because each spouse then claims credits of their own** — recomputed from the reference and the test updated. |
| The age amount and pension income amount were not claimed at all, overstating every retiree's tax | Both now applied (CRA lines 30100 and 31400), with eligibility: the age amount from 65, the pension amount on a workplace pension at any age and on RRIF payments from 65, never on CPP, OAS or ordinary RRSP withdrawals. Split pension income carries its eligibility to the receiving spouse. Validated against a new independent reference. |
| The Canada Child Benefit could be recorded but never estimated, so a family's plan silently omitted it | `lib/engine/benefits.dart` estimates it from the children and family net income recorded, and the adviser points out an unrecorded benefit. Validated against `tool/ccb_reference.py`. |

## Not supported (stated, not silently approximated)

* Disability and caregiver credits, medical and donation credits.
  (The **age amount** and **pension income amount** are now applied — see
  below.)
* Dividends (gross-up, dividend tax credit), interest and foreign income inside
  non-registered accounts beyond the stated capital-gain share.
* Provinces other than Ontario. CPP survivor and death benefits.
* Years after 2027 reuse the 2027 table (indexed with inflation in projections,
  not re-published); update `rules.dart` when CRA publishes new figures.
* AMT, clawbacks other than OAS, and Ontario Health Premium surtax edge cases
  outside the covered income range are modelled only as in the reference.
* The OAS 75+ increase is not modelled.
* **The Ontario age amount is not claimed.** No published figure for it could
  be sourced offline, and inventing one would be worse than omitting it.
  Leaving it out overstates Ontario tax for people 65 and over, which is the
  safe direction.
* The 2026 and 2027 **age amount** and **Ontario pension income amount** are
  indexed from the published 2025 figures ($9,028 on $45,522, and $1,762),
  using the same indexation factors as this build's verified brackets. They
  are labelled "Indexed estimate" on the Financial assumptions screen and are
  never presented as published figures.
* Net income for the age amount phase-out is taken as taxable income. For the
  income this app models the two are the same; they would differ if
  deductions below line 23600 were modelled.

## How to re-run

`python3 tool/tax_reference.py` prints the reference table; `flutter test
test/payroll_test.dart test/tax_planning_test.dart test/couple_test.dart`.
