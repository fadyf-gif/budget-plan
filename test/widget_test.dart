import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:budget_plan/app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Budget Planner opens the overview screen', (tester) async {
    await tester.pumpWidget(const BudgetPlannerApp());
    await tester.pumpAndSettle();

    expect(find.text('Your overview'), findsOneWidget);
    expect(find.text('A clearer view of your money.'), findsOneWidget);
  });
}
