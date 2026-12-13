# Tax sources and assumptions

All constants are in `lib/engine/tax_tables.dart`. They were re-checked against
the CRA pages below on 2026-12-13.

| Year | Source | Used for |
|---|---|---|
| 2026 | [T4032-ON, January 2026](https://www.canada.ca/en/revenue-agency/services/forms-publications/payroll/t4032-payroll-deductions-tables/t4032on-jan/t4032on-january-general-information.html) | Federal and Ontario brackets, basic amounts, surtax, reduction, health premium, CPP, CPP2, EI |
| 2027 | [T4127, January 2027](https://www.canada.ca/en/revenue-agency/services/forms-publications/payroll/t4127-payroll-deductions-formulas/t4127-jan/t4127-jan-payroll-deductions-formulas-computer-programs.html) | The same, for 2027. The CRA says this edition includes proposed changes, so check it again once they are law |
| Both | [Registered plans: what's new](https://www.canada.ca/en/revenue-agency/services/tax/registered-plans-administrators/whats-new.html) | TFSA and RRSP dollar limits |

The CESG (20% of the first $2,500 a year, $7,200 lifetime) and FHSA ($8,000 a
year, $40,000 lifetime) rules are in `lib/engine/registered.dart`.

## What the estimate assumes

- Ontario resident, one employer for the whole year.
- Basic personal amounts and the Canada employment amount only. No spousal,
  dependant, medical, donation or other credits, and no dependant Ontario tax
  reduction.
- Annual formulas. A pay stub, which is withheld per pay period, will differ.
- Self-employment tax and provinces other than Ontario are **not** estimated.
  Enter take-home pay from a pay stub instead.
- Years after 2027 use the 2027 table; years before 2026 use 2026.

## How it was verified

`tool/tax_reference.py` is a second implementation of the annual formulas,
written in Python. `test/payroll_test.dart` compares the app with it over 36
cases (both years, bracket edges, CPP/EI maximums, RRSP and pre-tax
deductions) to within five cents.

This shows the two implementations agree. It was **not** compared with the
CRA's Payroll Deductions Online Calculator or with actual tax returns, so no
accuracy percentage is claimed.

## Updating for a new year

Add a `TaxTable` in `tax_tables.dart`, add the year to `tool/tax_reference.py`,
regenerate the test vectors and update this file.
