import 'package:flutter/material.dart';

import 'app.dart';
import 'data/financial_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FinancialDatabase.instance.initialize();
  runApp(const BudgetPlannerApp());
}
