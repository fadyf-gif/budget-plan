# Financial accuracy report

Produced by `test/planning_test.dart` on GitHub Actions. Amounts are in cents
unless the case says bps (hundredths of a percent).

Expected values come from two places: the published government rule, worked by
hand, or `tool/finance_reference.py`, a separate Python calculation written from
the textbook formulas. They show that the app applies those rules and formulas
correctly. They are not a certification, and no case was checked by a financial
professional or against an official online calculator.

| Case | Expected | Actual | Difference | Result | Source or method |
|---|---|---|---|---|---|


The one non-zero difference, if shown for sustainable retirement spending, is
under a dollar a month: the app finds that figure by repeated trial.

## What these tests do not cover

- Payroll tax, CPP and EI are covered by the earlier tests described in
  [TAX_SOURCES.md](TAX_SOURCES.md), not newly benchmarked here.
- Projections depend on assumed returns and inflation. Correct arithmetic does
  not make a forecast accurate.
