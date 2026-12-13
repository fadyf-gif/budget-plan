#!/usr/bin/env python3
"""Independent reference values for the planning engines.

Written from the published rules and textbook formulas, without reading the
Dart implementation's intermediate results. The Dart tests compare against the
numbers printed here.
"""
from decimal import Decimal, ROUND_HALF_UP, ROUND_CEILING, getcontext

getcontext().prec = 50
D = Decimal


def cents(x):
    return int(x.quantize(D(1), ROUND_HALF_UP))


def mortgage(balance, annual_rate, months, extra=0, accelerated_biweekly=False):
    """Canadian fixed rate: compounded half-yearly (Interest Act s.6)."""
    per_year = 26 if accelerated_biweekly else 12
    half = 1 + D(annual_rate) / 2
    monthly = half ** (D(1) / 6) - 1
    i = half ** (D(2) / per_year) - 1
    level = balance * monthly / (1 - (1 + monthly) ** -months)
    if accelerated_biweekly:
        payment = int((D(int(level.to_integral_value(ROUND_CEILING))
                         if False else level) / 2)
                      .to_integral_value(ROUND_CEILING))
    else:
        payment = int(level.to_integral_value(ROUND_CEILING))
    left, total, count = balance, 0, 0
    first = None
    while left > 0:
        interest = cents(left * i)
        principal = min(payment + extra - interest, left)
        left -= principal
        total += interest
        count += 1
        if first is None:
            first = interest
    return payment, first, total, count


def annuity_case():
    """TFSA-only saver: 35, retiring at 65, $1,000 a month, 5% nominal return,
    2.1% inflation, money to last to 95, no pensions, no tax."""
    r = D('1.05') / D('1.021') - 1
    saving = D(1200000)
    at65 = saving * (1 + r / 2) * ((1 + r) ** 30 - 1) / r
    # Withdrawals at the start of each of 30 years.
    yearly = at65 * r / ((1 - (1 + r) ** -30) * (1 + r))
    return cents(at65), cents(yearly / 12)


def tfsa_room_2026():
    limits = [5000] * 4 + [5500] * 2 + [10000] + [5500] * 3 + [6000] * 4 \
        + [6500] + [7000] * 3
    return sum(limits) * 100


if __name__ == '__main__':
    print('mortgage monthly', mortgage(D(40000000), '0.0489', 300))
    print('mortgage +300', mortgage(D(40000000), '0.0489', 300, extra=30000))
    print('mortgage accel', mortgage(D(40000000), '0.0489', 300,
                                     accelerated_biweekly=True))
    print('annuity', annuity_case())
    print('tfsa 2026', tfsa_room_2026())
