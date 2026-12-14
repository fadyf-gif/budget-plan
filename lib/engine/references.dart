/// Every source the adviser relies on. A recommendation names the ids it uses.
library;

enum SourceKind {
  official('Government rule'),
  professional('Professional standard or guideline'),
  book('Book: general principle only'),
  product('Fund provider');

  const SourceKind(this.label);
  final String label;
}

class Reference {
  const Reference(this.id, this.kind, this.title, this.url, this.usedFor);
  final String id;
  final SourceKind kind;
  final String title;
  final String url;
  final String usedFor;
}

/// The date the official figures were last compared with their sources.
const rulesCheckedOn = '2026-12-13';

const _canada = 'https://www.canada.ca/en';
const _resp =
    '$_canada/revenue-agency/services/tax/individuals/topics/registered-education-savings-plans-resps/canada-education-savings-programs-cesp';

const references = <Reference>[
  Reference(
      'cra-payroll',
      SourceKind.official,
      'CRA payroll deduction formulas (T4127) and Ontario tables (T4032)',
      '$_canada/revenue-agency/services/forms-publications/payroll/t4127-payroll-deductions-formulas/t4127-jan/t4127-jan-payroll-deductions-formulas-computer-programs.html',
      'Income tax, CPP and EI estimates.'),
  Reference(
      'cra-limits',
      SourceKind.official,
      'CRA: MP, DB, RRSP, DPSP, TFSA limits and YMPE',
      '$_canada/revenue-agency/services/tax/registered-plans-administrators/pspa/mp-rrsp-dpsp-tfsa-limits-ympe.html',
      'RRSP and TFSA dollar limits by year.'),
  Reference(
      'cra-rrsp',
      SourceKind.official,
      'CRA: RRSPs and related plans',
      '$_canada/revenue-agency/services/tax/individuals/topics/rrsps-related-plans.html',
      'Deduction limit, carry-forward and excess contribution rules.'),
  Reference(
      'cra-tfsa',
      SourceKind.official,
      'CRA: calculate your TFSA contribution room',
      '$_canada/revenue-agency/services/tax/individuals/topics/tax-free-savings-account/contributing/calculate-room.html',
      'Room, withdrawals returning the next year, over-contributions.'),
  Reference(
      'cesg',
      SourceKind.official,
      'CRA: Canada Education Savings Grant',
      '$_resp/canada-education-savings-grant-cesg.html',
      'Basic and additional grant, carry-forward, age 16 and 17 rules.'),
  Reference(
      'clb',
      SourceKind.official,
      'CRA: Canada Learning Bond',
      '$_resp/canada-learning-bond.html',
      'Bond eligibility and amounts.'),
  Reference(
      'cpp',
      SourceKind.official,
      'Canada.ca: when to start your CPP retirement pension',
      '$_canada/services/benefits/publicpensions/cpp/when-start',
      'Reduction before 65 and increase after 65.'),
  Reference(
      'oas',
      SourceKind.official,
      'ESDC: CPP and OAS maximum amounts, October to December 2026',
      '$_canada/employment-social-development/programs/pensions/pension/statistics/2026-quarterly-october-december.html',
      'OAS amount, deferral and recovery tax threshold.'),
  Reference(
      'interest-act',
      SourceKind.official,
      'Interest Act, section 6',
      'https://laws-lois.justice.gc.ca/eng/acts/I-15/page-1.html',
      'Half-yearly compounding of fixed-rate mortgages.'),
  Reference(
      'fcac-prepay',
      SourceKind.official,
      'FCAC: mortgage prepayment penalties',
      '$_canada/financial-consumer-agency/services/mortgages/reduce-prepayment-penalties.html',
      'Prepayment privileges and penalties.'),
  Reference(
      'pag',
      SourceKind.professional,
      'FP Canada and Institute of Financial Planning: Projection Assumption Guidelines 2026',
      'https://www.fpcanada.ca/docs/professionalsitelibraries/standards/projection-assumption-guidelines.pdf?sfvrsn=6e32eebb_4',
      'Inflation and return assumptions, longevity.'),
  Reference(
      'fp-standards',
      SourceKind.professional,
      'FP Canada Standards of Professional Responsibility',
      'https://www.fpcanada.ca/professional-responsibility/fp-canada-standards-of-professional-responsibility',
      'Using the whole household picture and documenting assumptions.'),
  Reference(
      'cfa-allocation',
      SourceKind.professional,
      'CFA Institute: Principles of Asset Allocation',
      'https://www.cfainstitute.org/insights/professional-learning/refresher-readings/2026/principles-asset-allocation',
      'Goals-based allocation and risk constraints.'),
  Reference(
      'vanguard',
      SourceKind.professional,
      'Vanguard: Principles for Investing Success',
      'https://www.vanguard.ca/en/insights/principles-for-Investing-success',
      'Goals, balance, cost and discipline.'),
  Reference(
      'bkm',
      SourceKind.book,
      'Bodie, Kane and Marcus, Investments',
      'https://www.mheducation.com/highered/product/Investments-Bodie.html',
      'Diversification and the trade-off between risk and return.'),
  Reference(
      'bernstein',
      SourceKind.book,
      'William Bernstein, The Four Pillars of Investing',
      'https://www.mheducation.com/highered/mhp/product/four-pillars-investing-second-edition-lessons-building-winning-portfolio.html',
      'Costs, investor behaviour and long-term discipline.'),
  Reference(
      'bogleheads',
      SourceKind.book,
      'The Bogleheads’ Guide to Investing',
      'https://www.wiley.com/en-ca/shop/general-finance-investments/the-bogleheads%27-guide-to-investing-2nd-edition-p-9781118922361',
      'Saving consistently, low costs, avoiding performance chasing.'),
  Reference(
      'xeqt',
      SourceKind.product,
      'BlackRock: iShares Core Equity ETF Portfolio (XEQT)',
      'https://www.blackrock.com/ca/investors/en/products/309480/ishares-core-equity-etf-portfolio',
      'Fund objective, fees and structure.'),
];

Reference referenceById(String id) =>
    references.firstWhere((r) => r.id == id);
