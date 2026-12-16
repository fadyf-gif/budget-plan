# Independent OAS recovery reference (separate from the Dart code).
# CRA rule: repayment = 15% of net income above the threshold, capped at the
# OAS received. The repayment is deducted when taxable income is found (line
# 23500) AND the same amount is added to tax payable (line 42200 / 43500).
# Net income for the threshold test is before that deduction.
import sys
sys.path.insert(0, 'tool')
import tax_reference as t   # prints its own table on import; ignore
THRESH = {2026: 95323, 2027: 97801}
def case(year, net, oas):
    rec = min(oas, max(0, net - THRESH[year]) * .15)
    fed, ont = t.calc(year, 0, other=net - rec)[:2]
    return round(rec * 100), fed + ont
if __name__ == '__main__':
    for (y, net, oas) in [(2026, 80000, 9150), (2026, 96323, 9150),
        (2026, 130000, 9150), (2026, 200000, 9150), (2026, 110000, 9150),
        (2027, 96323, 9150), (2027, 110000, 9150), (2027, 200000, 9150)]:
        print(y, net * 100, oas * 100, *case(y, net, oas))
