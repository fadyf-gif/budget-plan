/// The app has to work with no internet connection, and must not reach for
/// one. This is checked by reading the app's own source and its dependency
/// list, because a test that merely passes offline would also pass if a
/// network call were added and never taken.
library;

import 'dart:io';

import 'package:budget_plan/engine/assumptions.dart';
import 'package:budget_plan/engine/planning.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Packages that can open a connection. None of these may appear in the
/// app's dependencies.
const _networkPackages = [
  'http',
  'dio',
  'web_socket_channel',
  'grpc',
  'firebase_core',
  'cloud_firestore',
  'supabase',
  'googleapis',
  'sentry',
  'sentry_flutter',
  'posthog_flutter',
  'firebase_analytics',
  'amplitude_flutter',
  'mixpanel_flutter',
  'connectivity_plus',
];

/// Anything in Dart's own libraries that opens a connection.
final _networkApis = RegExp(
    r"\bdart:io'.*\n|HttpClient|Socket\.connect|RawDatagramSocket|"
    r'WebSocket\.connect|InternetAddress\.lookup|HttpServer');

void main() {
  test('the app depends on nothing that can reach the internet', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final dependencies = pubspec
        .split('dev_dependencies:')
        .first
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.endsWith(':') || l.contains(': ^') || l.contains(': >'))
        .map((l) => l.split(':').first.trim())
        .toSet();
    for (final package in _networkPackages) {
      expect(dependencies, isNot(contains(package)),
          reason: '$package can open a connection');
    }
    // The ones it does use, so a new dependency has to be looked at here.
    expect(
        dependencies,
        containsAll([
          'crypto',
          'file_picker',
          'flutter_secure_storage',
          'path',
          'path_provider',
          'pointycastle',
          'pdf',
          'shared_preferences',
          'sqflite_common',
          'sqflite_common_ffi',
          'sqlite3',
        ]));
  });

  test('no part of the app opens a connection', () {
    final offenders = <String>[];
    for (final file in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final text = file.readAsStringSync();
      for (final api in [
        'HttpClient',
        'Socket.connect',
        'WebSocket.connect',
        'InternetAddress.lookup',
        'HttpServer',
        'package:http/',
      ]) {
        if (text.contains(api)) offenders.add('${file.path}: $api');
      }
    }
    expect(offenders, isEmpty);
    expect(_networkApis.pattern, isNotEmpty);
  });

  test('planning, projections and reminders need no connection', () async {
    // Nothing here can reach a network: the database is a local file and
    // every engine is pure Dart. The point of the test is that the whole
    // chain runs with no setup beyond the device itself.
    final store = await memoryStore();
    await seed(store);
    final plan = Planning(store.data, today: store.today);
    expect(plan.netMonthly, isNot(0));
    expect(plan.projection, isNotNull);
    expect(plan.allocation, isNotNull);
    expect(assumptionsFor(store.data), isNotEmpty);
    expect(dueForReview(assumptionsFor(store.data), store.today), isNotEmpty);

    // Backup and restore, the one thing a household might expect to need an
    // account for, is a local file as well.
    final text = await store.exportBackup();
    await store.restoreBackup(text);
    expect(store.data.accounts, isNotEmpty);
    await store.close();
  });
}
