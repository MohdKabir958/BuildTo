import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_repository.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_view.dart';
import 'package:vendor_app/v21/design/buildto_theme.dart';

const supplier = '123e4567-e89b-12d3-a456-426614174000';
const cementId = '123e4567-e89b-12d3-a456-426614174010';
const steelId = '123e4567-e89b-12d3-a456-426614174011';
const sandId = '123e4567-e89b-12d3-a456-426614174012';
const listingId = '123e4567-e89b-12d3-a456-426614174020';
const cementCat = '123e4567-e89b-12d3-a456-426614174030';
const steelCat = '123e4567-e89b-12d3-a456-426614174031';

http.Response data(Object object, {int code = 200}) =>
    http.Response(jsonEncode({'data': object}), code);

const coverId = '123e4567-e89b-12d3-a456-426614174050';

// Exact backend nested master-product shape.
Map<String, Object?> product(
        String id, String name, String catId, String catName,
        {bool on = false,
        List<String> units = const ['BAG'],
        bool hasPhoto = true}) =>
    {
      'id': id,
      'name': name,
      'code': name.toUpperCase(),
      'description': null,
      'category': {'id': catId, 'name': catName, 'slug': catName.toLowerCase()},
      'brand': null,
      'coverImageId': hasPhoto ? coverId : null,
      'coverImageUrl': hasPhoto ? '/api/v2/catalog/images/$coverId' : null,
      'hasApprovedPhoto': hasPhoto,
      'allowedUnitCodes': units,
      'myListing': on
          ? {
              'id': listingId,
              'on': true,
              'unitCode': 'BAG',
              'unitPrice': '315.2500',
              'minOrderQty': '10',
              'version': 3,
            }
          : null,
    };

class PickerServer {
  bool failToggle = false;
  bool steelOn = false;
  bool cementOn = true;
  bool steelHasPhoto = true;
  bool failCategories = false;
  bool failMaster = false;
  bool truncatedPage = false;
  String? toggleErrorCode;
  final List<Map<String, dynamic>> toggles = [];
  final List<Map<String, dynamic>> suggestions = [];
  final List<Uri> masterQueries = [];

  late final api = SupplierV21Api(
    origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
    token: () async => 'token',
    httpClient: MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/catalog/categories')) {
        if (failCategories) {
          return http.Response('{"error":{"code":"SERVER"}}', 500);
        }
        return data({
          'items': [
            {'id': cementCat, 'name': 'Cement'},
            {'id': steelCat, 'name': 'Steel'},
          ],
          'nextCursor': null,
        });
      }
      if (path.endsWith('/sourcing')) {
        suggestions.add(jsonDecode(req.body) as Map<String, dynamic>);
        return data({'id': listingId}, code: 201);
      }
      if (path.contains('/toggle')) {
        if (toggleErrorCode != null) {
          return http.Response('{"error":{"code":"$toggleErrorCode"}}', 409);
        }
        if (failToggle) {
          return http.Response('{"error":{"code":"SERVER"}}', 500);
        }
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        toggles.add(body);
        final on = body['on'] as bool;
        if (path.contains(steelId)) steelOn = on;
        if (path.contains(cementId)) cementOn = on;
        return data({
          'id': listingId,
          'productId': path.contains(steelId) ? steelId : cementId,
          'supplierId': supplier,
          'on': on,
          'unitCode': body['unitCode'],
          'unitPrice': body['unitPrice'],
          'minOrderQty': body['minOrderQty'],
          'version': 4,
        });
      }
      if (path.endsWith('/master-products')) {
        if (failMaster) {
          return http.Response('{"error":{"code":"SERVER"}}', 500);
        }
        masterQueries.add(req.url);
        final q = req.url.queryParameters;
        final cement =
            product(cementId, 'Cement 43', cementCat, 'Cement', on: cementOn);
        final steel = product(steelId, 'Steel rod', steelCat, 'Steel',
            on: steelOn, units: ['KG', 'TONNE'], hasPhoto: steelHasPhoto);
        final sand = product(sandId, 'River sand', cementCat, 'Cement',
            units: ['TONNE']);
        if (q['selectedOnly'] == 'true') {
          return data({
            'items': [if (cementOn) cement, if (steelOn) steel],
            'nextCursor': null,
          });
        }
        final search = (q['search'] ?? '').toLowerCase();
        if (search.isNotEmpty) {
          return data({
            'items': [cement, steel, sand]
                .where(
                    (x) => (x['name'] as String).toLowerCase().contains(search))
                .toList(),
            'nextCursor': null,
          });
        }
        if (q['categoryId'] == cementCat) {
          return data({
            'items': [cement, sand],
            'nextCursor': null
          });
        }
        if (q['categoryId'] == steelCat) {
          return data({
            'items': [steel],
            'nextCursor': null
          });
        }
        if (q['cursor'] != null) {
          return data({
            'items': [sand],
            'nextCursor': null
          });
        }
        if (truncatedPage) {
          return data({
            'items': [cement, steel],
            'nextCursor': null,
            'hasMore': true,
            'truncated': true,
          });
        }
        return data({
          'items': [cement, steel],
          'nextCursor': steelId
        });
      }
      return http.Response('{"error":{"code":"NOT_FOUND"}}', 404);
    }),
  );

  SupplierCatalogRepository get repo => SupplierCatalogRepository(api);
}

Future<void> pumpPicker(
  WidgetTester tester,
  PickerServer server, {
  bool canWrite = true,
  SplyzoLanguage language = SplyzoLanguage.english,
  Size size = const Size(393, 852),
  double scale = 1,
  VoidCallback? onOpenStock,
  VoidCallback? onOpenDelivery,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    SplyzoLanguageScope(
      language: language,
      child: MaterialApp(
        theme: BuildToTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: SafeArea(
            child: SupplierCatalogView(
              supplierId: supplier,
              repository: server.repo,
              canWrite: canWrite,
              onOpenStock: onOpenStock,
              onOpenDelivery: onOpenDelivery,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('My products first, stock/delivery links, no create or photo',
      (tester) async {
    final server = PickerServer();
    var stock = 0, delivery = 0;
    await pumpPicker(tester, server,
        onOpenStock: () => stock++, onOpenDelivery: () => delivery++);
    expect(find.text('My products'), findsOneWidget);
    expect(find.text('Cement 43'), findsOneWidget);
    expect(find.text('Steel rod'), findsNothing);
    expect(find.text('Selling'), findsOneWidget);
    expect(find.text('Add a product'), findsNothing);
    expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
    expect(find.byIcon(Icons.photo_library_outlined), findsNothing);
    await tester.tap(find.byKey(const Key('picker-open-stock')));
    await tester.tap(find.byKey(const Key('picker-open-delivery')));
    expect(stock, 1);
    expect(delivery, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('category-first All, toggle ON opens price sheet and saves',
      (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-categories')), findsOneWidget);
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    expect(find.text('Steel rod'), findsOneWidget);
    expect(find.text('Not selling'), findsOneWidget);

    await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-price')), findsOneWidget);
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-sheet-error')), findsOneWidget);
    expect(server.toggles, isEmpty);

    await tester.enterText(find.byKey(const Key('picker-price')), '62.50');
    await tester.enterText(find.byKey(const Key('picker-min')), '100');
    await tester.tap(find.byKey(const Key('picker-unit-TONNE')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(server.toggles.single['on'], isTrue);
    expect(server.toggles.single['unitCode'], 'TONNE');
    expect(server.toggles.single['unitPrice'], '62.50');
    expect(server.toggles.single['minOrderQty'], '100');
    expect(server.toggles.single.containsKey('expectedVersion'), isFalse);
    expect(find.text('Selling'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('toggle OFF asks first, then leaves My products', (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-switch-$cementId')));
    await tester.pumpAndSettle();
    expect(find.text('Stop selling this?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.toggles, isEmpty);
    expect(find.text('Cement 43'), findsOneWidget);

    await tester.tap(find.byKey(const Key('picker-switch-$cementId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-stop-confirm')));
    await tester.pumpAndSettle();
    expect(server.toggles.single['on'], isFalse);
    expect(server.toggles.single['expectedVersion'], 3);
    expect(find.text('Cement 43'), findsNothing);
    expect(find.byKey(const Key('picker-empty')), findsOneWidget);
  });

  testWidgets('search finds products across categories', (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('picker-search')), 'sand');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('River sand'), findsOneWidget);
    expect(find.text('Cement 43'), findsNothing);
    expect(server.masterQueries.last.queryParameters['search'], 'sand');
  });

  testWidgets('cursor pagination loads the next page', (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-all')));
    await tester.pumpAndSettle();
    expect(find.text('Cement 43'), findsOneWidget);
    expect(find.text('Steel rod'), findsOneWidget);
    expect(find.text('River sand'), findsNothing);
    await tester.tap(find.byKey(const Key('picker-load-more')));
    await tester.pumpAndSettle();
    expect(find.text('River sand'), findsOneWidget);
    expect(server.masterQueries.last.queryParameters['cursor'], steelId);
    expect(find.byKey(const Key('picker-load-more')), findsNothing);
  });

  testWidgets('failed save stays on the item with its own retry',
      (tester) async {
    final server = PickerServer()..failToggle = true;
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('picker-price')), '60');
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-retry-$steelId')), findsOneWidget);
    expect(find.text('Not selling'), findsOneWidget);

    server.failToggle = false;
    await tester.ensureVisible(find.byKey(const Key('picker-retry-$steelId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-retry-$steelId')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-retry-$steelId')), findsNothing);
    expect(find.text('Selling'), findsOneWidget);
    expect(server.toggles.single['unitPrice'], '60');
  });

  testWidgets('missing product button sends a sourcing request',
      (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-missing')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-missing-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-missing-error')), findsOneWidget);
    await tester.enterText(
        find.byKey(const Key('picker-missing-name')), 'White cement');
    await tester.enterText(
        find.byKey(const Key('picker-missing-note')), '25 kg bag');
    await tester.tap(find.byKey(const Key('picker-missing-send')));
    await tester.pumpAndSettle();
    expect(server.suggestions.single['materialName'], 'White cement');
    expect(server.suggestions.single.containsKey('categoryId'), isFalse);
    expect(find.text('Request sent. Our team will check.'), findsOneWidget);
  });

  testWidgets('Hindi picker and price sheet on a small phone', (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server,
        language: SplyzoLanguage.hindi, size: const Size(320, 800), scale: 1.3);
    expect(find.text('मेरे प्रोडक्ट'), findsOneWidget);
    expect(find.text('सभी प्रोडक्ट'), findsOneWidget);
    expect(find.text('बेच रहे हैं'), findsOneWidget);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    expect(find.text('नहीं बेच रहे'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(find.text('बेचना शुरू करें'), findsOneWidget);
    expect(find.text('इकाई चुनें'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('view-only supplier cannot toggle', (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server, canWrite: false);
    expect(find.text('You can only see products. Owner or manager can change.'),
        findsOneWidget);
    final toggle =
        tester.widget<Switch>(find.byKey(const Key('picker-switch-$cementId')));
    expect(toggle.onChanged, isNull);
  });

  testWidgets('no approved photo blocks ON with simple reason, Hindi too',
      (tester) async {
    final server = PickerServer()..steelHasPhoto = false;
    await pumpPicker(tester, server, language: SplyzoLanguage.hindi);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    expect(find.text('फोटो जल्द आएगा'), findsOneWidget);
    final toggle =
        tester.widget<Switch>(find.byKey(const Key('picker-switch-$steelId')));
    expect(toggle.onChanged, isNull);
    await tester.tap(find.byKey(const Key('picker-product-$steelId')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-price')), findsNothing);
    expect(server.toggles, isEmpty);
  });

  testWidgets('selling products come first in All products', (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-all')));
    await tester.pumpAndSettle();
    // Server order is cement(on), steel(off) already; flip: steel ON,
    // cement OFF proves the picker reorders selected first.
    server.steelOn = true;
    server.cementOn = false;
    await tester.tap(find.byKey(const Key('picker-refresh')));
    await tester.pumpAndSettle();
    final steelX =
        tester.getTopLeft(find.byKey(const Key('picker-product-$steelId'))).dx;
    final cementX =
        tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))).dx;
    expect(steelX, lessThan(cementX));
  });

  testWidgets('category load failure is shown with retry, All still works',
      (tester) async {
    final server = PickerServer()..failCategories = true;
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-categories-failed')), findsOneWidget);
    await tester.tap(find.byKey(const Key('picker-category-all')));
    await tester.pumpAndSettle();
    expect(find.text('Cement 43'), findsOneWidget);
    expect(find.byKey(const Key('picker-categories-failed')), findsOneWidget);
    server.failCategories = false;
    await tester.tap(find.byKey(const Key('picker-categories-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-categories-failed')), findsNothing);
    await tester.drag(
        find.byKey(const Key('picker-category-chips')), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-chip-$steelCat')), findsOneWidget);
  });

  testWidgets('search looks across the chosen category', (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('picker-search')), 'cement');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Cement 43'), findsOneWidget);
    expect(server.masterQueries.last.queryParameters.containsKey('categoryId'),
        isFalse);
  });

  testWidgets('version conflict refreshes and never retries stale terms',
      (tester) async {
    final server = PickerServer()..toggleErrorCode = 'LISTING_VERSION_CONFLICT';
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('picker-price')), '60');
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('This product changed'), findsWidgets);
    expect(find.byKey(const Key('picker-retry-$steelId')), findsNothing);
    expect(find.byKey(const Key('picker-retry-all')), findsNothing);
  });

  testWidgets('retry-all still saves a product filtered out of the grid',
      (tester) async {
    final server = PickerServer()..failToggle = true;
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('picker-price')), '60');
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-failed-banner')), findsOneWidget);
    // Filter steel out of the grid; the failed save must not orphan.
    await tester.enterText(find.byKey(const Key('picker-search')), 'cement');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Steel rod'), findsNothing);
    server.failToggle = false;
    await tester.tap(find.byKey(const Key('picker-retry-all')));
    await tester.pumpAndSettle();
    expect(server.toggles.single['unitPrice'], '60');
    expect(find.byKey(const Key('picker-failed-banner')), findsNothing);
  });

  testWidgets('capped page says more products exist, no silent end',
      (tester) async {
    final server = PickerServer()..truncatedPage = true;
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-more-products')), findsOneWidget);
    expect(find.byKey(const Key('picker-load-more')), findsNothing);
  });

  testWidgets('failed refresh keeps products on screen with retry',
      (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    expect(find.text('Cement 43'), findsOneWidget);
    server.failMaster = true;
    await tester.tap(find.byKey(const Key('picker-refresh')));
    await tester.pumpAndSettle();
    expect(find.text('Cement 43'), findsOneWidget);
    expect(find.byKey(const Key('picker-load-retry')), findsOneWidget);
    server.failMaster = false;
    await tester.tap(find.byKey(const Key('picker-load-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-load-retry')), findsNothing);
  });
}
