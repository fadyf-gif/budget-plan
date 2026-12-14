# Financial Advisor: what was built, and what was not

The adviser is educational planning from the household's own records. It is not
licensed advice. Official figures were compared with their sources on
2026-12-13.

## Stages

| Stage | Content | State |
|---|---|---|
| 1 | Audit and rules research | Done |
| 2 | Schema version 3, upgrade from version 2, backup of the old file | Done, tested |
| 3 | Mortgage, retirement, RESP and RRSP/TFSA engines | Done, tested |
| 4 | Monthly allocation, goal affordability, recommendations, warnings | Done, tested |
| 5 | What-if scenarios and next-dollar ranking | Done, tested |
| 6 | Financial Advisor screens, forms and setup step | Done, layout tested |
| 7 | Accuracy report | [FINANCIAL_ACCURACY.md](FINANCIAL_ACCURACY.md) |
| 8 | Android and Windows builds and device tests | GitHub Actions |

## In the Financial Advisor section

- **Summary:** missing information, warnings, ranked actions with their
  working, financial health measures, and a yearly review saved as a text file.
- **Monthly plan:** every dollar of take-home pay has one use; goals are rated
  affordable, affordable with adjustments, only if delayed, or not affordable.
- **Next dollar:** ranked uses of any one-time amount.
- **What if:** ready-made and custom changes, side by side.
- **Retirement:** three return cases, earlier and later retirement, seven
  stress tests, today's and future dollars.
- **Education:** a yearly grant ledger per child, catch-up room, age 16 and 17
  condition, Learning Bond check and projections.
- **Mortgage:** payment breakdown, extra payments, renewal rates, and prepaying
  against investing with the break-even return.
- **RRSP and TFSA:** room, contribution scenarios, deduct now or later,
  withdrawal history and the tax-saving split.
- **Protection:** emergency cover and a rough insurance needs estimate.
- **Sources:** the reference library.

The app does not choose between prepaying a mortgage and investing. Money left
over stays unassigned until the household states a preference.

XEQT is the preferred investment and is assumed, with a label, where a
retirement account has no stated holding.

## Rules of thumb chosen by the app

These are planning choices, not official rules: an emergency target of 3 or 6
months; debt at 8% or more treated as high-interest; 70% income replacement in
the life insurance estimate and 60% for disability; retirement money planned to
age 95.

## Not built, or simplified

- No tax on investment income or capital gains; non-registered growth is
  treated as tax-free, which flatters it.
- FHSA balances count toward savings, but there is no FHSA advice.
- Government benefits such as the Canada Child Benefit are not modelled.
- Variable income lengthens the emergency target but is not simulated.
- Retirement returns are smooth: the order of good and bad years is not
  simulated. Age and pension tax credits are not applied, and survivor
  situations are not modelled.
- The XEQT regional mix is an approximation; individual units and prices are
  not tracked.
- Mortgage insurance and break penalties are recorded but not analysed.
- Setup adds one step of optional questions; it is not a conversational
  interview. There is no file or bank import.
- References are attached by source; books are cited for principles only.
- Payroll estimates were not newly compared with the CRA payroll calculator.
- The new screens pass overflow tests at four sizes but their appearance has
  not been reviewed by eye. The CI run uploads screenshots for that purpose.

## Data

Upgrading copies a version 2 database to `*.v2-backup` first. Version 2 backup
files can still be restored.
