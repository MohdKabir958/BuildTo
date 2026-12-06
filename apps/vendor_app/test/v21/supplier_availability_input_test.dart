import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vendor_app/v21/delivery/supplier_availability_view.dart';
import 'package:vendor_app/v21/delivery/supplier_delivery_repository.dart';

void main() {
  test('split operating windows preserve exact minutes', () {
    expect(parseOpeningWindows('09:00-12:00,13:00-18:00'), [
      [540, 720],
      [780, 1080]
    ]);
    expect(parseOpeningWindows(''), isEmpty);
    expect(parseOpeningWindows('00:00-24:00'), [
      [0, 1440]
    ]);
    expect(() => parseOpeningWindows('09:00-12:00,11:00-18:00'),
        throwsFormatException);
    expect(() => parseOpeningWindows('25:00-26:00'), throwsFormatException);
  });
  test('closures validate actual dates', () {
    expect(parseHolidayClosures('2027-01-01'), {'2027-01-01': <List<int>>[]});
    expect(() => parseHolidayClosures('2027-02-30'), throwsFormatException);
  });

  testWidgets('failed history does not look empty or permit submission',
      (tester) async {
    final repository = _AvailabilityRepository()..failHistory = true;
    await _showView(tester, repository);
    expect(
        find.text('Could not verify availability revisions.'), findsOneWidget);
    expect(find.text('No revisions recorded.'), findsNothing);
    expect(tester.widget<FilledButton>(_submit).onPressed, isNull);

    repository.failHistory = false;
    await tester.tap(find.text('Refresh review history'));
    await tester.pumpAndSettle();
    expect(find.text('No revisions recorded.'), findsOneWidget);
    expect(tester.widget<FilledButton>(_submit).onPressed, isNotNull);
  });

  testWidgets('older backend is read-only without safe retry support',
      (tester) async {
    final repository = _AvailabilityRepository()..supportsRetry = false;
    await _showView(tester, repository);
    expect(find.text('No revisions recorded.'), findsOneWidget);
    expect(
        find.text(
            'This server does not support safe revision submission. History is read-only.'),
        findsOneWidget);
    expect(tester.widget<FilledButton>(_submit).onPressed, isNull);
    expect(repository.keys, isEmpty);
  });

  testWidgets('uncertain submission retries the original key and body',
      (tester) async {
    final repository = _AvailabilityRepository()..timeoutNext = true;
    await _showView(tester, repository);
    await tester.enterText(find.byType(TextField).first, '09:00-18:00');
    await tester.tap(_submit);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Submit'));
    await tester.pumpAndSettle();

    expect(repository.keys, hasLength(1));
    expect(tester.widget<FilledButton>(_submit).onPressed, isNull);
    expect(tester.widget<TextField>(find.byType(TextField).first).enabled,
        isFalse);
    await tester.tap(find.text('Retry same revision'));
    await tester.pumpAndSettle();

    expect(repository.keys, [repository.keys.first, repository.keys.first]);
    expect(repository.bodies[1], repository.bodies[0]);
    expect(find.text('Revision submitted for approval.'), findsOneWidget);
    expect(find.text('Retry same revision'), findsNothing);
  });
}

final _submit =
    find.widgetWithText(FilledButton, 'Submit availability revision');

Future<void> _showView(
    WidgetTester tester, _AvailabilityRepository repository) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(900, 1500);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SupplierAvailabilityView(
              repository: repository,
              supplierId: 'supplier',
              coverage: const []))));
  await tester.pumpAndSettle();
}

class _AvailabilityRepository implements SupplierDeliveryRepository {
  bool failHistory = false, supportsRetry = true, timeoutNext = false;
  final keys = <String>[];
  final bodies = <Map<String, Object?>>[];

  @override
  Future<bool> supportsAvailabilityRetry() async => supportsRetry;

  @override
  Future<Map<String, dynamic>> availability(
      String supplierId, String kind, int page) async {
    if (failHistory) throw StateError('Network unavailable');
    return {'items': <Map<String, dynamic>>[], 'nextPage': null};
  }

  @override
  Future<void> submitAvailability(String supplierId, String kind,
      Map<String, Object?> body, String key) async {
    keys.add(key);
    bodies.add(Map<String, Object?>.of(body));
    if (timeoutNext) {
      timeoutNext = false;
      throw TimeoutException('Response lost');
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
