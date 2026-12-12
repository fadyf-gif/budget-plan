# Budget Planner

A cross-platform household financial management application built with Flutter for Windows and Android.

## Product decisions

- One household, multiple financial accounts.
- CAD as the initial household currency.
- Manual income, expense and transfer entry.
- Assets and liabilities tracked separately.
- Household net worth calculated from account balances.
- Three selectable themes and light/dark/system appearance.
- Financial goals with a monthly savings calculator.

## Implemented

- Responsive Flutter navigation for phone and desktop layouts.
- Sage, Midnight and Sand theme palettes.
- Local SQLite database initialized on first launch.
- Household record seeded automatically.
- Account creation for chequing, savings, cash, investments, credit cards, lines of credit, loans and mortgage.
- Opening balances stored as integer cents.
- Account balances derived from opening balances and financial entries.
- Asset, liability and estimated net-worth totals.
- Manual income and expense entry against a selected account.
- Transfers between accounts stored as a single transfer entry, not income or expense.
- Transaction history and deletion.
- Account archiving is blocked when the account has financial history.

## Important accounting rules

- All monetary values are stored as integer cents to avoid floating-point currency errors.
- Asset balances increase with income and incoming transfers; they decrease with expenses and outgoing transfers.
- Liability balances represent amounts owed. Purchases increase liabilities; payments transferred to a liability account reduce them.
- Transfers between accounts are excluded from income and expense totals.
- A credit-card payment must not be counted as a second expense.
- Net worth equals assets minus liabilities.

## Not implemented yet

- Persistent financial goals and budgets.
- Dashboard charts driven by real data.
- Recurring transactions, scheduled bills and reminders.
- Editing existing accounts and transactions.
- Household member profiles and shared-device access controls.
- Backup, restore, export and data encryption.
- Cloud synchronization or bank connections.
- Native Android/Windows release artifacts.

Do not treat this project as production-ready financial software yet. It is an early implementation and needs automated accounting tests, platform builds, backup controls and further validation before relying on it for financial records.

## Development

Install Flutter and configure the Android and Windows toolchains:

- https://docs.flutter.dev/get-started/install
- https://docs.flutter.dev/platform-integration/windows/building
- https://docs.flutter.dev/platform-integration/android/setup

Generate platform runner folders and fetch dependencies:

\`\`\`bash
flutter create --platforms=android,windows .
flutter pub get
\`\`\`

Run on Windows:

\`\`\`bash
flutter run -d windows
\`\`\`

Build Android:

\`\`\`bash
flutter build apk --release
\`\`\`

Build Windows:

\`\`\`bash
flutter build windows --release
\`\`\`

## Architecture

- \`lib/main.dart\`: app startup and database initialization.
- \`lib/app.dart\`: application root, theme and navigation.
- \`lib/app_theme.dart\`: theme palettes.
- \`lib/data/financial_database.dart\`: SQLite schema, account and entry operations, and balance calculations.
- \`lib/screens/\`: feature screens.
- \`assets/branding/\`: application identity assets.
- \`.github/workflows/flutter-ci.yml\`: automated dependency, analysis and widget-test checks.
