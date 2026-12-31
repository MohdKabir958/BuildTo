import 'dart:convert';

import 'package:customer_app/v21/customer_sourcing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'customer_fixture.dart';
import 'customer_reference_ui_test.dart' show pumpCustomer;

class SourcingFixture extends CustomerFixture {
  final writes = <http.Request>[];
  DataForTest? stored;

  @override
  Future<http.Response> handle(http.Request r) async {
    if (r.url.path == '/api/v2/system') {
      return http.Response(
          jsonEncode({
            'data': {
              'apiVersion': 'v2',
              'capabilities': ['sourcing.requests'],
            },
          }),
          200);
    }
    if (r.url.path == '/api/v2/me/product-suggestions' && r.method == 'POST') {
      writes.add(r);
      stored ??= {
        ...jsonDecode(r.body) as Map<String, dynamic>,
        'id': id(98),
        'publicNumber': 'SRC-TEST',
        'status': 'NEW',
        'originType': 'CUSTOMER',
        'originSupplierId': null,
        'originSupplierName': null,
        'customerId': id(99),
        'customerName': 'Asha',
        'historyTruncated': true,
        'history': [
          {'status': 'NEW', 'createdAt': '2026-12-07T06:00:00Z'},
        ],
      };
      if (writes.length == 1) {
        return http.Response('{"error":{"code":"TEMPORARY"}}', 503);
      }
      return http.Response(jsonEncode({'data': stored}), 200);
    }
    if (r.url.path == '/api/v2/me/product-suggestions/${id(98)}') {
      return http.Response(jsonEncode({'data': stored}), 200);
    }
    return super.handle(r);
  }
}

typedef DataForTest = Map<String, dynamic>;

void main() {
  testWidgets('suggestion retry retains request body and idempotency key',
      (tester) async {
    final fixture = SourcingFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture,
        SuggestProductPage(search: 'AAC block', categoryId: id(13)));
    final send = find.text('Send suggestion');
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(fixture.writes, hasLength(1));
    final retry = find.text('Retry same suggestion');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(fixture.writes, hasLength(2));
    expect(fixture.writes.last.body, fixture.writes.first.body);
    expect(fixture.writes.last.headers['idempotency-key'],
        fixture.writes.first.headers['idempotency-key']);
    expect(fixture.stored?['materialName'], 'AAC block');
    expect(fixture.stored?['categoryId'], id(13));
    expect(find.text('Product suggestion'), findsOneWidget);
    expect(find.text('SRC-TEST'), findsOneWidget);
    expect(find.textContaining('Requested by customer: Asha'), findsOneWidget);
    expect(find.textContaining('Older updates exist'), findsOneWidget);
  });
}
