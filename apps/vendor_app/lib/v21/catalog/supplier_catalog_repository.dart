import 'dart:typed_data';
import 'dart:convert';
import '../api/supplier_v21_api.dart';
import 'supplier_catalog_models.dart';
import 'supplier_photo_type.dart';

class CatalogMasters {
  const CatalogMasters(this.categories, this.units);
  final List<CatalogCategory> categories;
  final List<CatalogUnit> units;
}

/// Form DTO; creates a new supplier-owned draft or edits mutable fields only.
class CatalogListingInput {
  const CatalogListingInput({
    required this.productId,
    required this.sku,
    this.productName,
    this.description,
    this.specification,
    this.categoryId,
    this.imageUrl,
    required this.unitCode,
    required this.packSize,
    required this.minOrderQty,
    required this.stepQty,
    required this.maxOrderQty,
    required this.unitPrice,
    required this.mrpPaise,
    required this.taxRateBps,
    required this.taxInclusive,
  });
  final String productId, sku, unitCode;
  final String? productName, categoryId, imageUrl, description;
  final Map<String, Object?>? specification;
  final String packSize, minOrderQty, stepQty, unitPrice;
  final String? maxOrderQty, mrpPaise;
  final int taxRateBps;
  final bool taxInclusive;

  bool get namesOwnProduct => (productName ?? '').trim().isNotEmpty;

  String? get normalizedDescription =>
      description?.trim().replaceAll(RegExp(r'[ \t]*[\r\n]+[ \t]*'), ' ');

  void validate() {
    if (namesOwnProduct) {
      final ownName = productName!.trim();
      if (ownName.length > 240) {
        throw const FormatException('Enter a shorter product name.');
      }
      if (categoryId != null && categoryId!.isNotEmpty) catalogId(categoryId!);
      if (description != null) catalogString(normalizedDescription, max: 3000);
    } else {
      catalogId(productId);
      catalogSku(sku);
    }
    if (unitCode.length > 20 ||
        !RegExp(r'^[A-Z0-9][A-Z0-9._-]*$').hasMatch(unitCode)) {
      throw const FormatException('Select a valid product unit');
    }
    catalogQty(packSize);
    catalogQty(minOrderQty);
    catalogQty(stepQty);
    if (maxOrderQty != null) {
      catalogQty(maxOrderQty);
      if (catalogScaled(maxOrderQty!, whole: 15, scale: 3) <
          catalogScaled(minOrderQty, whole: 15, scale: 3)) {
        throw const FormatException(
          'Maximum order must be at least the minimum',
        );
      }
    }
    catalogPrice(unitPrice);
    if (taxRateBps < 0 || taxRateBps > 10000) {
      throw const FormatException('GST tax rate outside 0–10000 bps');
    }
    if (mrpPaise != null &&
        (!RegExp(r'^(?:0|[1-9][0-9]{0,18})$').hasMatch(mrpPaise!) ||
            BigInt.parse(mrpPaise!) > BigInt.parse('9223372036854775807'))) {
      throw const FormatException(
        'MRP must be exact nonnegative integer paise',
      );
    }
  }

  Map<String, Object?> toJson({int? expectedVersion}) {
    validate();
    return {
      if (expectedVersion == null) ...{
        if (namesOwnProduct) ...{
          'productName': productName!.trim(),
          if (description != null) 'description': normalizedDescription,
          if (specification != null) 'specification': specification,
          if (categoryId != null && categoryId!.isNotEmpty)
            'categoryId': categoryId,
        } else ...{
          'productId': productId,
          'sku': catalogSku(sku),
        },
        'unitCode': unitCode,
      } else
        'expectedVersion': expectedVersion,
      'packSize': packSize,
      'minOrderQty': minOrderQty,
      'stepQty': stepQty,
      'maxOrderQty': maxOrderQty,
      'unitPrice': unitPrice,
      'mrpPaise': mrpPaise,
      'taxRateBps': taxRateBps,
      'taxInclusive': taxInclusive,
      if (imageUrl != null) 'imageUrl': imageUrl,
    };
  }
}

class SupplierPhotoSubmission {
  const SupplierPhotoSubmission(this.id, this.status, this.productId);
  final String id, status;
  final String? productId;
  factory SupplierPhotoSubmission.parse(Object? value, String supplierId) {
    final row = catalogObject(value);
    if (catalogId(row['uploadedBySupplierId']) != supplierId) {
      throw const FormatException('Foreign photo');
    }
    final status = catalogString(row['reviewStatus']);
    if (!['DRAFT', 'APPROVED', 'REJECTED'].contains(status)) {
      throw const FormatException('Unknown photo status');
    }
    return SupplierPhotoSubmission(
      catalogId(row['id']),
      status,
      row['proposedProductId'] == null
          ? null
          : catalogId(row['proposedProductId']),
    );
  }
}

class SupplierCatalogRepository {
  const SupplierCatalogRepository(this.client);
  final SupplierV21Api client;
  String _scope(String supplierId) =>
      '/api/v2/suppliers/${catalogId(supplierId)}/listings';

  Future<SupplierListPage<CatalogListing>> listingsPage(
    String supplierId,
  ) async {
    final result = await client.get(_scope(supplierId));
    return catalogPageList(
      result.data,
      (value) => CatalogListing.fromJson(value, supplierId),
      (CatalogListing listing) => listing.id,
    );
  }

  Future<List<CatalogListing>> listings(String supplierId) async =>
      (await listingsPage(supplierId)).items;

  Future<List<CatalogListing>> approvedListings(String supplierId) async {
    final items = <CatalogListing>[];
    final seen = <String>{};
    String? cursor;
    try {
      for (var pageNo = 0; pageNo < 20; pageNo++) {
        final response = await client.get(
          '${_scope(supplierId)}/approved',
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
      if (e.problem != SupplierV21Problem.notFound || items.isNotEmpty) rethrow;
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

  Future<CatalogMasters> masters() async {
    // Picker masters must be complete: follow cursors instead of
    // silently showing only the first Batch 8 page.
    final results = await Future.wait<Object>([
      supplierAllPages(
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
      ),
      supplierAllPages(
        (cursor) async => (await client.get(
          '/api/v2/catalog/units',
          query: cursor == null ? null : {'cursor': cursor},
        ))
            .data,
        (data) => catalogPageList(
          data,
          CatalogUnit.fromJson,
          (CatalogUnit unit) => unit.code,
        ),
        maxItems: 1000,
      ),
    ]);
    return CatalogMasters(
      results[0] as List<CatalogCategory>,
      results[1] as List<CatalogUnit>,
    );
  }

  Future<CatalogProductPage> products({
    String search = '',
    String? categoryId,
    String? cursor,
  }) async {
    final query = <String, String>{};
    final keyword = search.trim();
    if (keyword.isNotEmpty) {
      if (keyword.length > 80 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(keyword)) {
        throw const FormatException('Enter a search of up to 80 characters.');
      }
      query['search'] = keyword;
    }
    if (categoryId != null) query['categoryId'] = catalogId(categoryId);
    if (cursor != null) query['cursor'] = catalogId(cursor);
    final response = await client.get(
      '/api/v2/catalog/products',
      query: query.isEmpty ? null : query,
    );
    return CatalogProductPage.fromJson(response.data);
  }

  Future<String> uploadProductPhoto({
    required String supplierId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    // Allowlist + byte check before anything leaves the phone: a declared
    // type outside the list, or bytes that are not that type, never upload.
    if (!supplierPhotoTypeMatches(bytes, contentType)) {
      throw const FormatException(supplierPhotoTypeHint);
    }
    final response = await client.sendBytes(
      '/api/v2/suppliers/${catalogId(supplierId)}/product-photos',
      bytes,
      contentType,
    );
    final url = response.requireObject()['imageUrl'];
    if (url is! String || !url.startsWith('/api/v2/catalog/images/')) {
      throw const FormatException('Photo was not stored.');
    }
    return url;
  }

  String _photos(String supplierId) =>
      '/api/v2/suppliers/${catalogId(supplierId)}/product-photos';
  Future<bool> supportsPhotoReview() async {
    final data = (await client.get('/api/v2/system')).requireObject();
    final capabilities = data['capabilities'];
    return data['apiVersion'] == 'v2' &&
        capabilities is List &&
        capabilities.contains('catalog.supplier-photo-review');
  }

  Future<
      ({
        List<SupplierPhotoSubmission> items,
        String? nextCursor,
        bool truncated,
        int? remainingSlots,
      })> photoPage(CatalogListing listing, {String? cursor}) async {
    final result = await client.get(
      '${_photos(listing.supplierId)}/page',
      query: {
        'listingId': catalogId(listing.id),
        if (cursor != null) 'cursor': catalogId(cursor),
      },
    );
    final data = result.requireObject();
    final page = catalogPageList(
      result.data,
      (x) => SupplierPhotoSubmission.parse(x, listing.supplierId),
      (SupplierPhotoSubmission x) => x.id,
      max: 50,
    );
    final items = page.items;
    if (items.any(
      (x) =>
          x.productId != listing.productId &&
          (x.productId != null || x.status != 'DRAFT'),
    )) {
      throw const FormatException('Unexpected photo scope');
    }
    final next = page.nextCursor;
    if (next != null && next == cursor) {
      throw const FormatException('Repeated photo cursor');
    }
    return (
      items: items,
      nextCursor: next == null ? null : catalogId(next),
      truncated: page.truncated,
      remainingSlots: _remainingSlots(data),
    );
  }

  int? _remainingSlots(Map<String, dynamic> data) {
    final value = data['remainingSlots'];
    if (value == null) return null;
    if (value is! int || value < 0 || value > 12) {
      throw const FormatException('Invalid gallery capacity');
    }
    return value;
  }

  Future<int?> photoCapacity(String supplierId, String productId) async {
    if (!await supportsPhotoReview()) return null;
    final response = await client.get(
      '${_photos(supplierId)}/page',
      query: {'productId': catalogId(productId)},
    );
    return _remainingSlots(response.requireObject());
  }

  Future<Uint8List> photoPreview(String supplierId, String imageId) async {
    final row = (await client.get(
      '${_photos(supplierId)}/${catalogId(imageId)}/preview',
    ))
        .requireObject();
    final url = row['dataUrl'];
    if (url is! String ||
        !RegExp(
          r'^data:image/(jpeg|png|webp|gif|bmp|heic|heif|avif);base64,',
        ).hasMatch(url) ||
        url.length > 11200000) {
      throw const FormatException('Invalid preview');
    }
    final bytes = base64Decode(url.substring(url.indexOf(',') + 1));
    if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
      throw const FormatException('Invalid preview size');
    }
    return bytes;
  }

  Future<void> submitPhoto(CatalogListing listing, String id) async {
    final row = (await client.request(
      'POST',
      '${_photos(listing.supplierId)}/${catalogId(id)}/submit',
      body: {'listingId': listing.id},
    ))
        .requireObject();
    if (row['id'] != id ||
        row['proposedProductId'] != listing.productId ||
        row['reviewStatus'] != 'DRAFT') {
      throw const FormatException('Photo submission not confirmed');
    }
  }

  Future<void> withdrawPhoto(String supplierId, String id) async {
    final row = (await client.request(
      'DELETE',
      '${_photos(supplierId)}/${catalogId(id)}',
    ))
        .requireObject();
    if (row['id'] != id || row['reviewStatus'] != 'REJECTED') {
      throw const FormatException('Withdrawal not confirmed');
    }
  }

  Future<CatalogListing> create({
    required String supplierId,
    required CatalogListingInput input,
    required String idempotencyKey,
  }) async {
    final result = await client.request(
      'POST',
      _scope(supplierId),
      body: input.toJson(),
      idempotencyKey: idempotencyKey,
    );
    return CatalogListing.fromJson(result.data, supplierId);
  }

  Future<CatalogListing> update({
    required String supplierId,
    required CatalogListing original,
    required CatalogListingInput input,
  }) async {
    if (original.supplierId != supplierId || !original.status.canEdit) {
      throw StateError('Listing cannot be edited in this supplier state');
    }
    final result = await client.request(
      'PATCH',
      '${_scope(supplierId)}/${catalogId(original.id)}',
      body: input.toJson(expectedVersion: original.version),
    );
    return CatalogListing.fromJson(result.data, supplierId);
  }

  Future<CatalogListing> submit({
    required String supplierId,
    required CatalogListing listing,
  }) async {
    if (listing.supplierId != supplierId || !listing.status.canSubmit) {
      throw StateError(
        'Only own drafts and rejected listings can be submitted',
      );
    }
    final result = await client.request(
      'POST',
      '${_scope(supplierId)}/${catalogId(listing.id)}/submit',
      body: {'expectedVersion': listing.version},
    );
    return CatalogListing.fromJson(result.data, supplierId);
  }

  Future<CatalogListing> replaceTiers({
    required String supplierId,
    required CatalogListing listing,
    required List<CatalogTier> tiers,
  }) async {
    if (listing.supplierId != supplierId || !listing.status.canPrice) {
      throw StateError('Listing pricing is locked');
    }
    validateCatalogTiers(
      tiers,
      minOrderQty: listing.minOrderQty,
      unitPrice: listing.unitPrice,
    );
    final result = await client.request(
      'PUT',
      '${_scope(supplierId)}/${catalogId(listing.id)}/price-tiers',
      body: {
        'expectedVersion': listing.version,
        'tiers': tiers.map((tier) => tier.toJson()).toList(growable: false),
      },
    );
    return CatalogListing.fromJson(result.data, supplierId);
  }
}
