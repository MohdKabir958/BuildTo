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

/// Backend readiness truth for a master listing / supplier. ON alone
/// never means customers can see the offer: stock, service area,
/// delivery rate, shop hours and approval all gate visibility, and
/// only the server knows them. A missing readiness object (legacy
/// rollout) is unknown, never read as ready.
class MasterReadiness {
  const MasterReadiness({
    required this.customerVisibleNow,
    required this.blockers,
    this.gstVerified,
    this.defaultTaxRateBps,
    this.storeStatus,
    this.stockStatus,
    this.serviceAreaCount,
    this.deliveryRateCount,
    this.listingId,
  });
  final bool customerVisibleNow;
  final List<String> blockers;
  final bool? gstVerified;
  final int? defaultTaxRateBps;
  final String? storeStatus, stockStatus;
  final int? serviceAreaCount, deliveryRateCount;

  /// Exact listing row this readiness describes, when the backend
  /// sends it. Readiness for another row must never support a
  /// Selling claim for this one.
  final String? listingId;

  static MasterReadiness? fromJson(Object? input) {
    if (input == null) return null;
    final data = catalogObject(input);
    if (data['customerVisibleNow'] is! bool) {
      throw const FormatException('Invalid readiness state');
    }
    final rawBlockers = data['blockers'];
    if (rawBlockers is! List<dynamic> || rawBlockers.length > 32) {
      throw const FormatException('Invalid readiness blockers');
    }
    bool? flag(String key) {
      final value = data[key];
      if (value == null) return null;
      if (value is! bool) {
        throw const FormatException('Invalid readiness flag');
      }
      return value;
    }

    String? text(String key) =>
        data[key] == null ? null : catalogString(data[key], max: 40);
    int? count(String key) =>
        data[key] == null ? null : catalogInt(data[key], max: 1000000);
    return MasterReadiness(
      customerVisibleNow: data['customerVisibleNow'] as bool,
      blockers: List.unmodifiable([
        for (final blocker in rawBlockers) catalogString(blocker, max: 60),
      ]),
      gstVerified: flag('gstVerified'),
      defaultTaxRateBps: data['defaultTaxRateBps'] == null
          ? null
          : catalogInt(data['defaultTaxRateBps'], max: 10000),
      storeStatus: text('storeStatus'),
      stockStatus: text('stockStatus'),
      serviceAreaCount: count('serviceAreaCount'),
      deliveryRateCount: count('deliveryRateCount'),
      listingId:
          data['listingId'] == null ? null : catalogId(data['listingId']),
    );
  }

  /// Supplier-level blockers from the page-level readiness. That
  /// object is computed with no listing row, so LISTING_OFF and
  /// STOCK_UNVERIFIED are artefacts of the probe, not shop truth;
  /// per-product stock comes from the listing's own stockStatus.
  List<String> get supplierBlockers => [
        for (final blocker in blockers)
          if (blocker != 'LISTING_OFF' && blocker != 'STOCK_UNVERIFIED')
            blocker,
      ];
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
    this.stockStatus,
    this.gstVerified,
    this.defaultTaxRateBps,
    this.adminLockStatus,
    this.readiness,
    this.status,
    this.maxOrderQty,
    this.mrpPaise,
  });
  final String id;
  final bool on;
  final int version;
  final String? unitCode, unitPrice, minOrderQty, packSize, stepQty;
  final int? taxRateBps;
  final bool? taxInclusive;

  /// Backend listing status (DRAFT/PENDING/APPROVED/...) when sent.
  /// Duplicate-row choice prefers the APPROVED row over an older
  /// DRAFT, matching the backend toggle target.
  final String? status;
  final String? maxOrderQty, mrpPaise;

  /// Are the carried terms publishable as-is? Legacy duplicate rows
  /// can carry zero/negative/NaN price or quantities, max below min,
  /// MRP below price, or an out-of-range tax rate. Such a row must
  /// decode (so the picker can show/fix it) but never prefill, claim
  /// Selling, or be resent unchanged.
  bool get termsValid {
    bool positiveQty(String? v) {
      if (v == null) return false;
      try {
        return catalogScaled(v, whole: 15, scale: 3) > BigInt.zero;
      } on FormatException {
        return false;
      }
    }

    final price = unitPrice;
    if (price == null) return false;
    try {
      if (catalogScaled(price, whole: 14, scale: 4) <= BigInt.zero) {
        return false;
      }
    } on FormatException {
      return false;
    }
    if (!positiveQty(packSize) ||
        !positiveQty(minOrderQty) ||
        !positiveQty(stepQty)) {
      return false;
    }
    if (maxOrderQty != null &&
        (!positiveQty(maxOrderQty) ||
            catalogScaled(maxOrderQty!, whole: 15, scale: 3) <
                catalogScaled(minOrderQty!, whole: 15, scale: 3))) {
      return false;
    }
    if (taxRateBps == null || taxRateBps! < 0 || taxRateBps! > 10000) {
      return false;
    }
    if (mrpPaise != null) {
      final mrp = BigInt.tryParse(mrpPaise!);
      if (mrp == null || mrp <= BigInt.zero) return false;
      // MRP paise must cover the unit price in paise (price scale 4).
      final pricePaiseScaled =
          catalogScaled(price, whole: 14, scale: 4) * BigInt.from(100);
      if (mrp * BigInt.from(10000) < pricePaiseScaled) return false;
    }
    return true;
  }

  /// Backend stock truth for this listing (SUFFICIENT / OUT_OF_STOCK /
  /// UNVERIFIED). Null on a legacy row: unknown, never "in stock".
  final String? stockStatus;

  /// GST truth carried on the listing state itself (backend
  /// MasterListingState): whether this supplier's GST is verified and
  /// the backend default rate. Null on a legacy row: unknown, so the
  /// sheet must not guess an 18% default.
  final bool? gstVerified;
  final int? defaultTaxRateBps;

  /// Admin lock across every unit row for this product
  /// (REJECTED / SUSPENDED / ARCHIVED / PENDING), or null when no
  /// admin decision locks it. SUSPENDED/ARCHIVED always block ON;
  /// REJECTED/PENDING block unless repricing the already-approved
  /// same unit. Null on a legacy row: unknown, backend still gates.
  final String? adminLockStatus;

  bool get adminLocked =>
      adminLockStatus == 'SUSPENDED' || adminLockStatus == 'ARCHIVED';

  /// Would the admin lock block turning ON / saving [unitCode]?
  /// Mirrors the backend publish gate exactly.
  bool adminLockBlocks(String? unitCode) {
    if (adminLockStatus == null) return false;
    if (adminLocked) return true;
    // PENDING duplicate blocks writes until review finishes.
    if (adminLockStatus == 'PENDING') return true;
    // REJECTED: repricing the approved ON row in its own unit is not
    // a sidestep; every other unit (and OFF -> ON) is.
    return !(on && unitCode != null && unitCode == this.unitCode);
  }

  /// Toggle-response readiness. Null in picker rows (the page carries
  /// supplier readiness instead) and on legacy replies.
  final MasterReadiness? readiness;

  factory MasterListing.fromJson(Object? input) {
    final data = catalogObject(input);
    if (data['on'] is! bool) {
      throw const FormatException('Invalid master listing state');
    }
    final stock = data['stockStatus'];
    if (stock != null &&
        stock != 'SUFFICIENT' &&
        stock != 'OUT_OF_STOCK' &&
        stock != 'UNVERIFIED') {
      throw const FormatException('Invalid master stock state');
    }
    final lock = data['adminLockStatus'];
    if (lock != null &&
        lock != 'REJECTED' &&
        lock != 'SUSPENDED' &&
        lock != 'ARCHIVED' &&
        lock != 'PENDING') {
      throw const FormatException('Invalid admin lock state');
    }
    final gst = data['gstVerified'];
    if (gst != null && gst is! bool) {
      throw const FormatException('Invalid listing GST state');
    }
    // Legacy duplicate rows may carry invalid terms (zero/negative/
    // NaN price or quantities, out-of-range tax). Decode them raw so
    // one bad duplicate cannot blank the whole picker; termsValid
    // gates prefill/Selling/resend. A non-string term is still a
    // contract break.
    String? rawTerm(String key) {
      final value = data[key];
      if (value == null) return null;
      if (value is! String || value.isEmpty || value.length > 40) {
        throw const FormatException('Invalid master listing terms');
      }
      return value;
    }

    int? rawTax() {
      final value = data['taxRateBps'];
      if (value == null) return null;
      if (value is! int) {
        throw const FormatException('Invalid master listing tax');
      }
      return value;
    }

    return MasterListing(
      id: catalogId(data['id']),
      on: data['on'] as bool,
      version: catalogInt(data['version']),
      unitCode: data['unitCode'] == null
          ? null
          : catalogString(data['unitCode'], max: 20),
      unitPrice: rawTerm('unitPrice'),
      minOrderQty: rawTerm('minOrderQty'),
      packSize: rawTerm('packSize'),
      stepQty: rawTerm('stepQty'),
      maxOrderQty: rawTerm('maxOrderQty'),
      mrpPaise: rawTerm('mrpPaise'),
      status: data['status'] == null
          ? null
          : catalogString(data['status'], max: 20),
      taxRateBps: rawTax(),
      taxInclusive: data['taxInclusive'] == null
          ? null
          : data['taxInclusive'] is bool
              ? data['taxInclusive'] as bool
              : throw const FormatException('Invalid master tax flag'),
      stockStatus: stock as String?,
      gstVerified: gst as bool?,
      defaultTaxRateBps: data['defaultTaxRateBps'] == null
          ? null
          : catalogInt(data['defaultTaxRateBps'], max: 10000),
      adminLockStatus: lock as String?,
      readiness: MasterReadiness.fromJson(data['readiness']),
    );
  }

  MasterListing copyWith({
    bool? on,
    int? version,
    MasterReadiness? readiness,
  }) =>
      MasterListing(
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
        stockStatus: readiness?.stockStatus ?? stockStatus,
        gstVerified: readiness?.gstVerified ?? gstVerified,
        defaultTaxRateBps: readiness?.defaultTaxRateBps ?? defaultTaxRateBps,
        adminLockStatus: adminLockStatus,
        readiness: readiness ?? this.readiness,
        status: status,
        maxOrderQty: maxOrderQty,
        mrpPaise: mrpPaise,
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
    this.hasApprovedPhotoKnown = true,
    this.productActive,
    bool? gstVerified,
    int? defaultTaxRateBps,
    this.myListing,
    this.myListings = const [],
    this.myListingsTruncated = false,
    this.allowedUnitCodesTruncated = false,
  })  : _gstVerified = gstVerified,
        _defaultTaxRateBps = defaultTaxRateBps;
  final String id, name, code, categoryId, categoryName;
  final String? categorySlug, brandId, brandName, brandSlug;
  final String? coverImageId, imageUrl;

  /// Backend `hasApprovedPhoto`: turning ON publishes at once, so the
  /// master must already carry an admin-approved photo. Explicit false
  /// blocks ON in the picker; a legacy flat row without the flag is
  /// unknown (true here) and the backend gate still decides.
  final bool hasApprovedPhoto;

  /// Whether [hasApprovedPhoto] is backend truth or a legacy-row
  /// guess. Unknown photo state must never support a "Selling" claim.
  final bool hasApprovedPhotoKnown;

  /// Backend `productActive` (master + category + family all live).
  /// Null on a legacy row: unknown, never assumed active for a
  /// "Selling" claim.
  final bool? productActive;

  final bool? _gstVerified;
  final int? _defaultTaxRateBps;
  final List<String> allowedUnitCodes;
  final MasterListing? myListing;

  /// Every listing row for this product, one entry per unit row the
  /// backend sent in `myListings` (legacy duplicate rows included).
  /// Unit switches, prefill and CAS must use the row for the chosen
  /// unit from here, never carry the preferred row's terms/version
  /// across units. Empty only when the supplier has no row at all
  /// (or a legacy reply carried neither field).
  final List<MasterListing> myListings;

  /// Backend caps disclosed, never silent: more duplicate rows exist
  /// than [myListings] shows, or more allowed units than
  /// [allowedUnitCodes] shows. The picker says so instead of implying
  /// the visible rows/units are all of them.
  final bool myListingsTruncated;
  final bool allowedUnitCodesTruncated;

  /// Any ON row wins: the preferred row may be an OFF sibling while
  /// another unit row is ON, and that must never read as OFF.
  bool get on => (myListing?.on ?? false) || myListings.any((x) => x.on);

  /// The customer-facing ON row (preferred when it is ON, else the
  /// first ON sibling), or null when nothing is ON.
  MasterListing? get onListing {
    if (myListing?.on ?? false) return myListing;
    for (final row in myListings) {
      if (row.on) return row;
    }
    return null;
  }

  /// Row whose price/terms the card shows: the ON row first, never an
  /// OFF preferred sibling's price beside an ON state.
  MasterListing? get displayListing =>
      onListing ?? myListing ?? (myListings.isEmpty ? null : myListings.first);

  /// The row a save in [unitCode] claims/prefills from: the ON row
  /// for that unit first (the customer-visible one), else the first
  /// row for that unit in wire order (backend reusable-row order).
  MasterListing? listingForUnit(String? unitCode) {
    if (unitCode == null) return null;
    MasterListing? first;
    MasterListing? approved;
    for (final row in myListings) {
      if (row.unitCode != unitCode) continue;
      if (row.on) return row;
      // Backend toggle target prefers the APPROVED row over an older
      // DRAFT duplicate; claim/prefill that same row.
      if (row.status == 'APPROVED') approved ??= row;
      first ??= row;
    }
    if (approved != null) return approved;
    // Legacy reply with only the singular field.
    if (first == null && myListing?.unitCode == unitCode) return myListing;
    return first;
  }

  /// Backend GST truth for this supplier. The listing state carries
  /// it (MasterListingState.gstVerified/defaultTaxRateBps) and wins
  /// over the product-level copy; either way the sheet may prefill a
  /// GST rate only when verified, using the backend default.
  /// Unverified or unknown means the supplier writes the rate
  /// explicitly, 0 included. Never default 18.
  bool? get gstVerified =>
      myListing?.gstVerified ??
      (myListings.isEmpty ? null : myListings.first.gstVerified) ??
      _gstVerified;
  int? get defaultTaxRateBps =>
      myListing?.defaultTaxRateBps ??
      (myListings.isEmpty ? null : myListings.first.defaultTaxRateBps) ??
      _defaultTaxRateBps;

  /// Admin lock on this product, from the listing state.
  String? get adminLockStatus =>
      myListing?.adminLockStatus ??
      (myListings.isEmpty ? null : myListings.first.adminLockStatus);

  /// GST percent the sheet may prefill for a listing with no saved
  /// rate: the backend default, and only for a verified supplier.
  /// Null means leave the field blank for an explicit entry.
  String? get prefillGstPercent =>
      gstVerified == true && defaultTaxRateBps != null
          ? catalogPercentFromBps(defaultTaxRateBps!)
          : null;

  MasterProduct withListing(MasterListing? listing,
          {List<MasterListing>? listings, bool? listingsTruncated}) =>
      MasterProduct(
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
        hasApprovedPhotoKnown: hasApprovedPhotoKnown,
        productActive: productActive,
        gstVerified: _gstVerified,
        defaultTaxRateBps: _defaultTaxRateBps,
        allowedUnitCodes: allowedUnitCodes,
        myListingsTruncated: listingsTruncated ?? myListingsTruncated,
        allowedUnitCodesTruncated: allowedUnitCodesTruncated,
        myListing: listing,
        // Toggle replies carry fresh per-unit rows; use them whole so
        // a later unit switch claims/prefills the target row, not a
        // stale pre-save sibling. Without them keep prior siblings,
        // replacing the saved row by id.
        myListings: listings ??
            (listing == null
                ? myListings
                : List.unmodifiable([
                    for (final row in myListings)
                      if (row.id != listing.id) row,
                    listing,
                  ])),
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
    bool? flag(String key) {
      final value = data[key];
      if (value == null) return null;
      if (value is! bool) {
        throw const FormatException('Invalid master product flag');
      }
      return value;
    }

    // Gallery-only cover: derive the path from the gallery cover id
    // itself. A flat legacy imageUrl with no cover id / explicit
    // approved-photo flag is unknown provenance and is dropped, and a
    // foreign coverImageUrl is never loaded.
    final cover = coverId != null
        ? '/api/v2/catalog/images/$coverId'
        : (hasPhoto == true &&
                data['imageUrl'] is String &&
                (data['imageUrl'] as String)
                    .startsWith('/api/v2/catalog/images/')
            ? data['imageUrl'] as String
            : null);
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
      imageUrl: cover,
      hasApprovedPhoto: (hasPhoto as bool?) ??
          (coverId != null || !data.containsKey('coverImageId')),
      hasApprovedPhotoKnown:
          hasPhoto != null || data.containsKey('coverImageId'),
      productActive: flag('productActive'),
      gstVerified: flag('gstVerified'),
      defaultTaxRateBps: data['defaultTaxRateBps'] == null
          ? null
          : catalogInt(data['defaultTaxRateBps'], max: 10000),
      allowedUnitCodes: _allowedUnits(data['allowedUnitCodes']),
      myListingsTruncated: flag('myListingsTruncated') ?? false,
      allowedUnitCodesTruncated: flag('allowedUnitCodesTruncated') ?? false,
      myListing: _preferredListing(data),
      myListings: _myListings(data),
    );
  }

  /// Per-unit rows from `myListings`. A present-but-garbled list is a
  /// contract break (never silently dropped, which would resurrect
  /// cross-unit price/version carry); a legacy reply with only the
  /// singular `myListing` yields that one row.
  static List<MasterListing> _myListings(Map<String, dynamic> data) {
    final raw = data['myListings'];
    if (raw == null) {
      final single = data['myListing'];
      return single == null
          ? const []
          : List.unmodifiable([_withTopReadiness(data, single)]);
    }
    if (raw is! List<dynamic> || raw.length > 500) {
      throw const FormatException('Invalid per-unit listing list');
    }
    final rows = [for (final row in raw) MasterListing.fromJson(row)];
    if (rows.map((x) => x.id).toSet().length != rows.length) {
      throw const FormatException('Duplicate per-unit listing identity');
    }
    return List.unmodifiable(rows);
  }

  static MasterListing _withTopReadiness(
      Map<String, dynamic> data, Object? row) {
    final listing = MasterListing.fromJson(row);
    if (listing.readiness != null) return listing;
    final readiness = MasterReadiness.fromJson(data['readiness']);
    if (readiness == null ||
        (readiness.listingId != null && readiness.listingId != listing.id)) {
      return listing;
    }
    return listing.copyWith(readiness: readiness);
  }

  /// Preferred row: the backend's `myListing` (matched into
  /// `myListings` by id so its per-unit readiness wins), else the ON
  /// row, else the first row. Null only with no rows at all.
  static MasterListing? _preferredListing(Map<String, dynamic> data) {
    final rows = _myListings(data);
    final single = data['myListing'];
    if (single != null) {
      final parsed = _withTopReadiness(data, single);
      for (final row in rows) {
        if (row.id == parsed.id) {
          return row.readiness == null && parsed.readiness != null
              ? row.copyWith(readiness: parsed.readiness)
              : row;
        }
      }
      return parsed;
    }
    for (final row in rows) {
      if (row.on) return row;
    }
    return rows.isEmpty ? null : rows.first;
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
      {this.truncated = false, this.supplierReadiness});
  final List<MasterProduct> items;
  final String? nextCursor;

  /// More rows exist beyond this page. With a null [nextCursor] this is
  /// a capped page: the picker must say so, never imply the list ended.
  final bool truncated;

  /// Page-level backend readiness (service area / delivery rate /
  /// hours / approval / GST). Null on a legacy page: unknown, so the
  /// picker must not claim an ON product is selling to customers.
  final MasterReadiness? supplierReadiness;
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
      supplierReadiness: input is Map<String, dynamic>
          ? MasterReadiness.fromJson(input['supplierReadiness'])
          : null,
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
  String Function(T item)? idOf,
}) async {
  final items = <T>[];
  final seen = <String>{};
  final seenIds = <String>{};
  String? cursor;
  for (var pageNo = 0; pageNo < 20; pageNo++) {
    final page = parse(await fetch(cursor));
    // Duplicate identity across pages is a contract break: the
    // complete list cannot be trusted (never silently deduped).
    if (idOf != null) {
      for (final item in page.items) {
        if (!seenIds.add(idOf(item))) {
          throw const FormatException('Duplicate identity across pages');
        }
      }
    }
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
