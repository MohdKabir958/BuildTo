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
const cementChildCat = '123e4567-e89b-12d3-a456-426614174032';
const kgListingId = '123e4567-e89b-12d3-a456-426614174021';

http.Response data(Object object, {int code = 200}) =>
    http.Response(jsonEncode({'data': object}), code);

const coverId = '123e4567-e89b-12d3-a456-426614174050';

// Exact backend nested master-product shape.
Map<String, Object?> product(
        String id, String name, String catId, String catName,
        {bool on = false,
        List<String> units = const ['BAG'],
        bool hasPhoto = true,
        bool gstVerified = true,
        bool legacy = false,
        int version = 3,
        String listingUnit = 'BAG',
        String packSize = '1',
        String stepQty = '1',
        String stockStatus = 'SUFFICIENT',
        String? adminLock,
        bool visible = true,
        List<Map<String, Object?>> extraListings = const []}) =>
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
      if (!legacy) 'productActive': true,
      if (!legacy) 'gstVerified': gstVerified,
      if (!legacy) 'defaultTaxRateBps': gstVerified ? 1800 : 0,
      'allowedUnitCodes': units,
      'myListing': (on || adminLock != null || extraListings.isNotEmpty)
          ? {
              'id': listingId,
              'on': on,
              'unitCode': listingUnit,
              'packSize': packSize,
              'stepQty': stepQty,
              'unitPrice': '315.2500',
              'minOrderQty': '10',
              'taxRateBps': gstVerified ? 1800 : 0,
              'taxInclusive': true,
              if (!legacy) 'stockStatus': stockStatus,
              if (!legacy) 'gstVerified': gstVerified,
              if (!legacy) 'defaultTaxRateBps': gstVerified ? 1800 : 0,
              if (!legacy) 'adminLockStatus': adminLock,
              if (!legacy)
                'readiness': {
                  'customerVisibleNow': on &&
                      visible &&
                      stockStatus == 'SUFFICIENT' &&
                      adminLock != 'SUSPENDED' &&
                      adminLock != 'ARCHIVED',
                  'blockers': on &&
                          visible &&
                          stockStatus == 'SUFFICIENT' &&
                          adminLock != 'SUSPENDED' &&
                          adminLock != 'ARCHIVED'
                      ? <String>[]
                      : ['NO_SERVICE_AREA'],
                  'stockStatus': stockStatus,
                  'gstVerified': gstVerified,
                  'defaultTaxRateBps': gstVerified ? 1800 : 0,
                },
              'version': version,
            }
          : null,
      if (!legacy)
        'myListings': [
          if (on || adminLock != null || extraListings.isNotEmpty)
            {
              'id': listingId,
              'on': on,
              'unitCode': listingUnit,
              'packSize': packSize,
              'stepQty': stepQty,
              'unitPrice': '315.2500',
              'minOrderQty': '10',
              'taxRateBps': gstVerified ? 1800 : 0,
              'taxInclusive': true,
              'stockStatus': stockStatus,
              'gstVerified': gstVerified,
              'defaultTaxRateBps': gstVerified ? 1800 : 0,
              'adminLockStatus': adminLock,
              'readiness': {
                'customerVisibleNow': on &&
                    visible &&
                    stockStatus == 'SUFFICIENT' &&
                    adminLock != 'SUSPENDED' &&
                    adminLock != 'ARCHIVED',
                'blockers': on &&
                        visible &&
                        stockStatus == 'SUFFICIENT' &&
                        adminLock != 'SUSPENDED' &&
                        adminLock != 'ARCHIVED'
                    ? <String>[]
                    : ['NO_SERVICE_AREA'],
                'stockStatus': stockStatus,
                'gstVerified': gstVerified,
                'defaultTaxRateBps': gstVerified ? 1800 : 0,
              },
              'version': version,
            },
          ...extraListings,
        ],
    };

class PickerServer {
  bool failToggle = false;
  bool steelOn = false;
  bool cementOn = true;
  bool steelHasPhoto = true;
  bool failCategories = false;
  bool failMaster = false;
  bool truncatedPage = false;
  bool gstVerified = true;
  bool legacy = false;
  bool readinessVisible = true;
  bool conflictOnce = false;
  int cementVersion = 3;
  List<String> cementUnits = const ['BAG'];
  String cementPack = '1';
  String cementStep = '1';
  String cementStock = 'SUFFICIENT';
  String? cementLock;
  bool cementKgRow = false;
  bool cementKgOn = false;
  bool childCategory = false;
  // Page-level probe artefacts only: shop itself is ready.
  List<String> readinessBlockers = const ['LISTING_OFF', 'STOCK_UNVERIFIED'];
  String? toggleErrorCode;
  final List<Map<String, dynamic>> toggles = [];
  final List<Map<String, dynamic>> toggleAttempts = [];
  final List<Map<String, dynamic>> suggestions = [];
  final List<Uri> masterQueries = [];

  Map<String, Object?> page(Map<String, Object?> body) => {
        ...body,
        if (!legacy)
          'supplierReadiness': {
            'customerVisibleNow': false,
            'blockers': readinessBlockers,
            'serviceAreaCount': 1,
            'deliveryRateCount': 1,
            'storeStatus': 'OPEN',
            'gstVerified': gstVerified,
            'defaultTaxRateBps': gstVerified ? 1800 : 0,
          },
      };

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
            if (childCategory)
              {
                'id': cementChildCat,
                'name': 'White cement',
                'parentId': cementCat,
              },
          ],
          'nextCursor': null,
        });
      }
      if (path.endsWith('/sourcing')) {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        suggestions.add(body);
        return data({
          'id': listingId,
          'materialName': body['materialName'],
          'status': 'NEW',
          'originType': 'SUPPLIER',
          'originSupplierId': supplier,
          'originSupplierName': 'Cement House',
          'customerId': null,
          'customerName': null,
        }, code: 201);
      }
      if (path.contains('/toggle')) {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        toggleAttempts.add(body);
        if (conflictOnce) {
          conflictOnce = false;
          // Someone else saved first: fresh version is now 7.
          cementVersion = 7;
          return http.Response(
              '{"error":{"code":"LISTING_VERSION_CONFLICT"}}', 409);
        }
        if (toggleErrorCode != null) {
          return http.Response('{"error":{"code":"$toggleErrorCode"}}', 409);
        }
        if (failToggle) {
          return http.Response('{"error":{"code":"SERVER"}}', 500);
        }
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
          'packSize': body['packSize'],
          'stepQty': body['stepQty'],
          'unitPrice': body['unitPrice'],
          'minOrderQty': body['minOrderQty'],
          'taxRateBps': body['taxRateBps'],
          'version': 4,
          'myListing': {
            'id': listingId,
            'on': on,
            'unitCode': body['unitCode'],
            'packSize': body['packSize'],
            'stepQty': body['stepQty'],
            'unitPrice': body['unitPrice'],
            'minOrderQty': body['minOrderQty'],
            'taxRateBps': body['taxRateBps'],
            'stockStatus': readinessVisible ? 'SUFFICIENT' : 'UNVERIFIED',
            'gstVerified': gstVerified,
            'defaultTaxRateBps': gstVerified ? 1800 : 0,
            'adminLockStatus': null,
            'taxInclusive': true,
            'version': 4,
          },
          'myListings': [
            {
              'id': listingId,
              'on': on,
              'unitCode': body['unitCode'],
              'packSize': body['packSize'],
              'stepQty': body['stepQty'],
              'unitPrice': body['unitPrice'],
              'minOrderQty': body['minOrderQty'],
              'taxRateBps': body['taxRateBps'],
              'taxInclusive': true,
              'stockStatus': readinessVisible ? 'SUFFICIENT' : 'UNVERIFIED',
              'gstVerified': gstVerified,
              'defaultTaxRateBps': gstVerified ? 1800 : 0,
              'adminLockStatus': null,
              'readiness': {
                'customerVisibleNow': on && readinessVisible,
                'blockers':
                    on && readinessVisible ? <String>[] : ['STOCK_UNVERIFIED'],
                'stockStatus': readinessVisible ? 'SUFFICIENT' : 'UNVERIFIED',
                'gstVerified': gstVerified,
                'defaultTaxRateBps': gstVerified ? 1800 : 0,
              },
              'version': 4,
            },
          ],
          'readiness': {
            'customerVisibleNow': on && readinessVisible,
            'blockers':
                on && readinessVisible ? <String>[] : ['STOCK_UNVERIFIED'],
            'stockStatus': readinessVisible ? 'SUFFICIENT' : 'UNVERIFIED',
            'gstVerified': gstVerified,
            'defaultTaxRateBps': gstVerified ? 1800 : 0,
          },
        });
      }
      if (path.endsWith('/master-products')) {
        if (failMaster) {
          return http.Response('{"error":{"code":"SERVER"}}', 500);
        }
        masterQueries.add(req.url);
        final q = req.url.queryParameters;
        final cement = product(cementId, 'Cement 43', cementCat, 'Cement',
            on: cementOn,
            units: cementUnits,
            gstVerified: gstVerified,
            legacy: legacy,
            version: cementVersion,
            packSize: cementPack,
            stepQty: cementStep,
            stockStatus: cementStock,
            adminLock: cementLock,
            visible: readinessVisible &&
                !readinessBlockers
                    .any((b) => b != 'LISTING_OFF' && b != 'STOCK_UNVERIFIED'),
            extraListings: cementKgRow || cementKgOn
                ? [
                    {
                      'id': kgListingId,
                      'on': cementKgOn,
                      'unitCode': 'KG',
                      'packSize': '2',
                      'stepQty': '2',
                      'unitPrice': '8.5000',
                      'minOrderQty': '50',
                      'taxRateBps': 1800,
                      'taxInclusive': false,
                      'stockStatus': cementKgOn ? 'SUFFICIENT' : 'UNVERIFIED',
                      'gstVerified': gstVerified,
                      'defaultTaxRateBps': 1800,
                      'adminLockStatus': cementLock,
                      'readiness': {
                        'customerVisibleNow': cementKgOn,
                        'blockers': cementKgOn ? <String>[] : ['LISTING_OFF'],
                        'stockStatus': cementKgOn ? 'SUFFICIENT' : 'UNVERIFIED',
                        'gstVerified': gstVerified,
                        'defaultTaxRateBps': 1800,
                      },
                      'version': 5,
                    },
                  ]
                : const []);
        final steel = product(steelId, 'Steel rod', steelCat, 'Steel',
            on: steelOn,
            units: ['KG', 'TONNE'],
            hasPhoto: steelHasPhoto,
            gstVerified: gstVerified,
            legacy: legacy,
            listingUnit: 'KG');
        final sand = product(sandId, 'River sand', cementCat, 'Cement',
            units: ['TONNE'], gstVerified: gstVerified, legacy: legacy);
        if (q['selectedOnly'] == 'true') {
          final search = (q['search'] ?? '').toLowerCase();
          return data(page({
            'items': [if (cementOn || cementKgOn) cement, if (steelOn) steel]
                .where((x) =>
                    search.isEmpty ||
                    (x['name'] as String).toLowerCase().contains(search))
                .toList(),
            'nextCursor': null,
          }));
        }
        final search = (q['search'] ?? '').toLowerCase();
        if (search.isNotEmpty) {
          return data(page({
            'items': [cement, steel, sand]
                .where(
                    (x) => (x['name'] as String).toLowerCase().contains(search))
                .toList(),
            'nextCursor': null,
          }));
        }
        if (q['categoryId'] == cementCat) {
          return data(page({
            'items': [cement, sand],
            'nextCursor': null
          }));
        }
        if (q['categoryId'] == cementChildCat) {
          return data(page({
            'items': [sand],
            'nextCursor': null
          }));
        }
        if (q['categoryId'] == steelCat) {
          return data(page({
            'items': [steel],
            'nextCursor': null
          }));
        }
        if (q['cursor'] != null) {
          return data(page({
            'items': [sand],
            'nextCursor': null
          }));
        }
        if (truncatedPage) {
          return data(page({
            'items': [cement, steel],
            'nextCursor': null,
            'hasMore': true,
            'truncated': true,
          }));
        }
        return data(page({
          'items': [cement, steel],
          'nextCursor': steelId
        }));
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
  test('every readiness blocker code is localized, unknown included', () {
    for (final language in SplyzoLanguage.values) {
      final strings = SplyzoStrings(language);
      for (final code in [
        'LISTING_NOT_APPROVED',
        'POLICY_UNVERIFIED',
        'COD_DISABLED',
        'OUT_OF_STOCK',
        'STOCK_UNVERIFIED',
        'NO_SERVICE_AREA',
        'NO_DELIVERY_RATE',
        'STORE_CLOSED',
        'HOURS_UNVERIFIED',
        'GST_UNVERIFIED',
        'NO_APPROVED_PHOTO',
        'UNIT_NOT_ALLOWED',
        'ADMIN_LOCKED',
        'LISTING_PENDING_REVIEW',
        'LISTING_REJECTED_LOCKED',
        'SUPPLIER_NOT_APPROVED',
        'PRODUCT_INACTIVE',
        'INVALID_PRICE',
        'LISTING_OFF',
        'SOME_FUTURE_CODE',
      ]) {
        final message = readinessBlockerMessage(strings, [code]);
        expect(message, isNotNull, reason: '$language $code');
        expect(message, isNotEmpty, reason: '$language $code');
        expect(message, isNot(contains(code)), reason: '$language $code');
      }
      expect(readinessBlockerMessage(strings, const []), isNull);
    }
  });

  testWidgets('My products first, no duplicate stock/delivery, no create',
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
    // Stock/Delivery live in bottom navigation; duplicating them in
    // the picker header squeezed the product grid (Neo S1).
    expect(find.byKey(const Key('picker-open-stock')), findsNothing);
    expect(find.byKey(const Key('picker-open-delivery')), findsNothing);
    expect(stock, 0);
    expect(delivery, 0);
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
    // KG terms never carry into TONNE: price blanks, minimum resets.
    final tonnePrice =
        tester.widget<TextField>(find.byKey(const Key('picker-price')));
    expect(tonnePrice.controller!.text, isEmpty);
    await tester.enterText(find.byKey(const Key('picker-price')), '62500');
    await tester.enterText(find.byKey(const Key('picker-min')), '1');
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(server.toggles.single['on'], isTrue);
    expect(server.toggles.single['unitCode'], 'TONNE');
    expect(server.toggles.single['unitPrice'], '62500');
    expect(server.toggles.single['minOrderQty'], '1');
    expect(server.toggles.single.containsKey('expectedListingId'), isFalse);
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
    expect(server.toggles.single['expectedListingId'], listingId);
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
    expect(server.suggestions.single['notes'], '25 kg bag');
    expect(server.suggestions.single.containsKey('brandText'), isFalse);
    expect(server.suggestions.single.containsKey('categoryId'), isFalse);
    expect(find.text('Request sent. Our team will check.'), findsOneWidget);
  });

  testWidgets('refresh and missing are labelled buttons, small large-text',
      (tester) async {
    final handle = tester.ensureSemantics();
    final server = PickerServer();
    await pumpPicker(tester, server,
        language: SplyzoLanguage.hinglish,
        size: const Size(320, 800),
        scale: 2);
    // Visible words on the button itself, never icon-only with the
    // meaning hidden in a tooltip, and the same words are the
    // button's semantics label.
    for (final (key, label) in [
      ('picker-refresh', 'Phir dekhein'),
      ('picker-missing', 'Product nahi mila? Humein batayein'),
    ]) {
      final button = find.byKey(Key(key));
      expect(button, findsOneWidget);
      expect(tester.widget(button), isA<OutlinedButton>());
      expect(find.descendant(of: button, matching: find.text(label)),
          findsOneWidget);
      expect(find.bySemanticsLabel(label), findsOneWidget);
      // Reachable in the scrolling chrome, fully inside its
      // viewport (45% of 800) once scrolled to, never clipped
      // sideways or squeezed below a 48px tap target.
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      final rect = tester.getRect(button);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(360));
      expect(rect.height, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
    handle.dispose();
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

  testWidgets('version conflict keeps terms with a refetch retry, no dead end',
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
    // Entered terms survive with a Retry (card + banner), not a
    // dismiss-only dead end.
    expect(find.byKey(const Key('picker-retry-$steelId')), findsOneWidget);
    expect(find.byKey(const Key('picker-retry-all')), findsOneWidget);
    // Retry refetches the fresh product first, then resends the kept
    // price; the server still conflicts, so Retry stays available.
    final queriesBefore = server.masterQueries.length;
    await tester.ensureVisible(find.byKey(const Key('picker-retry-$steelId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-retry-$steelId')));
    await tester.pumpAndSettle();
    expect(server.masterQueries.length, greaterThan(queriesBefore));
    expect(server.masterQueries.last.queryParameters['search'], 'Steel rod');
    expect(server.toggleAttempts.length, 2);
    expect(server.toggleAttempts.last['unitPrice'], '60');
    expect(find.byKey(const Key('picker-retry-$steelId')), findsOneWidget);
  });

  testWidgets('conflict retry resends kept terms with the fresh version',
      (tester) async {
    final server = PickerServer()..conflictOnce = true;
    await pumpPicker(tester, server);
    expect(find.text('Selling'), findsOneWidget);
    await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))) +
            const Offset(30, 30));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-price')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('picker-price')), '300');
    await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(server.toggleAttempts.single['expectedVersion'], 3);
    expect(server.toggleAttempts.single['expectedListingId'], listingId);
    expect(find.byKey(const Key('picker-retry-$cementId')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('picker-retry-$cementId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-retry-$cementId')));
    await tester.pumpAndSettle();
    // Fresh version 7 from the refetch, same entered price.
    expect(server.toggleAttempts.length, 2);
    expect(server.toggleAttempts.last['expectedVersion'], 7);
    expect(server.toggleAttempts.last['expectedListingId'], listingId);
    expect(server.toggleAttempts.last['unitPrice'], '300');
    expect(find.byKey(const Key('picker-failed-banner')), findsNothing);
    expect(find.text('Selling'), findsOneWidget);
  });

  testWidgets('switching unit blanks source price, claims source id+version',
      (tester) async {
    final server = PickerServer()
      ..cementUnits = const ['BAG', 'KG']
      ..cementPack = '5'
      ..cementStep = '5';
    await pumpPicker(tester, server);
    await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))) +
            const Offset(30, 30));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-unit-KG')), findsOneWidget);
    await tester.tap(find.byKey(const Key('picker-unit-KG')));
    await tester.pumpAndSettle();
    // No KG row: the BAG price/minimum must not carry into KG.
    final kgPrice =
        tester.widget<TextField>(find.byKey(const Key('picker-price')));
    expect(kgPrice.controller!.text, isEmpty);
    final kgMin = tester.widget<TextField>(find.byKey(const Key('picker-min')));
    expect(kgMin.controller!.text, '1');
    await tester.enterText(find.byKey(const Key('picker-price')), '8.50');
    await tester.enterText(find.byKey(const Key('picker-min')), '50');
    await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    final body = server.toggles.single;
    expect(body['unitCode'], 'KG');
    expect(body['unitPrice'], '8.50');
    // BAG row is version 3 with pack/step 5. Pack/step restart for KG,
    // but the source row id+version is the CAS claim backend checks;
    // omitting it made switch-back a blind 409 retry could never pass.
    expect(body['expectedVersion'], 3);
    expect(body['expectedListingId'], listingId);
    expect(body['packSize'], '1');
    expect(body['stepQty'], '1');
  });

  testWidgets('unverified GST: no 18 default, explicit rate required',
      (tester) async {
    final server = PickerServer()..gstVerified = false;
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    final gstField =
        tester.widget<TextField>(find.byKey(const Key('picker-gst')));
    expect(gstField.controller!.text, isEmpty);
    expect(find.textContaining('GST is not verified'), findsWidgets);
    await tester.enterText(find.byKey(const Key('picker-price')), '60');
    await tester.enterText(find.byKey(const Key('picker-gst')), '18');
    await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    // Blocked in the sheet, nothing sent to the backend.
    expect(find.byKey(const Key('picker-sheet-error')), findsOneWidget);
    expect(server.toggleAttempts, isEmpty);
    await tester.enterText(find.byKey(const Key('picker-gst')), '0');
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(server.toggles.single['taxRateBps'], 0);
  });

  testWidgets('verified GST prefills the backend default with its reason',
      (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    final gstField =
        tester.widget<TextField>(find.byKey(const Key('picker-gst')));
    expect(gstField.controller!.text, '18');
    expect(find.textContaining('GST is verified'), findsOneWidget);
  });

  testWidgets('ON but readiness-blocked is not called Selling', (tester) async {
    final server = PickerServer()
      ..readinessBlockers = const [
        'LISTING_OFF',
        'STOCK_UNVERIFIED',
        'NO_SERVICE_AREA',
      ];
    await pumpPicker(tester, server);
    expect(find.text('ON, not visible yet'), findsOneWidget);
    expect(find.text('Selling'), findsNothing);
    expect(
        find.byKey(const Key('picker-not-visible-$cementId')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ON with out-of-stock listing is not called Selling, Hindi',
      (tester) async {
    final server = PickerServer()..cementStock = 'OUT_OF_STOCK';
    await pumpPicker(tester, server,
        language: SplyzoLanguage.hindi, size: const Size(320, 800), scale: 1.3);
    expect(find.text('ON है, अभी नहीं दिख रहा'), findsOneWidget);
    expect(find.text('बेच रहे हैं'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('legacy page without readiness says Turned ON, not Selling',
      (tester) async {
    final server = PickerServer()..legacy = true;
    await pumpPicker(tester, server);
    expect(find.text('Turned ON'), findsOneWidget);
    expect(find.text('Selling'), findsNothing);
  });

  testWidgets('admin-suspended ON product shows lock, not Selling',
      (tester) async {
    final server = PickerServer()..cementLock = 'SUSPENDED';
    await pumpPicker(tester, server);
    expect(
        find.byKey(const Key('picker-admin-lock-$cementId')), findsOneWidget);
    expect(find.textContaining('Admin stopped this product'), findsOneWidget);
    expect(find.text('ON, not visible yet'), findsOneWidget);
    expect(find.text('Selling'), findsNothing);
    // OFF stays possible; the sheet opens but saving is blocked.
    final toggle =
        tester.widget<Switch>(find.byKey(const Key('picker-switch-$cementId')));
    expect(toggle.onChanged, isNotNull);
    await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))) +
            const Offset(30, 30));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-sheet-admin-lock')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(server.toggleAttempts, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin-rejected OFF product cannot turn ON, reason shown',
      (tester) async {
    final server = PickerServer()
      ..cementOn = false
      ..cementLock = 'REJECTED';
    await pumpPicker(tester, server);
    // My products is empty (cement OFF), so the picker opens All
    // products directly (new-supplier flow, Neo S2).
    expect(
        find.byKey(const Key('picker-admin-lock-$cementId')), findsOneWidget);
    expect(find.textContaining('Admin did not approve'), findsOneWidget);
    expect(find.text('Not selling'), findsWidgets);
    final toggle =
        tester.widget<Switch>(find.byKey(const Key('picker-switch-$cementId')));
    expect(toggle.onChanged, isNull);
    await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))) +
            const Offset(30, 30));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-price')), findsNothing);
    expect(server.toggleAttempts, isEmpty);
  });

  testWidgets('rejected sibling: same-unit reprice ok, unit switch blocked',
      (tester) async {
    final server = PickerServer()
      ..cementLock = 'REJECTED'
      ..cementUnits = const ['BAG', 'KG'];
    await pumpPicker(tester, server);
    // Approved ON row keeps selling; no card alarm for the sibling.
    expect(find.text('Selling'), findsOneWidget);
    expect(find.byKey(const Key('picker-admin-lock-$cementId')), findsNothing);
    await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))) +
            const Offset(30, 30));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-sheet-admin-lock')), findsOneWidget);
    final kgChip =
        tester.widget<ChoiceChip>(find.byKey(const Key('picker-unit-KG')));
    expect(kgChip.onSelected, isNull);
    await tester.enterText(find.byKey(const Key('picker-price')), '300');
    await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    expect(server.toggles.single['unitCode'], 'BAG');
    expect(server.toggles.single['expectedVersion'], 3);
    expect(server.toggles.single['expectedListingId'], listingId);
  });

  testWidgets('saved ON with blocked readiness says customers cannot see it',
      (tester) async {
    final server = PickerServer()..readinessVisible = false;
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('picker-price')), '60');
    await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    // Specific blocker reason (stock), not a generic warning: the
    // supplier is told what to fix and where.
    expect(find.textContaining('Stock is not ready'), findsWidgets);
    expect(find.text('ON, not visible yet'), findsOneWidget);
    expect(find.text('Selling'), findsNothing);
  });

  testWidgets('refresh resets paging: same cursor loads more, no duplicates',
      (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-load-more')));
    await tester.pumpAndSettle();
    expect(find.text('River sand'), findsOneWidget);
    expect(find.byKey(const Key('picker-load-more')), findsNothing);
    // Refresh returns the same first page and the same nextCursor;
    // that is a new paging sequence, not a repeated-cursor loop.
    await tester.tap(find.byKey(const Key('picker-refresh')));
    await tester.pumpAndSettle();
    expect(find.text('River sand'), findsNothing);
    expect(find.byKey(const Key('picker-load-more')), findsOneWidget);
    expect(find.byKey(const Key('picker-more-products')), findsNothing);
    await tester.tap(find.byKey(const Key('picker-load-more')));
    await tester.pumpAndSettle();
    expect(find.text('Cement 43'), findsOneWidget);
    expect(find.text('Steel rod'), findsOneWidget);
    expect(find.text('River sand'), findsOneWidget);
    expect(find.byKey(const Key('picker-load-more')), findsNothing);
    expect(tester.takeException(), isNull);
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
  testWidgets('unit switch prefills target row terms and claims its id',
      (tester) async {
    final server = PickerServer()
      ..cementUnits = const ['BAG', 'KG']
      ..cementKgRow = true;
    await pumpPicker(tester, server);
    await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))) +
            const Offset(30, 30));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-unit-KG')));
    await tester.pumpAndSettle();
    // KG row terms (8.5000 / min 50), never the BAG 315.2500 / 10.
    final price =
        tester.widget<TextField>(find.byKey(const Key('picker-price')));
    expect(price.controller!.text, '8.5000');
    final min = tester.widget<TextField>(find.byKey(const Key('picker-min')));
    expect(min.controller!.text, '50');
    // Switching back restores the BAG row terms exactly.
    await tester.tap(find.byKey(const Key('picker-unit-BAG')));
    await tester.pumpAndSettle();
    expect(price.controller!.text, '315.2500');
    expect(min.controller!.text, '10');
    await tester.tap(find.byKey(const Key('picker-unit-KG')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-sheet-save')));
    await tester.pumpAndSettle();
    final body = server.toggles.single;
    expect(body['unitCode'], 'KG');
    expect(body['unitPrice'], '8.5000');
    // Exact target row CAS: KG id + version 5, its pack/step 2.
    expect(body['expectedListingId'], kgListingId);
    expect(body['expectedVersion'], 5);
    expect(body['packSize'], '2');
    expect(body['stepQty'], '2');
    expect(body['taxInclusive'], isFalse);
  });

  testWidgets('category grid shows roots; parent covers subtree, child narrows',
      (tester) async {
    final server = PickerServer()..childCategory = true;
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    // Child type is not a second top-level tile beside its parent.
    expect(find.byKey(const Key('picker-category-$cementCat')), findsOneWidget);
    expect(
        find.byKey(const Key('picker-category-$cementChildCat')), findsNothing);
    await tester.tap(find.byKey(const Key('picker-category-$cementCat')));
    await tester.pumpAndSettle();
    expect(server.masterQueries.last.queryParameters['categoryId'], cementCat);
    // Child chip appears inside the parent subtree and narrows to it.
    await tester.drag(
        find.byKey(const Key('picker-category-chips')), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('picker-chip-$cementChildCat')), findsOneWidget);
    await tester.tap(find.byKey(const Key('picker-chip-$cementChildCat')));
    await tester.pumpAndSettle();
    expect(server.masterQueries.last.queryParameters['categoryId'],
        cementChildCat);
    expect(find.text('River sand'), findsOneWidget);
  });

  testWidgets('ON sibling wins over OFF preferred row: state and price',
      (tester) async {
    final server = PickerServer()
      ..cementOn = false
      ..cementKgOn = true
      ..cementUnits = const ['BAG', 'KG'];
    await pumpPicker(tester, server);
    // Preferred BAG row is OFF at 315.25; ON KG row must win.
    expect(find.text('Selling'), findsOneWidget);
    expect(find.text('Not selling'), findsNothing);
    expect(find.textContaining('₹8.50 / KG'), findsOneWidget);
    expect(find.textContaining('315'), findsNothing);
    final toggle =
        tester.widget<Switch>(find.byKey(const Key('picker-switch-$cementId')));
    expect(toggle.value, isTrue);
    // Sheet opens on the ON unit with its price, not the OFF sibling.
    await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))) +
            const Offset(30, 30));
    await tester.pumpAndSettle();
    final price =
        tester.widget<TextField>(find.byKey(const Key('picker-price')));
    expect(price.controller!.text, '8.5000');
    expect(tester.takeException(), isNull);
  });

  testWidgets('My search miss offers See all with same keyword, and clear',
      (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.enterText(find.byKey(const Key('picker-search')), 'steel');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-empty')), findsOneWidget);
    expect(find.byKey(const Key('picker-empty-clear-search')), findsOneWidget);
    await tester.tap(find.text('See all products'));
    await tester.pumpAndSettle();
    expect(find.text('Steel rod'), findsOneWidget);
    final search =
        tester.widget<TextField>(find.byKey(const Key('picker-search')));
    expect(search.controller!.text, 'steel');
    expect(server.masterQueries.last.queryParameters['search'], 'steel');
    expect(server.masterQueries.last.queryParameters['selectedOnly'],
        isNot('true'));
  });

  testWidgets('banner dismiss hides banner only, card retry still saves',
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
    await tester.tap(find.byKey(const Key('picker-failed-dismiss')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-failed-banner')), findsNothing);
    // Retry was not thrown away with the banner.
    expect(find.byKey(const Key('picker-retry-$steelId')), findsOneWidget);
    server.failToggle = false;
    await tester.ensureVisible(find.byKey(const Key('picker-retry-$steelId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-retry-$steelId')));
    await tester.pumpAndSettle();
    expect(find.text('Selling'), findsOneWidget);
    expect(server.toggles.single['unitPrice'], '60');
  });

  testWidgets('chosen category chip toggles back to All, All is no reload',
      (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    await tester.tap(find.byKey(const Key('picker-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
    await tester.pumpAndSettle();
    expect(server.masterQueries.last.queryParameters['categoryId'], steelCat);
    await tester.tap(find.byKey(const Key('picker-chip-$steelCat')));
    await tester.pumpAndSettle();
    expect(server.masterQueries.last.queryParameters.containsKey('categoryId'),
        isFalse);
    expect(find.text('Cement 43'), findsOneWidget);
    final queries = server.masterQueries.length;
    await tester.tap(find.byKey(const Key('picker-chip-all')));
    await tester.pumpAndSettle();
    expect(server.masterQueries.length, queries);
  });

  testWidgets('sheet draft survives dismiss and Stock/Delivery links',
      (tester) async {
    final server = PickerServer();
    var stock = 0, delivery = 0;
    await pumpPicker(tester, server,
        onOpenStock: () => stock++, onOpenDelivery: () => delivery++);
    Future<void> openSheet() async {
      await tester.tapAt(
          tester.getTopLeft(find.byKey(const Key('picker-product-$cementId'))) +
              const Offset(30, 30));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picker-price')), findsOneWidget);
    }

    String priceText() => tester
        .widget<TextField>(find.byKey(const Key('picker-price')))
        .controller!
        .text;

    await openSheet();
    await tester.enterText(find.byKey(const Key('picker-price')), '999');
    await tester.ensureVisible(find.byKey(const Key('picker-open-stock')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-open-stock')));
    await tester.pumpAndSettle();
    expect(stock, 1);
    expect(find.byKey(const Key('picker-price')), findsNothing);

    await openSheet();
    expect(priceText(), '999');
    // Dismiss by tapping the barrier; draft must still survive.
    await tester.tapAt(const Offset(200, 30));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('picker-price')), findsNothing);

    await openSheet();
    expect(priceText(), '999');
    await tester.ensureVisible(find.byKey(const Key('picker-open-delivery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-open-delivery')));
    await tester.pumpAndSettle();
    expect(delivery, 1);

    await openSheet();
    expect(priceText(), '999');
    expect(tester.takeException(), isNull);
  });

  testWidgets('no duplicate title, labelled refresh/missing below tabs',
      (tester) async {
    final server = PickerServer();
    await pumpPicker(tester, server);
    expect(find.text('Your products'), findsNothing);
    expect(
        find.descendant(
            of: find.byKey(const Key('picker-refresh')),
            matching: find.text('Refresh')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const Key('picker-missing')),
            matching: find.text('Product not found? Tell us')),
        findsOneWidget);
    // Tabs first, so they stay reachable at large text; the
    // labelled actions wrap below them.
    final missingDy =
        tester.getTopLeft(find.byKey(const Key('picker-missing'))).dy;
    final tabDy = tester.getTopLeft(find.byKey(const Key('picker-tab-my'))).dy;
    expect(missingDy, greaterThan(tabDy));
    expect(find.byKey(const Key('picker-grid')), findsOneWidget);
  });

  for (final language in [SplyzoLanguage.hindi, SplyzoLanguage.hinglish]) {
    for (final scale in [1.3, 2.0]) {
      testWidgets('320px $language scale $scale failed card no overflow',
          (tester) async {
        final server = PickerServer()..failToggle = true;
        await pumpPicker(tester, server,
            language: language, size: const Size(320, 800), scale: scale);
        await tester.tap(find.byKey(const Key('picker-tab-all')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('picker-category-$steelCat')));
        await tester.pumpAndSettle();
        await tester
            .ensureVisible(find.byKey(const Key('picker-switch-$steelId')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('picker-switch-$steelId')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('picker-price')), '60');
        await tester.ensureVisible(find.byKey(const Key('picker-sheet-save')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('picker-sheet-save')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('picker-failed-banner')), findsOneWidget);
        expect(find.byKey(const Key('picker-retry-$steelId')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
