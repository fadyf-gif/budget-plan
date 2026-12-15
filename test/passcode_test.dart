/// The optional passcode: how it is kept, checked, locked and recovered.
library;

import 'dart:convert';

import 'package:budget_plan/services/passcode.dart';
import 'package:budget_plan/ui/lock_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

class Clock {
  DateTime now = DateTime.utc(2026, 6, 15, 9);
  DateTime call() => now;
}

Passcode make(MemorySecrets secrets, Clock clock) =>
    Passcode(secrets: secrets, clock: clock.call, iterations: 50);

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('the passcode is never stored, only a salted hash', () async {
    final secrets = MemorySecrets();
    final p = make(secrets, Clock());
    await p.enable('4821');
    final stored = secrets.values.values.join();
    expect(stored.contains('4821'), isFalse);
    final record = jsonDecode(secrets.values['passcode.v1']!) as Map;
    expect(record.keys, containsAll(['salt', 'hash']));
    expect(record.containsKey('pin'), isFalse);
    // The same passcode with another salt gives another hash.
    final other = MemorySecrets();
    await make(other, Clock()).enable('4821');
    expect((jsonDecode(other.values['passcode.v1']!) as Map)['hash'],
        isNot(record['hash']));
  });

  test('only four digits are accepted', () async {
    final p = make(MemorySecrets(), Clock());
    for (final bad in ['123', '12345', 'abcd', '12 4', '']) {
      await expectLater(p.enable(bad), throwsArgumentError);
    }
    expect(p.enabled, isFalse);
  });

  test('a saved passcode locks the app on the next start', () async {
    final secrets = MemorySecrets();
    await make(secrets, Clock()).enable('1234');
    final again = make(secrets, Clock());
    await again.load();
    expect(again.locked, isTrue);
    expect(await again.unlock('1111'), Attempt.wrong);
    expect(again.locked, isTrue);
    expect(await again.unlock('1234'), Attempt.unlocked);
    expect(again.locked, isFalse);
  });

  test('repeated mistakes are slowed down', () async {
    final clock = Clock();
    final p = make(MemorySecrets(), clock);
    await p.enable('1234');
    p.lock();
    for (var i = 0; i < 4; i++) {
      expect(await p.unlock('0000'), Attempt.wrong);
    }
    expect(await p.unlock('0000'), Attempt.wait);
    // Even the right passcode waits.
    expect(await p.unlock('1234'), Attempt.wait);
    clock.now = clock.now.add(const Duration(seconds: 31));
    expect(await p.unlock('1234'), Attempt.unlocked);
  });

  test('change and turn off need the current passcode', () async {
    final secrets = MemorySecrets();
    final p = make(secrets, Clock());
    await p.enable('1234');
    expect(await p.change('9999', '5555'), isFalse);
    expect(await p.change('1234', '555'), isFalse);
    expect(await p.change('1234', '5555'), isTrue);
    expect(await p.disable('1234'), isFalse);
    expect(await p.disable('5555'), isTrue);
    expect(p.enabled, isFalse);
    expect(secrets.values, isEmpty);
  });

  test('locks after the idle time and when the app is left', () async {
    final clock = Clock();
    final p = make(MemorySecrets(), clock);
    await p.enable('1234');
    await p.setAutoLock(minutes: 2);
    clock.now = clock.now.add(const Duration(minutes: 1));
    p.checkIdle();
    expect(p.locked, isFalse);
    p.touch();
    clock.now = clock.now.add(const Duration(minutes: 2));
    p.checkIdle();
    expect(p.locked, isTrue);

    await p.unlock('1234');
    p.appLeft();
    clock.now = clock.now.add(const Duration(seconds: 30));
    p.appReturned();
    expect(p.locked, isFalse);
    p.appLeft();
    clock.now = clock.now.add(const Duration(minutes: 3));
    p.appReturned();
    expect(p.locked, isTrue);

    await p.unlock('1234');
    await p.setAutoLock(onLeave: true);
    p.appLeft();
    expect(p.locked, isTrue);
  });

  test('forgetting the passcode: wait, then remove it, keeping data',
      () async {
    final clock = Clock();
    final p = make(MemorySecrets(), clock);
    await p.enable('1234');
    p.lock();
    expect(await p.removeAfterRecovery(), isFalse);
    await p.startRecovery();
    clock.now = clock.now.add(const Duration(hours: 23));
    expect(await p.removeAfterRecovery(), isFalse);
    expect(p.locked, isTrue);
    clock.now = clock.now.add(const Duration(hours: 2));
    expect(p.recoveryReady, isTrue);
    expect(await p.removeAfterRecovery(), isTrue);
    expect(p.enabled, isFalse);
    expect(p.locked, isFalse);
  });

  test('the right passcode cancels a recovery request', () async {
    final p = make(MemorySecrets(), Clock());
    await p.enable('1234');
    p.lock();
    await p.startRecovery();
    await p.unlock('1234');
    expect(p.recoveryReadyAt, isNull);
  });

  testWidgets('the lock screen hides the app until unlocked', (tester) async {
    useSize(tester, const Size(1280, 900));
    final store = await memoryStore();
    await seed(store);
    final secrets = MemorySecrets();
    final p = make(secrets, Clock());
    await p.enable('2468');
    p.lock();
    await pumpApp(tester, store, null, p);
    expect(find.text('Financial Planner is locked'), findsOneWidget);
    expect(find.text('Overview'), findsNothing);
    for (final d in '1111'.split('')) {
      await tapOn(tester, find.byKey(ValueKey('pin-$d')));
    }
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('Financial Planner is locked'), findsOneWidget);
    expect(find.textContaining('Wrong passcode'), findsOneWidget);
    for (final d in '2468'.split('')) {
      await tapOn(tester, find.byKey(ValueKey('pin-$d')));
    }
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text('Financial Planner is locked'), findsNothing);
    expect(find.text('Overview'), findsWidgets);
    expect(tester.takeException(), isNull);
    await store.close();
  });

  testWidgets('turn the passcode on and off in settings', (tester) async {
    useSize(tester, const Size(1280, 1100));
    final store = await memoryStore();
    await seed(store);
    final p = make(MemorySecrets(), Clock());
    await pumpApp(tester, store, null, p);
    await goTo(tester, 'Settings');
    await tapOn(tester, find.text('Turn on passcode'));
    await tester.enterText(find.byKey(const ValueKey('pin-new')), '1357');
    await tester.enterText(find.byKey(const ValueKey('pin-again')), '1358');
    await tapOn(tester, find.text('Save'));
    expect(find.text('The two entries do not match.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('pin-again')), '1357');
    await tapOn(tester, find.text('Save'));
    expect(p.enabled, isTrue);
    expect(p.locked, isFalse);
    await tapOn(tester, find.text('Turn off'));
    await tester.enterText(find.byKey(const ValueKey('pin-current')), '1357');
    await tapOn(tester, find.widgetWithText(FilledButton, 'Turn off'));
    expect(p.enabled, isFalse);
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
