import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:budget_plan/app.dart';
import 'package:budget_plan/data/financial_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsPath') {
        return Directory.systemTemp.path;
      }
      return null;
    });
    await FinancialDatabase.instance.initialize();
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
}
