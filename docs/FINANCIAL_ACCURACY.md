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
| Monthly payment, $400k at 4.89% over 25 years | 230144 | 230144 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| First month interest | 161364 | 161364 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| Total interest | 29042941 | 29042941 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| Number of payments | 300 | 300 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| Total interest with $300 extra a month | 22570587 | 22570587 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| Payments with $300 extra | 241 | 241 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| Accelerated bi-weekly payment | 115072 | 115072 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| Accelerated bi-weekly total interest | 24398977 | 24398977 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| Accelerated bi-weekly payments | 560 | 560 | 0 | Pass | finance_reference.py, Interest Act semi-annual compounding |
| Basic grant received | 160000 | 160000 | 0 | Pass | canada.ca CESG rules |
| Unused grant room | 290000 | 290000 | 0 | Pass | canada.ca CESG rules |
| Contribution to collect this year | 500000 | 500000 | 0 | Pass | canada.ca CESG rules |
| Grant from that contribution | 100000 | 100000 | 0 | Pass | canada.ca CESG rules |
| Additional grant rate, income $50,000 (bps) | 2000 | 2000 | 0 | Pass | canada.ca CESG rules |
| Additional grant this year | 10000 | 10000 | 0 | Pass | canada.ca CESG rules |
| TFSA room, adult since 2009, never contributed | 10900000 | 10900000 | 0 | Pass | canada.ca annual limits 2009 to 2026 |
| RRSP room left | 1500000 | 1500000 | 0 | Pass | limit − undeducted − contributed |
| RRSP excess above the $2,000 allowance | 150000 | 150000 | 0 | Pass | canada.ca excess contributions |
| TFSA room after a withdrawal returns next year | 1400000 | 1400000 | 0 | Pass | 10,000 − 4,000 + 7,000 + 1,000 |
| CPP $1,000 started at 60 | 64000 | 64000 | 0 | Pass | canada.ca CPP and OAS adjustment rates |
| CPP $1,000 started at 70 | 142000 | 142000 | 0 | Pass | canada.ca CPP and OAS adjustment rates |
| OAS deferred to 70, full residence | 103700 | 103700 | 0 | Pass | canada.ca CPP and OAS adjustment rates |
| OAS with 20 years of residence | 38125 | 38125 | 0 | Pass | canada.ca CPP and OAS adjustment rates |
| Savings at 65, today's dollars | 56426762 | 56426762 | 0 | Pass | finance_reference.py annuity formulas |
| Sustainable monthly spending to 95 | 228490 | 228436 | -54 | Pass | finance_reference.py annuity formulas |
| Allocation lines add up to take-home pay | 967068 | 967068 | 0 | Pass | reconciliation |
| Half of free money to the mortgage | 337062 | 337062 | 0 | Pass | household preference |
| Next-dollar split of 100000 | 100000 | 100000 | 0 | Pass | reconciliation |
| Next-dollar split of 5000000 | 5000000 | 5000000 | 0 | Pass | reconciliation |


The one non-zero difference, if shown for sustainable retirement spending, is
under a dollar a month: the app finds that figure by repeated trial.

## What these tests do not cover

- Payroll tax, CPP and EI are covered by the earlier tests described in
  [TAX_SOURCES.md](TAX_SOURCES.md), not newly benchmarked here.
- Projections depend on assumed returns and inflation. Correct arithmetic does
  not make a forecast accurate.
