import 'dart:async';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import '../api/supplier_v21_api.dart';
import '../catalog/catalog_search_sheet.dart';
import '../catalog/supplier_catalog_models.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_inventory_models.dart';
import 'supplier_inventory_repository.dart';

enum StockActionResult { saved, refresh }

enum _StockDirection {
  add('RECEIPT', false),
  damaged('DAMAGE', true),
  correctAdd('ADJUSTMENT', false),
  correctRemove('ADJUSTMENT', true);

  const _StockDirection(this.kind, this.decrease);
  final String kind;
  final bool decrease;
}

/// An immutable confirmed write. An uncertain response can only retry this
/// exact payload and request ID; changing a field cannot mutate the attempt.
class _StockAttempt {
  const _StockAttempt({
    required this.listing,
    required this.from,
    required this.to,
    required this.quantity,
    required this.reason,
    required this.direction,
    required this.fromVersion,
    required this.toVersion,
    required this.intent,
  });

  final CatalogListing listing;
  final SupplierWarehouse from;
  final SupplierWarehouse? to;
  final String quantity, reason, intent;
  final _StockDirection direction;
  final int fromVersion, toVersion;

  Future<void> submit(
    SupplierInventoryRepository repository,
    String supplierId,
  ) async {
    if (to != null) {
      await repository.transfer(
        supplierId: supplierId,
        listingId: listing.id,
        fromWarehouseId: from.id,
        toWarehouseId: to!.id,
        quantity: quantity,
        expectedFromVersion: fromVersion,
        expectedToVersion: toVersion,
        reason: reason,
        intent: intent,
      );
    } else {
      await repository.adjust(
        supplierId: supplierId,
        listingId: listing.id,
        warehouseId: from.id,
        kind: direction.kind,
        delta: direction.decrease ? '-$quantity' : quantity,
        expectedVersion: fromVersion,
        reason: reason,
        intent: intent,
      );
    }
  }
}

/// Long stock forms use a dedicated keyboard-safe page, not a cramped sheet.
/// Backend version checks remain authoritative; no stock is updated optimistically.
class SupplierStockActionPage extends StatefulWidget {
  const SupplierStockActionPage({
    super.key,
    required this.supplierId,
    required this.repository,
    required this.warehouses,
    required this.listings,
    required this.balances,
    required this.transfer,
  });

  final String supplierId;
  final SupplierInventoryRepository repository;
  final List<SupplierWarehouse> warehouses;
  final List<CatalogListing> listings;
  final List<SupplierStockBalance> balances;
  final bool transfer;

  @override
  State<SupplierStockActionPage> createState() =>
      _SupplierStockActionPageState();
}

class _SupplierStockActionPageState extends State<SupplierStockActionPage> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _reason = TextEditingController();
  CatalogListing? _product;
  SupplierWarehouse? _from, _to;
  _StockDirection _direction = _StockDirection.add;
  _StockAttempt? _attempt;
  bool _busy = false;
  bool _retryAllowed = false;
  bool _dialogOpen = false;
  String? _notice;

  bool get _locked => _busy || _attempt != null;
  bool get _dirty =>
      _product != null ||
      _quantity.text.isNotEmpty ||
      _reason.text.isNotEmpty ||
      _to != null;

  @override
  void initState() {
    super.initState();
    if (widget.warehouses.length == 1) _from = widget.warehouses.single;
  }

  @override
  void dispose() {
    _quantity.dispose();
    _reason.dispose();
    super.dispose();
  }

  SupplierStockBalance? _balance(
    CatalogListing? product,
    SupplierWarehouse? warehouse,
  ) =>
      widget.balances
          .where(
            (row) =>
                row.listingId == product?.id &&
                row.warehouseId == warehouse?.id,
          )
          .firstOrNull;

  String _productLabel(CatalogListing item) =>
      '${item.productName ?? item.sku} · ${item.unitCode.toLowerCase()}';

  Future<void> _chooseProduct() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => CatalogSearchSheet(
        title: SplyzoLanguageScope.of(context).chooseProduct,
        selected: _product?.id,
        options: [
          for (final item in widget.listings)
            CatalogSearchOption(
              item.id,
              '${_productLabel(item)} • ${item.sku}',
            ),
        ],
      ),
    );
    if (!mounted || selected == null || _locked) return;
    setState(() {
      _product = widget.listings.firstWhere((item) => item.id == selected);
      _notice = null;
    });
  }

  String? _validateQuantity(String? value) {
    try {
      final quantity = exactStockQuantity(
        (value ?? '').trim(),
        allowZero: false,
      );
      final available = _balance(_product, _from)?.availableQty;
      if ((widget.transfer || _direction.decrease) &&
          available != null &&
          catalogScaled(quantity, whole: 15, scale: 3) >
              catalogScaled(available, whole: 15, scale: 3, positive: false)) {
        return SplyzoLanguageScope.of(context).availableHereLine2(available);
      }
      return null;
    } on FormatException {
      return SplyzoLanguageScope.of(context).enterQuantityGreaterThanZero3;
    }
  }

  Future<void> _leave() async {
    if (_busy || _dialogOpen || !mounted) return;
    if (!_dirty && _attempt == null) {
      Navigator.pop(context);
      return;
    }
    _dialogOpen = true;
    final locked = _attempt != null;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          locked
              ? SplyzoLanguageScope.of(context).leaveStockEntry
              : SplyzoLanguageScope.of(context).discardChanges,
        ),
        content: Text(
          locked
              ? SplyzoLanguageScope.of(
                  context,
                ).checkStockHistoryMakingAnotherEntry
              : SplyzoLanguageScope.of(context).detailsEnteredBeenSaved,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.splyzo.stayHere),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(
              locked
                  ? SplyzoLanguageScope.of(context).closeRefresh
                  : context.splyzo.discard,
            ),
          ),
        ],
      ),
    );
    _dialogOpen = false;
    if (mounted && leave == true) {
      Navigator.pop(context, locked ? StockActionResult.refresh : null);
    }
  }

  Future<void> _review() async {
    if (_locked || _dialogOpen) return;
    final valid = _form.currentState?.validate() ?? false;
    if (_product == null ||
        _from == null ||
        (widget.transfer && (_to == null || _from!.id == _to!.id))) {
      setState(
        () => _notice = context.splyzo.chooseProductAndCorrectWarehouseS,
      );
      return;
    }
    if (!valid) {
      setState(() => _notice = context.splyzo.checkHighlightedFields);
      return;
    }
    final candidate = _StockAttempt(
      listing: _product!,
      from: _from!,
      to: widget.transfer ? _to : null,
      quantity: _quantity.text.trim(),
      reason: _reason.text.trim(),
      direction: _direction,
      fromVersion: _balance(_product, _from)?.version ?? 0,
      toVersion: _balance(_product, _to)?.version ?? 0,
      intent: supplierInventoryIntent(),
    );
    _dialogOpen = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.splyzo.checkStockChange),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_productLabel(candidate.listing)),
              const SizedBox(height: 8),
              Text(
                widget.transfer
                    ? SplyzoLanguageScope.of(context).moveStock
                    : SplyzoLanguageScope.of(context)
                        .stockDirectionLabel(candidate.direction.name),
              ),
              Text(
                context.splyzo.stockQuantityLine(
                  candidate.quantity,
                  candidate.listing.unitCode.toLowerCase(),
                ),
              ),
              Text(context.splyzo.fromLine(candidate.from.name)),
              if (candidate.to != null)
                Text(context.splyzo.toLine(candidate.to!.name)),
              const SizedBox(height: 8),
              Text(context.splyzo.reasonLine(candidate.reason)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.splyzo.goBack),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(context.splyzo.saveStockEntry),
          ),
        ],
      ),
    );
    _dialogOpen = false;
    if (!mounted || confirmed != true || _locked) return;
    setState(() => _attempt = candidate);
    await _send();
  }

  Future<void> _send() async {
    final attempt = _attempt;
    if (attempt == null || _busy) return;
    setState(() {
      _busy = true;
      _notice = null;
      _retryAllowed = false;
    });
    try {
      await attempt.submit(widget.repository, widget.supplierId);
      if (!mounted) return;
      setState(() => _busy = false);
      Navigator.pop(context, StockActionResult.saved);
    } catch (error) {
      if (!mounted) return;
      final problem = error is SupplierV21Exception ? error.problem : null;
      final retry = problem == null ||
          const {
            SupplierV21Problem.network,
            SupplierV21Problem.server,
            SupplierV21Problem.invalidResponse,
            SupplierV21Problem.rateLimited,
          }.contains(problem);
      setState(() {
        _busy = false;
        _retryAllowed = retry;
        _notice = retry
            ? 'We could not confirm whether this entry was saved. Retry the same entry, or check stock history before making another change.'
            : 'This entry could not be confirmed. Close and refresh your stock before trying again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final balance = _balance(_product, _from);
    return PopScope<StockActionResult>(
      canPop: !_busy && !_dirty && _attempt == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.transfer
                ? SplyzoLanguageScope.of(context).moveStock
                : SplyzoLanguageScope.of(context).updateStock,
          ),
          leading: IconButton(
            tooltip: context.splyzo.back,
            onPressed: _busy ? null : () => unawaited(_leave()),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        body: SafeArea(
          top: false,
          child: BuildToPageWidth(
            child: Column(
              children: [
                Expanded(
                  child: Form(
                    key: _form,
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                      children: [
                        BuildToSectionHeading(
                          title: SplyzoLanguageScope.of(
                            context,
                          ).productWarehouse,
                          subtitle: SplyzoLanguageScope.of(
                            context,
                          ).chooseWhereWantChangeStock,
                        ),
                        const SizedBox(height: 12),
                        BuildToCard(
                          padding: EdgeInsets.zero,
                          child: ListTile(
                            key: const Key('stock-choose-product'),
                            enabled: !_locked,
                            leading: _product?.imageUrl == null
                                ? const Icon(Icons.inventory_2_outlined)
                                : SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Image.network(
                                      widget.repository.client.origin
                                          .resolve(_product!.imageUrl!)
                                          .toString(),
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const Icon(
                                        Icons.inventory_2_outlined,
                                      ),
                                    ),
                                  ),
                            title: Text(
                              _product == null
                                  ? SplyzoLanguageScope.of(
                                      context,
                                    ).chooseProduct2
                                  : _productLabel(_product!),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: _locked
                                ? null
                                : () => unawaited(_chooseProduct()),
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: const Key('stock-source'),
                          initialValue: _from?.id,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: widget.transfer
                                ? SplyzoLanguageScope.of(context).warehouse
                                : SplyzoLanguageScope.of(context).warehouse2,
                          ),
                          items: [
                            for (final warehouse in widget.warehouses)
                              DropdownMenuItem(
                                value: warehouse.id,
                                child: Text(
                                  warehouse.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _locked
                              ? null
                              : (id) => setState(() {
                                    _from = widget.warehouses
                                        .where((w) => w.id == id)
                                        .firstOrNull;
                                    if (_to?.id == id) _to = null;
                                    _notice = null;
                                  }),
                        ),
                        if (widget.transfer) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            key: ValueKey('stock-destination-${_from?.id}'),
                            initialValue: _to?.id,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: SplyzoLanguageScope.of(
                                context,
                              ).warehouse3,
                            ),
                            items: [
                              for (final warehouse in widget.warehouses)
                                if (warehouse.id != _from?.id)
                                  DropdownMenuItem(
                                    value: warehouse.id,
                                    child: Text(
                                      warehouse.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                            ],
                            onChanged: _locked
                                ? null
                                : (id) => setState(() {
                                      _to = widget.warehouses
                                          .where((w) => w.id == id)
                                          .firstOrNull;
                                      _notice = null;
                                    }),
                          ),
                        ],
                        if (_product != null && _from != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            balance == null
                                ? SplyzoLanguageScope.of(
                                    context,
                                  ).availableStockCheckedSave
                                : SplyzoLanguageScope.of(
                                    context,
                                  ).availableHereLine(
                                    balance.availableQty,
                                    _product!.unitCode.toLowerCase(),
                                  ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        BuildToSectionHeading(
                          title: SplyzoLanguageScope.of(context).stockChange,
                        ),
                        const SizedBox(height: 12),
                        if (!widget.transfer) ...[
                          DropdownButtonFormField<_StockDirection>(
                            initialValue: _direction,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: SplyzoLanguageScope.of(
                                context,
                              ).whatWant,
                            ),
                            items: [
                              for (final direction in _StockDirection.values)
                                DropdownMenuItem(
                                  value: direction,
                                  child: Text(
                                    SplyzoLanguageScope.of(context)
                                        .stockDirectionLabel(direction.name),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _locked
                                ? null
                                : (value) => setState(() {
                                      _direction = value ?? _StockDirection.add;
                                      _notice = null;
                                    }),
                          ),
                          const SizedBox(height: 12),
                        ],
                        TextFormField(
                          key: const Key('stock-quantity'),
                          controller: _quantity,
                          enabled: !_locked,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: SplyzoLanguageScope.of(context).quantity,
                            suffixText: _product?.unitCode.toLowerCase(),
                            hintText: 'e.g. 10',
                          ),
                          validator: _validateQuantity,
                          onChanged: (_) => setState(() => _notice = null),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('stock-reason'),
                          controller: _reason,
                          enabled: !_locked,
                          maxLines: 2,
                          maxLength: 300,
                          decoration: InputDecoration(
                            labelText: SplyzoLanguageScope.of(
                              context,
                            ).reasonChange,
                            hintText: SplyzoLanguageScope.of(
                              context,
                            ).eGNewDeliveryWholesaler,
                            alignLabelWithHint: true,
                          ),
                          validator: (value) => (value ?? '').trim().isEmpty
                              ? 'Enter a reason.'
                              : null,
                          onChanged: (_) => setState(() => _notice = null),
                        ),
                        if (_notice != null)
                          BuildToCard(
                            child: Text(
                              _notice!,
                              style: const TextStyle(
                                color: BuildToPalette.danger,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Material(
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BuildToPrimaryButton(
                          key: const Key('stock-action-review'),
                          label: _attempt == null
                              ? SplyzoLanguageScope.of(
                                  context,
                                ).reviewStockChange
                              : _retryAllowed
                                  ? SplyzoLanguageScope.of(context)
                                      .retrySameEntry
                                  : SplyzoLanguageScope.of(context)
                                      .closeRefresh,
                          busy: _busy,
                          onPressed: _busy
                              ? null
                              : () => unawaited(
                                    _attempt == null
                                        ? _review()
                                        : _retryAllowed
                                            ? _send()
                                            : _leave(),
                                  ),
                        ),
                        if (_attempt != null && _retryAllowed && !_busy)
                          TextButton(
                            onPressed: () => unawaited(_leave()),
                            child: Text(
                              SplyzoLanguageScope.of(context).closeRefresh,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
