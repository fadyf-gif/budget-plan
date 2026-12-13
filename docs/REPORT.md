# Redesign report

## Implemented

| Area | What the app does |
|---|---|
| Guided setup | 8 steps: household, members, income, savings and debts, home, bills, everyday spending, goals. Every step can be skipped, answers save as given, and setup can be rerun. Housing questions depend on whether you rent or own |
| Household | Income earners and financial dependants, several incomes per person, salary or hourly, bonuses, other taxable income, before- and after-tax deductions, take-home pay confirmed from a pay stub |
| Tax estimate | Ontario 2026 and 2027: federal and provincial tax, surtax, health premium, CPP, CPP2, EI, with a "How this is calculated" breakdown |
| Spending | Recurring payments (weekly to yearly, or custom) with pause and archive; monthly estimates for everyday costs; optional transactions with transfers and search |
| Wealth | Chequing, savings, investments, property, debts, RRSP, TFSA, RESP (basic grant estimate), FHSA; balance updates, contributions, projections |
| Goals | Savings goals with weekly, biweekly and monthly amounts, completion date and affordability warning; investment goals with three scenarios, fees, inflation, what-if sliders and a year-by-year table |
| Overview and reports | Net or gross, surplus, net worth, charts, comparisons, upcoming bills, insights that show their arithmetic, assumptions in use |
| Records | Edit and delete on every record, confirmation before deleting, change history |
| Data | Local SQLite in integer cents, upgrade from the first release with a copy of the old file, backup and restore, CSV and PDF export |
| Look | Sage, Midnight and Sand themes, each in light, dark or system; new icon; layouts for tablet landscape and portrait, narrow screens and desktop |

## Test results

Flutter 3.50.3, on GitHub Actions.

| Check | Result |
|---|---|
| Static analysis | No issues |
| Unit, database, interface and layout tests | 40 passed |
| Screenshot renders (4 window sizes) | 9 passed |
| Device journey on an Android 14 tablet emulator (1280×840, landscape) | Passed: setup, add and edit income, add a bill, change theme, restart, data kept |
| Same journey on Windows | Passed |
| Release APK and Windows release build | Built, installed or launched |
| Release APK rotated to portrait | Stayed running; screenshot checked |

## Not tested

- No physical tablet or PC. Portrait was not driven through the device journey.
- The system file pickers (backup, restore, export) were tested with a stand-in, not on a device.
- Deductions and the investment sliders have no interface test. The calculations behind them are unit tested.
- The upgrade from the first release was tested with a made-up old database, not with real data.
- Tax figures were not compared with the CRA's online calculator. See [TAX_SOURCES.md](TAX_SOURCES.md). No accuracy percentage is claimed.

## Limitations

- Tax is estimated for Ontario employees only. Others enter take-home pay from a pay stub. Self-employment tax is not estimated.
- Basic personal amounts only. No income-tested extra education grant or grant carry-forward.
- Contribution room is only checked if you enter it.
- Everyday-spending buttons are quick picks, not suggested ranges or averages.
- Setup adapts to housing, role, pay type and account type; it does not ask about cars, childcare and so on.
- Backup files are not encrypted. The PDF summary supports Latin characters only.
- No bank connection, sync or cloud, by design.

## Moving from the old app

- **Android:** the new app has a different ID, so it installs beside the old one and starts empty. Keep the old app until you have re-entered what you need.
- **Windows:** the old data is upgraded on first run, and a copy of the old file is kept next to it with `.v1-backup` added to its name. Back up your data folder first anyway.
