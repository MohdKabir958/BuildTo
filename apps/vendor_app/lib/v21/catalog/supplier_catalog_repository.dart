import '../api/supplier_v21_api.dart';
import 'supplier_catalog_models.dart';

/// One ON/OFF change for a master product. The supplier sets only selling
/// terms (price, unit, minimum, GST); the product itself, its photo and
/// its category are fixed by the master list and never sent from here.
class MasterToggleInput {
  const MasterToggleInput({
    required this.on,
    required this.unitCode,
    required this.packSize,
    required this.minOrderQty,
    required this.stepQty,
    required this.unitPrice,
    required this.taxRateBps,
    required this.taxInclusive,
    required this.expectedVersion,
  });
  final bool on;
  final String unitCode, packSize, minOrderQty, stepQty, unitPrice;
  final int taxRateBps;
  final bool taxInclusive;
  final int? expectedVersion;

  void validate() {
    if (unitCode.length > 20 ||
        !RegExp(r'^[A-Z0-9][A-Z0-9._-]*$').hasMatch(unitCode)) {
      throw const FormatException('Select a valid product unit');
    }
    catalogQty(packSize);
    catalogQty(minOrderQty);
    catalogQty(stepQty);
    catalogPrice(unitPrice);
    if (taxRateBps < 0 || taxRateBps > 10000) {
      throw const FormatException('GST tax rate outside 0-10000 bps');
    }
    if (expectedVersion != null && expectedVersion! < 0) {
      throw const FormatException('Invalid listing version');
    }
  }

  Map<String, Object?> toJson() {
    validate();
    return {
      'on': on,
      'unitCode': unitCode,
      'packSize': packSize,
      'minOrderQty': minOrderQty,
      'stepQty': stepQty,
      'unitPrice': unitPrice,
      'taxRateBps': taxRateBps,
      'taxInclusive': taxInclusive,
      'expectedVersion': expectedVersion,
    };
  }
}

class SupplierCatalogRepository {
  const SupplierCatalogRepository(this.client);
  final SupplierV21Api client;

  String _listings(String supplierId) =>
      '/api/v2/suppliers/${catalogId(supplierId)}/listings';
  String _master(String supplierId) =>
      '/api/v2/suppliers/${catalogId(supplierId)}/master-products';

  /// Ready master products for the picker, cursor-paged. [selectedOnly]
  /// is the supplier's own ON products ("My products").
  Future<MasterProductPage> masterProducts(
    String supplierId, {
    String search = '',
    String? categoryId,
    String? cursor,
    int limit = 24,
    bool selectedOnly = false,
  }) async {
    final query = <String, String>{'limit': '$limit'};
    final keyword = search.trim();
    if (keyword.isNotEmpty) {
      if (keyword.length > 80 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(keyword)) {
        throw const FormatException('Enter a search of up to 80 characters.');
      }
      query['search'] = keyword;
    }
    if (categoryId != null) query['categoryId'] = catalogId(categoryId);
    if (cursor != null) query['cursor'] = catalogId(cursor);
    if (selectedOnly) query['selectedOnly'] = 'true';
    final response = await client.get(_master(supplierId), query: query);
    return MasterProductPage.fromJson(response.data);
  }

  /// Turn one master product ON/OFF (or change its selling terms).
  /// Returns the server's listing when it sends one back.
  Future<MasterListing?> toggleMasterProduct({
    required String supplierId,
    required String productId,
    required MasterToggleInput input,
  }) async {
    final result = await client.request(
      'PUT',
      '${_master(supplierId)}/${catalogId(productId)}/toggle',
      body: input.toJson(),
    );
    final data = result.data;
    if (data is Map<String, dynamic>) {
      final listing = data['myListing'];
      if (listing != null) return MasterListing.fromJson(listing);
      if (data.containsKey('on') && data.containsKey('version')) {
        return MasterListing.fromJson(data);
      }
    }
    return null;
  }

  /// Category tiles for category-first browsing. Browsing only: the
  /// supplier never chooses a category for a product.
  Future<List<CatalogCategory>> categories() => supplierAllPages(
        (cursor) async => (await client.get(
          '/api/v2/catalog/categories',
          query: cursor == null ? null : {'cursor': cursor},
        ))
            .data,
        (data) => catalogPageList(
          data,
          CatalogCategory.fromJson,
          (CatalogCategory category) => category.id,
        ),
        maxItems: 1000,
      );

  /// Missing product: reuse the existing sourcing suggestion flow. The
  /// supplier only names what is missing; the team decides and adds it.
  /// No category is sent (supplier does not choose one).
  Future<void> requestMissingProduct({
    required String supplierId,
    required String name,
    String? note,
    required String idempotencyKey,
  }) async {
    final material = name.trim();
    if (material.length < 2 || material.length > 240) {
      throw const FormatException('Enter a material name.');
    }
    final detail = note?.trim();
    await client.request(
      'POST',
      '/api/v2/suppliers/${catalogId(supplierId)}/sourcing',
      body: {
        'materialName': material,
        'searchContext': 'supplier-picker',
        if (detail != null && detail.isNotEmpty) 'brandText': detail,
      },
      idempotencyKey: idempotencyKey,
    );
  }

  Future<SupplierListPage<CatalogListing>> listingsPage(
    String supplierId,
  ) async {
    final result = await client.get(_listings(supplierId));
    return catalogPageList(
      result.data,
      (value) => CatalogListing.fromJson(value, supplierId),
      (CatalogListing listing) => listing.id,
    );
  }

  Future<List<CatalogListing>> listings(String supplierId) async =>
      (await listingsPage(supplierId)).items;

  /// Approved own offers for stock / availability / RFQ screens, which
  /// keep working on listings exactly as before.
  Future<List<CatalogListing>> approvedListings(String supplierId) async {
    final items = <CatalogListing>[];
    final seen = <String>{};
    String? cursor;
    try {
      for (var pageNo = 0; pageNo < 20; pageNo++) {
        final response = await client.get(
          '${_listings(supplierId)}/approved',
          query: {if (cursor != null) 'cursor': cursor},
        );
        final page = catalogPageList(
          response.data,
          (value) => CatalogListing.fromJson(value, supplierId),
          (CatalogListing listing) => listing.id,
          max: 50,
        );
        items.addAll(
          page.items.where(
            (x) => x.active && x.status == CatalogListingStatus.approved,
          ),
        );
        if (page.truncated && page.nextCursor == null) {
          throw const FormatException(
            'Update the server to load all approved offers.',
          );
        }
        cursor = page.nextCursor == null ? null : catalogId(page.nextCursor);
        if (cursor != null && !seen.add(cursor)) {
          throw const FormatException('Repeated offer page.');
        }
        if (cursor == null) return items;
      }
      throw const FormatException(
        'Update the server to load all approved offers.',
      );
    } on SupplierV21Exception catch (e) {
      if (e.problem != SupplierV21Problem.notFound || items.isNotEmpty) {
        rethrow;
      }
      final legacy = await listings(supplierId);
      if (legacy.length >= 100) {
        throw const FormatException(
          'Update the server to load all approved offers.',
        );
      }
      return legacy
          .where((x) => x.active && x.status == CatalogListingStatus.approved)
          .toList();
    }
  }
}
