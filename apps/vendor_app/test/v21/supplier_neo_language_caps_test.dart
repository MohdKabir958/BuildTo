import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'package:vendor_app/v21/auth/supplier_auth_controller.dart'
    show SupplierAuthNotice, SupplierAuthNoticeText;
import 'package:vendor_app/v21/business/supplier_business_view.dart';
import 'package:vendor_app/v21/care/supplier_care_repository.dart';
import 'package:vendor_app/v21/delivery/supplier_delivery_repository.dart';
import 'package:vendor_app/v21/finance/supplier_finance_repository.dart';
import 'package:vendor_app/v21/orders/supplier_orders_repository.dart';
import 'package:vendor_app/v21/rfq/supplier_rfq_repository.dart';
import 'package:vendor_app/v21/shipments/supplier_shipments_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/api/supplier_v21_models.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_models.dart';
import 'package:vendor_app/v21/dashboard/supplier_dashboard_repository.dart';

const supplierId = '123e4567-e89b-12d3-a456-426614174000';

String uuid(int i) =>
    '123e4567-e89b-12d3-a456-${i.toRadixString(16).padLeft(12, '0')}';

Map<String, Object?> order(int i) => {
      'id': uuid(i + 1),
      'status': 'PENDING_ACCEPTANCE',
      'totalPaise': '1000',
      'createdAt': '2026-11-05T09:00:00.000Z',
      'items': [
        {
          'id': uuid(9000 + i),
          'sku': 'SKU-$i',
          'quantity': '1',
          'unitCode': 'BAG'
        }
      ],
    };

SupplierDashboardRepository repoWithOrders(int count) =>
    SupplierDashboardRepository(
      SupplierV21Api(
        origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
        token: () async => 'token',
        httpClient: MockClient((request) async {
          final Object data = request.url.path.endsWith('/orders')
              ? [for (var i = 0; i < count; i++) order(i)]
              : <Object?>[];
          return http.Response(
            jsonEncode({'data': data, 'requestId': 'r'}),
            200,
          );
        }),
      ),
    );

void main() {
  test('supplierPageItems bare-array boundaries 99/100/101, missing meta', () {
    List<Map<String, String>> rows(int n) => [
          for (var i = 0; i < n; i++) {'id': 'row-$i'}
        ];
    expect(supplierPageItems(rows(99)).truncated, isFalse);
    expect(supplierPageItems(rows(100)).truncated, isTrue);
    expect(supplierPageItems(rows(101)).truncated, isTrue);
    expect(
      () => supplierPageItems({
        'items': [
          {'id': 'a'}
        ],
      }),
      throwsFormatException,
    );
  });

  test('dashboard bare-array orders: 99 exact, 100 bounded, 101 rejected',
      () async {
    final exact = await repoWithOrders(99)
        .load(supplierId: supplierId, role: SupplierV21Role.owner);
    expect(exact.awaitingAcceptance.value, 99);
    expect(exact.awaitingAcceptance.bounded, isFalse);
    expect(exact.awaitingAcceptance.label, '99');

    final bounded = await repoWithOrders(100)
        .load(supplierId: supplierId, role: SupplierV21Role.owner);
    expect(bounded.awaitingAcceptance.value, 100);
    expect(bounded.awaitingAcceptance.bounded, isTrue);
    expect(bounded.awaitingAcceptance.label, '100+');

    await expectLater(
      repoWithOrders(101)
          .load(supplierId: supplierId, role: SupplierV21Role.owner),
      throwsFormatException,
    );
  });

  testWidgets('Hindi sign-out confirm dialog, auth notice and error text',
      (tester) async {
    final api = SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'token',
      httpClient: MockClient((_) async => http.Response(
          jsonEncode({
            'data': {'items': <Object>[], 'nextCursor': null}
          }),
          200)),
    );
    await tester.pumpWidget(
      SplyzoLanguageScope(
        language: SplyzoLanguage.hindi,
        child: MaterialApp(
          home: Scaffold(
            body: SupplierBusinessView(
              supplierId: supplierId,
              role: SupplierV21Role.owner,
              delivery: SupplierDeliveryRepository(api),
              rfqs: SupplierRfqRepository(api),
              orders: SupplierOrdersRepository(api),
              care: SupplierCareRepository(api),
              finance: SupplierFinanceRepository(api),
              shipments: SupplierShipmentsRepository(api),
              onSignOut: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Auth notice kind + error getter render Hindi, not English.
    const hindi = SplyzoStrings(SplyzoLanguage.hindi);
    expect(
      SupplierAuthNotice.accessIsHiddenHereNativeSignOut.localized(hindi),
      contains('एक्सेस छिपा'),
    );
    expect(
        hindi.couldNotVerifyLiveShipmentsStaleData, contains('लाइव शिपमेंट'));
    final signOut = find.text('लॉग आउट करें');
    expect(signOut, findsWidgets);
    await tester.ensureVisible(signOut.last);
    await tester.tap(signOut.last);
    await tester.pumpAndSettle();
    expect(find.text('लॉग आउट करें?'), findsOneWidget);
    expect(find.text('बिना सेव फॉर्म बंद हो जाएंगे।'), findsOneWidget);
    expect(find.text('लॉगिन रहें'), findsOneWidget);
    expect(find.text('Sign out?'), findsNothing);
    expect(find.text('Stay signed in'), findsNothing);
  });
}
