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

  testWidgets('thread title is localized, unknown topic never raw',
      (tester) async {
    Future<Map<String, dynamic>> call(
      String method,
      String path, [
      Map<String, dynamic>? data,
    ]) async {
      if (path.contains('/v1/support-cases/case-9')) {
        return {
          'data': {
            'id': 'case-9',
            'subject': 'Brand new server topic',
            'status': 'OPEN',
            'description': 'Help please',
            'notes': <dynamic>[],
            'nextNotesCursor': null,
          },
        };
      }
      return {
        'data': [
          {
            'id': 'case-9',
            'subject': 'Brand new server topic',
            'status': 'OPEN',
            'description': 'Help please',
          },
        ],
        'nextCursor': null,
      };
    }

    await tester.pumpWidget(
      SplyzoLanguageScope(
        language: SplyzoLanguage.hindi,
        child: MaterialApp(home: Scaffold(body: SupportCenter(call: call))),
      ),
    );
    await tester.pumpAndSettle();
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    expect(find.text('Brand new server topic'), findsNothing);
    expect(find.text(hi.supportTopicLabel('Brand new server topic')),
        findsOneWidget);
    await tester.ensureVisible(find.byType(ListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    // Thread app-bar title uses the same localized generic label.
    expect(find.text('Brand new server topic'), findsNothing);
    expect(find.text(hi.supportTopicLabel('Brand new server topic')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('repeated cursor stops paging, rows deduped, error shown',
      (tester) async {
    var calls = 0;
    Future<Map<String, dynamic>> call(
      String method,
      String path, [
      Map<String, dynamic>? data,
    ]) async {
      calls++;
      return {
        'data': [
          {
            'id': 'case-1',
            'subject': 'Order issue',
            'status': 'OPEN',
            'description': 'Wet cement',
          },
        ],
        'nextCursor': 'same-cursor',
      };
    }

    await tester.pumpWidget(
      MaterialApp(
        home: SplyzoLanguageScope(
          language: SplyzoLanguage.english,
          child: Scaffold(body: SupportCenter(call: call)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    const en = SplyzoStrings(SplyzoLanguage.english);
    await tester.tap(find.text(en.loadOlderRequests));
    await tester.pumpAndSettle();
    expect(calls, 2);
    // Duplicate page did not duplicate the row; paging stopped.
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text(en.loadOlderRequests), findsNothing);
    expect(find.text(en.couldNotOpen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
