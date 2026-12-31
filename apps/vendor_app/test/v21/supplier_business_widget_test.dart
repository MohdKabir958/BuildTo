import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/api/supplier_v21_models.dart';
import 'package:vendor_app/v21/business/supplier_business_view.dart';
import 'package:vendor_app/v21/delivery/supplier_delivery_repository.dart';
import 'package:vendor_app/v21/rfq/supplier_rfq_repository.dart';
import 'package:vendor_app/v21/orders/supplier_orders_repository.dart';
import 'package:vendor_app/v21/care/supplier_care_repository.dart';
import 'package:vendor_app/v21/finance/supplier_finance_repository.dart';
import 'package:vendor_app/v21/shipments/supplier_shipments_repository.dart';

const supplier = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  testWidgets('viewer cannot call restricted RFQs when switching business tabs',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final paths = <String>[];
    final api = SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'verified-clerk-token',
      httpClient: MockClient((request) async {
        paths.add(request.url.path);
        return http.Response(
            jsonEncode({
              'data': {
                'items': <Object>[],
                'nextCursor': null,
                'hasMore': false,
                'truncated': false,
              }
            }),
            200);
      }),
    );
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: SupplierBusinessView(
        supplierId: supplier,
        role: SupplierV21Role.viewer,
        delivery: SupplierDeliveryRepository(api),
        rfqs: SupplierRfqRepository(api),
        orders: SupplierOrdersRepository(api),
        care: SupplierCareRepository(api),
        finance: SupplierFinanceRepository(api),
        shipments: SupplierShipmentsRepository(api),
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('supplier-more-menu')), findsOneWidget);
    expect(find.text('Delivery coverage'), findsNothing);
    expect(paths, isEmpty);
    await tester.tap(find.text('Delivery areas'));
    await tester.pumpAndSettle();
    expect(find.text('Delivery coverage'), findsOneWidget);
    expect(find.text('Price requests'), findsNothing);
    await tester.tap(find.byKey(const Key('supplier-more-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Price requests'));
    await tester.pumpAndSettle();
    expect(find.text('RFQ access restricted'), findsOneWidget);
    expect(paths.where((p) => p.endsWith('/rfqs')), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
