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
    this.expectedListingId,
  });
  final bool on;
  final String unitCode, packSize, minOrderQty, stepQty, unitPrice;
  final int taxRateBps;
  final bool taxInclusive;
  final int? expectedVersion;

  /// Exact listing row [expectedVersion] belongs to. Version alone is
  /// ambiguous across unit rows (BAG v3 and KG v3 are different rows),
  /// so an existing-row save always claims id+version together;
  /// first ON (no row yet) claims neither.
  final String? expectedListingId;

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
    if ((expectedListingId == null) != (expectedVersion == null)) {
      throw const FormatException(
          'Listing id and version must be claimed together');
    }
    if (expectedListingId != null) catalogId(expectedListingId);
  }

  /// Same selling terms with a fresher CAS claim (retry after a
  /// refresh must never resend a stale id+version).
  MasterToggleInput withCas(String? listingId, int? version) =>
      MasterToggleInput(
        on: on,
        unitCode: unitCode,
        packSize: packSize,
        minOrderQty: minOrderQty,
        stepQty: stepQty,
        unitPrice: unitPrice,
        taxRateBps: taxRateBps,
        taxInclusive: taxInclusive,
        expectedVersion: version,
        expectedListingId: listingId,
      );

  MasterToggleInput withExpectedVersion(int? version) =>
      withCas(version == null ? null : expectedListingId, version);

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
      // First ON has no listing version yet: omit the field. Sending
      // null is rejected by the backend integer validator.
      if (expectedVersion != null) 'expectedVersion': expectedVersion,
      if (expectedListingId != null) 'expectedListingId': expectedListingId,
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
  /// Returns the server listing, or null only for OFF when no listing
  /// ever existed (backend replies `id: null, on: false`). Any other
  /// shapeless reply is a contract break, never a fake local save.
  Future<MasterListing?> toggleMasterProduct({
    required String supplierId,
    required String productId,
    required MasterToggleInput input,
  }) async =>
      (await toggleMasterProductResult(
              supplierId: supplierId, productId: productId, input: input))
          .listing;

  /// Toggle plus the fresh per-unit rows (`myListings`) from the
  /// reply, so the picker never keeps stale sibling rows after a save.
  Future<
      ({
        MasterListing? listing,
        List<MasterListing> listings,
        bool listingsTruncated,
        int priceTiersRetired,
      })> toggleMasterProductResult({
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
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid toggle response');
    }
    // A reply about another product/supplier is never trusted.
    if (data['productId'] != null &&
        catalogId(data['productId']) != productId) {
      throw const FormatException('Toggle response for another product');
    }
    if (data['supplierId'] != null &&
        catalogId(data['supplierId']) != supplierId) {
      throw const FormatException('Toggle response for another supplier');
    }
    final listingsTruncated = data['myListingsTruncated'];
    if (listingsTruncated != null && listingsTruncated is! bool) {
      throw const FormatException('Invalid toggle truncation state');
    }
    final tiersRetired = data['priceTiersRetired'];
    if (tiersRetired != null && (tiersRetired is! int || tiersRetired < 0)) {
      throw const FormatException('Invalid toggle tier state');
    }
    // Fresh per-unit rows; garbled/duplicated rows are a contract
    // break, never silently dropped back to stale siblings.
    List<MasterListing> perUnit() {
      final raw = data['myListings'];
      if (raw == null) return const [];
      if (raw is! List<dynamic> || raw.length > 500) {
        throw const FormatException('Invalid per-unit listing list');
      }
      final rows = [for (final row in raw) MasterListing.fromJson(row)];
      if (rows.map((x) => x.id).toSet().length != rows.length) {
        throw const FormatException('Duplicate per-unit listing identity');
      }
      return List.unmodifiable(rows);
    }

    if (data.containsKey('myListing')) {
      final listing = data['myListing'];
      if (listing == null) {
        if (!input.on) {
          return (
            listing: null,
            listings: perUnit(),
            listingsTruncated: listingsTruncated == true,
            priceTiersRetired: (tiersRetired as int?) ?? 0
          );
        }
        throw const FormatException('Toggle ON returned no listing');
      }
      var parsed = MasterListing.fromJson(listing);
      if (parsed.on != input.on) {
        throw const FormatException('Toggle response state mismatch');
      }
      // Readiness rides beside myListing in the toggle reply; keep it
      // so "saved" never claims customers can see a blocked offer.
      final readiness = MasterReadiness.fromJson(data['readiness']);
      if (readiness != null &&
          parsed.readiness == null &&
          (readiness.listingId == null || readiness.listingId == parsed.id)) {
        parsed = parsed.copyWith(readiness: readiness);
      }
      final rows = perUnit();
      return (
        listing: parsed,
        listings: rows.isEmpty ? [parsed] : rows,
        listingsTruncated: listingsTruncated == true,
        priceTiersRetired: (tiersRetired as int?) ?? 0,
      );
    }
    if (data['on'] is bool && data.containsKey('version')) {
      if (data['id'] == null) {
        // OFF with nothing to hide: idempotent success, no listing.
        if (data['on'] == false && !input.on) {
          return (
            listing: null,
            listings: perUnit(),
            listingsTruncated: listingsTruncated == true,
            priceTiersRetired: (tiersRetired as int?) ?? 0
          );
        }
        throw const FormatException('Toggle response has no listing id');
      }
      final listing = MasterListing.fromJson(data);
      if (listing.on != input.on) {
        throw const FormatException('Toggle response state mismatch');
      }
      final rows = perUnit();
      return (
        listing: listing,
        listings: rows.isEmpty ? [listing] : rows,
        listingsTruncated: listingsTruncated == true,
        priceTiersRetired: (tiersRetired as int?) ?? 0,
      );
    }
    throw const FormatException('Invalid toggle response');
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
        idOf: (CatalogCategory category) => category.id,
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
    if (detail != null && detail.length > 2000) {
      throw const FormatException('Note is too long.');
    }
    final result = await client.request(
      'POST',
      '/api/v2/suppliers/${catalogId(supplierId)}/sourcing',
      body: {
        'materialName': material,
        'searchContext': 'supplier-picker',
        // The picker's free-text note is notes, never brandText:
        // sending it as a brand invents a brand the supplier
        // never named.
        if (detail != null && detail.isNotEmpty) 'notes': detail,
      },
      idempotencyKey: idempotencyKey,
    );
    // Exact DTO: this supplier's own request, in a known status.
    // Anything else is a contract break, not a saved request.
    final data = result.data;
    if (data is! Map<String, dynamic> ||
        data['originType'] != 'SUPPLIER' ||
        catalogId(data['originSupplierId']) != supplierId ||
        data['customerId'] != null ||
        !const {'NEW', 'UNDER_REVIEW', 'SOURCED', 'DECLINED', 'DUPLICATE'}
            .contains(data['status']) ||
        data['materialName'] != material) {
      throw const FormatException('Invalid sourcing response');
    }
    catalogId(data['id']);
  }

  Future<SupplierListPage<CatalogListing>> listingsPage(
    String supplierId, {
    String? cursor,
  }) async {
    final result = await client.get(
      _listings(supplierId),
      query: cursor == null ? null : {'cursor': catalogId(cursor)},
    );
    return catalogPageList(
      result.data,
      (value) => CatalogListing.fromJson(value, supplierId),
      (CatalogListing listing) => listing.id,
    );
  }

  /// Every listing, following nextCursor to the end. Inventory
  /// labels stock rows from this list, so a silently truncated
  /// first page would mislabel rows; a capped/repeated/duplicate
  /// page fails loudly instead (supplierAllPages).
  Future<List<CatalogListing>> listings(String supplierId) =>
      supplierAllPages(
        (cursor) async =>
            (await client.get(
              _listings(supplierId),
              query: cursor == null ? null : {'cursor': catalogId(cursor)},
            ))
                .data,
        (data) => catalogPageList(
          data,
          (value) => CatalogListing.fromJson(value, supplierId),
          (CatalogListing listing) => listing.id,
        ),
        maxItems: 2000,
        idOf: (CatalogListing listing) => listing.id,
      );

  /// Approved own offers for stock / availability / RFQ screens, which
  /// keep working on listings exactly as before.
  Future<List<CatalogListing>> approvedListings(String supplierId) async {
    final items = <CatalogListing>[];
    final seen = <String>{};
    final seenIds = <String>{};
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
        for (final item in page.items) {
          if (!seenIds.add(item.id)) {
            throw const FormatException('Duplicate offer identity');
          }
        }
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
