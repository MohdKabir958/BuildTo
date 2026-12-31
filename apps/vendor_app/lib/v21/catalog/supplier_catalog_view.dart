import 'dart:async';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import '../api/supplier_v21_api.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_catalog_models.dart';
import 'supplier_catalog_repository.dart';

/// Simple-words reason for the first backend readiness blocker, so an
/// ON-but-not-visible product says what to fix (and where) instead of
/// a generic warning with no reachable next step.
String? readinessBlockerMessage(SplyzoStrings strings, List<String> blockers) {
  for (final blocker in blockers) {
    final message = switch (blocker) {
      'OUT_OF_STOCK' || 'STOCK_UNVERIFIED' => strings.pickerCheckStock,
      'NO_SERVICE_AREA' || 'NO_DELIVERY_RATE' => strings.pickerCheckDelivery,
      'STORE_CLOSED' || 'HOURS_UNVERIFIED' => strings.pickerShopClosed,
      'GST_UNVERIFIED' ||
      'GST_SUPPLIER_UNVERIFIED' =>
        strings.pickerGstNotVerified,
      'NO_APPROVED_PHOTO' ||
      'MASTER_PHOTO_REQUIRED' =>
        strings.pickerPhotoComingHelp,
      'UNIT_INACTIVE' ||
      'UNIT_NOT_ALLOWED' ||
      'CATEGORY_UNIT_NOT_ALLOWED' =>
        strings.pickerUnitNotAllowed,
      'ADMIN_LOCKED' ||
      'LISTING_LOCKED' ||
      'LISTING_SUSPENDED' ||
      'LISTING_SUSPENDED_LOCKED' ||
      'LISTING_ARCHIVED_LOCKED' =>
        strings.pickerSuspended,
      'LISTING_PENDING_REVIEW' => strings.pickerAdminReviewPending,
      'LISTING_REJECTED_LOCKED' => strings.pickerAdminRejected,
      'LISTING_NOT_APPROVED' => strings.pickerListingNotApproved,
      'POLICY_UNVERIFIED' => strings.pickerPolicyUnverified,
      'COD_DISABLED' => strings.pickerCodDisabled,
      'SUPPLIER_NOT_APPROVED' => strings.pickerNotApproved,
      'LISTING_OFF' => strings.pickerNotSelling,
      'PRODUCT_INACTIVE' ||
      'PRODUCT_NOT_PUBLISHED' ||
      'CATEGORY_INACTIVE' ||
      'FAMILY_INACTIVE' ||
      'LISTING_NOT_YET_PUBLISHED' =>
        strings.pickerProductGone,
      'INVALID_PACK_SIZE' ||
      'INVALID_QUANTITY_RANGE' ||
      'INVALID_STEP_QTY' ||
      'INVALID_PRICE' ||
      'MRP_BELOW_PRICE' ||
      'INVALID_TAX_RATE' ||
      'INVALID_PRICE_TIERS' =>
        strings.pickerCheckTerms,
      // Every blocker gets words in the supplier's language; an
      // unrecognised code is a generic reason, never silence.
      _ => strings.pickerBlockerUnknown,
    };
    return message;
  }
  return null;
}

/// Simple-words admin lock reason, or null when not locked.
String? adminLockMessage(SplyzoStrings strings, String? lockStatus) =>
    switch (lockStatus) {
      'SUSPENDED' || 'ARCHIVED' => strings.pickerSuspended,
      'REJECTED' => strings.pickerAdminRejected,
      'PENDING' => strings.pickerAdminReviewPending,
      _ => null,
    };

/// Batch 9 product picker. The supplier cannot create a product, upload a
/// product photo or choose a category: ready master products are turned
/// ON/OFF and priced here. "My products" (already ON) comes first; "All
/// products" starts from category tiles, then a photo grid.
class SupplierCatalogView extends StatefulWidget {
  const SupplierCatalogView({
    super.key,
    required this.supplierId,
    required this.repository,
    required this.canWrite,
    this.onRecheckAccess,
    this.onOpenStock,
    this.onOpenDelivery,
  });
  final String supplierId;
  final SupplierCatalogRepository repository;
  final bool canWrite;
  final VoidCallback? onRecheckAccess;
  final VoidCallback? onOpenStock;
  final VoidCallback? onOpenDelivery;

  @override
  State<SupplierCatalogView> createState() => _SupplierCatalogViewState();
}

enum _PickerTab { my, all }

typedef _UnitDraft = ({String price, String min, String gst, bool included});

class _SupplierCatalogViewState extends State<SupplierCatalogView> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  _PickerTab _tab = _PickerTab.my;
  bool _browsingCategories = false;
  CatalogCategory? _category;
  List<CatalogCategory> _categories = const [];
  bool _categoriesLoading = true;
  bool _categoriesFailed = false;
  List<MasterProduct> _items = const [];
  String? _cursor;
  bool _truncatedNoCursor = false;
  // Page-level backend readiness; null until a page carries it, and
  // null means unknown (never claim an ON product is selling).
  MasterReadiness? _supplierReadiness;
  // PR144 pagination guard ported from the deleted exact picker: a
  // cursor seen before (even non-consecutively) stops paging instead
  // of looping forever on scroll.
  final _seenCursors = <String>{};
  bool _loading = true;
  bool _loadingMore = false;
  bool _loadFailed = false;
  bool _loadMoreFailed = false;
  bool _searchTooLong = false;
  bool _sheetOpen = false;
  bool _retryingAll = false;
  // New supplier (nothing ON yet) starts in All products once, so the
  // first screen is products to turn ON, not an empty My list.
  bool _autoAllChecked = false;
  int _generation = 0;
  int _categoryGeneration = 0;
  // Failed saves keep the product snapshot: retry-all must still work
  // when the product is filtered/paged out of the current grid (no
  // orphan banner that retries nothing).
  final Map<String, _FailedSave> _failed = {};
  // Banner dismiss hides the banner only; the failed saves (and their
  // card Retry buttons) stay until they succeed or are replaced.
  final Set<String> _dismissedFailedIds = {};
  // Sheet drafts survive dismiss/swipe per product+unit, so leaving
  // for Stock/Delivery or closing the sheet never loses typed terms.
  final Map<String, ({String? unit, Map<String, _UnitDraft> drafts})>
      _sheetDrafts = {};
  final Set<String> _saving = {};

  bool get _hasMore => _cursor != null;
  String get _keyword => _search.text.trim();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_loadCategories());
    unawaited(_loadFirst());
  }

  @override
  void didUpdateWidget(SupplierCatalogView old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId ||
        !identical(old.repository, widget.repository)) {
      // Full reset: nothing from the old supplier may stay on screen,
      // and in-flight loads/saves for it are generation-stale.
      _debounce?.cancel();
      _generation++;
      _categoryGeneration++;
      _search.clear();
      _tab = _PickerTab.my;
      _category = null;
      _browsingCategories = false;
      _categories = const [];
      _categoriesFailed = false;
      _items = const [];
      _cursor = null;
      _seenCursors.clear();
      _truncatedNoCursor = false;
      _supplierReadiness = null;
      _loadingMore = false;
      _loadFailed = false;
      _loadMoreFailed = false;
      _searchTooLong = false;
      _failed.clear();
      _dismissedFailedIds.clear();
      _sheetDrafts.clear();
      _saving.clear();
      _autoAllChecked = false;
      unawaited(_loadCategories());
      unawaited(_loadFirst());
    }
  }

  @override
  void dispose() {
    _generation++;
    _categoryGeneration++;
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loadingMore || !_hasMore || _loading) return;
    final pos = _scroll.position;
    if (pos.pixels > pos.maxScrollExtent - 400) unawaited(_loadMore());
  }

  bool _sameScope(String supplierId, SupplierCatalogRepository repo) =>
      mounted &&
      widget.supplierId == supplierId &&
      identical(widget.repository, repo);

  /// Selling (ON) products first, stable within each group.
  List<MasterProduct> _selectedFirst(List<MasterProduct> items) => [
        ...items.where((x) => x.on),
        ...items.where((x) => !x.on),
      ];

  /// Can customers actually see this ON product? True/false from
  /// backend readiness, null when readiness is unknown (legacy page).
  /// ON alone is never "Selling": stock, service area, delivery
  /// rate, shop hours, approval, photo and master-active all gate it.
  bool? _customerVisible(MasterProduct product) {
    // Exact ON row(s) only: the preferred myListing may be an OFF
    // sibling while another unit row is ON (or the reverse), and
    // its readiness/terms must not speak for the ON row.
    final onRows = [
      for (final row in product.myListings)
        if (row.on) row,
      if (product.myListings.isEmpty &&
          product.myListing != null &&
          product.myListing!.on)
        product.myListing!,
    ];
    if (onRows.isEmpty) return false;
    bool? result = false;
    for (final row in onRows) {
      final visible = _rowVisible(product, row);
      if (visible == true) return true;
      if (visible == null) result = null;
    }
    return result;
  }

  /// Blockers of the exact ON row(s), never an OFF preferred sibling.
  List<String> _onBlockers(MasterProduct product) => [
        for (final row in product.myListings)
          if (row.on &&
              (row.readiness?.listingId == null ||
                  row.readiness!.listingId == row.id))
            ...?row.readiness?.blockers,
        if (product.myListings.isEmpty && product.myListing?.on == true)
          ...?product.myListing!.readiness?.blockers,
      ];

  bool? _rowVisible(MasterProduct product, MasterListing listing) {
    // A suspended/archived admin lock stops selling in every unit,
    // whatever readiness last said.
    if (listing.adminLocked) return false;
    // "Selling" only from this listing's own backend readiness, which
    // is the only place geo/postal service area, delivery rate/tiers,
    // pack/MRP/tier validity, tax/GST, stock, hours and approval are
    // all known together. Page-level supplier readiness plus client
    // guesses about the rest must never add up to a Selling claim:
    // without per-listing readiness the truth is "Turned ON" (null),
    // unless a known blocker already proves not-visible (false).
    final readiness = listing.readiness;
    if (readiness == null ||
        (readiness.listingId != null && readiness.listingId != listing.id)) {
      if ((product.hasApprovedPhotoKnown && !product.hasApprovedPhoto) ||
          product.productActive == false ||
          !listing.termsValid ||
          listing.stockStatus == 'OUT_OF_STOCK' ||
          listing.adminLocked ||
          (listing.unitCode != null &&
              !product.allowedUnitCodesTruncated &&
              product.allowedUnitCodes.isNotEmpty &&
              !product.allowedUnitCodes.contains(listing.unitCode)) ||
          ((listing.taxRateBps ?? 0) > 0 && listing.gstVerified == false) ||
          (_supplierReadiness?.supplierBlockers.isNotEmpty ?? false)) {
        return false;
      }
      return null;
    }
    if (!readiness.customerVisibleNow || readiness.blockers.isNotEmpty) {
      return false;
    }
    // Defence in depth against a contradictory readiness object:
    // visible-now with no/invalid pack, step, minimum, price or tax
    // terms, unverified stock, or a disallowed unit is not Selling.
    bool positiveQty(String? v) {
      if (v == null) return false;
      try {
        return catalogScaled(v, whole: 15, scale: 3) > BigInt.zero;
      } on FormatException {
        return false;
      }
    }

    final price = listing.unitPrice;
    var priceOk = false;
    if (price != null) {
      try {
        priceOk = catalogScaled(price, whole: 14, scale: 4) > BigInt.zero;
      } on FormatException {
        priceOk = false;
      }
    }
    if (!priceOk ||
        !positiveQty(listing.packSize) ||
        !positiveQty(listing.stepQty) ||
        !positiveQty(listing.minOrderQty) ||
        listing.taxRateBps == null ||
        (listing.taxRateBps! > 0 && listing.gstVerified != true) ||
        listing.stockStatus != 'SUFFICIENT' ||
        readiness.stockStatus != 'SUFFICIENT' ||
        listing.unitCode == null ||
        !listing.termsValid ||
        (!product.allowedUnitCodesTruncated &&
            product.allowedUnitCodes.isNotEmpty &&
            !product.allowedUnitCodes.contains(listing.unitCode)) ||
        !product.hasApprovedPhoto ||
        listing.adminLocked) {
      return false;
    }
    // Unknown photo/active truth never supports Selling, even with
    // a visible-now readiness object.
    if (!product.hasApprovedPhotoKnown || product.productActive != true) {
      return null;
    }
    return true;
  }

  /// The exact row a save claims (id+version together): the target
  /// unit's own row from `myListings` when one exists, else the
  /// preferred/source row the picker holds (switching onto a unit
  /// with no row yet still CAS-guards the source against a concurrent
  /// change), else null for a true first ON. Version alone is never
  /// claimed: BAG v3 and KG v3 are different rows.
  MasterListing? _claimForUnit(MasterProduct product, String unitCode) =>
      product.listingForUnit(unitCode) ?? product.myListing;

  /// Row an OFF save claims: the ON row being stopped.
  MasterListing? _offClaim(MasterProduct product) {
    for (final row in product.myListings) {
      if (row.on) return row;
    }
    return product.myListing;
  }

  Future<void> _loadCategories() async {
    final generation = ++_categoryGeneration;
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    if (mounted) {
      setState(() {
        _categoriesLoading = true;
        _categoriesFailed = false;
      });
    }
    try {
      final rows = await repo.categories();
      if (!_sameScope(supplierId, repo) || generation != _categoryGeneration) {
        return;
      }
      setState(() {
        _categories = rows;
        _categoriesLoading = false;
      });
    } catch (_) {
      if (!_sameScope(supplierId, repo) || generation != _categoryGeneration) {
        return;
      }
      // Never swallowed: All-products still works, but the missing
      // type tiles are shown with a Retry (see _categoriesBanner).
      setState(() {
        _categoriesLoading = false;
        _categoriesFailed = true;
      });
    }
  }

  Future<MasterProductPage> _fetch(String? cursor) =>
      widget.repository.masterProducts(
        widget.supplierId,
        search: _keyword,
        // Search looks across every type; a chosen type only narrows
        // browsing, never silently hides search results.
        categoryId:
            _tab == _PickerTab.all && _keyword.isEmpty ? _category?.id : null,
        cursor: cursor,
        selectedOnly: _tab == _PickerTab.my,
      );

  Future<void> _loadFirst({bool keepItems = false}) async {
    final generation = ++_generation;
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _loadFailed = false;
      _loadMoreFailed = false;
      if (!keepItems) {
        _items = const [];
        _cursor = null;
        _seenCursors.clear();
        _truncatedNoCursor = false;
      }
    });
    try {
      final page = await _fetch(null);
      if (!_sameScope(supplierId, repo) || generation != _generation) return;
      setState(() {
        _items = _selectedFirst(page.items);
        // A first page starts a new paging sequence, refresh included:
        // the seen set resets here, on success only, so a refresh
        // returning the same nextCursor as before is not mistaken for
        // a repeated-cursor loop (which killed Load more), and a
        // failed refresh keeps the old items/cursor/seen untouched.
        _seenCursors.clear();
        final next = page.nextCursor;
        if (next != null) _seenCursors.add(next);
        _cursor = next;
        _truncatedNoCursor = page.truncated && page.nextCursor == null;
        // Assign unconditionally: a page without readiness (legacy /
        // rollback) clears stale readiness instead of letting an old
        // page keep claiming products are Selling.
        _supplierReadiness = page.supplierReadiness;
        _loading = false;
      });
      if (!_autoAllChecked &&
          _tab == _PickerTab.my &&
          _keyword.isEmpty &&
          page.items.isEmpty) {
        _autoAllChecked = true;
        // Straight to the product grid (ON first), not category tiles:
        // a new supplier's first job is turning products ON.
        setState(() {
          _tab = _PickerTab.all;
          _browsingCategories = false;
        });
        unawaited(_loadFirst());
      } else {
        _autoAllChecked = true;
      }
    } catch (_) {
      if (!_sameScope(supplierId, repo) || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
        // A failed refresh keeps the products already on screen.
        if (!keepItems) _items = const [];
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore || _loading) return;
    final generation = _generation;
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    try {
      final page = await _fetch(cursor);
      if (!_sameScope(supplierId, repo) || generation != _generation) return;
      final seen = _items.map((x) => x.id).toSet();
      setState(() {
        _items = _selectedFirst([
          ..._items,
          ...page.items.where((x) => seen.add(x.id)),
        ]);
        // A repeated cursor (even non-consecutive, PR144 guard) would
        // loop forever on scroll: stop and disclose instead of
        // fetching the same page silently.
        final next = page.nextCursor;
        final repeated =
            next != null && (next == cursor || !_seenCursors.add(next));
        _truncatedNoCursor =
            repeated || (page.truncated && page.nextCursor == null);
        _cursor = repeated ? null : next;
        // Assign unconditionally: a page without readiness (legacy /
        // rollback) clears stale readiness instead of letting an old
        // page keep claiming products are Selling.
        _supplierReadiness = page.supplierReadiness;
        _loadingMore = false;
      });
    } catch (_) {
      if (!_sameScope(supplierId, repo) || generation != _generation) return;
      setState(() {
        _loadingMore = false;
        _loadMoreFailed = true;
      });
    }
  }

  void _switchTab(_PickerTab tab) {
    if (_tab == tab) return;
    _debounce?.cancel();
    setState(() {
      _tab = tab;
      _browsingCategories = tab == _PickerTab.all && _keyword.isEmpty;
      if (tab == _PickerTab.my) _category = null;
    });
    if (_browsingCategories) {
      // Invalidate any in-flight product load so it cannot land
      // behind the type tiles and flip loading/error state.
      _generation++;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _loadFailed = false;
        _loadMoreFailed = false;
      });
    } else {
      unawaited(_loadFirst());
    }
  }

  void _chooseCategory(CatalogCategory? category) {
    // Re-tapping the already-chosen type (or All) is not a reload.
    if (!_browsingCategories && _category?.id == category?.id) return;
    _debounce?.cancel();
    setState(() {
      _category = category;
      _browsingCategories = false;
    });
    unawaited(_loadFirst());
  }

  void _backToCategories() {
    _debounce?.cancel();
    _generation++;
    setState(() {
      _category = null;
      _browsingCategories = _keyword.isEmpty;
      _loading = false;
      _loadingMore = false;
      _loadFailed = false;
      _loadMoreFailed = false;
    });
    if (!_browsingCategories) unawaited(_loadFirst());
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final tooLong = value.trim().length > 80;
    setState(() => _searchTooLong = tooLong);
    if (tooLong) return;
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      // One filter at a time: typing a search clears the category
      // chip, so the chip never looks active while search ignores it.
      setState(() {
        _browsingCategories = false;
        if (_keyword.isNotEmpty) _category = null;
      });
      unawaited(_loadFirst());
    });
  }

  Future<void> _refresh() async {
    unawaited(_loadCategories());
    if (_tab == _PickerTab.all && _browsingCategories) return;
    await _loadFirst(keepItems: _items.isNotEmpty);
  }

  MasterToggleInput _offInput(MasterProduct product) {
    final listing = _offClaim(product);
    // OFF must always work, even when the legacy row's terms are
    // invalid: never resend a zero/NaN term the validator rejects.
    String qty(String? value) {
      if (value == null) return '1';
      try {
        return catalogScaled(value, whole: 15, scale: 3) > BigInt.zero
            ? value
            : '1';
      } on FormatException {
        return '1';
      }
    }

    String price(String? value) {
      if (value == null) return '1';
      try {
        return catalogScaled(value, whole: 14, scale: 4) > BigInt.zero
            ? value
            : '1';
      } on FormatException {
        return '1';
      }
    }

    final tax = listing?.taxRateBps;
    return MasterToggleInput(
      on: false,
      unitCode: listing?.unitCode ??
          (product.allowedUnitCodes.isEmpty
              ? 'PIECE'
              : product.allowedUnitCodes.first),
      packSize: qty(listing?.packSize),
      minOrderQty: qty(listing?.minOrderQty),
      stepQty: qty(listing?.stepQty),
      unitPrice: price(listing?.unitPrice),
      taxRateBps: tax != null && tax >= 0 && tax <= 10000 ? tax : 0,
      taxInclusive: listing?.taxInclusive ?? true,
      expectedVersion: listing?.version,
      expectedListingId: listing?.id,
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggle(MasterProduct product, bool value) async {
    if (!widget.canWrite || _saving.contains(product.id)) return;
    if (value) {
      await _openSheet(product);
      return;
    }
    final strings = context.splyzo;
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        icon: const Icon(Icons.pause_circle_outline_rounded),
        title: Text(strings.pickerStopQuestion),
        content: Text('${product.name}\n${strings.pickerStopHelp}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            key: const Key('picker-stop-confirm'),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(strings.pickerStopSelling),
          ),
        ],
      ),
    );
    if (ok == true && _sameScope(supplierId, repo)) {
      await _save(product, _offInput(product));
    }
  }

  Future<void> _openSheet(MasterProduct product) async {
    if (!widget.canWrite || _saving.contains(product.id) || _sheetOpen) {
      return;
    }
    if (!product.hasApprovedPhoto) {
      // ON publishes at once and needs an approved photo; say so in
      // simple words instead of opening a sheet that must fail.
      // Turning OFF stays available on the switch.
      _showMessage(context.splyzo.pickerPhotoComingHelp);
      return;
    }
    final lockMessage =
        adminLockMessage(context.splyzo, product.adminLockStatus);
    if (!product.on && lockMessage != null) {
      // Admin lock: no unit can turn ON until admin decides again.
      // Say so instead of opening a sheet that must fail.
      _showMessage(lockMessage);
      return;
    }
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    _sheetOpen = true;
    try {
      final input = await showModalBottomSheet<MasterToggleInput>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _ToggleSheet(
          product: product,
          repository: widget.repository,
          onOpenStock: widget.onOpenStock,
          onOpenDelivery: widget.onOpenDelivery,
          initialUnit: _sheetDrafts[product.id]?.unit,
          initialDrafts: _sheetDrafts[product.id]?.drafts ?? const {},
          onDraftChanged: (unit, drafts) =>
              _sheetDrafts[product.id] = (unit: unit, drafts: drafts),
        ),
      );
      if (input != null && _sameScope(supplierId, repo)) {
        await _save(product, input);
      }
    } finally {
      _sheetOpen = false;
    }
  }

  /// Simple-words reason for a save failure, and whether tapping
  /// Retry with the same terms can ever succeed. A version conflict
  /// is retryable, but only after refetching the fresh listing
  /// version (needsFreshVersion): the entered terms are kept, the
  /// stale version is never resent, and the user is not left at a
  /// dead end re-typing the sheet.
  ({String message, bool retryable, bool refresh, bool needsFreshVersion})
      _saveFailure(
    Object error,
  ) {
    final strings = context.splyzo;
    final code = error is SupplierV21Exception ? error.code : null;
    final bareConflict = error is SupplierV21Exception &&
        error.statusCode == 409 &&
        code == null;
    if (code == 'LISTING_VERSION_CONFLICT' || bareConflict) {
      return (
        message: strings.pickerVersionChanged,
        retryable: true,
        refresh: false,
        needsFreshVersion: true,
      );
    }
    return switch (code) {
      'MASTER_PHOTO_REQUIRED' => (
          message: strings.pickerPhotoComingHelp,
          retryable: false,
          refresh: true,
          needsFreshVersion: false,
        ),
      'LISTING_SUSPENDED' ||
      'LISTING_SUSPENDED_LOCKED' ||
      'LISTING_ARCHIVED_LOCKED' ||
      'LISTING_LOCKED' =>
        (
          message: strings.pickerSuspended,
          retryable: false,
          refresh: true,
          needsFreshVersion: false,
        ),
      'LISTING_REJECTED_LOCKED' => (
          message: strings.pickerAdminRejected,
          retryable: false,
          refresh: true,
          needsFreshVersion: false,
        ),
      'LISTING_PENDING_REVIEW' => (
          message: strings.pickerAdminReviewPending,
          retryable: false,
          refresh: true,
          needsFreshVersion: false,
        ),
      'GST_SUPPLIER_UNVERIFIED' => (
          message: strings.pickerGstNotVerified,
          retryable: false,
          refresh: true,
          needsFreshVersion: false,
        ),
      'SUPPLIER_NOT_APPROVED' => (
          message: strings.pickerNotApproved,
          retryable: false,
          refresh: false,
          needsFreshVersion: false,
        ),
      'CATEGORY_UNIT_NOT_ALLOWED' || 'UNIT_INACTIVE' || 'UNIT_REQUIRED' => (
          message: strings.pickerUnitNotAllowed,
          retryable: false,
          refresh: true,
          needsFreshVersion: false,
        ),
      'PRODUCT_NOT_PUBLISHED' || 'NOT_FOUND' => (
          message: strings.pickerProductGone,
          retryable: false,
          refresh: true,
          needsFreshVersion: false,
        ),
      _ => (
          message: strings.pickerSaveFailed,
          retryable: true,
          refresh: false,
          needsFreshVersion: false,
        ),
    };
  }

  /// Fresh copy of one product from the server, searched by name and
  /// paged (repeat-guarded) until found. Null only when the search
  /// truly ends without it; a paging loop or endless search throws,
  /// so "not found" is never claimed from a partial look.
  Future<MasterProduct?> _fetchFreshProduct(MasterProduct product) async {
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    final keyword =
        product.name.length > 80 ? product.name.substring(0, 80) : product.name;
    // Browsing first, then My products: an ON product whose master
    // was deactivated leaves browsing but must still be refetchable
    // (turning it OFF always works on the backend).
    for (final selectedOnly in [false, true]) {
      final seenCursors = <String>{};
      String? cursor;
      for (var pageNo = 0; pageNo < 20; pageNo++) {
        final page = await repo.masterProducts(
          supplierId,
          search: keyword,
          cursor: cursor,
          limit: 50,
          selectedOnly: selectedOnly,
        );
        if (!_sameScope(supplierId, repo)) return null;
        if (mounted) {
          setState(() => _supplierReadiness = page.supplierReadiness);
        }
        for (final item in page.items) {
          if (item.id == product.id) return item;
        }
        final next = page.nextCursor;
        if (next == null) {
          if (page.truncated) {
            throw const FormatException('Fresh product search is capped');
          }
          break;
        }
        if (next == cursor || !seenCursors.add(next)) {
          throw const FormatException('Fresh product search looped');
        }
        cursor = next;
        if (pageNo == 19) {
          throw const FormatException('Fresh product search too large');
        }
      }
    }
    return null;
  }

  /// After a conflict, pull the fresh product so the card shows the
  /// truth beside the Retry button. Failure here never loses the
  /// retry: _retry refetches again before resending anything.
  Future<void> _refreshAfterConflict(MasterProduct product) async {
    try {
      final fresh = await _fetchFreshProduct(product);
      if (fresh == null || !mounted) return;
      setState(() {
        _items = _selectedFirst([
          for (final item in _items) item.id == fresh.id ? fresh : item,
        ]);
        final entry = _failed[fresh.id];
        if (entry != null && entry.needsFreshVersion) {
          _failed[fresh.id] = entry.copyWith(product: fresh);
        }
      });
    } catch (_) {
      // Keep the entered terms and the Retry button; retry refetches.
    }
  }

  Future<void> _save(MasterProduct product, MasterToggleInput input) async {
    if (_saving.contains(product.id)) return;
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    final strings = context.splyzo;
    setState(() => _saving.add(product.id));
    try {
      final result = await repo.toggleMasterProductResult(
        supplierId: supplierId,
        productId: product.id,
        input: input,
      );
      final listing = result.listing;
      if (!_sameScope(supplierId, repo)) return;
      setState(() {
        _failed.remove(product.id);
        _dismissedFailedIds.remove(product.id);
        _sheetDrafts.remove(product.id);
        if (_tab == _PickerTab.my && !input.on) {
          _items = _items.where((x) => x.id != product.id).toList();
        } else {
          // listing is null only for OFF with no listing ever: the
          // product is simply not selling, no fabricated listing.
          _items = _selectedFirst([
            for (final item in _items)
              item.id == product.id
                  ? item.withListing(listing,
                      listings: result.listings,
                      listingsTruncated: result.listingsTruncated)
                  : item,
          ]);
        }
      });
      // "Customers can see it" only when backend readiness says so;
      // ON-but-blocked and readiness-unknown get truthful messages.
      final savedProduct = _items.where((x) => x.id == product.id).firstOrNull;
      final savedMessage = !input.on
          ? strings.pickerStopped
          : switch (listing?.readiness == null ||
                  savedProduct == null ||
                  !savedProduct.hasApprovedPhotoKnown ||
                  savedProduct.productActive != true
              ? null
              : listing!.readiness!.customerVisibleNow &&
                  listing.readiness!.blockers.isEmpty) {
              true => strings.pickerSaved,
              false => readinessBlockerMessage(
                      strings, listing!.readiness!.blockers) ??
                  strings.pickerSavedNotVisible,
              null => strings.pickerSavedOn,
            };
      _showMessage(result.priceTiersRetired > 0
          ? '$savedMessage ${strings.pickerTiersRetired}'
          : savedMessage);
    } catch (error) {
      if (!_sameScope(supplierId, repo)) return;
      final failure = _saveFailure(error);
      setState(() {
        // A fresh failure re-shows the banner even if an older one
        // for this product was dismissed.
        _dismissedFailedIds.remove(product.id);
        _failed[product.id] = _FailedSave(
          product: product,
          input: input,
          message: failure.message,
          retryable: failure.retryable,
          needsFreshVersion: failure.needsFreshVersion,
        );
      });
      _showMessage(failure.message);
      if (failure.needsFreshVersion) {
        // Conflict: refetch the fresh listing beside the kept terms;
        // Retry then resends with the fresh version for that unit.
        unawaited(_refreshAfterConflict(product));
      } else if (failure.refresh) {
        // Photo / suspended / unit / gone: pull fresh state so the
        // card shows the truth; the old terms are never resent as-is.
        unawaited(_loadFirst(keepItems: _items.isNotEmpty));
      }
    } finally {
      if (mounted) setState(() => _saving.remove(product.id));
    }
  }

  Future<void> _retry(String productId) async {
    final entry = _failed[productId];
    if (entry == null || !entry.retryable || _saving.contains(productId)) {
      return;
    }
    var current =
        _items.where((x) => x.id == productId).firstOrNull ?? entry.product;
    final strings = context.splyzo;
    if (entry.needsFreshVersion) {
      // Conflict retry: refetch first, always. Resending the stale
      // version would just 409 again; if the refetch fails, keep the
      // entered terms and the Retry button instead of guessing.
      final supplierId = widget.supplierId;
      final repo = widget.repository;
      MasterProduct? fresh;
      try {
        fresh = await _fetchFreshProduct(entry.product);
      } catch (_) {
        if (_sameScope(supplierId, repo)) {
          _showMessage(strings.pickerLoadFailed);
        }
        return;
      }
      if (!_sameScope(supplierId, repo)) return;
      if (fresh == null) {
        setState(() {
          _failed[productId] = entry.copyWith(
            message: strings.pickerProductGone,
            retryable: false,
            needsFreshVersion: false,
          );
        });
        _showMessage(strings.pickerProductGone);
        return;
      }
      current = fresh;
      setState(() {
        _items = _selectedFirst([
          for (final item in _items) item.id == fresh!.id ? fresh : item,
        ]);
      });
    }
    if (entry.input.on && !current.hasApprovedPhoto) {
      setState(() {
        _failed[productId] = _FailedSave(
          product: current,
          input: entry.input,
          message: strings.pickerPhotoComingHelp,
          retryable: false,
        );
      });
      _showMessage(strings.pickerPhotoComingHelp);
      return;
    }
    // Fresh exact-row CAS claim (target-unit row, else source row;
    // ON row for OFF): never resend the stale id+version, and never
    // pair a fresh version with the old row's id.
    final claim = entry.input.on
        ? _claimForUnit(current, entry.input.unitCode)
        : _offClaim(current);
    await _save(
      current,
      entry.input.withCas(claim?.id, claim?.version),
    );
  }

  Future<void> _retryAll() async {
    if (_retryingAll) return;
    _retryingAll = true;
    try {
      for (final id in _failed.keys.toList()) {
        if (!mounted) return;
        await _retry(id);
      }
    } finally {
      _retryingAll = false;
    }
  }

  Future<void> _missing() async {
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    final strings = context.splyzo;
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MissingSheet(
        repository: widget.repository,
        supplierId: widget.supplierId,
      ),
    );
    if (sent == true && _sameScope(supplierId, repo)) {
      _showMessage(strings.pickerRequestSent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.splyzo;
    final visibleFailed = [
      for (final e in _failed.entries)
        if (!_dismissedFailedIds.contains(e.key)) e
    ];
    return Column(
      key: const Key('supplier-picker'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Chrome is capped and scrolls at large text / with the
        // failed banner, so the grid always keeps most of the screen.
        ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.45),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // No duplicate heading: the Products tab already
                  // titles this screen. Refresh and missing-product
                  // are labelled buttons below the tabs, never
                  // icon-only with the meaning hidden in a tooltip
                  // a low-literacy supplier cannot discover. They
                  // wrap (labels wrap too) instead of squeezing
                  // the search or overflowing a small screen /
                  // large text, and the tabs stay reachable first.
                  TextField(
                    key: const Key('picker-search'),
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      labelText: strings.pickerSearch,
                      hintText: strings.eGCementSteelSand,
                      errorText:
                          _searchTooLong ? strings.pickerSearchTooLong : null,
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              key: const Key('picker-search-clear'),
                              tooltip: strings.clearSearch,
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _search.clear();
                                _onSearchChanged('');
                              },
                            ),
                    ),
                    onChanged: _onSearchChanged,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _TabButton(
                          buttonKey: const Key('picker-tab-my'),
                          icon: Icons.check_circle_outline_rounded,
                          label: strings.pickerMyProducts,
                          selected: _tab == _PickerTab.my,
                          onPressed: () => _switchTab(_PickerTab.my),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _TabButton(
                          buttonKey: const Key('picker-tab-all'),
                          icon: Icons.grid_view_rounded,
                          label: strings.pickerAllProducts,
                          selected: _tab == _PickerTab.all,
                          onPressed: () => _switchTab(_PickerTab.all),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('picker-refresh'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: _loading && _items.isEmpty
                            ? null
                            : () => unawaited(_refresh()),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(strings.refresh),
                      ),
                      OutlinedButton.icon(
                        key: const Key('picker-missing'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: () => unawaited(_missing()),
                        icon: const Icon(Icons.help_outline_rounded),
                        label: Text(strings.pickerMissingButton),
                      ),
                    ],
                  ),
                  if (!widget.canWrite) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.visibility_outlined, size: 18),
                        const SizedBox(width: 6),
                        Expanded(child: Text(strings.pickerViewOnly)),
                      ],
                    ),
                  ],
                  if (visibleFailed.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    BuildToCard(
                        key: const Key('picker-failed-banner'),
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: BuildToPalette.danger,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    // Cap names so the banner never squeezes
                                    // the Retry button off a small screen.
                                    '${strings.pickerSomeNotSaved}\n'
                                    '${visibleFailed.take(2).map((e) => e.value.product.name).join(', ')}'
                                    '${visibleFailed.length > 2 ? ' +${visibleFailed.length - 2}' : ''}',
                                  ),
                                ),
                                IconButton(
                                  key: const Key('picker-failed-dismiss'),
                                  tooltip: strings.cancel,
                                  icon: const Icon(Icons.close_rounded),
                                  // Hide the banner only: Retry stays on the
                                  // card (and a new failure re-shows this).
                                  onPressed: () => setState(() =>
                                      _dismissedFailedIds.addAll(_failed.keys)),
                                ),
                              ],
                            ),
                            if (visibleFailed.any((e) => e.value.retryable))
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  key: const Key('picker-retry-all'),
                                  onPressed: _retryingAll
                                      ? null
                                      : () => unawaited(_retryAll()),
                                  icon: const Icon(Icons.replay_rounded),
                                  label: Text(strings.pickerRetryAll),
                                ),
                              ),
                          ],
                        )),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: _body(context)),
      ],
    );
  }

  Widget _categoriesBanner(BuildContext context) {
    final strings = context.splyzo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: BuildToCard(
        key: const Key('picker-categories-failed'),
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined, color: BuildToPalette.danger),
            const SizedBox(width: 8),
            Expanded(child: Text(strings.pickerCategoriesFailed)),
            TextButton.icon(
              key: const Key('picker-categories-retry'),
              onPressed: _categoriesLoading
                  ? null
                  : () => unawaited(_loadCategories()),
              icon: const Icon(Icons.replay_rounded),
              label: Text(strings.retry),
            ),
          ],
        ),
      ),
    );
  }

  /// Type chips stay visible in All-products even when the type list
  /// failed or the grid is empty, so a chosen type can always be
  /// cleared and is never a silent filter.
  /// Root types only in the grid: a parent tile already covers its
  /// whole subtree on the backend, so listing children beside parents
  /// would show the same products under two tiles. A category whose
  /// parent is missing from the loaded list (legacy/partial) is
  /// treated as a root so it never disappears.
  List<CatalogCategory> get _rootCategories {
    final ids = _categories.map((x) => x.id).toSet();
    return [
      for (final category in _categories)
        if (category.parentId == null || !ids.contains(category.parentId))
          category,
    ];
  }

  List<CatalogCategory> _childrenOf(String? parentId) => [
        for (final category in _categories)
          if (parentId != null && category.parentId == parentId) category,
      ];

  Widget _categoryChips(BuildContext context) {
    final strings = context.splyzo;
    // Roots, plus the chosen type's children (to narrow inside its
    // subtree) or its siblings when a child is chosen.
    final selected = _category;
    final chipCategories = <CatalogCategory>[
      // Selected type first: it is never scrolled off-screen.
      if (selected != null) selected,
      ..._rootCategories,
      if (selected != null) ..._childrenOf(selected.id),
      if (selected?.parentId != null) ..._childrenOf(selected!.parentId),
    ];
    final seenChipIds = <String>{};
    chipCategories.retainWhere((x) => seenChipIds.add(x.id));
    final chips = <Widget>[
      ChoiceChip(
        key: const Key('picker-category-back'),
        avatar: const Icon(Icons.apps_rounded, size: 18),
        label: Text(strings.pickerBackToCategories),
        selected: false,
        onSelected: (_) => _backToCategories(),
      ),
      ChoiceChip(
        key: const Key('picker-chip-all'),
        label: Text(strings.all),
        selected: _category == null,
        onSelected: (_) => _chooseCategory(null),
      ),
      if (_category != null && !_categories.any((x) => x.id == _category!.id))
        ChoiceChip(
          label: Text(_category!.name),
          selected: true,
          onSelected: (_) => _chooseCategory(null),
        ),
      for (final category in chipCategories)
        ChoiceChip(
          key: Key('picker-chip-${category.id}'),
          label: Text(category.name),
          selected: _category?.id == category.id,
          // Tapping the chosen chip again clears it back to All.
          onSelected: (_) =>
              _chooseCategory(_category?.id == category.id ? null : category),
        ),
    ];
    return SizedBox(
      height: 48 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.6),
      child: ListView.separated(
        key: const Key('picker-category-chips'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, index) => chips[index],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final strings = context.splyzo;
    if (_tab == _PickerTab.all && _browsingCategories) {
      return Column(
        children: [
          if (_categoriesFailed) _categoriesBanner(context),
          Expanded(child: _categoryGrid(context)),
        ],
      );
    }
    final Widget content;
    if (_loading && _items.isEmpty) {
      content = const Center(
        key: Key('picker-loading'),
        child: BuildToLoadingIndicator(),
      );
    } else if (_loadFailed && _items.isEmpty) {
      content = RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          key: const Key('picker-error'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            BuildToStatePanel(
              title: strings.catalogUnavailable,
              message: strings.pickerLoadFailed,
              icon: Icons.cloud_off_outlined,
              actionLabel: strings.retry,
              onAction: () => unawaited(_loadFirst()),
            ),
            if (widget.onRecheckAccess != null)
              OutlinedButton.icon(
                onPressed: widget.onRecheckAccess,
                icon: const Icon(Icons.verified_user_outlined),
                label: Text(strings.recheckSupplierPermissions),
              ),
          ],
        ),
      );
    } else if (_items.isEmpty) {
      final myEmpty = _tab == _PickerTab.my && _keyword.isEmpty;
      // My-products search miss: the product may exist in All with
      // the same keyword, so offer that jump (keyword carried over).
      final mySearchEmpty = _tab == _PickerTab.my && _keyword.isNotEmpty;
      content = RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          key: const Key('picker-empty'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            BuildToStatePanel(
              title: myEmpty
                  ? strings.pickerNoMyProducts
                  : strings.pickerNoProducts,
              // Honest empty state: unfiltered empty means no master
              // product is published yet, not a wrong search.
              message: myEmpty
                  ? strings.pickerNoMyProductsHelp
                  : (_keyword.isEmpty && _category == null)
                      ? strings.pickerNoMasterProductsHelp
                      : strings.tryAnotherProductName,
              icon: Icons.inventory_2_outlined,
              actionLabel: myEmpty || mySearchEmpty
                  ? strings.pickerSeeAllProducts
                  : _category != null
                      ? strings.pickerAllProducts
                      : null,
              onAction: myEmpty || mySearchEmpty
                  ? () => _switchTab(_PickerTab.all)
                  : _category != null
                      ? () => _chooseCategory(null)
                      : null,
            ),
            if (_keyword.isNotEmpty)
              TextButton.icon(
                key: const Key('picker-empty-clear-search'),
                onPressed: () {
                  _search.clear();
                  _onSearchChanged('');
                },
                icon: const Icon(Icons.close_rounded),
                label: Text(strings.clearSearch),
              ),
          ],
        ),
      );
    } else {
      content = Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(1);
                // One column on narrow screens or large text: two
                // squeezed cards are unreadable at 320px / 1.3 scale.
                final columns = constraints.maxWidth >= 560
                    ? 3
                    : (constraints.maxWidth < 340 || scale > 1.3 ? 1 : 2);
                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: GridView.builder(
                    key: const Key('picker-grid'),
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      mainAxisExtent: 284 * scale.clamp(1, 1.8) +
                          (_items.any((x) => _failed.containsKey(x.id))
                              ? 48 * scale.clamp(1, 1.8)
                              : 0),
                    ),
                    itemCount: _items.length,
                    itemBuilder: (context, index) =>
                        _card(context, _items[index]),
                  ),
                );
              },
            ),
          ),
          if (_loadFailed || _loadMoreFailed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(child: Text(strings.pickerLoadFailed)),
                  TextButton.icon(
                    key: const Key('picker-load-retry'),
                    onPressed: () => unawaited(
                      _loadMoreFailed
                          ? _loadMore()
                          : _loadFirst(keepItems: true),
                    ),
                    icon: const Icon(Icons.replay_rounded),
                    label: Text(strings.retry),
                  ),
                ],
              ),
            )
          else if (_truncatedNoCursor)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                key: const Key('picker-more-products'),
                children: [
                  const Icon(Icons.info_outline_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(strings.pickerMoreProducts)),
                ],
              ),
            )
          else if (_hasMore)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: OutlinedButton.icon(
                key: const Key('picker-load-more'),
                onPressed: _loadingMore ? null : () => unawaited(_loadMore()),
                icon: _loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.expand_more_rounded),
                label: Text(strings.loadMore),
              ),
            ),
        ],
      );
    }
    if (_tab != _PickerTab.all) return content;
    return Column(
      children: [
        _categoryChips(context),
        if (_categoriesFailed) _categoriesBanner(context),
        Expanded(child: content),
      ],
    );
  }

  Widget _categoryGrid(BuildContext context) {
    final strings = context.splyzo;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: GridView.builder(
        key: const Key('picker-categories'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent:
              108 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.8),
        ),
        itemCount: _rootCategories.length + 1,
        itemBuilder: (context, index) {
          final category = index == 0 ? null : _rootCategories[index - 1];
          return BuildToCard(
            padding: EdgeInsets.zero,
            child: InkWell(
              key: Key(
                category == null
                    ? 'picker-category-all'
                    : 'picker-category-${category.id}',
              ),
              borderRadius: BorderRadius.circular(16),
              onTap: () => _chooseCategory(category),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      category == null
                          ? Icons.grid_view_rounded
                          : Icons.category_outlined,
                      size: 26,
                      color: BuildToPalette.navy,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      category?.name ?? strings.pickerAllProducts,
                      maxLines: MediaQuery.textScalerOf(context).scale(1) > 1.3
                          ? 1
                          : 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _card(BuildContext context, MasterProduct product) {
    final strings = context.splyzo;
    final listing = product.displayListing;
    final failed = _failed[product.id];
    final noPhoto = !product.hasApprovedPhoto;
    final saving = _saving.contains(product.id);
    // Truthful selling state: ON + backend readiness, never ON alone.
    final visible = _customerVisible(product);
    // Admin lock shown when it blocks now: OFF products cannot turn
    // ON in any unit; a suspended/archived lock stops an ON product.
    // A rejected/pending sibling beside an approved ON row does not
    // stop that row selling, so it is not alarmed on the card.
    final lockMessage = (!product.on || (listing?.adminLocked ?? false))
        ? adminLockMessage(strings, product.adminLockStatus)
        : null;
    return BuildToCard(
      key: Key('picker-product-${product.id}'),
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.canWrite && !saving
            ? () => unawaited(_openSheet(product))
            : null,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                // Photo shrinks at large text so words keep the room.
                height:
                    MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 56 : 76,
                child: product.imageUrl == null
                    ? const Icon(
                        Icons.construction_rounded,
                        size: 44,
                        color: BuildToPalette.navy,
                      )
                    : Image.network(
                        widget.repository.client.origin
                            .resolve(product.imageUrl!)
                            .toString(),
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.construction_rounded,
                          size: 44,
                          color: BuildToPalette.navy,
                        ),
                      ),
              ),
              const SizedBox(height: 6),
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                product.brandName ?? product.categoryName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              if (failed != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: BuildToPalette.danger,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            failed.message,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(color: BuildToPalette.danger),
                          ),
                        ),
                      ],
                    ),
                    if (failed.retryable)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          key: Key('picker-retry-${product.id}'),
                          onPressed: saving
                              ? null
                              : () => unawaited(_retry(product.id)),
                          child: Text(strings.retry),
                        ),
                      ),
                  ],
                )
              else if (lockMessage != null)
                Row(
                  key: Key('picker-admin-lock-${product.id}'),
                  children: [
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: BuildToPalette.danger,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        lockMessage,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                )
              else if (noPhoto)
                Row(
                  key: Key('picker-photo-coming-${product.id}'),
                  children: [
                    const Icon(Icons.photo_outlined, size: 18),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        strings.pickerPhotoComing,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                )
              else if (product.on && listing != null && !listing.termsValid)
                Text(
                  strings.pickerCheckTerms,
                  key: Key('picker-invalid-terms-${product.id}'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else if (product.on && listing?.unitPrice != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${catalogInr(listing!.unitPrice!)} / ${listing.unitCode ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (visible == false)
                      Text(
                        readinessBlockerMessage(
                                strings, _onBlockers(product)) ??
                            strings.pickerNotVisibleHelp,
                        key: Key('picker-not-visible-${product.id}'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                )
              else
                // Brand/category already shown under the name; do not
                // repeat it as a second status line.
                const SizedBox.shrink(),
              if (product.myListingsTruncated ||
                  product.allowedUnitCodesTruncated)
                Text(
                  product.myListingsTruncated
                      ? strings.pickerMoreRowsExist
                      : strings.pickerMoreUnitsExist,
                  key: Key('picker-truncated-${product.id}'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const Spacer(),
              Row(
                children: [
                  Icon(
                    !product.on
                        ? Icons.pause_circle_outline_rounded
                        : visible == false
                            ? Icons.warning_amber_rounded
                            : Icons.check_circle_rounded,
                    size: 20,
                    color: !product.on
                        ? BuildToPalette.navy
                        : visible == true
                            ? BuildToPalette.success
                            : visible == false
                                ? BuildToPalette.warning
                                : BuildToPalette.navy,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      !product.on
                          ? strings.pickerNotSelling
                          : switch (visible) {
                              true => strings.pickerSelling,
                              false => strings.pickerOnNotVisible,
                              null => strings.pickerTurnedOn,
                            },
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (saving)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Switch(
                      key: Key('picker-switch-${product.id}'),
                      value: product.on,
                      // No photo or an admin lock: ON is blocked with
                      // the reason on the card; OFF always possible.
                      onChanged: widget.canWrite &&
                              (product.on || (!noPhoto && lockMessage == null))
                          ? (value) => unawaited(_toggle(product, value))
                          : null,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FailedSave {
  const _FailedSave({
    required this.product,
    required this.input,
    required this.message,
    required this.retryable,
    this.needsFreshVersion = false,
  });
  final MasterProduct product;
  final MasterToggleInput input;
  final String message;
  final bool retryable;

  /// Version conflict: retry must refetch the fresh listing version
  /// before resending the kept terms.
  final bool needsFreshVersion;

  _FailedSave copyWith({
    MasterProduct? product,
    String? message,
    bool? retryable,
    bool? needsFreshVersion,
  }) =>
      _FailedSave(
        product: product ?? this.product,
        input: input,
        message: message ?? this.message,
        retryable: retryable ?? this.retryable,
        needsFreshVersion: needsFreshVersion ?? this.needsFreshVersion,
      );
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });
  final Key buttonKey;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => selected
      ? FilledButton.icon(
          key: buttonKey,
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        )
      : OutlinedButton.icon(
          key: buttonKey,
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
}

/// Price/unit/minimum sheet shown when turning a product ON (and when
/// changing price). Stock and delivery stay on their own screens; this
/// sheet only links to them.
class _ToggleSheet extends StatefulWidget {
  const _ToggleSheet({
    required this.product,
    required this.repository,
    this.onOpenStock,
    this.onOpenDelivery,
    this.initialUnit,
    this.initialDrafts = const {},
    this.onDraftChanged,
  });
  final MasterProduct product;
  final SupplierCatalogRepository repository;
  final VoidCallback? onOpenStock;
  final VoidCallback? onOpenDelivery;
  final String? initialUnit;
  final Map<String, _UnitDraft> initialDrafts;
  final void Function(String? unit, Map<String, _UnitDraft> drafts)?
      onDraftChanged;

  @override
  State<_ToggleSheet> createState() => _ToggleSheetState();
}

class _ToggleSheetState extends State<_ToggleSheet> {
  // Terms are per unit. The sheet opens on the preferred row's unit
  // with that row's terms; switching unit prefills the TARGET unit
  // row's terms from `myListings`, or blanks the price when that unit
  // has no row yet. The source unit's price/minimum must never carry
  // across (a BAG price is not a KG price). Drafts typed in this
  // sheet are kept per unit, so switching away and back restores
  // exactly what was typed for that unit, nothing from another unit.
  final _price = TextEditingController();
  final _min = TextEditingController(text: '1');
  final _gst = TextEditingController();
  String? _unit;
  bool _gstIncluded = true;
  String? _error;
  late final Map<String, _UnitDraft> _drafts = {...widget.initialDrafts};

  MasterListing? get _targetRow => widget.product.listingForUnit(_unit);

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    // Reopen where the supplier left off; else the ON row's unit
    // (never an OFF preferred sibling), else the preferred row.
    _unit = (widget.initialUnit != null &&
                product.allowedUnitCodes.contains(widget.initialUnit)
            ? widget.initialUnit
            : null) ??
        product.onListing?.unitCode ??
        product.myListing?.unitCode ??
        (product.allowedUnitCodes.isEmpty
            ? null
            : product.allowedUnitCodes.first);
    _prefillFor(_unit);
  }

  /// Fill the fields for [unit] from its own row/draft only.
  void _prefillFor(String? unit) {
    final draft = unit == null ? null : _drafts[unit];
    if (draft != null) {
      _price.text = draft.price;
      _min.text = draft.min;
      _gst.text = draft.gst;
      _gstIncluded = draft.included;
      return;
    }
    final row = widget.product.listingForUnit(unit);
    // Invalid legacy terms never prefill: blank price / minimum 1
    // forces an explicit correct entry instead of resending bad terms.
    _price.text = row != null && row.termsValid ? row.unitPrice ?? '' : '';
    _min.text = row != null && row.termsValid ? row.minOrderQty ?? '1' : '1';
    // GST truth: a saved rate for this unit stays; a new rate is
    // prefilled only from the backend default for a GST-verified
    // supplier. Unverified/unknown leaves it blank for an explicit
    // entry (0 counts), never a silent 18 the backend must reject.
    _gst.text = row?.taxRateBps != null &&
            row!.taxRateBps! >= 0 &&
            row.taxRateBps! <= 10000
        ? catalogPercentFromBps(row.taxRateBps!)
        : widget.product.prefillGstPercent ?? '';
    _gstIncluded = row?.taxInclusive ?? true;
  }

  /// Hand the typed terms to the picker on every edit, so dismissing
  /// the sheet (swipe/back) or leaving for Stock/Delivery keeps them.
  void _reportDraft() {
    final unit = _unit;
    if (unit != null) {
      _drafts[unit] = (
        price: _price.text,
        min: _min.text,
        gst: _gst.text,
        included: _gstIncluded,
      );
    }
    widget.onDraftChanged?.call(unit, Map.of(_drafts));
  }

  void _selectUnit(String unit) {
    if (unit == _unit) return;
    _reportDraft();
    setState(() {
      _unit = unit;
      _error = null;
      _prefillFor(unit);
    });
    // Remember the chosen unit without stashing its prefill as a
    // typed draft (server terms may still change under it).
    widget.onDraftChanged?.call(unit, Map.of(_drafts));
  }

  void _leaveFor(VoidCallback? open) {
    if (open == null) return;
    _reportDraft();
    Navigator.pop(context);
    open();
  }

  bool _lockBlocks(String? unit) {
    final product = widget.product;
    final lock = product.adminLockStatus;
    if (lock == null) return false;
    if (lock == 'SUSPENDED' || lock == 'ARCHIVED' || lock == 'PENDING') {
      return true;
    }
    final onSameUnit = product.myListings
            .any((r) => r.on && r.unitCode == unit) ||
        (product.myListing?.on == true && product.myListing!.unitCode == unit);
    return !onSameUnit;
  }

  @override
  void dispose() {
    _price.dispose();
    _min.dispose();
    _gst.dispose();
    super.dispose();
  }

  void _save() {
    final strings = context.splyzo;
    try {
      if (_unit == null) throw const FormatException('unit');
      if (_lockBlocks(_unit)) {
        setState(() =>
            _error = adminLockMessage(strings, widget.product.adminLockStatus));
        return;
      }
      final taxRateBps = catalogTaxBasisPoints(_gst.text.trim());
      if (taxRateBps > 0 && widget.product.gstVerified == false) {
        // Backend rejects a taxable rate without verified GST; say so
        // here instead of sending a save that must fail.
        setState(() => _error = strings.pickerGstNotVerified);
        return;
      }
      // CAS claim: target unit row when it exists, else the source
      // row held by the picker; pack/step come from the target row
      // only (restart at 1 for a unit with no row).
      final target = _targetRow;
      final claim = target ?? widget.product.myListing;
      final input = MasterToggleInput(
        on: true,
        unitCode: _unit!,
        packSize:
            target != null && target.termsValid ? target.packSize ?? '1' : '1',
        minOrderQty: _min.text.trim(),
        stepQty:
            target != null && target.termsValid ? target.stepQty ?? '1' : '1',
        unitPrice: _price.text.trim(),
        taxRateBps: taxRateBps,
        taxInclusive: _gstIncluded,
        expectedVersion: claim?.version,
        expectedListingId: claim?.id,
      );
      input.validate();
      Navigator.pop(context, input);
    } on FormatException catch (e) {
      setState(
        () => _error = e.message.toString().contains('GST')
            ? strings.enterGstRate0100
            : strings.pickerCheckPriceMin,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.splyzo;
    final product = widget.product;
    // Exact ON row(s) blockers, never an OFF preferred sibling.
    final onBlockers = <String>[
      for (final row in product.myListings)
        if (row.on &&
            (row.readiness?.listingId == null ||
                row.readiness!.listingId == row.id))
          ...?row.readiness?.blockers,
      if (product.myListings.isEmpty && product.myListing?.on == true)
        ...?product.myListing!.readiness?.blockers,
    ];
    // Save stays pinned below the scroll area: with keyboard open on
    // a small phone the main action must never scroll away.
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 64,
                        height: 64,
                        child: product.imageUrl == null
                            ? const Icon(Icons.construction_rounded, size: 40)
                            : Image.network(
                                widget.repository.client.origin
                                    .resolve(product.imageUrl!)
                                    .toString(),
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(
                                    Icons.construction_rounded,
                                    size: 40),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.name,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            Text(product.brandName ?? product.categoryName),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('picker-price'),
                    controller: _price,
                    onChanged: (_) => _reportDraft(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.currency_rupee_rounded),
                      labelText: strings.unitPrice,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.straighten_rounded, size: 20),
                      const SizedBox(width: 6),
                      Expanded(child: Text(strings.pickerChooseUnit)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (product.allowedUnitCodes.isEmpty)
                    Text(
                      strings.pickerNoUnit,
                      key: const Key('picker-no-unit'),
                      style: const TextStyle(color: BuildToPalette.danger),
                    )
                  // One warning at a time (first blocker): stacked red
                  // lines bury the price/unit job.
                  else if (!product.hasApprovedPhoto)
                    Text(
                      strings.pickerPhotoComingHelp,
                      key: const Key('picker-sheet-photo'),
                      style: const TextStyle(color: BuildToPalette.danger),
                    )
                  else if (adminLockMessage(strings, product.adminLockStatus) !=
                      null)
                    Text(
                      adminLockMessage(strings, product.adminLockStatus)!,
                      key: const Key('picker-sheet-admin-lock'),
                      style: const TextStyle(color: BuildToPalette.danger),
                    )
                  else if (product.myListingsTruncated)
                    Text(
                      strings.pickerMoreRowsExist,
                      key: const Key('picker-sheet-truncated-rows'),
                      style: const TextStyle(color: BuildToPalette.danger),
                    )
                  else if (product.allowedUnitCodesTruncated)
                    Text(
                      strings.pickerMoreUnitsExist,
                      key: const Key('picker-sheet-truncated-units'),
                      style: const TextStyle(color: BuildToPalette.danger),
                    )
                  else if (readinessBlockerMessage(strings, onBlockers) != null)
                    Text(
                      readinessBlockerMessage(strings, onBlockers)!,
                      key: const Key('picker-sheet-blocker'),
                      style: const TextStyle(color: BuildToPalette.danger),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      // Chosen unit first, then every other allowed unit.
                      for (final unit in [
                        if (_unit != null &&
                            product.allowedUnitCodes.contains(_unit))
                          _unit!,
                        ...product.allowedUnitCodes.where((x) => x != _unit),
                      ])
                        ChoiceChip(
                          key: Key('picker-unit-$unit'),
                          label: Text(unit),
                          selected: _unit == unit,
                          // Admin-locked units cannot be chosen; the lock
                          // reason is shown above the chips.
                          onSelected: _lockBlocks(unit)
                              ? null
                              : (_) => _selectUnit(unit),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('picker-min'),
                    controller: _min,
                    onChanged: (_) => _reportDraft(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.shopping_basket_outlined),
                      labelText: strings.minimumOrder2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('picker-gst'),
                    controller: _gst,
                    onChanged: (_) => _reportDraft(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.percent_rounded),
                      labelText: strings.gstRate2,
                      helperText: product.gstVerified == false
                          ? strings.pickerGstNotVerified
                          : _targetRow?.taxRateBps == null &&
                                  product.prefillGstPercent != null
                              ? strings.pickerGstVerifiedFilled
                              : _targetRow?.taxRateBps == null
                                  ? strings.pickerGstEnterRate
                                  : null,
                      helperMaxLines: 3,
                    ),
                  ),
                  SwitchListTile(
                    key: const Key('picker-gst-included'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(strings.gstIncludedPrice),
                    value: _gstIncluded,
                    onChanged: (value) {
                      setState(() => _gstIncluded = value);
                      _reportDraft();
                    },
                  ),
                  // Real links, not dead notes: the draft is kept by
                  // the picker, so leaving and coming back is safe.
                  const Divider(),
                  if (widget.onOpenStock != null)
                    ListTile(
                      key: const Key('picker-open-stock'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.warehouse_outlined),
                      title: Text(strings.pickerOpenStock),
                      subtitle: Text(strings.pickerStockNote),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _leaveFor(widget.onOpenStock),
                    )
                  else
                    Row(children: [
                      const Icon(Icons.warehouse_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(strings.pickerStockNote)),
                    ]),
                  if (widget.onOpenDelivery != null)
                    ListTile(
                      key: const Key('picker-open-delivery'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.local_shipping_outlined),
                      title: Text(strings.deliveryAreas),
                      subtitle: Text(strings.pickerDeliveryNote),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _leaveFor(widget.onOpenDelivery),
                    )
                  else
                    Row(children: [
                      const Icon(Icons.local_shipping_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(strings.pickerDeliveryNote)),
                    ]),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      key: const Key('picker-sheet-error'),
                      style: const TextStyle(color: BuildToPalette.danger),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              MediaQuery.viewInsetsOf(context).bottom + 16,
            ),
            child: BuildToPrimaryButton(
              key: const Key('picker-sheet-save'),
              label: product.on
                  ? strings.pickerChangePrice
                  : strings.pickerStartSelling,
              icon: Icons.check_circle_outline_rounded,
              onPressed: _unit == null ||
                      !product.hasApprovedPhoto ||
                      _lockBlocks(_unit)
                  ? null
                  : _save,
            ),
          ),
        ],
      ),
    );
  }
}

/// Missing-product request sheet: name + optional brand/size only, sent
/// through the existing sourcing suggestion flow for the team to add.
class _MissingSheet extends StatefulWidget {
  const _MissingSheet({required this.repository, required this.supplierId});
  final SupplierCatalogRepository repository;
  final String supplierId;

  @override
  State<_MissingSheet> createState() => _MissingSheetState();
}

class _MissingSheetState extends State<_MissingSheet> {
  final _name = TextEditingController();
  final _note = TextEditingController();
  // One key per sheet: a retry after a network failure replays the same
  // request instead of creating a duplicate.
  final String _key =
      'supplier-picker-${DateTime.now().microsecondsSinceEpoch}';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    final strings = context.splyzo;
    if (_name.text.trim().length < 2) {
      setState(() => _error = strings.pickerWriteName);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.requestMissingProduct(
        supplierId: widget.supplierId,
        name: _name.text,
        note: _note.text,
        idempotencyKey: _key,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = strings.pickerRequestFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.splyzo;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.help_outline_rounded, size: 28),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.pickerMissingTitle,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(strings.pickerMissingHelp),
            const SizedBox(height: 16),
            TextField(
              key: const Key('picker-missing-name'),
              controller: _name,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.inventory_2_outlined),
                labelText: strings.pickerMissingName,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('picker-missing-note'),
              controller: _note,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.label_outline_rounded),
                labelText: strings.pickerMissingNote,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                key: const Key('picker-missing-error'),
                style: const TextStyle(color: BuildToPalette.danger),
              ),
            ],
            const SizedBox(height: 16),
            BuildToPrimaryButton(
              key: const Key('picker-missing-send'),
              label: strings.pickerSendRequest,
              icon: Icons.send_outlined,
              busy: _busy,
              onPressed: _busy ? null : () => unawaited(_send()),
            ),
          ],
        ),
      ),
    );
  }
}
