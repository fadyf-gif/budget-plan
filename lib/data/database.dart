import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';

const schemaVersion = 17;

const tables = [
  'members', 'dependant_supporters', 'life_events', 'incomes', 'deductions', 'accounts', 'account_owners', 'resp_beneficiaries',
  'recurring', 'budgets', 'entries', 'goals', 'mortgages', 'tax_positions',
  'tfsa_moves', 'rrsp_moves', 'resp_years', 'policies', 'contributions', 'occurrences', 'hbp_plans', 'hbp_repayments', 'actions', 'settings', 'audit_log',
];

const _schema = [
  '''
  CREATE TABLE members (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    role TEXT NOT NULL CHECK(role IN ('earner','dependant','member')),
    birth_year INTEGER,
    supported_by_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    province TEXT NOT NULL DEFAULT 'ON',
    retirement_age INTEGER
  )''',
  '''
  CREATE TABLE incomes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    label TEXT NOT NULL,
    employment TEXT NOT NULL DEFAULT 'employee',
    basis TEXT NOT NULL DEFAULT 'salary',
    amount_cents INTEGER NOT NULL DEFAULT 0 CHECK(amount_cents >= 0),
    hours_x100 INTEGER,
    frequency TEXT NOT NULL DEFAULT 'biweekly',
    bonus_cents INTEGER NOT NULL DEFAULT 0,
    other_taxable_cents INTEGER NOT NULL DEFAULT 0,
    net_per_pay_cents INTEGER,
    is_estimate INTEGER NOT NULL DEFAULT 1
  )''',
  '''
  CREATE TABLE deductions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    label TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN ('pretax','aftertax')),
    amount_cents INTEGER NOT NULL CHECK(amount_cents >= 0),
    frequency TEXT NOT NULL DEFAULT 'biweekly'
  )''',
  '''
  CREATE TABLE accounts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    kind TEXT NOT NULL,
    owner_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    beneficiary_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    opening_cents INTEGER NOT NULL DEFAULT 0,
    as_of TEXT NOT NULL,
    opened_on TEXT,
    contribution_cents INTEGER NOT NULL DEFAULT 0,
    contribution_frequency TEXT NOT NULL DEFAULT 'monthly',
    via_payroll INTEGER NOT NULL DEFAULT 0,
    return_bps INTEGER,
    fee_bps INTEGER NOT NULL DEFAULT 0,
    room_cents INTEGER,
    grant_received_cents INTEGER,
    allocation TEXT,
    archived INTEGER NOT NULL DEFAULT 0
  )''',
  '''
  CREATE TABLE recurring (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    category TEXT NOT NULL,
    amount_cents INTEGER NOT NULL CHECK(amount_cents >= 0),
    frequency TEXT NOT NULL DEFAULT 'monthly',
    every_n INTEGER,
    every_unit TEXT,
    payment_date TEXT,
    start_date TEXT,
    end_date TEXT,
    account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
    variable INTEGER NOT NULL DEFAULT 0,
    paused INTEGER NOT NULL DEFAULT 0,
    archived INTEGER NOT NULL DEFAULT 0
  )''',
  '''
  CREATE TABLE budgets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    category TEXT NOT NULL UNIQUE,
    monthly_cents INTEGER NOT NULL CHECK(monthly_cents >= 0),
    is_estimate INTEGER NOT NULL DEFAULT 1
  )''',
  '''
  CREATE TABLE entries (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    destination_account_id INTEGER REFERENCES accounts(id) ON DELETE CASCADE,
    entry_type TEXT NOT NULL CHECK(entry_type IN ('income','expense','transfer','adjustment')),
    amount_cents INTEGER NOT NULL CHECK(amount_cents > 0 OR (entry_type = 'adjustment' AND amount_cents <> 0)),
    description TEXT NOT NULL,
    category TEXT NOT NULL,
    occurred_on TEXT NOT NULL,
    notes TEXT
  )''',
  '''
  CREATE TABLE goals (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN ('short','long')),
    category TEXT,
    target_cents INTEGER,
    saved_cents INTEGER NOT NULL DEFAULT 0,
    target_date TEXT,
    frequency TEXT NOT NULL DEFAULT 'monthly',
    planned_cents INTEGER,
    interest_bps INTEGER NOT NULL DEFAULT 0,
    years INTEGER,
    return_bps INTEGER,
    fee_bps INTEGER NOT NULL DEFAULT 0,
    inflation_bps INTEGER NOT NULL DEFAULT 0,
    compounding INTEGER NOT NULL DEFAULT 12,
    at_start INTEGER NOT NULL DEFAULT 0
  )''',
  'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)',
  '''
  CREATE TABLE audit_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    at TEXT NOT NULL,
    table_name TEXT NOT NULL,
    row_id INTEGER NOT NULL,
    action TEXT NOT NULL,
    before_json TEXT,
    after_json TEXT
  )''',
  'CREATE INDEX idx_entries_account ON entries(account_id, occurred_on)',
  'CREATE INDEX idx_entries_destination ON entries(destination_account_id)',
];

/// Everything version 3 added. It only adds columns and tables, so upgrading
/// never rewrites or removes an existing record.
const _version3 = [
  'ALTER TABLE members ADD COLUMN birth_date TEXT',
  'ALTER TABLE members ADD COLUMN cpp_monthly_cents INTEGER',
  'ALTER TABLE members ADD COLUMN cpp_start_age INTEGER',
  'ALTER TABLE members ADD COLUMN oas_start_age INTEGER',
  'ALTER TABLE members ADD COLUMN oas_years INTEGER',
  'ALTER TABLE members ADD COLUMN pension_annual_cents INTEGER',
  'ALTER TABLE members ADD COLUMN match_pct_bps INTEGER',
  'ALTER TABLE members ADD COLUMN match_rate_bps INTEGER',
  'ALTER TABLE members ADD COLUMN edu_start_year INTEGER',
  'ALTER TABLE members ADD COLUMN edu_cost_cents INTEGER',
  'ALTER TABLE members ADD COLUMN edu_years INTEGER',
  'ALTER TABLE incomes ADD COLUMN low_cents INTEGER',
  'ALTER TABLE accounts ADD COLUMN rate_bps INTEGER',
  'ALTER TABLE accounts ADD COLUMN min_payment_cents INTEGER',
  'ALTER TABLE accounts ADD COLUMN holding TEXT',
  'ALTER TABLE goals ADD COLUMN priority INTEGER NOT NULL DEFAULT 3',
  'ALTER TABLE goals ADD COLUMN essential INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE goals ADD COLUMN can_delay INTEGER NOT NULL DEFAULT 1',
  'ALTER TABLE goals ADD COLUMN partial_ok INTEGER NOT NULL DEFAULT 0',
  '''
  CREATE TABLE mortgages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id INTEGER NOT NULL UNIQUE REFERENCES accounts(id) ON DELETE CASCADE,
    original_cents INTEGER,
    original_months INTEGER,
    remaining_months INTEGER NOT NULL CHECK(remaining_months > 0),
    rate_bps INTEGER NOT NULL CHECK(rate_bps >= 0),
    rate_type TEXT NOT NULL DEFAULT 'fixed',
    frequency TEXT NOT NULL DEFAULT 'monthly',
    payment_cents INTEGER,
    renewal_date TEXT,
    lump_privilege_bps INTEGER,
    increase_privilege_bps INTEGER,
    extra_cents INTEGER NOT NULL DEFAULT 0,
    lump_cents INTEGER NOT NULL DEFAULT 0,
    insurance_cents INTEGER,
    penalty_cents INTEGER
  )''',
  '''
  CREATE TABLE tax_positions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    year INTEGER NOT NULL,
    rrsp_limit_cents INTEGER,
    rrsp_contributed_cents INTEGER NOT NULL DEFAULT 0,
    rrsp_undeducted_cents INTEGER NOT NULL DEFAULT 0,
    rrsp_claim_cents INTEGER,
    pension_adjustment_cents INTEGER,
    next_income_cents INTEGER,
    tfsa_room_cents INTEGER,
    tfsa_history_complete INTEGER NOT NULL DEFAULT 0,
    UNIQUE(member_id, year)
  )''',
  '''
  CREATE TABLE tfsa_moves (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    occurred_on TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN ('contribution','withdrawal')),
    amount_cents INTEGER NOT NULL CHECK(amount_cents > 0)
  )''',
  '''
  CREATE TABLE resp_years (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    year INTEGER NOT NULL,
    contribution_cents INTEGER NOT NULL DEFAULT 0 CHECK(contribution_cents >= 0),
    basic_cents INTEGER,
    additional_cents INTEGER NOT NULL DEFAULT 0,
    clb_cents INTEGER NOT NULL DEFAULT 0,
    UNIQUE(member_id, year)
  )''',
  '''
  CREATE TABLE policies (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK(kind IN ('life','disability','critical')),
    coverage_cents INTEGER NOT NULL CHECK(coverage_cents >= 0),
    label TEXT
  )''',
];

/// Version 4 allows any number of every kind of record. Columns and tables are
/// added; `budgets` and `policies` are rebuilt because their constraints were
/// too narrow, and every existing row is copied across unchanged.
const _version4 = [
  'ALTER TABLE members ADD COLUMN archived INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE incomes ADD COLUMN archived INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE deductions ADD COLUMN archived INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE accounts ADD COLUMN secured_by_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL',
  'ALTER TABLE accounts ADD COLUMN maturity_date TEXT',
  'ALTER TABLE accounts ADD COLUMN notes TEXT',
  'ALTER TABLE accounts ADD COLUMN make TEXT',
  'ALTER TABLE accounts ADD COLUMN model TEXT',
  'ALTER TABLE accounts ADD COLUMN model_year INTEGER',
  'ALTER TABLE recurring ADD COLUMN debt_account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL',
  'ALTER TABLE recurring ADD COLUMN asset_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL',
  'ALTER TABLE recurring ADD COLUMN member_id INTEGER REFERENCES members(id) ON DELETE SET NULL',
  'ALTER TABLE recurring ADD COLUMN notes TEXT',
  'ALTER TABLE goals ADD COLUMN archived INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE goals ADD COLUMN notes TEXT',
  'ALTER TABLE goals ADD COLUMN funding_account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL',
  'ALTER TABLE goals ADD COLUMN saving_account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL',
  '''
  CREATE TABLE account_owners (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    UNIQUE(account_id, member_id)
  )''',
  '''
  CREATE TABLE budgets_v4 (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    category TEXT NOT NULL,
    monthly_cents INTEGER NOT NULL CHECK(monthly_cents >= 0),
    is_estimate INTEGER NOT NULL DEFAULT 1,
    name TEXT,
    member_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    notes TEXT,
    archived INTEGER NOT NULL DEFAULT 0
  )''',
  'INSERT INTO budgets_v4 (id, category, monthly_cents, is_estimate) SELECT id, category, monthly_cents, is_estimate FROM budgets',
  'DROP TABLE budgets',
  'ALTER TABLE budgets_v4 RENAME TO budgets',
  '''
  CREATE TABLE policies_v4 (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    kind TEXT NOT NULL CHECK(kind IN ('life','disability','critical','home','auto','health','other')),
    coverage_cents INTEGER NOT NULL DEFAULT 0 CHECK(coverage_cents >= 0),
    label TEXT,
    premium_cents INTEGER NOT NULL DEFAULT 0 CHECK(premium_cents >= 0),
    frequency TEXT NOT NULL DEFAULT 'monthly',
    renewal_date TEXT,
    expiry_date TEXT,
    beneficiary TEXT,
    notes TEXT,
    account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
    asset_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
    recurring_id INTEGER REFERENCES recurring(id) ON DELETE SET NULL,
    archived INTEGER NOT NULL DEFAULT 0
  )''',
  'INSERT INTO policies_v4 (id, member_id, kind, coverage_cents, label) SELECT id, member_id, kind, coverage_cents, label FROM policies',
  'DROP TABLE policies',
  'ALTER TABLE policies_v4 RENAME TO policies',
  // Records with financial history are archived, never removed underneath it.
  '''
  CREATE TRIGGER keep_account_history BEFORE DELETE ON accounts
  WHEN EXISTS (SELECT 1 FROM entries
               WHERE account_id = OLD.id OR destination_account_id = OLD.id)
  BEGIN SELECT RAISE(ABORT, 'This account has transactions. Archive it instead.'); END''',
  '''
  CREATE TRIGGER keep_member_history BEFORE DELETE ON members
  WHEN EXISTS (SELECT 1 FROM incomes WHERE member_id = OLD.id)
    OR EXISTS (SELECT 1 FROM deductions WHERE member_id = OLD.id)
    OR EXISTS (SELECT 1 FROM accounts WHERE owner_id = OLD.id OR beneficiary_id = OLD.id)
    OR EXISTS (SELECT 1 FROM tax_positions WHERE member_id = OLD.id)
    OR EXISTS (SELECT 1 FROM tfsa_moves WHERE member_id = OLD.id)
    OR EXISTS (SELECT 1 FROM resp_years WHERE member_id = OLD.id)
  BEGIN SELECT RAISE(ABORT, 'This person has financial records. Archive them instead.'); END''',
];

/// Version 5 adds dated and non-employment income, and life events. It only
/// adds, so an existing income keeps meaning a gross, taxable yearly amount.
const _version5 = [
  '''
  CREATE TABLE life_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    kind TEXT NOT NULL,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    child_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    income_id INTEGER,
    start_date TEXT NOT NULL,
    end_date TEXT CHECK(end_date IS NULL OR end_date >= start_date),
    work_pay_pct INTEGER NOT NULL DEFAULT 100 CHECK(work_pay_pct BETWEEN 0 AND 100),
    topup_pct INTEGER NOT NULL DEFAULT 0 CHECK(topup_pct BETWEEN 0 AND 100),
    notes TEXT,
    archived INTEGER NOT NULL DEFAULT 0
  )''',
  "ALTER TABLE incomes ADD COLUMN per TEXT NOT NULL DEFAULT 'annual'",
  'ALTER TABLE incomes ADD COLUMN amount_net INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE incomes ADD COLUMN taxable INTEGER NOT NULL DEFAULT 1',
  'ALTER TABLE incomes ADD COLUMN temporary INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE incomes ADD COLUMN start_date TEXT',
  'ALTER TABLE incomes ADD COLUMN end_date TEXT',
  'ALTER TABLE incomes ADD COLUMN notes TEXT',
  'ALTER TABLE incomes ADD COLUMN life_event_id INTEGER REFERENCES life_events(id) ON DELETE SET NULL',
];

/// Links the single supporter recorded before version 6, where it is valid.
/// Also used when restoring an older backup.
const linkSupportersSql = '''
  INSERT OR IGNORE INTO dependant_supporters (dependant_id, supporter_id)
  SELECT m.id, s.id FROM members m JOIN members s ON s.id = m.supported_by_id
  WHERE m.id <> s.id AND m.role <> 'earner' AND s.role <> 'dependant' ''';

const _supportRules = '''
  WHEN (SELECT role FROM members WHERE id = NEW.supporter_id) = 'dependant'
    OR (SELECT role FROM members WHERE id = NEW.dependant_id) = 'earner'
  BEGIN SELECT RAISE(ABORT, 'A dependant cannot be responsible for another dependant, and an earner is not listed as one.'); END''';

/// Version 6 lets several people support a dependant.
const _version6 = [
  '''
  CREATE TABLE dependant_supporters (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    dependant_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    supporter_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    UNIQUE(dependant_id, supporter_id),
    CHECK(dependant_id <> supporter_id)
  )''',
  linkSupportersSql,
  'CREATE TRIGGER supporter_insert BEFORE INSERT ON dependant_supporters $_supportRules',
  'CREATE TRIGGER supporter_update BEFORE UPDATE ON dependant_supporters $_supportRules',
  '''
  CREATE TRIGGER supporter_role BEFORE UPDATE OF role ON members
  WHEN (NEW.role = 'dependant' AND EXISTS
          (SELECT 1 FROM dependant_supporters WHERE supporter_id = OLD.id))
    OR (NEW.role = 'earner' AND EXISTS
          (SELECT 1 FROM dependant_supporters WHERE dependant_id = OLD.id))
  BEGIN SELECT RAISE(ABORT, 'Change who supports whom before changing this role.'); END''',
];

/// Version 7 keeps RRSP contributions as their own records, apart from room
/// and deductions, and notes when CRA figures were entered.
const _version7 = [
  '''
  CREATE TABLE rrsp_moves (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    occurred_on TEXT NOT NULL,
    amount_cents INTEGER NOT NULL CHECK(amount_cents > 0),
    account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
    notes TEXT
  )''',
  'ALTER TABLE tax_positions ADD COLUMN confirmed_on TEXT',
  'ALTER TABLE tax_positions ADD COLUMN rrsp_deducted_cents INTEGER',
  'ALTER TABLE tfsa_moves ADD COLUMN account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL',
  'ALTER TABLE tfsa_moves ADD COLUMN notes TEXT',
  '''
  CREATE TRIGGER keep_member_rrsp BEFORE DELETE ON members
  WHEN EXISTS (SELECT 1 FROM rrsp_moves WHERE member_id = OLD.id)
  BEGIN SELECT RAISE(ABORT, 'This person has financial records. Archive them instead.'); END''',
];

/// Version 8 adds family RESPs, funding details and education withdrawals.
const _version8 = [
  "ALTER TABLE accounts ADD COLUMN resp_plan TEXT NOT NULL DEFAULT 'individual'",
  'ALTER TABLE accounts ADD COLUMN funding_account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL',
  'ALTER TABLE accounts ADD COLUMN expected_grant_cents INTEGER',
  'ALTER TABLE members ADD COLUMN has_sin INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE resp_years ADD COLUMN withdrawal_cents INTEGER NOT NULL DEFAULT 0',
  '''
  CREATE TABLE resp_beneficiaries (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    UNIQUE(account_id, member_id)
  )''',
];

/// Version 9 adds confirmed contributions, the money that actually moved for
/// a savings goal or a planned investment.
final _version9 = [
  'ALTER TABLE goals ADD COLUMN plan_start TEXT',
  'ALTER TABLE accounts ADD COLUMN plan_start TEXT',
  '''
  CREATE TABLE contributions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    goal_id INTEGER REFERENCES goals(id) ON DELETE CASCADE,
    account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    from_account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
    period_start TEXT NOT NULL,
    planned_cents INTEGER NOT NULL,
    actual_cents INTEGER NOT NULL CHECK(actual_cents > 0),
    occurred_on TEXT NOT NULL,
    entry_id INTEGER REFERENCES entries(id) ON DELETE SET NULL,
    created_entry INTEGER NOT NULL DEFAULT 1,
    reversal_entry_id INTEGER REFERENCES entries(id) ON DELETE SET NULL,
    status TEXT NOT NULL DEFAULT 'done' CHECK(status IN ('done','reversed')),
    tfsa_move_id INTEGER,
    rrsp_move_id INTEGER,
    resp_added TEXT
  )''',
  // One confirmation per interval, so money is never deducted twice.
  "CREATE UNIQUE INDEX one_goal_contribution ON contributions(goal_id, period_start) WHERE status = 'done' AND goal_id IS NOT NULL",
  "CREATE UNIQUE INDEX one_plan_contribution ON contributions(account_id, period_start) WHERE status = 'done' AND goal_id IS NULL",
  // A transaction behind a confirmation changes only by undoing it.
  '''
  CREATE TRIGGER keep_contribution_entry BEFORE DELETE ON entries
  WHEN $_behindContribution
  BEGIN SELECT RAISE(ABORT, 'This transaction belongs to a confirmed contribution. Undo the contribution instead.'); END''',
  '''
  CREATE TRIGGER fix_contribution_entry BEFORE UPDATE OF account_id, destination_account_id, entry_type, amount_cents, occurred_on ON entries
  WHEN $_behindContribution
  BEGIN SELECT RAISE(ABORT, 'This transaction belongs to a confirmed contribution. Undo the contribution instead.'); END''',
  '''
  CREATE TRIGGER keep_goal_history BEFORE DELETE ON goals
  WHEN EXISTS (SELECT 1 FROM contributions WHERE goal_id = OLD.id)
  BEGIN SELECT RAISE(ABORT, 'This goal has contribution history. Archive it instead.'); END''',
];

const _behindContribution = '''
EXISTS (SELECT 1 FROM contributions c WHERE
  (c.entry_id = OLD.id AND (c.created_entry = 1 OR c.status = 'done'))
  OR c.reversal_entry_id = OLD.id)''';

/// Version 10 lets a chequing account be marked as where an earner's pay is
/// deposited. One account per earner, and one per employment income.
const _version10 = [
  'ALTER TABLE accounts ADD COLUMN salary_member_id INTEGER REFERENCES members(id) ON DELETE SET NULL',
  'ALTER TABLE accounts ADD COLUMN salary_income_id INTEGER REFERENCES incomes(id) ON DELETE SET NULL',
  'CREATE UNIQUE INDEX one_salary_account_per_member ON accounts(salary_member_id) WHERE salary_member_id IS NOT NULL AND archived = 0',
  'CREATE UNIQUE INDEX one_salary_account_per_income ON accounts(salary_income_id) WHERE salary_income_id IS NOT NULL AND archived = 0',
  '''
  CREATE TRIGGER salary_rules_insert BEFORE INSERT ON accounts
  WHEN NEW.salary_member_id IS NOT NULL AND NEW.kind <> 'chequing'
  BEGIN SELECT RAISE(ABORT, 'Only a chequing account can receive salary.'); END''',
  '''
  CREATE TRIGGER salary_rules_update BEFORE UPDATE ON accounts
  WHEN NEW.salary_member_id IS NOT NULL AND NEW.kind <> 'chequing'
  BEGIN SELECT RAISE(ABORT, 'Only a chequing account can receive salary.'); END''',
  '''
  CREATE TRIGGER salary_income_owner BEFORE UPDATE OF salary_income_id, salary_member_id ON accounts
  WHEN NEW.salary_income_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM incomes WHERE id = NEW.salary_income_id AND member_id IS NEW.salary_member_id)
  BEGIN SELECT RAISE(ABORT, 'That income belongs to someone else.'); END''',
  '''
  CREATE TRIGGER salary_income_owner_new BEFORE INSERT ON accounts
  WHEN NEW.salary_income_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM incomes WHERE id = NEW.salary_income_id AND member_id IS NEW.salary_member_id)
  BEGIN SELECT RAISE(ABORT, 'That income belongs to someone else.'); END''',
];

/// Version 11 adds recurring income, confirmation of each occurrence, and
/// reversal of transactions without deleting them.
const _version11 = [
  "ALTER TABLE recurring ADD COLUMN direction TEXT NOT NULL DEFAULT 'expense' CHECK(direction IN ('income','expense'))",
  'ALTER TABLE recurring ADD COLUMN cancelled INTEGER NOT NULL DEFAULT 0',
  // Occurrences are only asked about from this date, so existing bills stay
  // plain estimates until the household chooses to confirm them.
  'ALTER TABLE recurring ADD COLUMN track_from TEXT',
  'ALTER TABLE recurring ADD COLUMN generated_through TEXT',
  'ALTER TABLE entries ADD COLUMN voided INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE entries ADD COLUMN voided_on TEXT',
  'ALTER TABLE entries ADD COLUMN occurrence_id INTEGER',
  '''
  CREATE TABLE occurrences (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    recurring_id INTEGER NOT NULL REFERENCES recurring(id) ON DELETE CASCADE,
    due_on TEXT NOT NULL,
    expected_cents INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','confirmed','skipped')),
    remind_on TEXT,
    entry_id INTEGER REFERENCES entries(id) ON DELETE SET NULL,
    UNIQUE(recurring_id, due_on)
  )''',
  'CREATE INDEX idx_occurrence_status ON occurrences(status, due_on)',
  '''
  CREATE TRIGGER keep_occurrence_entry BEFORE DELETE ON entries
  WHEN OLD.occurrence_id IS NOT NULL
  BEGIN SELECT RAISE(ABORT, 'This transaction came from a schedule. Reverse it instead, which keeps the history.'); END''',
  '''
  CREATE TRIGGER keep_schedule_history BEFORE DELETE ON recurring
  WHEN EXISTS (SELECT 1 FROM occurrences WHERE recurring_id = OLD.id AND status <> 'pending')
  BEGIN SELECT RAISE(ABORT, 'This schedule has confirmed or skipped occurrences. Archive it instead.'); END''',
];

/// Version 12 adds Home Buyers' Plan tracking beside RRSP contributions.
const _version12 = [
  '''
  CREATE TABLE hbp_plans (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    withdrawal_year INTEGER NOT NULL,
    withdrawal_cents INTEGER NOT NULL CHECK(withdrawal_cents > 0),
    first_repayment_year INTEGER,
    cra_year INTEGER,
    cra_balance_cents INTEGER,
    cra_minimum_cents INTEGER,
    notes TEXT,
    archived INTEGER NOT NULL DEFAULT 0
  )''',
  // A repayment is an explicit designation of all or part of one RRSP
  // contribution. The same dollars cannot be designated twice.
  '''
  CREATE TABLE hbp_repayments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    plan_id INTEGER NOT NULL REFERENCES hbp_plans(id) ON DELETE CASCADE,
    rrsp_move_id INTEGER NOT NULL REFERENCES rrsp_moves(id),
    repayment_year INTEGER NOT NULL,
    amount_cents INTEGER NOT NULL CHECK(amount_cents > 0)
  )''',
  'CREATE INDEX idx_hbp_repayment_move ON hbp_repayments(rrsp_move_id)',
  '''
  CREATE TRIGGER hbp_designation_limit_insert BEFORE INSERT ON hbp_repayments
  WHEN (SELECT COALESCE(SUM(amount_cents), 0) FROM hbp_repayments WHERE rrsp_move_id = NEW.rrsp_move_id) + NEW.amount_cents
       > (SELECT amount_cents FROM rrsp_moves WHERE id = NEW.rrsp_move_id)
  BEGIN SELECT RAISE(ABORT, 'That is more than the contribution has left to designate.'); END''',
  '''
  CREATE TRIGGER keep_hbp_designation BEFORE DELETE ON rrsp_moves
  WHEN EXISTS (SELECT 1 FROM hbp_repayments WHERE rrsp_move_id = OLD.id)
  BEGIN SELECT RAISE(ABORT, 'Part of this contribution is designated as an HBP repayment. Remove the designation first.'); END''',
  '''
  CREATE TRIGGER fix_hbp_designation BEFORE UPDATE OF amount_cents ON rrsp_moves
  WHEN NEW.amount_cents < (SELECT COALESCE(SUM(amount_cents), 0) FROM hbp_repayments WHERE rrsp_move_id = OLD.id)
  BEGIN SELECT RAISE(ABORT, 'Part of this contribution is designated as an HBP repayment. Remove the designation first.'); END''',
  '''
  CREATE TRIGGER keep_member_hbp BEFORE DELETE ON members
  WHEN EXISTS (SELECT 1 FROM hbp_plans WHERE member_id = OLD.id)
  BEGIN SELECT RAISE(ABORT, 'This person has financial records. Archive them instead.'); END''',
];

/// Version 13 adds tracked actions taken from the adviser's recommendations.
const _version13 = [
  '''
  CREATE TABLE actions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    rec_key TEXT NOT NULL,
    title TEXT NOT NULL,
    detail TEXT,
    amount_cents INTEGER,
    status TEXT NOT NULL DEFAULT 'open'
      CHECK(status IN ('open', 'in_progress', 'done', 'dismissed')),
    due_on TEXT,
    created_on TEXT NOT NULL,
    completed_on TEXT,
    note TEXT
  )''',
  // One live action per recommendation; finished ones stay as history.
  '''
  CREATE UNIQUE INDEX idx_actions_live ON actions(rec_key)
  WHERE status IN ('open', 'in_progress')''',
];

/// Version 14 lets goals be suggested from the household's records. A
/// suggested goal keeps a key so it is never created twice, a state the
/// household controls, and a flag that stops later updates overwriting
/// anything they changed.
/// Lets a payroll deduction, and an RRSP taken from pay, name the income it
/// comes off. Someone with two jobs has deductions on each, and splitting
/// them across both pays was the only thing the app could do before.
const _version17 = [
  'ALTER TABLE deductions ADD COLUMN income_id INTEGER '
      'REFERENCES incomes(id) ON DELETE SET NULL',
  'ALTER TABLE accounts ADD COLUMN payroll_income_id INTEGER '
      'REFERENCES incomes(id) ON DELETE SET NULL',
];

Future<void> upgradeToVersion17(DatabaseExecutor db) async {
  for (final statement in _version17) {
    await db.execute(statement);
  }
}

/// Widens the status a reviewable figure can have, so a value the app worked
/// out by indexing last year's published figure is never shown as though CRA
/// had published it. SQLite cannot alter a CHECK constraint, so the table is
/// rebuilt with its rows carried over.
const _version16 = [
  '''CREATE TABLE assumptions_v16 (
    key TEXT PRIMARY KEY,
    value_cents INTEGER,
    effective_year INTEGER,
    source TEXT,
    status TEXT NOT NULL DEFAULT 'unverified'
      CHECK(status IN ('unverified','verified','outdated','extrapolated')),
    reviewed_on TEXT,
    next_review_on TEXT,
    note TEXT
  )''',
  '''INSERT INTO assumptions_v16 (key, value_cents, effective_year, source,
       status, reviewed_on, next_review_on, note)
     SELECT key, value_cents, effective_year, source, status, reviewed_on,
       next_review_on, note FROM assumptions''',
  'DROP TABLE assumptions',
  'ALTER TABLE assumptions_v16 RENAME TO assumptions',
];

Future<void> upgradeToVersion16(DatabaseExecutor db) async {
  for (final statement in _version16) {
    await db.execute(statement);
  }
}

/// The figures the app plans with, so they can be reviewed, sourced and
/// corrected without an app update, and their history kept.
const _version15 = [
  '''CREATE TABLE assumptions (
    key TEXT PRIMARY KEY,
    value_cents INTEGER,
    effective_year INTEGER,
    source TEXT,
    status TEXT NOT NULL DEFAULT 'unverified'
      CHECK(status IN ('unverified','verified','outdated')),
    reviewed_on TEXT,
    next_review_on TEXT,
    note TEXT
  )''',
  '''CREATE TABLE assumption_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    key TEXT NOT NULL,
    value_cents INTEGER,
    effective_year INTEGER,
    source TEXT,
    status TEXT,
    recorded_on TEXT NOT NULL,
    note TEXT
  )''',
  'CREATE INDEX idx_assumption_history_key ON assumption_history(key)',
];

Future<void> upgradeToVersion15(DatabaseExecutor db) async {
  for (final statement in _version15) {
    await db.execute(statement);
  }
}

const _version14 = [
  'ALTER TABLE goals ADD COLUMN suggestion_key TEXT',
  "ALTER TABLE goals ADD COLUMN suggestion_state TEXT CHECK(suggestion_state IS NULL OR suggestion_state IN ('suggested','active','postponed','dismissed'))",
  'ALTER TABLE goals ADD COLUMN customized INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE goals ADD COLUMN linked_account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL',
  'ALTER TABLE goals ADD COLUMN linked_member_id INTEGER REFERENCES members(id) ON DELETE SET NULL',
  'CREATE UNIQUE INDEX idx_goals_suggestion ON goals(suggestion_key) WHERE suggestion_key IS NOT NULL',
];

Future<void> upgradeToVersion14(DatabaseExecutor db) async {
  for (final statement in _version14) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion13(DatabaseExecutor db) async {
  for (final statement in _version13) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion12(DatabaseExecutor db) async {
  for (final statement in _version12) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion11(DatabaseExecutor db) async {
  for (final statement in _version11) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion10(DatabaseExecutor db) async {
  for (final statement in _version10) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion9(DatabaseExecutor db) async {
  for (final statement in _version9) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion8(DatabaseExecutor db) async {
  for (final statement in _version8) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion7(DatabaseExecutor db) async {
  for (final statement in _version7) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion6(DatabaseExecutor db) async {
  for (final statement in _version6) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion5(DatabaseExecutor db) async {
  for (final statement in _version5) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion4(DatabaseExecutor db) async {
  for (final statement in _version4) {
    await db.execute(statement);
  }
}

Future<void> upgradeToVersion3(DatabaseExecutor db) async {
  for (final statement in _version3) {
    await db.execute(statement);
  }
}

/// The second release's schema. Kept separate so its upgrade can be tested.
Future<void> createSchemaVersion2(DatabaseExecutor db) async {
  for (final statement in _schema) {
    await db.execute(statement);
  }
}

/// The third release's schema, kept for the same reason.
Future<void> createSchemaVersion3(DatabaseExecutor db) async {
  await createSchemaVersion2(db);
  await upgradeToVersion3(db);
}

Future<void> createSchemaVersion4(DatabaseExecutor db) async {
  await createSchemaVersion3(db);
  await upgradeToVersion4(db);
}

Future<void> createSchemaVersion5(DatabaseExecutor db) async {
  await createSchemaVersion4(db);
  await upgradeToVersion5(db);
}

Future<void> createSchemaVersion6(DatabaseExecutor db) async {
  await createSchemaVersion5(db);
  await upgradeToVersion6(db);
}

Future<void> createSchemaVersion7(DatabaseExecutor db) async {
  await createSchemaVersion6(db);
  await upgradeToVersion7(db);
}

Future<void> createSchemaVersion8(DatabaseExecutor db) async {
  await createSchemaVersion7(db);
  await upgradeToVersion8(db);
}

Future<void> createSchemaVersion9(DatabaseExecutor db) async {
  await createSchemaVersion8(db);
  await upgradeToVersion9(db);
}

Future<void> createSchemaVersion10(DatabaseExecutor db) async {
  await createSchemaVersion9(db);
  await upgradeToVersion10(db);
}

Future<void> createSchemaVersion11(DatabaseExecutor db) async {
  await createSchemaVersion10(db);
  await upgradeToVersion11(db);
}

Future<void> createSchema(DatabaseExecutor db) async {
  await createSchemaVersion11(db);
  await upgradeToVersion12(db);
  await upgradeToVersion13(db);
  await upgradeToVersion14(db);
  await upgradeToVersion15(db);
  await upgradeToVersion16(db);
  await upgradeToVersion17(db);
}

const _v1Kinds = {
  'Chequing': 'chequing',
  'Savings': 'savings',
  'Cash': 'cash',
  'Investment': 'investment',
  'Other asset': 'otherAsset',
  'Credit card': 'creditCard',
  'Line of credit': 'lineOfCredit',
  'Personal loan': 'loan',
  'Mortgage': 'mortgage',
  'Other liability': 'otherLiability',
};

/// Moves the first release's data into the new schema. Old tables are renamed
/// first and dropped only after every row has been copied; the whole upgrade
/// runs in one transaction.
Future<void> migrateFromV1(DatabaseExecutor db) async {
  const old = ['households', 'accounts', 'entries', 'goals'];
  await db.execute('DROP INDEX IF EXISTS idx_entries_account_date');
  await db.execute('DROP INDEX IF EXISTS idx_entries_destination');
  for (final table in old) {
    await db.execute('ALTER TABLE $table RENAME TO v1_$table');
  }
  await createSchema(db);

  String day(Object? iso) {
    final text = iso?.toString() ?? '';
    return text.length >= 10 ? text.substring(0, 10) : '2000-01-01';
  }

  for (final row in await db.query('v1_households', limit: 1)) {
    final name = row['name']?.toString() ?? '';
    if (name.isNotEmpty && name != 'My household') {
      await db.insert('settings', {'key': 'household_name', 'value': name});
    }
  }
  final accounts = await db.query('v1_accounts');
  for (final a in accounts) {
    final liability = a['account_class'] == 'liability';
    await db.insert('accounts', {
      'id': a['id'],
      'name': a['name'],
      'kind': _v1Kinds[a['account_type']] ??
          (liability ? 'otherLiability' : 'otherAsset'),
      'opening_cents': a['opening_balance_cents'],
      'as_of': day(a['created_at']),
      'archived': a['archived'],
    });
  }
  for (final e in await db.query('v1_entries')) {
    await db.insert('entries', {
      'id': e['id'],
      'account_id': e['account_id'],
      'destination_account_id': e['destination_account_id'],
      'entry_type': e['entry_type'],
      'amount_cents': e['amount_cents'],
      'description': e['description'],
      'category': e['category'],
      'occurred_on': day(e['occurred_at']),
      'notes': e['notes'],
    });
  }
  for (final g in await db.query('v1_goals')) {
    final created = DateTime.tryParse(g['created_at']?.toString() ?? '') ??
        DateTime.now();
    final target = DateTime.utc(
        created.year, created.month + (g['months'] as int), created.day);
    await db.insert('goals', {
      'id': g['id'],
      'name': g['name'],
      'kind': 'short',
      'target_cents': g['target_cents'],
      'saved_cents': g['saved_cents'],
      'target_date': target.toIso8601String().substring(0, 10),
    });
  }
  for (final table in ['entries', 'goals', 'accounts', 'households']) {
    await db.execute('DROP TABLE v1_$table');
  }
}

/// Keeps an untouched copy of an older database before it is upgraded.
/// The schema version is stored big-endian at byte 60 of the SQLite header.
Future<void> backUpBeforeUpgrade(String databasePath) async {
  final file = File(databasePath);
  if (!await file.exists() || await file.length() < 100) return;
  final handle = await file.open();
  await handle.setPosition(60);
  final bytes = await handle.read(4);
  await handle.close();
  final version =
      (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
  if (version >= schemaVersion || version == 0) return;
  final copy = File('$databasePath.v$version-backup');
  if (!await copy.exists()) await file.copy(copy.path);
}
