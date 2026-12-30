import 'dart:async';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import '../api/supplier_v21_api.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_catalog_models.dart';
import 'supplier_catalog_repository.dart';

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
  int _generation = 0;
  int _categoryGeneration = 0;
  // Failed saves keep the product snapshot: retry-all must still work
  // when the product is filtered/paged out of the current grid (no
  // orphan banner that retries nothing).
  final Map<String, _FailedSave> _failed = {};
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
      _loadingMore = false;
      _loadFailed = false;
      _loadMoreFailed = false;
      _searchTooLong = false;
      _failed.clear();
      _saving.clear();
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
        final next = page.nextCursor;
        final repeated = next != null && !_seenCursors.add(next);
        _cursor = repeated ? null : next;
        _truncatedNoCursor =
            repeated || (page.truncated && page.nextCursor == null);
        _loading = false;
      });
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
      setState(() => _browsingCategories = false);
      unawaited(_loadFirst());
    });
  }

  Future<void> _refresh() async {
    unawaited(_loadCategories());
    if (_tab == _PickerTab.all && _browsingCategories) return;
    await _loadFirst(keepItems: _items.isNotEmpty);
  }

  MasterToggleInput _offInput(MasterProduct product) {
    final listing = product.myListing;
    return MasterToggleInput(
      on: false,
      unitCode: listing?.unitCode ??
          (product.allowedUnitCodes.isEmpty
              ? 'PIECE'
              : product.allowedUnitCodes.first),
      packSize: listing?.packSize ?? '1',
      minOrderQty: listing?.minOrderQty ?? '1',
      stepQty: listing?.stepQty ?? '1',
      unitPrice: listing?.unitPrice ?? '1',
      taxRateBps: listing?.taxRateBps ?? 0,
      taxInclusive: listing?.taxInclusive ?? true,
      expectedVersion: listing?.version,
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
  /// Retry with the same terms can ever succeed.
  ({String message, bool retryable, bool refresh}) _saveFailure(
    Object error,
  ) {
    final strings = context.splyzo;
    final code = error is SupplierV21Exception ? error.code : null;
    return switch (code) {
      'LISTING_VERSION_CONFLICT' => (
          message: strings.pickerVersionChanged,
          retryable: false,
          refresh: true,
        ),
      'MASTER_PHOTO_REQUIRED' => (
          message: strings.pickerPhotoComingHelp,
          retryable: false,
          refresh: true,
        ),
      'LISTING_SUSPENDED' => (
          message: strings.pickerSuspended,
          retryable: false,
          refresh: true,
        ),
      'SUPPLIER_NOT_APPROVED' => (
          message: strings.pickerNotApproved,
          retryable: false,
          refresh: false,
        ),
      'CATEGORY_UNIT_NOT_ALLOWED' || 'UNIT_INACTIVE' || 'UNIT_REQUIRED' => (
          message: strings.pickerUnitNotAllowed,
          retryable: false,
          refresh: true,
        ),
      'PRODUCT_NOT_PUBLISHED' || 'NOT_FOUND' => (
          message: strings.pickerProductGone,
          retryable: false,
          refresh: true,
        ),
      _ => (
          message: strings.pickerSaveFailed,
          retryable: true,
          refresh: false,
        ),
    };
  }

  Future<void> _save(MasterProduct product, MasterToggleInput input) async {
    if (_saving.contains(product.id)) return;
    final supplierId = widget.supplierId;
    final repo = widget.repository;
    final strings = context.splyzo;
    setState(() => _saving.add(product.id));
    try {
      final listing = await repo.toggleMasterProduct(
        supplierId: supplierId,
        productId: product.id,
        input: input,
      );
      if (!_sameScope(supplierId, repo)) return;
      setState(() {
        _failed.remove(product.id);
        if (_tab == _PickerTab.my && !input.on) {
          _items = _items.where((x) => x.id != product.id).toList();
        } else {
          // listing is null only for OFF with no listing ever: the
          // product is simply not selling, no fabricated listing.
          _items = _selectedFirst([
            for (final item in _items)
              item.id == product.id ? item.withListing(listing) : item,
          ]);
        }
      });
      _showMessage(input.on ? strings.pickerSaved : strings.pickerStopped);
    } catch (error) {
      if (!_sameScope(supplierId, repo)) return;
      final failure = _saveFailure(error);
      setState(() {
        _failed[product.id] = _FailedSave(
          product: product,
          input: input,
          message: failure.message,
          retryable: failure.retryable,
        );
      });
      _showMessage(failure.message);
      if (failure.refresh) {
        // Stale version / photo / suspended: pull fresh state so the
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
    // Prefer the freshest copy on screen (new version/photo state);
    // fall back to the snapshot so filtered-out products still retry.
    final current =
        _items.where((x) => x.id == productId).firstOrNull ?? entry.product;
    if (entry.input.on && !current.hasApprovedPhoto) {
      setState(() {
        _failed[productId] = _FailedSave(
          product: current,
          input: entry.input,
          message: context.splyzo.pickerPhotoComingHelp,
          retryable: false,
        );
      });
      _showMessage(context.splyzo.pickerPhotoComingHelp);
      return;
    }
    final freshVersion =
        current.myListing?.version ?? entry.product.myListing?.version;
    await _save(
      current,
      entry.input.withExpectedVersion(freshVersion),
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
    return Column(
      key: const Key('supplier-picker'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.yourProducts,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        Text(
                          strings.pickerHelp,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('picker-refresh'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _loading && _items.isEmpty
                        ? null
                        : () => unawaited(_refresh()),
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(strings.refresh, maxLines: 1),
                  ),
                ],
              ),
              const SizedBox(height: 10),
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
              if (_tab == _PickerTab.my &&
                  (widget.onOpenStock != null ||
                      widget.onOpenDelivery != null)) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (widget.onOpenStock != null)
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('picker-open-stock'),
                          onPressed: widget.onOpenStock,
                          icon: const Icon(Icons.warehouse_outlined),
                          label: Text(strings.stock),
                        ),
                      ),
                    if (widget.onOpenStock != null &&
                        widget.onOpenDelivery != null)
                      const SizedBox(width: 10),
                    if (widget.onOpenDelivery != null)
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('picker-open-delivery'),
                          onPressed: widget.onOpenDelivery,
                          icon: const Icon(Icons.local_shipping_outlined),
                          label: Text(strings.deliveryAreas),
                        ),
                      ),
                  ],
                ),
              ],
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
              if (_failed.isNotEmpty) ...[
                const SizedBox(height: 10),
                BuildToCard(
                  key: const Key('picker-failed-banner'),
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: BuildToPalette.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${strings.pickerSomeNotSaved}\n'
                          '${_failed.values.map((x) => x.product.name).join(', ')}',
                        ),
                      ),
                      if (_failed.values.any((x) => x.retryable))
                        TextButton.icon(
                          key: const Key('picker-retry-all'),
                          onPressed: _retryingAll
                              ? null
                              : () => unawaited(_retryAll()),
                          icon: const Icon(Icons.replay_rounded),
                          label: Text(strings.pickerRetryAll),
                        ),
                      IconButton(
                        key: const Key('picker-failed-dismiss'),
                        tooltip: strings.cancel,
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(_failed.clear),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(child: _body(context)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: OutlinedButton.icon(
            key: const Key('picker-missing'),
            onPressed: () => unawaited(_missing()),
            icon: const Icon(Icons.help_outline_rounded),
            label: Text(strings.pickerMissingButton),
          ),
        ),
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
  Widget _categoryChips(BuildContext context) {
    final strings = context.splyzo;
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
      for (final category in _categories)
        ChoiceChip(
          key: Key('picker-chip-${category.id}'),
          label: Text(category.name),
          selected: _category?.id == category.id,
          onSelected: (_) => _chooseCategory(category),
        ),
    ];
    return SizedBox(
      height: 48,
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
              message: myEmpty
                  ? strings.pickerNoMyProductsHelp
                  : strings.tryAnotherProductName,
              icon: Icons.inventory_2_outlined,
              actionLabel: myEmpty
                  ? strings.pickerSeeAllProducts
                  : _category != null
                      ? strings.pickerAllProducts
                      : null,
              onAction: myEmpty
                  ? () => _switchTab(_PickerTab.all)
                  : _category != null
                      ? () => _chooseCategory(null)
                      : null,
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
                final columns = constraints.maxWidth >= 560
                    ? 3
                    : (constraints.maxWidth < 340 && scale > 1.4 ? 1 : 2);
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
                      mainAxisExtent: 276 * scale.clamp(1, 1.5),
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
              108 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.5),
        ),
        itemCount: _categories.length + 1,
        itemBuilder: (context, index) {
          final category = index == 0 ? null : _categories[index - 1];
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
                      maxLines: 2,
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
    final listing = product.myListing;
    final failed = _failed[product.id];
    final noPhoto = !product.hasApprovedPhoto;
    final saving = _saving.contains(product.id);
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
                height: 58,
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
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: BuildToPalette.danger),
                      ),
                    ),
                    if (failed.retryable)
                      TextButton(
                        key: Key('picker-retry-${product.id}'),
                        onPressed:
                            saving ? null : () => unawaited(_retry(product.id)),
                        child: Text(strings.retry),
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
              else if (product.on && listing?.unitPrice != null)
                Text(
                  '${catalogInr(listing!.unitPrice!)} / ${listing.unitCode ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                )
              else
                Text(
                  product.categoryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const Spacer(),
              Row(
                children: [
                  Icon(
                    product.on
                        ? Icons.check_circle_rounded
                        : Icons.pause_circle_outline_rounded,
                    size: 20,
                    color: product.on
                        ? BuildToPalette.success
                        : BuildToPalette.navy,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      product.on
                          ? strings.pickerSelling
                          : strings.pickerNotSelling,
                      maxLines: 1,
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
                      // No approved photo: ON is blocked with the
                      // reason on the card; OFF always stays possible.
                      onChanged: widget.canWrite && (product.on || !noPhoto)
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
  });
  final MasterProduct product;
  final MasterToggleInput input;
  final String message;
  final bool retryable;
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
  });
  final MasterProduct product;
  final SupplierCatalogRepository repository;
  final VoidCallback? onOpenStock;
  final VoidCallback? onOpenDelivery;

  @override
  State<_ToggleSheet> createState() => _ToggleSheetState();
}

class _ToggleSheetState extends State<_ToggleSheet> {
  late final _price = TextEditingController(
    text: widget.product.myListing?.unitPrice ?? '',
  );
  late final _min = TextEditingController(
    text: widget.product.myListing?.minOrderQty ?? '1',
  );
  late final _gst = TextEditingController(
    text: widget.product.myListing?.taxRateBps == null
        ? '18'
        : catalogPercentFromBps(widget.product.myListing!.taxRateBps!),
  );
  late String? _unit = widget.product.myListing?.unitCode ??
      (widget.product.allowedUnitCodes.isEmpty
          ? null
          : widget.product.allowedUnitCodes.first);
  late bool _gstIncluded = widget.product.myListing?.taxInclusive ?? true;
  String? _error;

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
      final input = MasterToggleInput(
        on: true,
        unitCode: _unit!,
        packSize: widget.product.myListing?.packSize ?? '1',
        minOrderQty: _min.text.trim(),
        stepQty: widget.product.myListing?.stepQty ?? '1',
        unitPrice: _price.text.trim(),
        taxRateBps: catalogTaxBasisPoints(_gst.text.trim()),
        taxInclusive: _gstIncluded,
        expectedVersion: widget.product.myListing?.version,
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
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.construction_rounded, size: 40),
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
                Text(strings.pickerChooseUnit),
              ],
            ),
            const SizedBox(height: 6),
            if (product.allowedUnitCodes.isEmpty)
              Text(
                strings.pickerNoUnit,
                key: const Key('picker-no-unit'),
                style: const TextStyle(color: BuildToPalette.danger),
              ),
            if (!product.hasApprovedPhoto)
              Text(
                strings.pickerPhotoComingHelp,
                key: const Key('picker-sheet-photo'),
                style: const TextStyle(color: BuildToPalette.danger),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                // Chosen unit first, then every other allowed unit.
                for (final unit in [
                  if (_unit != null && product.allowedUnitCodes.contains(_unit))
                    _unit!,
                  ...product.allowedUnitCodes.where((x) => x != _unit),
                ])
                  ChoiceChip(
                    key: Key('picker-unit-$unit'),
                    label: Text(unit),
                    selected: _unit == unit,
                    onSelected: (_) => setState(() => _unit = unit),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('picker-min'),
              controller: _min,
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
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.percent_rounded),
                labelText: strings.gstRate2,
              ),
            ),
            SwitchListTile(
              key: const Key('picker-gst-included'),
              contentPadding: EdgeInsets.zero,
              title: Text(strings.gstIncludedPrice),
              value: _gstIncluded,
              onChanged: (value) => setState(() => _gstIncluded = value),
            ),
            if (widget.onOpenStock != null) ...[
              const Divider(),
              Row(
                children: [
                  const Icon(Icons.warehouse_outlined),
                  const SizedBox(width: 8),
                  Expanded(child: Text(strings.pickerStockNote)),
                  TextButton(
                    key: const Key('picker-sheet-stock'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onOpenStock!();
                    },
                    child: Text(strings.pickerOpenStock),
                  ),
                ],
              ),
            ],
            if (widget.onOpenDelivery != null)
              Row(
                children: [
                  const Icon(Icons.local_shipping_outlined),
                  const SizedBox(width: 8),
                  Expanded(child: Text(strings.pickerDeliveryNote)),
                  TextButton(
                    key: const Key('picker-sheet-delivery'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onOpenDelivery!();
                    },
                    child: Text(strings.deliveryAreas),
                  ),
                ],
              ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                key: const Key('picker-sheet-error'),
                style: const TextStyle(color: BuildToPalette.danger),
              ),
            ],
            const SizedBox(height: 16),
            BuildToPrimaryButton(
              key: const Key('picker-sheet-save'),
              label: product.on
                  ? strings.pickerChangePrice
                  : strings.pickerStartSelling,
              icon: Icons.check_circle_outline_rounded,
              onPressed:
                  _unit == null || !product.hasApprovedPhoto ? null : _save,
            ),
          ],
        ),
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
