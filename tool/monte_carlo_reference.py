"""Independent reference for the Monte Carlo return process.

Written separately from the Dart code, with Python's own random numbers, so
agreement is evidence about the model rather than about one implementation.

The model being checked: each year's real return is

    exp(mu + sigma * z) / (1 + inflation) - 1,   z ~ N(0, 1)
    mu = ln(1 + nominal return)

and a plan fails in the year the balance cannot pay the withdrawal, where the
withdrawal is a fixed amount in today's dollars.

Run: python3 tool/monte_carlo_reference.py
"""
import random
import statistics

RUNS = 200_000
YEARS = 30
NOMINAL = 0.065
INFLATION = 0.02
SIGMA = 0.15
START = 1_000_000.0
WITHDRAWAL = 50_000.0

MU = __import__('math').log(1 + NOMINAL)


def main() -> None:
    rng = random.Random(987654321)
    finals, ruins, yearly = [], 0, []
    for _ in range(RUNS):
        balance = START
        failed = False
        for _ in range(YEARS):
            r = __import__('math').exp(MU + SIGMA * rng.gauss(0, 1)) / (1 + INFLATION) - 1
            yearly.append(r)
            balance = (balance - WITHDRAWAL) * (1 + r)
            if balance <= 0:
                failed = True
                break
        ruins += failed
        finals.append(max(0.0, balance))

    finals.sort()
    def pct(p):
        return finals[int((len(finals) - 1) * p)]

    print(f'runs {RUNS}, years {YEARS}')
    print(f'mean real return      {statistics.fmean(yearly):.5f}')
    print(f'sd of real return     {statistics.pstdev(yearly):.5f}')
    print(f'ruin probability      {ruins / RUNS:.4f}')
    print(f'median final balance  {pct(0.5):,.0f}')
    print(f'5th percentile        {pct(0.05):,.0f}')
    print(f'95th percentile       {pct(0.95):,.0f}')


if __name__ == '__main__':
    main()
