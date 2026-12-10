import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_models.dart';
import 'package:vendor_app/v21/design/buildto_theme.dart';
import 'package:vendor_app/v21/inventory/supplier_inventory_models.dart';
import 'package:vendor_app/v21/inventory/supplier_inventory_repository.dart';
import 'package:vendor_app/v21/inventory/supplier_stock_action_page.dart';

const supplier = '123e4567-e89b-42d3-a456-426614174000';
const warehouse = '123e4567-e89b-42d3-a456-426614174001';
const listing = '123e4567-e89b-42d3-a456-426614174002';
const balance = '123e4567-e89b-42d3-a456-426614174003';

const product = CatalogListing(
  id: listing,
  supplierId: supplier,
  productId: listing,
  sku: 'CEMENT-50',
  productName: 'Cement 50 kg',
  unitCode: 'BAG',
  status: CatalogListingStatus.approved,
  active: true,
  version: 1,
  packSize: '1',
  minOrderQty: '1',
  stepQty: '1',
  maxOrderQty: null,
  unitPrice: '350',
  mrpPaise: null,
  taxRateBps: 1800,
  taxInclusive: true,
  tiers: [],
);
const location = SupplierWarehouse(
    id: warehouse,
    supplierId: supplier,
    code: 'YARD-1',
    name: 'Main warehouse',
    active: true);
const stock = SupplierStockBalance(
    id: balance,
    listingId: listing,
    warehouseId: warehouse,
    onHandQty: '10',
    reservedQty: '4',
    availableQty: '6',
    version: 7);

Future<void> openForm(WidgetTester tester, SupplierInventoryRepository repo,
    {double scale = 1}) async {
  tester.view.physicalSize = const Size(320, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: BuildToTheme.light(),
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Builder(
        builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<StockActionResult>(
                  context,
                  MaterialPageRoute(
                      builder: (_) => SupplierStockActionPage(
                            supplierId: supplier,
                            repository: repo,
                            warehouses: const [location],
                            listings: const [product],
                            balances: const [stock],
                            transfer: false,
                          )),
                ),
                child: const Text('Open stock'),
              ),
            )),
  ));
  await tester.tap(find.text('Open stock'));
  await tester.pumpAndSettle();
}

Future<void> selectProduct(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('stock-choose-product')));
  await tester.pumpAndSettle();
  await tester.enterText(
      find.byKey(const Key('catalog-option-search')), 'cement');
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('catalog-option-$listing')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('stock form validates, confirms and retries the exact entry',
      (tester) async {
    final bodies = <String>[];
    final keys = <String?>[];
    final api = SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'fixture',
      httpClient: MockClient((request) async {
        bodies.add(request.body);
        keys.add(request.headers['Idempotency-Key']);
        if (bodies.length == 1) {
          return http.Response('{"error":{"code":"UNAVAILABLE"}}', 503);
        }
        return http.Response(
            jsonEncode({
              'data': {
                'currentBalance': {
                  'id': balance,
                  'listingId': listing,
                  'warehouseId': warehouse,
                  'onHandQty': '12',
                  'reservedQty': '4',
                  'availableQty': '8',
                  'version': 8,
                }
              }
            }),
            201);
      }),
    );
    addTearDown(api.close);
    await openForm(tester, SupplierInventoryRepository(api));
    await selectProduct(tester);
    final quantity = find.byKey(const Key('stock-quantity'));
    final reason = find.byKey(const Key('stock-reason'));
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '0');
    await tester.ensureVisible(reason);
    await tester.enterText(reason, 'New delivery');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    final review = find.byKey(const Key('stock-action-review'));
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(bodies, isEmpty);
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '2');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Check stock change'), findsOneWidget);
    expect(bodies, isEmpty);
    await tester.tap(find.text('Save stock entry'));
    await tester.pumpAndSettle();
    expect(bodies.length, 1);
    expect(find.text('Retry same entry'), findsOneWidget);
    expect(tester.widget<TextFormField>(quantity).enabled, isFalse);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(bodies.length, 2);
    expect(bodies[1], bodies[0]);
    expect(keys[0], isNotEmpty);
    expect(keys[1], keys[0]);
    expect(jsonDecode(bodies[0])['delta'], '2');
    expect(jsonDecode(bodies[0])['expectedVersion'], 7);
    expect(find.text('Open stock'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stock form remains usable at larger text size', (tester) async {
    final api = SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'fixture',
      httpClient: MockClient((_) async {
        fail('No request is expected without confirmation.');
      }),
    );
    addTearDown(api.close);
    await openForm(tester, SupplierInventoryRepository(api), scale: 1.5);
    await selectProduct(tester);
    final reason = find.byKey(const Key('stock-reason'));
    await tester.scrollUntilVisible(reason, 150,
        scrollable: find
            .descendant(
                of: find.byType(SupplierStockActionPage),
                matching: find.byType(Scrollable))
            .first);
    await tester.pumpAndSettle();
    expect(reason.hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('stock-action-review')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
