# Feature expansion report

Branch `redesign/expansion` (schema 3 to 10). Every stage was committed only after CI analysis and tests passed, and
the Android and Windows builds were confirmed before the next record of results. Latest run: 49541311480.

| Stage | What | Schema |
|---|---|---|
| 1 | Multiple entries everywhere, search, archive instead of delete | 4 |
| 2 | Home and vehicle equity, net worth breakdown | |
| 3 | Income types and life events (leave, benefits) | 5 |
| 4 | Dependants with several supporters | 6 |
| 5 | Yearly RRSP and TFSA update and reminders | 7 |
| 6 | Individual and family RESPs, funding breakdown | 8 |
| 7 | Short-term goal comparison (mortgage vs retirement) | |
| 8 | Planned vs confirmed contributions, reversal | 9 |
| 9 | Salary account per earner | 10 |
| 10 | Optional 4-digit passcode | |

## Checks run (in CI, last run)
Format and analyze: no issues. 125 unit and widget tests plus 13 screen-render tests (migrations from each earlier
version with backups, backup restore, equity, EI and leave cash flow, RRSP, TFSA, RESP, comparisons, contribution
confirmation and reversal, passcode). Android release APK built and exercised on a tablet emulator. Windows release built.

## Not verified
No device was used by hand. The APK is signed with a temporary key until the signing secrets are added, so it cannot
update an installed copy. Screenshot hiding is Android only. Estimates (tax, grants, projections) are labelled estimates.
