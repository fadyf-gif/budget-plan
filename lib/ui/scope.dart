import 'package:flutter/widgets.dart';

import '../data/store.dart';
import '../services/files.dart';

/// Makes the store available everywhere and rebuilds dependants on change.
class AppScope extends InheritedNotifier<Store> {
  const AppScope({
    required Store store,
    required this.files,
    required super.child,
    super.key,
  }) : super(notifier: store);

  final FileGateway files;

  static AppScope _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  static Store store(BuildContext context) => _of(context).notifier!;
  static FileGateway filesOf(BuildContext context) => _of(context).files;
}
