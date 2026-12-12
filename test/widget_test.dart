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

  testWidgets('Financial Planner opens the overview screen', (tester) async {
    await tester.pumpWidget(const BudgetPlannerApp());
    await tester.pumpAndSettle();

    expect(find.text('Financial overview'), findsOneWidget);
    expect(find.text('Your household at a glance'), findsOneWidget);
  });

  testWidgets('household tab is created when selected', (tester) async {\n    await tester.pumpWidget(const BudgetPlannerApp());\n    await tester.pumpAndSettle();\n    await tester.tap(find.text('Household').last);\n    await tester.pumpAndSettle();\n    expect(find.text('Household overview'), findsOneWidget);\n    expect(find.text('Add member'), findsOneWidget);\n  });\n\n  testWidgets('settings tab is created only when selected', (tester) async {
    await tester.pumpWidget(const BudgetPlannerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();

    expect(find.text('Make it feel like yours.'), findsOneWidget);
    expect(find.text('Choose a theme'), findsOneWidget);
  });
}
