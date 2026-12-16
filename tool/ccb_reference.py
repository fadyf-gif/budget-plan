"""Independent Canada Child Benefit reference.

Written from the CRA page "How much you can get - Canada child benefit",
payment period July 2026 to June 2027 (2025 base year), separately from the
Dart implementation. Amounts in dollars here; the Dart code works in cents.

Run: python3 tool/ccb_reference.py
"""
UNDER_6 = 8157.00
SIX_TO_17 = 6883.00
T1 = 38237.00
T2 = 82847.00
FIRST = {1: 0.07, 2: 0.135, 3: 0.19, 4: 0.23}
SECOND_FIXED = {1: 3123.00, 2: 6022.00, 3: 8476.00, 4: 10260.00}
SECOND_RATE = {1: 0.032, 2: 0.057, 3: 0.08, 4: 0.095}


def ccb(ages, afni, shared=()):
    kids = [a for a in ages if 0 <= a < 18]
    if not kids:
        return 0.0
    maximum = 0.0
    for i, age in enumerate(kids):
        full = UNDER_6 if age < 6 else SIX_TO_17
        maximum += full / 2 if i in shared else full
    n = min(4, len(kids))
    if afni > T2:
        reduction = SECOND_FIXED[n] + (afni - T2) * SECOND_RATE[n]
    elif afni > T1:
        reduction = (afni - T1) * FIRST[n]
    else:
        reduction = 0.0
    return max(0.0, maximum - min(reduction, maximum))


if __name__ == '__main__':
    cases = [
        ([3], 30000), ([3], 50000), ([3], 100000), ([3], 250000),
        ([4, 8], 90000), ([2, 5, 9], 60000), ([1, 3, 6, 10], 120000),
        ([8], 38237), ([8], 82847), ([19], 50000), ([4, 8], 0),
    ]
    for ages, afni in cases:
        value = ccb(ages, afni)
        print(f'  [{ages}, {int(afni*100)}, {round(value*100)}],  '
              f'# {ages} at ${afni:,} -> ${value:,.2f}/yr')
