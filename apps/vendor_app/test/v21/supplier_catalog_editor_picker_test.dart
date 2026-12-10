import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vendor_app/v21/catalog/catalog_search_sheet.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_editor.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_models.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_repository.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';

const supplierId = '123e4567-e89b-12d3-a456-426614174000';
const cementCategoryId = '123e4567-e89b-12d3-a456-426614174030';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('search picker filters and returns the selected backend value', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showModalBottomSheet<String>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const CatalogSearchSheet(
                    title: 'Select product category',
                    options: [
                      CatalogSearchOption('cement', 'Cement'),
                      CatalogSearchOption('steel', 'Steel'),
                      CatalogSearchOption('sand', 'Sand'),
                    ],
                  ),
                );
              },
              child: const Text('Open category picker'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open category picker'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('catalog-option-search')),
      'ste',
    );
    await tester.pumpAndSettle();
    expect(find.text('Steel'), findsOneWidget);
    expect(find.text('Cement'), findsNothing);
    await tester.tap(find.text('Steel'));
    await tester.pumpAndSettle();
    expect(result, 'steel');
    expect(tester.takeException(), isNull);
  });

  testWidgets('add product puts photo first and uses searchable selectors', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final api = SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'test-only',
    );
    addTearDown(api.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SupplierListingEditor(
            supplierId: supplierId,
            repository: SupplierCatalogRepository(api),
            masters: const CatalogMasters(
              [CatalogCategory(cementCategoryId, 'Cement')],
              [CatalogUnit('BAG', 'Bag'), CatalogUnit('KG', 'Kilogram')],
            ),
          ),
        ),
      ),
    );
    expect(find.text('1. Product photo'), findsOneWidget);
    expect(find.byKey(const Key('catalog-save-product')), findsOneWidget);
    expect(find.text('Select category'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('Select unit'));
    expect(find.textContaining('Select unit'), findsOneWidget);
    expect(find.byKey(const Key('catalog-save-product')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Select category'));
    await tester.tap(find.text('Select category'));
    await tester.pumpAndSettle();
    expect(find.text('Cement'), findsOneWidget);
    await tester.tap(find.text('Cement'));
    await tester.pumpAndSettle();
    expect(find.text('Cement'), findsOneWidget);

    await tester.ensureVisible(find.textContaining('Select unit'));
    await tester.tap(find.textContaining('Select unit'));
    await tester.pumpAndSettle();
    expect(find.text('Kilogram'), findsOneWidget);
    await tester.tap(find.text('Kilogram'));
    await tester.pumpAndSettle();
    expect(find.text('Kilogram'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new product save stays visible and retries an unchanged request',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String>[];
    final keys = <String?>[];
    final api = SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'fixture',
      httpClient: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path.endsWith('/listings'), isTrue);
        requests.add(request.body);
        keys.add(request.headers['Idempotency-Key']);
        if (requests.length == 1) {
          return http.Response('{"error":{"code":"UNAVAILABLE"}}', 503);
        }
        return http.Response(
            jsonEncode({
              'data': {
                'id': '123e4567-e89b-12d3-a456-426614174010',
                'productId': '123e4567-e89b-12d3-a456-426614174020',
                'supplierId': supplierId,
                'sku': 'CEMENT-50',
                'productName': 'Cement 50 kg',
                'unitCode': 'BAG',
                'packSize': '1',
                'minOrderQty': '1',
                'stepQty': '1',
                'maxOrderQty': null,
                'unitPrice': '350',
                'mrpPaise': null,
                'taxRateBps': 1800,
                'taxInclusive': true,
                'status': 'PENDING',
                'active': false,
                'version': 1,
                'priceTiers': [],
              }
            }),
            201);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push<CatalogListing>(
                    MaterialPageRoute(
                        builder: (_) => Scaffold(
                              body: SupplierListingEditor(
                                supplierId: supplierId,
                                repository: SupplierCatalogRepository(api),
                                masters: const CatalogMasters(
                                  [CatalogCategory(cementCategoryId, 'Cement')],
                                  [CatalogUnit('BAG', 'Bag')],
                                ),
                              ),
                            )),
                  ),
                  child: const Text('Open product form'),
                ),
              )),
    ));
    await tester.tap(find.text('Open product form'));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('catalog-save-product'));
    expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(800));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    final name = find.byKey(const ValueKey('catalog-field-Product name'));
    await tester.ensureVisible(name);
    await tester.enterText(name, 'Cement 50 kg');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Select category'));
    await tester.tap(find.text('Select category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cement'));
    await tester.pumpAndSettle();
    final unit = find.textContaining('Select unit');
    await tester.ensureVisible(unit);
    await tester.tap(unit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bag'));
    await tester.pumpAndSettle();
    final price = find.byKey(const ValueKey('catalog-field-Your price (₹)'));
    await tester.ensureVisible(price);
    await tester.enterText(price, '350');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(800));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(requests.length, 1);
    expect(find.text('Retry same product'), findsOneWidget);
    expect(tester.widget<TextFormField>(price).enabled, isFalse);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(requests.length, 2);
    expect(requests[1], requests[0]);
    expect(keys.first, isNotEmpty);
    expect(keys.last, keys.first);
    expect(jsonDecode(requests.first)['unitPrice'], '350');
    expect(find.text('Open product form'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
