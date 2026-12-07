import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:customer_app/v21/customer_return_terms.dart';

void main() {
  testWidgets('unknown and saved return terms are distinct', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: ReturnTerms(policy: {}, saved: true))));
    expect(
        find.text(
            'Return terms were not recorded for this item. Contact support for help.'),
        findsOneWidget);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: ReturnTerms(policy: {
      'title': 'Reviewed policy',
      'returnsAllowed': true,
      'exchangeAllowed': false,
      'windowDays': 7,
      'conditions': 'Unused materials',
    }, saved: true))));
    expect(find.text('Return terms at purchase'), findsOneWidget);
    expect(find.text('Window: 7 days'), findsOneWidget);
    expect(find.text('Conditions: Unused materials'), findsOneWidget);
    expect(find.text('Standard exchange not offered'), findsOneWidget);
  });
}
