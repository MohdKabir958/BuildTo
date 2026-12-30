import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_models.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_repository.dart';

const supplier = '123e4567-e89b-12d3-a456-426614174000';
const outsider = '123e4567-e89b-12d3-a456-426614174001';
const product = '123e4567-e89b-12d3-a456-426614174010';
const listingId = '123e4567-e89b-12d3-a456-426614174020';
const category = '123e4567-e89b-12d3-a456-426614174030';

Map<String, Object?> row({
  String status = 'DRAFT',
  int version = 0,
  String owner = supplier,
}) =>
    {
      'id': listingId,
      'supplierId': owner,
      'productId': product,
      'sku': 'CEMENT-43',
      'unitCode': 'BAG',
      'status': status,
      'active': status == 'APPROVED',
      'version': version,
      'packSize': '1',
      'minOrderQty': '10',
      'stepQty': '5',
      'maxOrderQty': '100',
      'unitPrice': '315.2500',
      'mrpPaise': '39900',
      'taxRateBps': 1800,
      'taxInclusive': true,
      'priceTiers': [],
    };

const brand = '123e4567-e89b-12d3-a456-426614174040';
const cover = '123e4567-e89b-12d3-a456-426614174050';

// Exact backend supplierMasterProducts shape: nested category/brand,
// cover image + hasApprovedPhoto (never flat categoryId/brandName).
Map<String, Object?> master({bool on = false, bool hasPhoto = true}) => {
      'id': product,
      'name': 'Portland cement 43',
      'code': 'CEM-43',
      'description': null,
      'category': {'id': category, 'name': 'Cement', 'slug': 'cement'},
      'brand': {'id': brand, 'name': 'BuildCo', 'slug': 'buildco'},
      'coverImageId': hasPhoto ? cover : null,
      'coverImageUrl': hasPhoto ? '/api/v2/catalog/images/$cover' : null,
      'hasApprovedPhoto': hasPhoto,
      'allowedUnitCodes': ['BAG', 'TONNE'],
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

const toggle = MasterToggleInput(
  on: true,
  unitCode: 'BAG',
  packSize: '1',
  minOrderQty: '10',
  stepQty: '1',
  unitPrice: '315.2500',
  taxRateBps: 1800,
  taxInclusive: true,
  expectedVersion: null,
);

http.Response ok(Object object, {int code = 200}) =>
    http.Response(jsonEncode({'data': object}), code);

Map<String, Object?> paged(Object? items,
        {String? nextCursor, bool truncated = false}) =>
    {
      'items': items,
      'nextCursor': nextCursor,
      'hasMore': truncated,
      'truncated': truncated,
    };

SupplierCatalogRepository repository(http.Client client) =>
    SupplierCatalogRepository(SupplierV21Api(
        origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
        token: () async => 's05-clerk-token',
        httpClient: client));

void main() {
  test('money and quantity remain exact decimal strings', () {
    expect(
        catalogScaled('315.2500', whole: 14, scale: 4), BigInt.from(3152500));
    expect(catalogScaled('10.500', whole: 15, scale: 3), BigInt.from(10500));
    expect(catalogInr('315.2500'), '₹315.25');
    expect(catalogInr('315.2575'), '₹315.2575');
    for (final bad in ['0', '-1', '1e9', '12.12345', '01.20', '1,200']) {
      expect(() => catalogPrice(bad), throwsFormatException);
    }
    expect(() => catalogQty('1.0000'), throwsFormatException);
    expect(toggle.toJson()['unitPrice'], '315.2500');
    expect(toggle.toJson()['taxRateBps'], 1800);
  });

  test('GST percent is exactly converted to basis points for V2.1', () {
    expect(catalogTaxBasisPoints('18'), 1800);
    expect(catalogTaxBasisPoints('18.50'), 1850);
    expect(catalogTaxBasisPoints('0'), 0);
    expect(catalogPercentFromBps(1850), '18.5');
    expect(catalogPercentFromBps(1800), '18');
    for (final invalid in ['-1', '101', '18.123', '18e2', '01']) {
      expect(() => catalogTaxBasisPoints(invalid), throwsFormatException);
    }
  });

  test('tier quantities and discounts are ordered without floating-point math',
      () {
    validateCatalogTiers([
      const CatalogTier('10', '300'),
      const CatalogTier('30', '280.2500'),
    ], minOrderQty: '10', unitPrice: '315.2500');
    for (final tiers in [
      [const CatalogTier('20', '300'), const CatalogTier('15', '290')],
      [const CatalogTier('10', '300'), const CatalogTier('30', '310')],
      [const CatalogTier('5', '300')],
    ]) {
      expect(
          () => validateCatalogTiers(tiers,
              minOrderQty: '10', unitPrice: '315.2500'),
          throwsFormatException);
    }
  });

  test('master products page sends search, category, cursor and selectedOnly',
      () async {
    final service = repository(MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v2/suppliers/$supplier/master-products');
      expect(request.url.queryParameters, {
        'limit': '24',
        'search': 'cement',
        'categoryId': category,
        'cursor': product,
        'selectedOnly': 'true',
      });
      return ok({
        'items': [master(on: true)],
        'nextCursor': listingId,
      });
    }));
    final page = await service.masterProducts(
      supplier,
      search: ' cement ',
      categoryId: category,
      cursor: product,
      selectedOnly: true,
    );
    expect(page.items.single.on, isTrue);
    expect(page.items.single.categoryId, category);
    expect(page.items.single.categoryName, 'Cement');
    expect(page.items.single.brandId, brand);
    expect(page.items.single.brandName, 'BuildCo');
    expect(page.items.single.coverImageId, cover);
    expect(page.items.single.imageUrl, '/api/v2/catalog/images/$cover');
    expect(page.items.single.hasApprovedPhoto, isTrue);
    expect(page.items.single.allowedUnitCodes, ['BAG', 'TONNE']);
    expect(page.items.single.myListing!.version, 3);
    expect(page.nextCursor, listingId);
  });

  test('foreign image URLs on master products are dropped, never loaded', () {
    final parsed = MasterProduct.fromJson({
      ...master(),
      'coverImageUrl': 'https://evil.example/x.png',
    });
    expect(parsed.imageUrl, isNull);
    expect(parsed.on, isFalse);
  });

  test('nested brand null, no photo, and legacy flat rows all parse', () {
    final noBrand = MasterProduct.fromJson({
      ...master(hasPhoto: false),
      'brand': null,
    });
    expect(noBrand.brandId, isNull);
    expect(noBrand.brandName, isNull);
    expect(noBrand.hasApprovedPhoto, isFalse);
    expect(noBrand.imageUrl, isNull);
    // Mixed rollout: older flat fixture still parses, photo unknown.
    final flat = MasterProduct.fromJson({
      'id': product,
      'name': 'Portland cement 43',
      'code': 'CEM-43',
      'categoryId': category,
      'categoryName': 'Cement',
      'brandName': null,
      'imageUrl': null,
      'allowedUnitCodes': ['BAG'],
      'myListing': null,
    });
    expect(flat.categoryId, category);
    expect(flat.hasApprovedPhoto, isTrue);
    // A present-but-null nested category is a contract break.
    expect(
      () => MasterProduct.fromJson({...master(), 'category': null}),
      throwsFormatException,
    );
    expect(
      () => MasterProduct.fromJson({...master(), 'hasApprovedPhoto': 'yes'}),
      throwsFormatException,
    );
  });

  test('capped master page discloses truncation without a cursor', () {
    final page = MasterProductPage.fromJson(paged([master()], truncated: true));
    expect(page.truncated, isTrue);
    expect(page.nextCursor, isNull);
  });

  test('toggle PUT sends only selling terms, never product/photo/category',
      () async {
    final service = repository(MockClient((request) async {
      expect(request.method, 'PUT');
      expect(
        request.url.path,
        '/api/v2/suppliers/$supplier/master-products/$product/toggle',
      );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body, {
        'on': true,
        'unitCode': 'BAG',
        'packSize': '1',
        'minOrderQty': '10',
        'stepQty': '1',
        'unitPrice': '315.2500',
        'taxRateBps': 1800,
        'taxInclusive': true,
        // First ON: expectedVersion omitted, never sent as null.
      });
      expect(body.containsKey('expectedVersion'), isFalse);
      // Backend toggle returns the flat listing DTO plus `on`.
      return ok({
        'id': listingId,
        'productId': product,
        'supplierId': supplier,
        'on': true,
        'unitCode': 'BAG',
        'unitPrice': '315.2500',
        'minOrderQty': '10',
        'version': 1,
      });
    }));
    final saved = await service.toggleMasterProduct(
      supplierId: supplier,
      productId: product,
      input: toggle,
    );
    expect(saved!.on, isTrue);
    expect(saved.version, 1);
  });

  test('toggle with a version sends it; OFF with id null is accepted',
      () async {
    final bodies = <Map<String, dynamic>>[];
    final service = repository(MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      bodies.add(body);
      if (body['on'] == false) {
        // Backend OFF when nothing was ever listed.
        return ok({
          'id': null,
          'productId': product,
          'supplierId': supplier,
          'on': false,
          'version': 0,
        });
      }
      return ok({
        'id': listingId,
        'productId': product,
        'supplierId': supplier,
        'on': true,
        'unitCode': 'BAG',
        'unitPrice': '315.2500',
        'minOrderQty': '10',
        'version': 4,
      });
    }));
    final saved = await service.toggleMasterProduct(
      supplierId: supplier,
      productId: product,
      input: toggle.withExpectedVersion(3),
    );
    expect(bodies.single['expectedVersion'], 3);
    expect(saved!.version, 4);
    final off = await service.toggleMasterProduct(
      supplierId: supplier,
      productId: product,
      input: const MasterToggleInput(
        on: false,
        unitCode: 'BAG',
        packSize: '1',
        minOrderQty: '10',
        stepQty: '1',
        unitPrice: '315.2500',
        taxRateBps: 1800,
        taxInclusive: true,
        expectedVersion: null,
      ),
    );
    expect(off, isNull);
    expect(bodies.last.containsKey('expectedVersion'), isFalse);
  });

  test('shapeless or foreign toggle replies are never a fake save', () async {
    for (final reply in [
      {'ok': true},
      {'id': null, 'on': true, 'version': 0},
      {
        'id': listingId,
        'productId': listingId,
        'on': true,
        'version': 1,
      },
    ]) {
      final service = repository(MockClient((request) async => ok(reply)));
      await expectLater(
        service.toggleMasterProduct(
            supplierId: supplier, productId: product, input: toggle),
        throwsFormatException,
      );
    }
  });

  test('toggle input rejects bad price, unit and GST before any call', () {
    for (final bad in [
      const MasterToggleInput(
        on: true,
        unitCode: 'bag',
        packSize: '1',
        minOrderQty: '1',
        stepQty: '1',
        unitPrice: '10',
        taxRateBps: 0,
        taxInclusive: true,
        expectedVersion: null,
      ),
      const MasterToggleInput(
        on: true,
        unitCode: 'BAG',
        packSize: '1',
        minOrderQty: '0',
        stepQty: '1',
        unitPrice: '10',
        taxRateBps: 0,
        taxInclusive: true,
        expectedVersion: null,
      ),
      const MasterToggleInput(
        on: true,
        unitCode: 'BAG',
        packSize: '1',
        minOrderQty: '1',
        stepQty: '1',
        unitPrice: '0',
        taxRateBps: 10001,
        taxInclusive: true,
        expectedVersion: null,
      ),
    ]) {
      expect(bad.toJson, throwsFormatException);
    }
  });

  test('missing product reuses sourcing suggestion without a category',
      () async {
    final service = repository(MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v2/suppliers/$supplier/sourcing');
      expect(request.headers['Idempotency-Key'], 'supplier-picker-1');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['materialName'], 'White cement');
      expect(body['brandText'], 'Any brand, 25 kg');
      expect(body.containsKey('categoryId'), isFalse);
      return ok({'id': listingId}, code: 201);
    }));
    await service.requestMissingProduct(
      supplierId: supplier,
      name: ' White cement ',
      note: 'Any brand, 25 kg',
      idempotencyKey: 'supplier-picker-1',
    );
    await expectLater(
      service.requestMissingProduct(
          supplierId: supplier, name: 'x', idempotencyKey: 'k-12345678'),
      throwsFormatException,
    );
  });

  test('categories page through cursors for category-first browsing', () async {
    var calls = 0;
    final service = repository(MockClient((request) async {
      calls++;
      if (calls == 1) {
        return ok(paged([
          {'id': category, 'name': 'Cement'}
        ], nextCursor: category, truncated: true));
      }
      expect(request.url.queryParameters, {'cursor': category});
      return ok(paged([
        {'id': product, 'name': 'Steel'}
      ]));
    }));
    final rows = await service.categories();
    expect(rows.map((x) => x.name), ['Cement', 'Steel']);
  });

  test('foreign supplier data and unknown review states are never trusted',
      () async {
    expect(() => CatalogListing.fromJson(row(owner: outsider), supplier),
        throwsFormatException);
    expect(() => CatalogListing.fromJson(row(status: 'UNKNOWN'), supplier),
        throwsFormatException);
    final service =
        repository(MockClient((request) async => ok(paged([row(), row()]))));
    await expectLater(service.listings(supplier), throwsFormatException);
  });

  test('approved listings still load for stock and RFQ screens', () async {
    final service = repository(MockClient((request) async {
      expect(request.url.path.endsWith('/listings/approved'), isTrue);
      return ok(paged([row(status: 'APPROVED')], truncated: false));
    }));
    final approved = await service.approvedListings(supplier);
    expect(approved.single.sku, 'CEMENT-43');
    expect(approved.single.active, isTrue);
  });

  test('approvedListings stops after 20 pages of distinct cursors', () async {
    var calls = 0;
    final service = repository(MockClient((request) async {
      calls++;
      return ok(paged([row(status: 'APPROVED')],
          nextCursor:
              '123e4567-e89b-42d3-a456-4266141740${calls.toString().padLeft(2, '0')}',
          truncated: true));
    }));
    await expectLater(
        service.approvedListings(supplier), throwsFormatException);
    expect(calls, 20);
  });
}
