/// Strict V2.1 supplier catalog DTOs and exact decimal validators.
final _uuid = RegExp(r'^[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$');
final _sku = RegExp(r'^[A-Z0-9][A-Z0-9._-]*$');

String catalogId(Object? value) {
  if (value is! String || !_uuid.hasMatch(value)) {
    throw const FormatException('Invalid catalog identifier');
  }
  return value;
}

Map<String, dynamic> catalogObject(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid catalog object');
  }
  return value;
}

String catalogString(Object? value, {int max = 250}) {
  if (value is! String ||
      value.isEmpty ||
      value.length > max ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
    throw const FormatException('Invalid catalog text');
  }
  return value;
}

int catalogInt(Object? value, {int max = 2147483647}) {
  if (value is! int || value < 0 || value > max) {
    throw const FormatException('Invalid catalog integer');
  }
  return value;
}

/// Decimal validation converts to scaled BigInt; never to double.
BigInt catalogScaled(
  String value, {
  required int whole,
  required int scale,
  bool positive = true,
}) {
  final valid = switch ((whole, scale)) {
    (15, 3) => RegExp(r'^(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,3})?$'),
    (14, 4) => RegExp(r'^(?:0|[1-9][0-9]{0,13})(?:\.[0-9]{1,4})?$'),
    _ => throw const FormatException('Unsupported decimal precision'),
  };
  if (!valid.hasMatch(value)) {
    throw const FormatException('Invalid exact decimal string');
  }
  final split = value.split('.');
  final scaled = BigInt.parse(
    split.first + (split.length == 2 ? split.last : '').padRight(scale, '0'),
  );
  if (positive && scaled <= BigInt.zero) {
    throw const FormatException('Amount must be greater than zero');
  }
  return scaled;
}

String catalogQty(Object? value) {
  if (value is! String) throw const FormatException('Quantity not a string');
  catalogScaled(value, whole: 15, scale: 3);
  return value;
}

String catalogPrice(Object? value) {
  if (value is! String) throw const FormatException('Price not a string');
  catalogScaled(value, whole: 14, scale: 4);
  return value;
}

String catalogSku(String value) {
  final normalized = value.trim().toUpperCase();
  if (normalized.length > 100 || !_sku.hasMatch(normalized)) {
    throw const FormatException(
      'Use uppercase SKU letters, digits, dot, dash or underscore',
    );
  }
  return normalized;
}

String catalogInr(String price) {
  catalogPrice(price);
  final parts = price.split('.');
  final fractional = parts.length == 2 ? parts[1] : '';
  final useful = fractional.padRight(2, '0');
  final digits = useful.length > 2 && int.parse(useful.substring(2)) != 0
      ? useful.replaceFirst(RegExp(r'0+$'), '')
      : useful.substring(0, 2);
  return '₹${parts[0]}.$digits';
}

/// Supplier-visible rupees to exact backend integer paise (never double).
String catalogPaiseFromRupees(String amount) {
  final normalized = amount.trim();
  if (!RegExp(
    r'^(?:0|[1-9][0-9]{0,16})(?:\.[0-9]{1,2})?$',
  ).hasMatch(normalized)) {
    throw const FormatException('MRP must be in rupees, up to two decimals');
  }
  final parts = normalized.split('.');
  final paise = BigInt.parse(
    parts.first + (parts.length > 1 ? parts.last : '').padRight(2, '0'),
  );
  if (paise > BigInt.parse('9223372036854775807')) {
    throw const FormatException('MRP exceeds permitted value');
  }
  return paise.toString();
}

/// Converts backend paise to display rupees without precision loss.
String catalogRupeesFromPaise(String paise) {
  if (!RegExp(r'^(?:0|[1-9][0-9]{0,18})$').hasMatch(paise) ||
      BigInt.parse(paise) > BigInt.parse('9223372036854775807')) {
    throw const FormatException('Invalid backend paise');
  }
  final pennies = BigInt.parse(paise);
  return '${pennies ~/ BigInt.from(100)}.${(pennies % BigInt.from(100)).toString().padLeft(2, '0')}';
}

/// Human-friendly GST percent, exact conversion to backend basis points.
int catalogTaxBasisPoints(String percent) {
  final text = percent.trim();
  if (!RegExp(
    r'^(?:100(?:\.0{1,2})?|(?:0|[1-9][0-9]?)(?:\.[0-9]{1,2})?)$',
  ).hasMatch(text)) {
    throw const FormatException('GST must be 0–100% with up to two decimals');
  }
  final parts = text.split('.');
  final basis = int.parse(parts.first) * 100 +
      int.parse((parts.length == 2 ? parts.last : '').padRight(2, '0'));
  if (basis > 10000) throw const FormatException('GST rate above 100%');
  return basis;
}

String catalogPercentFromBps(int rate) {
  if (rate < 0 || rate > 10000) {
    throw const FormatException('Invalid backend GST basis points');
  }
  final fraction = (rate % 100).toString().padLeft(2, '0');
  return rate % 100 == 0
      ? (rate ~/ 100).toString()
      : '${rate ~/ 100}.${fraction.replaceFirst(RegExp(r'0+$'), '')}';
}

enum CatalogListingStatus {
  draft,
  pending,
  approved,
  rejected,
  suspended,
  archived;

  static CatalogListingStatus fromJson(Object? value) => switch (value) {
        'DRAFT' => draft,
        'PENDING' => pending,
        'APPROVED' => approved,
        'REJECTED' => rejected,
        'SUSPENDED' => suspended,
        'ARCHIVED' => archived,
        _ => throw const FormatException('Unknown listing review state'),
      };
  bool get canEdit =>
      this == draft || this == rejected || this == approved || this == pending;
  bool get canSubmit => this == draft || this == rejected || this == pending;
  bool get canPrice => this != archived && this != suspended;
}

class CatalogCategory {
  const CatalogCategory(this.id, this.name, {this.parentId});
  final String id, name;
  final String? parentId;
  factory CatalogCategory.fromJson(Object? input) {
    final data = catalogObject(input);
    return CatalogCategory(
      catalogId(data['id']),
      catalogString(data['name']),
      parentId: data['parentId'] == null ? null : catalogId(data['parentId']),
    );
  }
}

class CatalogTier {
  const CatalogTier(this.minQty, this.pricePerUnit);
  final String minQty, pricePerUnit;
  factory CatalogTier.fromJson(Object? input) {
    final data = catalogObject(input);
    return CatalogTier(
      catalogQty(data['minQty']),
      catalogPrice(data['pricePerUnit']),
    );
  }
  Map<String, Object?> toJson() => {
        'minQty': minQty,
        'pricePerUnit': pricePerUnit,
      };
}

void validateCatalogTiers(
  List<CatalogTier> tiers, {
  required String minOrderQty,
  required String unitPrice,
}) {
  if (tiers.length > 12) throw const FormatException('Maximum 12 price tiers');
  final floor = catalogScaled(minOrderQty, whole: 15, scale: 3);
  var priorMin = BigInt.zero;
  var priorPrice = catalogScaled(unitPrice, whole: 14, scale: 4);
  for (final tier in tiers) {
    final min = catalogScaled(tier.minQty, whole: 15, scale: 3);
    final price = catalogScaled(tier.pricePerUnit, whole: 14, scale: 4);
    if (min < floor || min <= priorMin || price > priorPrice) {
      throw const FormatException(
        'Tiers must increase in quantity and never increase in price',
      );
    }
    priorMin = min;
    priorPrice = price;
  }
}

class CatalogListing {
  const CatalogListing({
    required this.id,
    required this.supplierId,
    required this.productId,
    required this.sku,
    required this.unitCode,
    required this.status,
    required this.active,
    required this.version,
    required this.packSize,
    required this.minOrderQty,
    required this.stepQty,
    required this.maxOrderQty,
    required this.unitPrice,
    required this.mrpPaise,
    required this.taxRateBps,
    required this.taxInclusive,
    required this.tiers,
    this.productName,
    this.imageUrl,
  });
  final String id, supplierId, productId, sku, unitCode;
  final String? productName, imageUrl;
  final CatalogListingStatus status;
  final bool active, taxInclusive;
  final int version, taxRateBps;
  final String packSize, minOrderQty, stepQty, unitPrice;
  final String? maxOrderQty, mrpPaise;
  final List<CatalogTier> tiers;

  factory CatalogListing.fromJson(Object? input, String supplierId) {
    final data = catalogObject(input);
    if (catalogId(data['supplierId']) != supplierId) {
      throw const FormatException('Foreign supplier listing');
    }
    final state = CatalogListingStatus.fromJson(data['status']);
    if (data['active'] is! bool || data['taxInclusive'] is! bool) {
      throw const FormatException('Invalid listing flags');
    }
    final mrp = data['mrpPaise'];
    if (mrp != null &&
        (mrp is! String ||
            !RegExp(r'^(?:0|[1-9][0-9]{0,18})$').hasMatch(mrp) ||
            BigInt.parse(mrp) > BigInt.parse('9223372036854775807'))) {
      throw const FormatException('Invalid price MRP');
    }
    final min = catalogQty(data['minOrderQty']);
    final max =
        data['maxOrderQty'] == null ? null : catalogQty(data['maxOrderQty']);
    if (max != null &&
        catalogScaled(max, whole: 15, scale: 3) <
            catalogScaled(min, whole: 15, scale: 3)) {
      throw const FormatException('Maximum order below minimum');
    }
    final price = catalogPrice(data['unitPrice']);
    final tiers = catalogList(
      data['priceTiers'],
      CatalogTier.fromJson,
      (CatalogTier x) => x.minQty,
      max: 12,
    );
    validateCatalogTiers(tiers, minOrderQty: min, unitPrice: price);
    return CatalogListing(
      id: catalogId(data['id']),
      supplierId: supplierId,
      productId: catalogId(data['productId']),
      sku: catalogSku(catalogString(data['sku'], max: 100)),
      unitCode: catalogString(data['unitCode'], max: 20),
      status: state,
      active: data['active'] as bool,
      version: catalogInt(data['version']),
      packSize: catalogQty(data['packSize']),
      minOrderQty: min,
      stepQty: catalogQty(data['stepQty']),
      maxOrderQty: max,
      unitPrice: price,
      mrpPaise: mrp as String?,
      taxRateBps: catalogInt(data['taxRateBps'], max: 10000),
      taxInclusive: data['taxInclusive'] as bool,
      tiers: tiers,
      productName: data['productName'] == null
          ? null
          : catalogString(data['productName'], max: 240),
      imageUrl: data['imageUrl'] is String &&
              (data['imageUrl'] as String).startsWith('/api/v2/catalog/images/')
          ? data['imageUrl'] as String
          : null,
    );
  }
}

/// Batch 9: a ready master product the supplier can only turn ON/OFF.
/// The supplier never creates it, uploads its photo or picks its category;
/// name, photo, category and allowed units all come from the master list.
class MasterListing {
  const MasterListing({
    required this.id,
    required this.on,
    required this.version,
    this.unitCode,
    this.unitPrice,
    this.minOrderQty,
    this.packSize,
    this.stepQty,
    this.taxRateBps,
    this.taxInclusive,
  });
  final String id;
  final bool on;
  final int version;
  final String? unitCode, unitPrice, minOrderQty, packSize, stepQty;
  final int? taxRateBps;
  final bool? taxInclusive;

  factory MasterListing.fromJson(Object? input) {
    final data = catalogObject(input);
    if (data['on'] is! bool) {
      throw const FormatException('Invalid master listing state');
    }
    return MasterListing(
      id: catalogId(data['id']),
      on: data['on'] as bool,
      version: catalogInt(data['version']),
      unitCode: data['unitCode'] == null
          ? null
          : catalogString(data['unitCode'], max: 20),
      unitPrice:
          data['unitPrice'] == null ? null : catalogPrice(data['unitPrice']),
      minOrderQty:
          data['minOrderQty'] == null ? null : catalogQty(data['minOrderQty']),
      packSize: data['packSize'] == null ? null : catalogQty(data['packSize']),
      stepQty: data['stepQty'] == null ? null : catalogQty(data['stepQty']),
      taxRateBps: data['taxRateBps'] == null
          ? null
          : catalogInt(data['taxRateBps'], max: 10000),
      taxInclusive: data['taxInclusive'] == null
          ? null
          : data['taxInclusive'] is bool
              ? data['taxInclusive'] as bool
              : throw const FormatException('Invalid master tax flag'),
    );
  }

  MasterListing copyWith({bool? on, int? version}) => MasterListing(
        id: id,
        on: on ?? this.on,
        version: version ?? this.version,
        unitCode: unitCode,
        unitPrice: unitPrice,
        minOrderQty: minOrderQty,
        packSize: packSize,
        stepQty: stepQty,
        taxRateBps: taxRateBps,
        taxInclusive: taxInclusive,
      );
}

class MasterProduct {
  const MasterProduct({
    required this.id,
    required this.name,
    required this.code,
    required this.categoryId,
    required this.categoryName,
    required this.allowedUnitCodes,
    this.categorySlug,
    this.brandId,
    this.brandName,
    this.brandSlug,
    this.coverImageId,
    this.imageUrl,
    this.hasApprovedPhoto = true,
    this.myListing,
  });
  final String id, name, code, categoryId, categoryName;
  final String? categorySlug, brandId, brandName, brandSlug;
  final String? coverImageId, imageUrl;

  /// Backend `hasApprovedPhoto`: turning ON publishes at once, so the
  /// master must already carry an admin-approved photo. Explicit false
  /// blocks ON in the picker; a legacy flat row without the flag is
  /// unknown (true here) and the backend gate still decides.
  final bool hasApprovedPhoto;
  final List<String> allowedUnitCodes;
  final MasterListing? myListing;

  bool get on => myListing?.on ?? false;

  MasterProduct withListing(MasterListing? listing) => MasterProduct(
        id: id,
        name: name,
        code: code,
        categoryId: categoryId,
        categoryName: categoryName,
        categorySlug: categorySlug,
        brandId: brandId,
        brandName: brandName,
        brandSlug: brandSlug,
        coverImageId: coverImageId,
        imageUrl: imageUrl,
        hasApprovedPhoto: hasApprovedPhoto,
        allowedUnitCodes: allowedUnitCodes,
        myListing: listing,
      );

  /// Backend contract (supplierMasterProducts) is nested:
  /// `category:{id,name,slug}`, `brand:{id,name,slug}|null`,
  /// `coverImageId`, `coverImageUrl`, `hasApprovedPhoto`. The older flat
  /// fixture shape (`categoryId`/`categoryName`/`brandName`/`imageUrl`)
  /// is still accepted so a mixed rollout never blanks the picker, but
  /// a present nested object must be well formed: a null/garbled nested
  /// id is a contract break, never silently read as a flat null.
  factory MasterProduct.fromJson(Object? input) {
    final data = catalogObject(input);
    String? slugOf(Object? value) =>
        value == null ? null : catalogString(value, max: 160);

    final String categoryId, categoryName;
    final String? categorySlug;
    if (data.containsKey('category') && data['category'] != null) {
      final category = catalogObject(data['category']);
      categoryId = catalogId(category['id']);
      categoryName = catalogString(category['name'], max: 160);
      categorySlug = slugOf(category['slug']);
    } else if (data.containsKey('category') && data['categoryId'] == null) {
      throw const FormatException('Master product category is missing');
    } else {
      categoryId = catalogId(data['categoryId']);
      categoryName = catalogString(data['categoryName'], max: 160);
      categorySlug = slugOf(data['categorySlug']);
    }

    final String? brandId, brandName, brandSlug;
    if (data.containsKey('brand')) {
      final brand = data['brand'];
      if (brand == null) {
        brandId = null;
        brandName = data['brandName'] == null
            ? null
            : catalogString(data['brandName'], max: 160);
        brandSlug = null;
      } else {
        final row = catalogObject(brand);
        brandId = catalogId(row['id']);
        brandName = catalogString(row['name'], max: 160);
        brandSlug = slugOf(row['slug']);
      }
    } else {
      brandId = null;
      brandName = data['brandName'] == null
          ? null
          : catalogString(data['brandName'], max: 160);
      brandSlug = null;
    }

    final coverId = data['coverImageId'];
    if (coverId != null) catalogId(coverId);
    final hasPhoto = data['hasApprovedPhoto'];
    if (hasPhoto != null && hasPhoto is! bool) {
      throw const FormatException('Invalid master photo state');
    }
    // Only our own catalog image path is ever rendered; anything else
    // from the wire is dropped, never loaded as a remote URL.
    final cover = data['coverImageUrl'] ?? data['imageUrl'];
    return MasterProduct(
      id: catalogId(data['id']),
      name: catalogString(data['name'], max: 240),
      code: catalogString(data['code'], max: 100),
      categoryId: categoryId,
      categoryName: categoryName,
      categorySlug: categorySlug,
      brandId: brandId,
      brandName: brandName,
      brandSlug: brandSlug,
      coverImageId: coverId as String?,
      imageUrl: cover is String && cover.startsWith('/api/v2/catalog/images/')
          ? cover
          : null,
      hasApprovedPhoto: (hasPhoto as bool?) ??
          (coverId != null || !data.containsKey('coverImageId')),
      allowedUnitCodes: _allowedUnits(data['allowedUnitCodes']),
      myListing: data['myListing'] == null
          ? null
          : MasterListing.fromJson(data['myListing']),
    );
  }

  /// Every allowed unit, de-duplicated in wire order. No silent cap:
  /// an absurd list fails loudly instead of hiding units from the sheet.
  static List<String> _allowedUnits(Object? value) {
    if (value == null) return const [];
    if (value is! List<dynamic> || value.length > 200) {
      throw const FormatException('Invalid allowed unit list');
    }
    final seen = <String>{};
    return List.unmodifiable([
      for (final unit in value)
        if (seen.add(catalogString(unit, max: 20))) unit as String,
    ]);
  }
}

class MasterProductPage {
  const MasterProductPage(this.items, this.nextCursor,
      {this.truncated = false});
  final List<MasterProduct> items;
  final String? nextCursor;

  /// More rows exist beyond this page. With a null [nextCursor] this is
  /// a capped page: the picker must say so, never imply the list ended.
  final bool truncated;
  factory MasterProductPage.fromJson(Object? input) {
    final page = catalogPageList(
      input,
      MasterProduct.fromJson,
      (MasterProduct x) => x.id,
      max: 100,
    );
    return MasterProductPage(
      page.items,
      page.nextCursor == null ? null : catalogId(page.nextCursor),
      truncated: page.truncated,
    );
  }
}

/// One list page: parsed items plus whether more rows exist beyond it.
/// `truncated` covers cursor pages and capped lists (truncated with a
/// null cursor) alike; it is never silently dropped where a list is shown.
typedef SupplierListPage<T> = ({
  List<T> items,
  bool truncated,
  String? nextCursor,
});

/// Strict Batch 8 page unwrap: `{items, nextCursor, hasMore, truncated}`,
/// older `{items, nextCursor}`, or a legacy bare array. A bare array at
/// the 100-row server cap is truncated, not complete: exactly 100 rows
/// cannot prove there is no 101st. Non-boolean flags, a missing/empty
/// cursor, or a flag that contradicts a present cursor are contract
/// breaks, not empty data.
({List<dynamic> items, bool truncated, String? nextCursor}) supplierPageItems(
  Object? value,
) {
  if (value is List<dynamic>) {
    return (items: value, truncated: value.length >= 100, nextCursor: null);
  }
  if (value is! Map<String, dynamic> ||
      value['items'] is! List<dynamic> ||
      !value.containsKey('nextCursor')) {
    throw const FormatException('Invalid paginated response');
  }
  final next = value['nextCursor'];
  if (next != null && (next is! String || next.isEmpty)) {
    throw const FormatException('Invalid paginated response');
  }
  for (final key in ['hasMore', 'truncated']) {
    if (value.containsKey(key) && value[key] is! bool) {
      throw const FormatException('Invalid paginated response');
    }
  }
  final truncated =
      value['truncated'] == true || value['hasMore'] == true || next != null;
  return (
    items: value['items'] as List<dynamic>,
    truncated: truncated,
    nextCursor: next as String?,
  );
}

SupplierListPage<T> catalogPageList<T>(
  Object? value,
  T Function(Object?) parse,
  String Function(T) id, {
  int max = 100,
}) {
  final page = supplierPageItems(value);
  if (page.items.length > max) {
    throw const FormatException('Invalid bounded catalog data');
  }
  final items = page.items.map(parse).toList(growable: false);
  if (items.map(id).toSet().length != items.length) {
    throw const FormatException('Duplicate catalog identity');
  }
  return (
    items: List.unmodifiable(items),
    truncated: page.truncated,
    nextCursor: page.nextCursor,
  );
}

/// Complete-list parse for nested/bounded lists. Truncation is never
/// silently dropped: a capped or cursor page fails loudly here, and
/// callers that can page or disclose must use [catalogPageList] instead.
List<T> catalogList<T>(
  Object? value,
  T Function(Object?) parse,
  String Function(T) id, {
  int max = 100,
}) {
  final page = catalogPageList(value, parse, id, max: max);
  if (page.truncated) {
    throw const FormatException(
      'List is truncated; load the remaining rows before using it.',
    );
  }
  return page.items;
}

/// Every row of a cursor-paged list, following nextCursor to the end.
/// For picker/master lists where a silently truncated first page would
/// hide choices. A capped page (truncated, no cursor), a repeated
/// cursor, or an absurd total fails loudly instead of pretending the
/// partial list is complete.
Future<List<T>> supplierAllPages<T>(
  Future<Object?> Function(String? cursor) fetch,
  SupplierListPage<T> Function(Object? data) parse, {
  int maxItems = 2000,
}) async {
  final items = <T>[];
  final seen = <String>{};
  String? cursor;
  for (var pageNo = 0; pageNo < 20; pageNo++) {
    final page = parse(await fetch(cursor));
    items.addAll(page.items);
    if (items.length > maxItems) {
      throw const FormatException('List too large to load completely');
    }
    if (!page.truncated) return List.unmodifiable(items);
    cursor = page.nextCursor;
    if (cursor == null || !seen.add(cursor)) {
      throw const FormatException('List too large to load completely');
    }
  }
  throw const FormatException('List too large to load completely');
}
