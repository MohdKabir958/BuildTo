import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import '../catalog/supplier_catalog_repository.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_inventory_models.dart';
import 'supplier_inventory_repository.dart';
import 'supplier_stock_action_page.dart';

/// Supplier-only warehouse/stock screen. The backend alone commits stock.
class SupplierInventoryView extends StatefulWidget {
  const SupplierInventoryView({
    super.key,
    required this.supplierId,
    required this.repository,
    required this.catalog,
    required this.canWrite,
    this.onRecheckAccess,
  });
  final String supplierId;
  final SupplierInventoryRepository repository;
  final SupplierCatalogRepository catalog;
  final bool canWrite;
  final VoidCallback? onRecheckAccess;

  @override
  State<SupplierInventoryView> createState() => _SupplierInventoryViewState();
}

class _SupplierInventoryViewState extends State<SupplierInventoryView> {
  List<SupplierWarehouse> warehouses = const [];
  List<SupplierStockBalance> balances = const [];
  bool balancesTruncated = false;
  List<CatalogListing> listings = const [];
  bool loading = true;
  String? error;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void didUpdateWidget(SupplierInventoryView old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId ||
        old.canWrite != widget.canWrite ||
        old.repository != widget.repository) {
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  Future<void> refresh() async {
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = null;
      warehouses = const [];
      balances = const [];
      balancesTruncated = false;
      listings = const [];
    });
    try {
      final rows = await Future.wait<Object>([
        widget.repository.warehouses(widget.supplierId),
        widget.repository.balancesPage(widget.supplierId),
        widget.catalog.listings(widget.supplierId),
      ]);
      if (!mounted || ticket != generation) return;
      final fetchedWarehouses = rows[0] as List<SupplierWarehouse>;
      final balancePage = rows[1] as SupplierListPage<SupplierStockBalance>;
      final fetchedBalances = balancePage.items;
      final fetchedListings = rows[2] as List<CatalogListing>;
      // Supplier-scoped endpoints are independently bounded; a stock row
      // may refer to a listing outside the latest catalog page.
      setState(() {
        warehouses = fetchedWarehouses;
        balances = fetchedBalances;
        balancesTruncated = balancePage.truncated;
        listings = fetchedListings;
        loading = false;
      });
    } catch (e) {
      if (!mounted || ticket != generation) return;
      setState(() {
        loading = false;
        error = switch (e) {
          SupplierV21Exception(problem: SupplierV21Problem.authentication) =>
            context.splyzo.yourSessionExpiredSignInAgain,
          SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
          SupplierV21Exception(
            problem: SupplierV21Problem.notFound,
          ) =>
            context.splyzo.supplierPermissionsChangedRecheckYourMembership,
          _ => context.splyzo.couldNotLoadStockTryAgain,
        };
      });
    }
  }

  String listingLabel(String id) {
    for (final row in listings) {
      if (row.id == id) return row.productName ?? row.sku;
    }
    return SplyzoLanguageScope.of(context).unknownListing;
  }

  Future<void> warehouseForm() async {
    final code = TextEditingController();
    final name = TextEditingController();
    var busy = false;
    String? notice;
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, change) => AlertDialog(
            title: Text(context.splyzo.newWarehouse),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(context.splyzo.afterAddingWarehouseTurnItOnBefore),
                  const SizedBox(height: 12),
                  TextField(
                    controller: code,
                    maxLength: 80,
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(context).warehouseCode,
                    ),
                  ),
                  TextField(
                    controller: name,
                    maxLength: 150,
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(context).warehouseName,
                    ),
                  ),
                  if (notice != null)
                    Text(
                      notice!,
                      style: const TextStyle(color: BuildToPalette.danger),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(dialog, false),
                child: Text(context.splyzo.cancel),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        change(() {
                          busy = true;
                          notice = null;
                        });
                        try {
                          await widget.repository.createWarehouse(
                            widget.supplierId,
                            code: code.text,
                            name: name.text,
                          );
                          if (dialog.mounted) Navigator.pop(dialog, true);
                        } catch (e) {
                          if (dialog.mounted) {
                            change(() {
                              notice = e is SupplierV21Exception &&
                                      e.problem == SupplierV21Problem.network
                                  ? context.splyzo
                                      .outcomeUncertainRefreshWarehousesBeforeTryingAgain
                                  : SplyzoLanguageScope.of(context)
                                      .warehouseNotSaved;
                              busy = false;
                            });
                          }
                        }
                      },
                child: Text(
                  SplyzoLanguageScope.of(context).createInactive,
                ),
              ),
            ],
          ),
        ),
      );
      if (saved == true && mounted) await refresh();
    } finally {
      code.dispose();
      name.dispose();
    }
  }

  Future<void> _toggleWarehouseActive(SupplierWarehouse warehouse) async {
    if (!widget.canWrite) return;
    final nextState = !warehouse.active;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          nextState
              ? SplyzoLanguageScope.of(context).activateWarehouse
              : SplyzoLanguageScope.of(context).deactivateWarehouse,
        ),
        content: Text(
          nextState
              ? SplyzoLanguageScope.of(
                  context,
                ).enableVerifiedStockOperationsLine(warehouse.name)
              : SplyzoLanguageScope.of(
                  context,
                ).deactivateStockWarehouseCannotDispatchedUntilLine(
                  warehouse.name,
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.splyzo.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(
              nextState
                  ? SplyzoLanguageScope.of(context).activate
                  : SplyzoLanguageScope.of(context).deactivate,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.repository.updateWarehouse(
        widget.supplierId,
        warehouse,
        active: nextState,
      );
      if (mounted) await refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.splyzo.warehouseStateError(nextState)),
          ),
        );
        await refresh();
      }
    }
  }

  Future<void> history(SupplierWarehouse warehouse) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .76,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: FutureBuilder<SupplierListPage<SupplierStockMovement>>(
              future: widget.repository.movementsPage(
                widget.supplierId,
                warehouse.id,
              ),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return BuildToStatePanel(
                    title: SplyzoLanguageScope.of(context).movementsUnavailable,
                    message: SplyzoLanguageScope.of(
                      context,
                    ).refreshSupplierPermissionsTryAgain,
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: BuildToLoadingIndicator());
                }
                return Column(
                  children: [
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).movementsLine(warehouse.code),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView(
                        children: snapshot.data!.items
                            .map(
                              (movement) => BuildToCard(
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${movement.kind} · ${movement.delta}',
                                  ),
                                  subtitle: Text(
                                    '${listingLabel(movement.listingId)}\n${movement.reason.isEmpty ? SplyzoLanguageScope.of(context).systemMovement : movement.reason}',
                                  ),
                                  isThreeLine: true,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    if (snapshot.data!.truncated)
                      Text(context.splyzo.moreListItemsExist),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> stockAction({required bool transfer}) async {
    final active = warehouses.where((w) => w.active).toList();
    if (!widget.canWrite ||
        active.length < (transfer ? 2 : 1) ||
        listings.isEmpty) {
      return;
    }
    final result = await Navigator.of(context).push<StockActionResult>(
      MaterialPageRoute(
        builder: (_) => SupplierStockActionPage(
          supplierId: widget.supplierId,
          repository: widget.repository,
          warehouses: List.unmodifiable(active),
          listings: List.unmodifiable(listings),
          balances: List.unmodifiable(balances),
          transfer: transfer,
        ),
      ),
    );
    if (!mounted || result == null) return;
    await refresh();
    if (mounted && result == StockActionResult.saved) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.splyzo.stockEntrySaved)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          BuildToSkeleton(height: 145),
          SizedBox(height: 12),
          BuildToSkeleton(),
          SizedBox(height: 12),
          BuildToSkeleton(),
        ],
      );
    }
    if (error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          BuildToStatePanel(
            title: SplyzoLanguageScope.of(context).inventoryUnavailable,
            message: error!,
            actionLabel: SplyzoLanguageScope.of(context).retryInventory,
            onAction: () => unawaited(refresh()),
          ),
          if (widget.onRecheckAccess != null)
            OutlinedButton(
              onPressed: widget.onRecheckAccess,
              child: Text(
                SplyzoLanguageScope.of(context).recheckSupplierAccess,
              ),
            ),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-stock-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  SplyzoLanguageScope.of(context).warehouseStock,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              IconButton(
                onPressed: () => unawaited(refresh()),
                tooltip: context.splyzo.refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          BuildToCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warehouse_outlined,
                  color: BuildToPalette.navy,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        SplyzoLanguageScope.of(context)
                            .warehousesCountLine(warehouses.length),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).stockHeldCustomerOrdersCannotMoved,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (widget.canWrite) ...[
            const SizedBox(height: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed:
                      warehouses.any((w) => w.active) && listings.isNotEmpty
                          ? () => unawaited(stockAction(transfer: false))
                          : null,
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: Text(
                    SplyzoLanguageScope.of(context).updateStock,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => unawaited(warehouseForm()),
                  icon: const Icon(Icons.add_business_outlined),
                  label: Text(
                    SplyzoLanguageScope.of(context).addWarehouse,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: warehouses.where((w) => w.active).length > 1 &&
                          listings.isNotEmpty
                      ? () => unawaited(stockAction(transfer: true))
                      : null,
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: Text(SplyzoLanguageScope.of(context).moveStock),
                ),
              ],
            ),
          ],
          const SizedBox(height: 22),
          BuildToSectionHeading(
            title: SplyzoLanguageScope.of(context).warehouses,
            subtitle: SplyzoLanguageScope.of(context).warehousesCurrentStatus,
          ),
          const SizedBox(height: 10),
          if (warehouses.isEmpty)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).warehousesYet,
              message: SplyzoLanguageScope.of(
                context,
              ).createWarehouseActivatePostingStock,
            ),
          ...warehouses.map(
            (w) => BuildToCard(
              child: Column(
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.warehouse_outlined,
                        color: BuildToPalette.navy,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              w.name,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              w.code,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      BuildToStatusChip(
                        label: w.active
                            ? SplyzoLanguageScope.of(context).active
                            : SplyzoLanguageScope.of(context).inactive,
                        status: w.active
                            ? BuildToStatus.success
                            : BuildToStatus.warning,
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      TextButton(
                        onPressed: () => unawaited(history(w)),
                        child: Text(
                          SplyzoLanguageScope.of(context).stockHistory,
                        ),
                      ),
                      if (widget.canWrite)
                        TextButton(
                          onPressed: () => unawaited(_toggleWarehouseActive(w)),
                          child: Text(
                            w.active
                                ? SplyzoLanguageScope.of(context).deactivate
                                : SplyzoLanguageScope.of(context).activate,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          BuildToSectionHeading(
            title: SplyzoLanguageScope.of(context).availableStock,
            subtitle: SplyzoLanguageScope.of(
              context,
            ).seeTotalStockStockHeldOrders,
          ),
          const SizedBox(height: 10),
          if (balances.isEmpty)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).stockPosted,
              message: SplyzoLanguageScope.of(
                context,
              ).approvedSuppliersRecordReceiptsActiveWarehouses,
            ),
          ...balances.map(
            (b) => BuildToCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    listingLabel(b.listingId),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    warehouses
                            .where((w) => w.id == b.warehouseId)
                            .map((w) => w.name)
                            .firstOrNull ??
                        SplyzoLanguageScope.of(context).warehouseUnavailable,
                  ),
                  const Divider(),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      Text(
                        SplyzoLanguageScope.of(context).totalLine(b.onHandQty),
                      ),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).heldOrdersLine(b.reservedQty),
                      ),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).availableLine2(b.availableQty),
                        style: const TextStyle(
                          color: BuildToPalette.navy,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (balancesTruncated) Text(context.splyzo.moreListItemsExist),
        ],
      ),
    );
  }
}
