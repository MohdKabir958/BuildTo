import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_catalog_details.dart';
import 'supplier_catalog_editor.dart';
import 'supplier_catalog_models.dart';
import 'supplier_catalog_repository.dart';

/// Own supplier listing view. No admin approval controls or legacy API calls.
class SupplierCatalogView extends StatefulWidget {
  const SupplierCatalogView({
    super.key,
    required this.supplierId,
    required this.repository,
    required this.canWrite,
    this.onRecheckAccess,
  });
  final String supplierId;
  final SupplierCatalogRepository repository;
  final bool canWrite;
  final VoidCallback? onRecheckAccess;
  @override
  State<SupplierCatalogView> createState() => _SupplierCatalogViewState();
}

class _SupplierCatalogViewState extends State<SupplierCatalogView> {
  final search = TextEditingController();
  List<CatalogListing> listings = const [];
  bool listingsTruncated = false;
  CatalogMasters? masters;
  CatalogListingStatus? filter;
  bool loading = true;
  String? error;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void didUpdateWidget(SupplierCatalogView old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId ||
        old.canWrite != widget.canWrite ||
        !identical(old.repository, widget.repository)) {
      search.clear();
      filter = null;
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    generation++;
    search.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final current = ++generation;
    setState(() {
      loading = true;
      error = null;
      masters = null;
      listings = const [];
      listingsTruncated = false;
    });
    try {
      final result = await Future.wait<Object>([
        widget.repository.listingsPage(widget.supplierId),
        if (widget.canWrite) widget.repository.masters(),
      ]);
      if (!mounted || current != generation) return;
      final page = result[0] as SupplierListPage<CatalogListing>;
      setState(() {
        listings = page.items;
        listingsTruncated = page.truncated;
        masters = widget.canWrite ? result[1] as CatalogMasters : null;
        loading = false;
      });
    } catch (e) {
      if (!mounted || current != generation) return;
      setState(() {
        error = switch (e) {
          SupplierV21Exception(problem: SupplierV21Problem.authentication) =>
            context.splyzo.yourClerkSessionExpiredVerifyYourAccount,
          SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
          SupplierV21Exception(problem: SupplierV21Problem.notFound) =>
            context.splyzo.supplierPermissionChangedRecheckYourActiveMembership,
          SupplierV21Exception(problem: SupplierV21Problem.network) =>
            context.splyzo.cannotReachSplyzoPreviousListingDataHas,
          _ => context.splyzo.unableToVerifyCurrentCatalogNoStale,
        };
        loading = false;
      });
    }
  }

  bool get bounded => listingsTruncated;
  int count(CatalogListingStatus state) =>
      listings.where((listing) => listing.status == state).length;

  Future<void> create() async {
    if (!widget.canWrite || masters == null) return;
    final result = await Navigator.of(context).push<CatalogListing>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          body: SupplierListingEditor(
            repository: widget.repository,
            supplierId: widget.supplierId,
            masters: masters!,
          ),
        ),
      ),
    );
    if (mounted && result != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.splyzo.listingSavedCheckItsApprovalStatus),
        ),
      );
    }
    if (mounted) await refresh();
  }

  Future<void> details(CatalogListing listing) async {
    await showModalBottomSheet<CatalogListing>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .94,
        child: SupplierListingDetails(
          supplierId: widget.supplierId,
          listing: listing,
          repository: widget.repository,
          masters: masters ?? const CatalogMasters([], []),
          canWrite: widget.canWrite,
        ),
      ),
    );
    if (mounted) await refresh();
  }

  BuildToStatus stateChip(CatalogListingStatus state) => switch (state) {
        CatalogListingStatus.approved => BuildToStatus.success,
        CatalogListingStatus.pending => BuildToStatus.pending,
        CatalogListingStatus.rejected => BuildToStatus.warning,
        CatalogListingStatus.suspended => BuildToStatus.danger,
        _ => BuildToStatus.neutral,
      };
  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
        key: const Key('catalog-loading'),
        padding: const EdgeInsets.all(20),
        children: const [
          BuildToSkeleton(height: 150),
          SizedBox(height: 15),
          BuildToSkeleton(height: 140),
          SizedBox(height: 12),
          BuildToSkeleton(height: 140),
        ],
      );
    }
    if (error != null) {
      return ListView(
        key: const Key('catalog-error'),
        padding: const EdgeInsets.all(20),
        children: [
          BuildToStatePanel(
            title: SplyzoLanguageScope.of(context).catalogUnavailable,
            message: error!,
            icon: Icons.shield_outlined,
            actionLabel: SplyzoLanguageScope.of(context).retrySupplierCatalog,
            onAction: () => unawaited(refresh()),
          ),
          if (widget.onRecheckAccess != null)
            OutlinedButton.icon(
              onPressed: widget.onRecheckAccess,
              icon: const Icon(Icons.verified_user_outlined),
              label: Text(
                SplyzoLanguageScope.of(context).recheckSupplierPermissions,
              ),
            ),
        ],
      );
    }
    final keyword = search.text.trim().toUpperCase();
    final shown = listings
        .where(
          (x) =>
              (filter == null || x.status == filter) &&
              (keyword.isEmpty ||
                  x.sku.contains(keyword) ||
                  (x.productName ?? '').toUpperCase().contains(keyword)),
        )
        .toList();
    return RefreshIndicator(
      color: BuildToPalette.navy,
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-catalog-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.splyzo.yourProducts,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    Text(
                      context.splyzo.productsHelp,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.splyzo.refresh,
                onPressed: () => unawaited(refresh()),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('catalog-sku-search'),
            controller: search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              labelText: context.splyzo.searchProducts,
              hintText: SplyzoLanguageScope.of(context).eGCementSteelSand,
            ),
            onChanged: (_) => setState(() {}),
          ),
          // Search filters only the loaded page (the listings endpoint
          // has no server keyword), so a truncated page must say so
          // instead of implying "no such product".
          if (bounded && keyword.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              SplyzoLanguageScope.of(
                context,
              ).searchCoversFirstProductsShownMoreLine(listings.length),
              key: const Key('catalog-search-truncated'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 12),
          if (widget.canWrite) ...[
            BuildToPrimaryButton(
              key: const Key('catalog-create'),
              label: context.splyzo.addProduct,
              icon: Icons.add_circle_outline_rounded,
              onPressed: () => unawaited(create()),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            bounded
                ? SplyzoLanguageScope.of(context).productsLine(listings.length)
                : SplyzoLanguageScope.of(context)
                    .productsCountLine(listings.length),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                SplyzoLanguageScope.of(context).approvedCountLine(
                  count(CatalogListingStatus.approved),
                  bounded ? '+' : '',
                ),
              ),
              Text(
                SplyzoLanguageScope.of(context).reviewLine(
                  count(CatalogListingStatus.pending),
                  bounded ? '+' : '',
                ),
              ),
              Text(
                SplyzoLanguageScope.of(context).draftsCountLine(
                  count(CatalogListingStatus.draft),
                  bounded ? '+' : '',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(SplyzoLanguageScope.of(context).all),
                    selected: filter == null,
                    onSelected: (_) => setState(() => filter = null),
                  ),
                ),
                for (final state in CatalogListingStatus.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).catalogListingStatusLabel(state.name),
                      ),
                      selected: filter == state,
                      onSelected: (_) => setState(() => filter = state),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (shown.isEmpty)
            BuildToStatePanel(
              title: listings.isEmpty
                  ? SplyzoLanguageScope.of(context).supplierListingsYet
                  : SplyzoLanguageScope.of(context).matchingListings,
              message: listings.isEmpty
                  ? SplyzoLanguageScope.of(context).addProductKeepWarehouse
                  : bounded
                      ? SplyzoLanguageScope.of(
                          context,
                        ).matchProductsShownMoreProductsExist
                      : SplyzoLanguageScope.of(context).tryAnotherProductName,
              icon: Icons.category_outlined,
            )
          else
            for (final listing in shown) ...[
              BuildToCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  key: Key('catalog-listing-${listing.id}'),
                  contentPadding: const EdgeInsets.all(14),
                  leading: listing.imageUrl == null
                      ? const CircleAvatar(
                          backgroundColor: BuildToPalette.sky,
                          foregroundColor: BuildToPalette.navy,
                          child: Icon(Icons.construction_rounded),
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            widget.repository.client.origin
                                .resolve(listing.imageUrl!)
                                .toString(),
                            width: 52,
                            height: 52,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.image_not_supported_outlined),
                          ),
                        ),
                  title: Text(
                    listing.productName ?? listing.sku,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 5),
                      Text(
                        '${catalogInr(listing.unitPrice)} / ${listing.unitCode}',
                      ),
                      const SizedBox(height: 7),
                      BuildToStatusChip(
                        label: SplyzoLanguageScope.of(
                          context,
                        ).catalogListingStatusLabel(listing.status.name),
                        status: stateChip(listing.status),
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => unawaited(details(listing)),
                ),
              ),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 15),
          Text(
            bounded
                ? context.splyzo.moreListItemsExist
                : SplyzoLanguageScope.of(context).listingsBecomePublicApproval,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
