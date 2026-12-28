import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/api/supplier_v21_models.dart';
import 'package:vendor_app/v21/business/supplier_business_view.dart';
import 'package:vendor_app/v21/care/supplier_care_repository.dart';
import 'package:vendor_app/v21/delivery/supplier_delivery_repository.dart';
import 'package:vendor_app/v21/finance/supplier_finance_repository.dart';
import 'package:vendor_app/v21/orders/supplier_orders_repository.dart';
import 'package:vendor_app/v21/rfq/supplier_rfq_repository.dart';
import 'package:vendor_app/v21/shipments/supplier_shipments_repository.dart';
import 'package:vendor_app/v21/design/buildto_theme.dart';

const supplier = '123e4567-e89b-42d3-a456-426614174000';
const second = '123e4567-e89b-42d3-a456-426614174001';

/// Batch 8 cursor-page envelope for list endpoints.
Map<String, Object?> paged(Object? items,
        {String? nextCursor, bool truncated = false}) =>
    {
      'items': items,
      'nextCursor': nextCursor,
      'hasMore': truncated,
      'truncated': truncated,
    };

Object fixture(String path) {
  if (path.endsWith('/finance/statement')) {
    return <String, Object?>{
      'settlements': <Object>[],
      'codCommissionReceivables': <Object>[],
      'settlementsNextCursor': null,
      'settlementsTruncated': false,
      'codCommissionReceivablesNextCursor': null,
      'codCommissionReceivablesTruncated': false,
      'hasMore': false,
      'truncated': false,
      'bankingReconciled': false,
      'payoutExecutionEnabled': false,
    };
  }
  if (path.endsWith('/finance/payouts')) {
    return paged([
      {
        'id': '123e4567-e89b-42d3-a456-426614174002',
        'supplierId': path.split('/')[4],
        'settlementId': '123e4567-e89b-42d3-a456-426614174003',
        'currency': 'INR',
        'amountPaise': '12550',
        'status': 'SUCCEEDED',
        'payoutStatusMeaning': 'RAZORPAYX_PROCESSED',
        'payoutExecutionByBuildtoApi': false,
        'bankEvidenceType': 'PROVIDER_ONLY',
        'maskedBankAccount': '****1234',
        'createdAt': '2026-11-04T10:00:00Z',
        'completedAt': '2026-11-04T11:00:00Z',
      },
    ]);
  }
  return paged(<Object>[]);
}

SupplierV21Api api(List<String> requests) => SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'verified-test-session',
      httpClient: MockClient((request) async {
        requests.add(request.url.path);
        expect(
            request.headers['Authorization'], 'Bearer verified-test-session');
        return http.Response(
            jsonEncode({'data': fixture(request.url.path)}), 200);
      }),
    );

SupplierBusinessView workspace(SupplierV21Api client, SupplierV21Role role,
        {String supplierId = supplier}) =>
    SupplierBusinessView(
      supplierId: supplierId,
      role: role,
      delivery: SupplierDeliveryRepository(client),
      rfqs: SupplierRfqRepository(client),
      orders: SupplierOrdersRepository(client),
      care: SupplierCareRepository(client),
      finance: SupplierFinanceRepository(client),
      shipments: SupplierShipmentsRepository(client),
    );

void main() {
  testWidgets('viewer has no finance navigation or finance API calls',
      (tester) async {
    final calls = <String>[];
    final client = api(calls);
    addTearDown(client.close);
    await tester.pumpWidget(MaterialApp(
        theme: BuildToTheme.light(),
        home: Scaffold(body: workspace(client, SupplierV21Role.viewer))));
    await tester.pumpAndSettle();
    expect(find.text('Payment and bills'), findsNothing);
    expect(calls.where((p) => p.contains('/finance/')), isEmpty);
    expect(calls.where((p) => p.endsWith('/invoices')), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finance role sees honest provider-only evidence across devices',
      (tester) async {
    final calls = <String>[];
    final client = api(calls);
    addTearDown(client.close);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final size in [
      const Size(320, 800),
      const Size(360, 800),
      const Size(393, 852),
      const Size(412, 915),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
          theme: BuildToTheme.light(),
          home: Scaffold(body: workspace(client, SupplierV21Role.finance))));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Payment and bills'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Payment and bills'));
      await tester.pumpAndSettle();
      expect(find.text('Payment and bills'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.text(
              'A transfer marked processed may not have reached your bank yet.'),
          100,
          scrollable: find.descendant(
              of: find.byKey(const Key('supplier-finance-loaded')),
              matching: find.byType(Scrollable)));
      expect(
          find.text(
              'A transfer marked processed may not have reached your bank yet.'),
          findsOneWidget);
      final scrollable = find.descendant(
          of: find.byKey(const Key('supplier-finance-loaded')),
          matching: find.byType(Scrollable));
      final heading = find.text('Bank transfer status');
      await tester.scrollUntilVisible(heading, 150, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(heading.hitTestable(), findsOneWidget);
      final amount = find.text('₹125.50');
      await tester.scrollUntilVisible(amount, 150, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(amount.hitTestable(), findsOneWidget);
      final status = find.text('Provider status: SUCCEEDED');
      await tester.scrollUntilVisible(status, 100, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(status.hitTestable(), findsOneWidget);
      expect(find.text('Evidence: RAZORPAYX PROCESSED'), findsOneWidget);
      expect(find.text('Destination: ****1234'), findsOneWidget);
      final caution = find.text('Provider status is not a bank statement.');
      await tester.scrollUntilVisible(caution, 100, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(caution.hitTestable(), findsOneWidget);
      expect(find.text('No bank transfer requests recorded.'), findsNothing);
      expect(tester.takeException(), isNull, reason: 'overflow at $size');
      await tester.pumpWidget(const SizedBox.shrink());
    }
    expect(calls.where((p) => p.endsWith('/finance/statement')), hasLength(4));
    expect(calls.where((p) => p.endsWith('/finance/payouts')), hasLength(4));
  });

  testWidgets('switching suppliers reloads finance from new supplier ID',
      (tester) async {
    final calls = <String>[];
    final client = api(calls);
    addTearDown(client.close);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: workspace(client, SupplierV21Role.finance))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payment and bills'));
    await tester.pumpAndSettle();
    expect(
        calls.any((p) => p.contains('/suppliers/$supplier/finance/')), isTrue);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: workspace(client, SupplierV21Role.finance,
                supplierId: second))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payment and bills'));
    await tester.pumpAndSettle();
    expect(calls.any((p) => p.contains('/suppliers/$second/finance/')), isTrue);
    expect(tester.takeException(), isNull);
  });
}
