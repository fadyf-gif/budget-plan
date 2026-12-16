# Pension splitting, survivor and rollover assumptions

## Pension income splitting (`lib/engine/couple.dart`)
* Eligible: workplace pension (lifetime annuity) at any age; RRIF payments only
  when the holder is 65 by year end. Never eligible: RRSP withdrawals, CPP, OAS.
* At most 50 % of eligible income moves; both spouses must elect; it is off by
  default and chosen on the Tax plan screen.
* The amount moved is found by a 10-step search that minimises combined tax, so
  it is not always the maximum. The engine never reports a saving larger than
  the combined-tax difference, and the pension and age credits are not applied
  (see `TAX_VALIDATION.md`), so real savings are usually at least as large.

## Survivor and rollover (all editable on the Tax plan screen)
* RRSP/RRIF roll to the spouse tax-deferred (default); if switched off the
  balance is taxed on the final return.
* TFSA passes to the spouse as successor holder (default); if switched off it
  goes to others tax-free.
* Non-registered assets roll over at cost (default); if switched off they are
  deemed sold and the included gain is taxed on the final return.
* Final-return tax is computed from the deceased's own income that year plus
  any deemed income; the survivor is then taxed from their own position.
* Survivor spends 70 % of household spending and keeps 60 % of a workplace
  pension by default (both editable). CPP survivor benefits are not modelled.
* Simplifications: no probate, no capital-loss use, no deemed-disposition on
  principal residence, one death per scenario, estimates not advice.
