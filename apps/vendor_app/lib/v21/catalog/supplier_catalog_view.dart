import 'dart:async';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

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
  List<MasterProduct> _items = const [];
  String? _cursor;
  // PR144 pagination guard ported from the deleted exact picker: a
  // cursor seen before (even non-consecutively) stops paging instead
  // of looping forever on scroll.
  final _seenCursors = <String>{};
  bool _loading = true;
  bool _loadingMore = false;
  bool _loadFailed = false;
  int _generation = 0;
  final Map<String, MasterToggleInput> _failed = {};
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
      _search.clear();
      _tab = _PickerTab.my;
      _category = null;
      _browsingCategories = false;
      _failed.clear();
      unawaited(_loadCategories());
      unawaited(_loadFirst());
    }
  }

  @override
  void dispose() {
    _generation++;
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

  Future<void> _loadCategories() async {
    try {
      final rows = await widget.repository.categories();
      if (mounted) setState(() => _categories = rows);
    } catch (_) {
      // Category tiles are a shortcut; the All-products tile still works
      // and search/My products never depend on this list.
      if (mounted) setState(() => _categories = const []);
    }
  }

  Future<MasterProductPage> _fetch(String? cursor) =>
      widget.repository.masterProducts(
        widget.supplierId,
        search: _keyword,
        categoryId: _tab == _PickerTab.all ? _category?.id : null,
        cursor: cursor,
        selectedOnly: _tab == _PickerTab.my,
      );

  Future<void> _loadFirst() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _loadFailed = false;
      _items = const [];
      _cursor = null;
      _seenCursors.clear();
    });
    try {
      final page = await _fetch(null);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = page.items;
        final next = page.nextCursor;
        _cursor = next != null && _seenCursors.add(next) ? next : null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final page = await _fetch(cursor);
      if (!mounted || generation != _generation) return;
      final seen = _items.map((x) => x.id).toSet();
      setState(() {
        _items = [
          ..._items,
          ...page.items.where((x) => seen.add(x.id)),
        ];
        final next = page.nextCursor;
        _cursor =
            next != null && next != cursor && _seenCursors.add(next)
                ? next
                : null;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loadingMore = false;
        _loadFailed = true;
      });
    }
  }

  void _switchTab(_PickerTab tab) {
    if (_tab == tab) return;
    setState(() {
      _tab = tab;
      _browsingCategories = tab == _PickerTab.all && _keyword.isEmpty;
      if (tab == _PickerTab.my) _category = null;
    });
    if (!_browsingCategories) unawaited(_loadFirst());
  }

  void _chooseCategory(CatalogCategory? category) {
    setState(() {
      _category = category;
      _browsingCategories = false;
    });
    unawaited(_loadFirst());
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() => _browsingCategories = false);
      unawaited(_loadFirst());
    });
  }

  Future<void> _refresh() async {
    unawaited(_loadCategories());
    await _loadFirst();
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

  Future<void> _toggle(MasterProduct product, bool value) async {
    if (!widget.canWrite || _saving.contains(product.id)) return;
    if (value) {
      await _openSheet(product);
      return;
    }
    final strings = context.splyzo;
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
    if (mounted && ok == true) await _save(product, _offInput(product));
  }

  Future<void> _openSheet(MasterProduct product) async {
    if (!widget.canWrite || _saving.contains(product.id)) return;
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
    if (mounted && input != null) await _save(product, input);
  }

  Future<void> _save(MasterProduct product, MasterToggleInput input) async {
    if (_saving.contains(product.id)) return;
    setState(() => _saving.add(product.id));
    try {
      final listing = await widget.repository.toggleMasterProduct(
        supplierId: widget.supplierId,
        productId: product.id,
        input: input,
      );
      if (!mounted) return;
      final saved = listing ??
          MasterListing(
            id: product.myListing?.id ?? product.id,
            on: input.on,
            version: (input.expectedVersion ?? -1) + 1,
            unitCode: input.unitCode,
            unitPrice: input.unitPrice,
            minOrderQty: input.minOrderQty,
          );
      setState(() {
        _failed.remove(product.id);
        if (_tab == _PickerTab.my && !saved.on) {
          _items = _items.where((x) => x.id != product.id).toList();
        } else {
          _items = [
            for (final item in _items)
              item.id == product.id ? item.withListing(saved) : item,
          ];
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            input.on
                ? context.splyzo.pickerSaved
                : context.splyzo.pickerStopped,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      // Per-item failure: this product stays marked with its own Retry,
      // other products keep saving normally.
      setState(() => _failed[product.id] = input);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.splyzo.pickerSaveFailed)),
      );
    } finally {
      if (mounted) setState(() => _saving.remove(product.id));
    }
  }

  Future<void> _retryAll() async {
    for (final entry in Map.of(_failed).entries) {
      final product = _items.where((x) => x.id == entry.key).firstOrNull;
      if (product != null) await _save(product, entry.value);
    }
  }

  Future<void> _missing() async {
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
    if (mounted && sent == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.splyzo.pickerRequestSent)),
      );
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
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
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: strings.refresh,
                    onPressed: () => unawaited(_refresh()),
                    icon: const Icon(Icons.refresh_rounded),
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
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: BuildToPalette.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(strings.pickerSomeNotSaved)),
                      TextButton.icon(
                        key: const Key('picker-retry-all'),
                        onPressed: () => unawaited(_retryAll()),
                        icon: const Icon(Icons.replay_rounded),
                        label: Text(strings.pickerRetryAll),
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

  Widget _body(BuildContext context) {
    final strings = context.splyzo;
    if (_tab == _PickerTab.all && _browsingCategories) {
      return _categoryGrid(context);
    }
    if (_loading) {
      return const Center(
        key: Key('picker-loading'),
        child: BuildToLoadingIndicator(),
      );
    }
    if (_loadFailed && _items.isEmpty) {
      return ListView(
        key: const Key('picker-error'),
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
      );
    }
    if (_items.isEmpty) {
      final myEmpty = _tab == _PickerTab.my && _keyword.isEmpty;
      return ListView(
        key: const Key('picker-empty'),
        padding: const EdgeInsets.all(16),
        children: [
          BuildToStatePanel(
            title:
                myEmpty ? strings.pickerNoMyProducts : strings.pickerNoProducts,
            message: myEmpty
                ? strings.pickerNoMyProductsHelp
                : strings.tryAnotherProductName,
            icon: Icons.inventory_2_outlined,
            actionLabel: myEmpty ? strings.pickerSeeAllProducts : null,
            onAction: myEmpty ? () => _switchTab(_PickerTab.all) : null,
          ),
        ],
      );
    }
    return Column(
      children: [
        if (_tab == _PickerTab.all && _categories.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView.builder(
              key: const Key('picker-category-chips'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _categories.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: const Icon(Icons.apps_rounded, size: 18),
                      label: Text(strings.pickerBackToCategories),
                      selected: false,
                      onSelected: (_) => setState(() {
                        _category = null;
                        _browsingCategories = _keyword.isEmpty;
                      }),
                    ),
                  );
                }
                if (index == 1) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(strings.all),
                      selected: _category == null,
                      onSelected: (_) => _chooseCategory(null),
                    ),
                  );
                }
                final category = _categories[index - 2];
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(category.name),
                    selected: _category?.id == category.id,
                    onSelected: (_) => _chooseCategory(category),
                  ),
                );
              },
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final columns = constraints.maxWidth >= 560
                  ? 3
                  : (constraints.maxWidth < 340 && scale > 1.4 ? 1 : 2);
              return GridView.builder(
                key: const Key('picker-grid'),
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 270 * scale.clamp(1, 1.5),
                ),
                itemCount: _items.length,
                itemBuilder: (context, index) => _card(context, _items[index]),
              );
            },
          ),
        ),
        if (_loadFailed && _items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(child: Text(strings.pickerLoadFailed)),
                TextButton.icon(
                  onPressed: () => unawaited(_loadMore()),
                  icon: const Icon(Icons.replay_rounded),
                  label: Text(strings.retry),
                ),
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

  Widget _categoryGrid(BuildContext context) {
    final strings = context.splyzo;
    return GridView.builder(
      key: const Key('picker-categories'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        mainAxisExtent:
            134 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.5),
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
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    category == null
                        ? Icons.grid_view_rounded
                        : Icons.category_outlined,
                    size: 32,
                    color: BuildToPalette.navy,
                  ),
                  const SizedBox(height: 10),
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
    );
  }

  Widget _card(BuildContext context, MasterProduct product) {
    final strings = context.splyzo;
    final listing = product.myListing;
    final failed = _failed.containsKey(product.id);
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
                height: 68,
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
              if (failed)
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
                        strings.pickerSaveFailed,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: BuildToPalette.danger),
                      ),
                    ),
                    TextButton(
                      key: Key('picker-retry-${product.id}'),
                      onPressed: saving
                          ? null
                          : () => unawaited(
                                _save(product, _failed[product.id]!),
                              ),
                      child: Text(strings.retry),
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
                      onChanged: widget.canWrite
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
        : (widget.product.myListing!.taxRateBps! / 100).toString(),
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
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final unit in product.allowedUnitCodes)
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
              onPressed: _save,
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
