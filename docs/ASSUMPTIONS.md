# Financial assumptions and how they stay current

This app has no internet connection and never looks anything up. Every tax,
benefit and market figure was copied into the build from the source named
beside it. Those figures go stale — CRA indexes most amounts every November
and OAS is revised quarterly — and the app cannot notice on its own.

So it does the next best thing: it keeps a review record for every figure, it
says what it is unsure about, and it never presents an older year's figure as
this year's.

## What is tracked

`lib/engine/assumptions.dart` holds the catalogue. Each entry has a current
value, the year it applies to, what it affects, the source to check it
against, how to tell whether it has changed, a status, the date it was last
checked on this device, and the date it is next due. Every change keeps the
previous record in `assumption_history`, so a household can always see what
the app used before and when.

| Figure | Reviewable | Entered value is used |
|---|---|---|
| Federal brackets and rates | Yes | No — app update |
| Ontario brackets, surtax, reduction, health premium | Yes | No — app update |
| Federal and Ontario basic personal amounts | Yes | No — app update |
| CPP ceilings (YMPE, YAMPE) | Yes | No — app update |
| Maximum CPP at 65 | Yes | No — app update |
| Full OAS at 65 to 74 | Yes | No — app update |
| OAS recovery threshold | Yes | No — app update |
| RRSP and TFSA limits | Yes | No — app update |
| CESG lifetime maximum | Yes | No — app update |
| RRIF minimum factors | Yes | No — app update |
| Federal age amount (65+) | Yes | No — app update |
| Pension income amount | Yes | No — app update |
| Canada Child Benefit maximum | Yes | No — app update |
| Mortgage rate at renewal | Reviewed here, recorded per mortgage | Per mortgage |
| Inflation | Yes | **Yes** |
| Long-term return after fees | Yes | **Yes** |
| Share volatility | Yes | **Yes** |

### Why the statutory figures are not simply overwritten

The tax engine holds whole tables — brackets, credits, phase-outs, surtax,
the Ontario tax reduction — that are checked line by line against an
independent Python implementation (`docs/TAX_VALIDATION.md`). Letting one
number be replaced from a form would take it outside that check, and a
mistyped bracket would quietly change every tax figure in the app with
nothing to catch it.

So a figure recorded against one of those is kept, shown beside the app's own,
and **warned about**: "you recorded a different figure, but the app still
plans with the one built into it. Update the app to use yours." The household
is never left thinking a correction took effect when it did not.

The three planning assumptions are different: they are single numbers with no
table behind them, and a household has every right to plan on its own view of
inflation or returns. Those are read straight from the record
(`HouseholdData.assumed`), so editing one changes projections, goal funding
and the Monte Carlo spread immediately.

## Reminders

The dashboard lists figures whose review date has arrived, newest concern
first, with the current value, when it was last checked and what it affects.
Three choices, all local:

* **Record a review** — enter what the official page says, where you looked,
  and whether it matched. This sets the date and pushes the next review out by
  the interval.
* **I have looked at these** — acknowledges without claiming the figure was
  verified. The status stays "not checked", and the reminder stays away until
  the interval passes.
* **Remind me next month** — postpones without recording a check at all.

The interval is 6, 12 or 24 months, set on the assumptions screen. An
acknowledged reminder does not come back before its next date, which is
tested.

## Stale-data protection

Two separate things, deliberately:

1. **Reminders** are about habit — a figure nobody has looked at for a year.
   They can be acknowledged and they go quiet.
2. **Warnings** are about correctness — a figure that is actually behind. They
   cannot be dismissed, because the number on the screen is wrong. They appear
   with the plan's own assumptions, so they show wherever figures are
   presented.

A warning is raised when:

* the planning year has no published tax table in this build. `TaxTable`
  reuses the nearest year, and `borrowedNoteFor` says so in plain words,
  including which way the error runs: indexed amounts rise, so tax is
  probably overstated and contribution room understated.
* a figure's own year is behind the planning year.
* the household recorded a newer figure that the app cannot use yet.
* a figure was **indexed by the app** rather than published by the government.
  These carry the status "Indexed estimate", and the screen says where the
  last published figure came from so it can be replaced with the real one.
* a figure is marked out of date and not yet corrected.

## Offline

Nothing here reaches a network, and `test/offline_test.dart` enforces it by
reading `pubspec.yaml` and every file under `lib/`: the test fails if a
package that can open a connection is added, or if any source file mentions
`HttpClient`, a socket, a web socket, an address lookup or `package:http`.
It also runs the whole chain — database, cash flow, projections, allocation,
assumptions, reminders, backup and restore — with nothing but the device.

The app's dependencies are `crypto`, `file_picker`, `flutter_secure_storage`,
`path`, `path_provider`, `pointycastle`, `pdf`, `shared_preferences`,
`sqflite_common`, `sqflite_common_ffi` and `sqlite3`. None of them is a
network client, and the test lists them so that adding one has to be a
deliberate decision.

## Limitations

* The age amount and the Ontario pension income amount for 2026 and 2027 are
  indexed from the published 2025 figures, because no published figure for
  those years could be sourced offline. They are labelled as estimates.
* The Ontario age amount is not claimed at all, for the same reason: no
  sourced figure. Ontario tax for people 65 and over is therefore slightly
  overstated.
* Reviewing a figure records what a household says they found. The app cannot
  check it, so a wrong entry is accepted. Entries are shown beside the app's
  own figure for exactly that reason.
* The catalogue covers the figures the engines use. It is not every number in
  Canadian tax law.
* Years after the latest published table reuse it. That is now stated rather
  than hidden, but it is still an approximation, and the right fix is an app
  update each year.
* The OAS increase at 75 is not modelled.
