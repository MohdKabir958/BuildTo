import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kraveo_ui/kraveo_ui.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

void main() {
  testWidgets('support center shows Hindi topic and status, not raw codes',
      (tester) async {
    Future<Map<String, dynamic>> call(
      String method,
      String path, [
      Map<String, dynamic>? data,
    ]) async =>
        {
          'data': [
            {
              'id': 'case-1',
              'subject': 'Order issue',
              'status': 'WAITING_SUPPORT',
              'description': 'Cement bags are wet',
            },
          ],
          'nextCursor': null,
        };
    await tester.pumpWidget(
      MaterialApp(
        home: SplyzoLanguageScope(
          language: SplyzoLanguage.hindi,
          child: Scaffold(body: SupportCenter(call: call)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Raw English subject/status codes must not be displayed.
    expect(find.text('Order issue'), findsNothing);
    expect(find.textContaining('WAITING_SUPPORT'), findsNothing);
    expect(find.textContaining('WAITING'), findsNothing);
    // Hindi topic + status are shown instead.
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    expect(find.text(hi.supportTopicLabel('Order issue')), findsWidgets);
    expect(
      find.textContaining(hi.statusLabel('WAITING_SUPPORT')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('support center error is localized, never raw exception',
      (tester) async {
    Future<Map<String, dynamic>> call(
      String method,
      String path, [
      Map<String, dynamic>? data,
    ]) async =>
        throw Exception('socket exploded 500');
    await tester.pumpWidget(
      MaterialApp(
        home: SplyzoLanguageScope(
          language: SplyzoLanguage.hindi,
          child: Scaffold(body: SupportCenter(call: call)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('socket exploded'), findsNothing);
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    expect(find.text(hi.couldNotOpen), findsOneWidget);
  });
}
