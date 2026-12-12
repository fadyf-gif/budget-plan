import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:budget_plan/app.dart';
import 'package:budget_plan/data/financial_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await FinancialDatabase.instance.initialize(databasePath: ':memory:');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDownAll(() async {
    await FinancialDatabase.instance.close();
  });

  testWidgets('Budget Planner opens the overview screen', (tester) async {
    await tester.pumpWidget(const BudgetPlannerApp());
    await tester.pumpAndSettle();

    expect(find.text('Your overview'), findsOneWidget);
    expect(find.text('A clearer view of your money.'), findsOneWidget);
  });

  testWidgets('feature tabs load only when selected', (tester) async {
    await tester.pumpWidget(const BudgetPlannerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Accounts').last);
    await tester.pumpAndSettle();
    expect(find.text('All accounts'), findsOneWidget);

    await tester.tap(find.text('Transactions').last);
    await tester.pumpAndSettle();
    expect(find.text('No financial entries yet'), findsOneWidget);
  });
}
