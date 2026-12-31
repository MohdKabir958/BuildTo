import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_catalog_editor.dart';
import 'supplier_catalog_models.dart';
import 'supplier_catalog_repository.dart';
import 'supplier_photo_review_view.dart';

/// Read-only listing details plus explicitly permissioned actions. Supplier
/// cannot approve its own listing: only admin catalog review changes approval.
class SupplierListingDetails extends StatefulWidget {
  const SupplierListingDetails({
    super.key,
    required this.supplierId,
    required this.listing,
    required this.repository,
    required this.masters,
    required this.canWrite,
  });
  final String supplierId;
  final CatalogListing listing;
  final SupplierCatalogRepository repository;
  final CatalogMasters masters;
  final bool canWrite;
  @override
  State<SupplierListingDetails> createState() => _SupplierListingDetailsState();
}

class _SupplierListingDetailsState extends State<SupplierListingDetails> {
  bool busy = false;
  bool photoReviewSupported = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.canWrite) unawaited(checkPhotoSupport());
  }

  Future<void> checkPhotoSupport() async {
    try {
      final supported = await widget.repository.supportsPhotoReview();
      if (mounted) setState(() => photoReviewSupported = supported);
    } catch (_) {
      // New photo controls fail closed on older/unreachable backends.
    }
  }

  Future<void> edit() async {
    final changed = await Navigator.of(context).push<CatalogListing>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          body: SupplierListingEditor(
            repository: widget.repository,
            supplierId: widget.supplierId,
            masters: widget.masters,
            original: widget.listing,
          ),
        ),
      ),
    );
    // Refresh the parent even when an uncertain edit was closed.
    if (mounted) Navigator.pop(context, changed);
  }

  Future<void> prices() async {
    final changed = await showModalBottomSheet<CatalogListing>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .85,
        child: SupplierTierEditor(
          supplierId: widget.supplierId,
          listing: widget.listing,
          repository: widget.repository,
        ),
      ),
    );
    if (mounted && changed != null) Navigator.pop(context, changed);
  }

  Future<void> submit() async {
    if (busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.splyzo.submitThisListingForReview),
        content: Text(
          context.splyzo.catalogAdministratorMustApproveThisListingBefore,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.splyzo.back),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.splyzo.submitForApproval),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final changed = await widget.repository.submit(
        supplierId: widget.supplierId,
        listing: widget.listing,
      );
      if (!mounted) return;
      Navigator.pop(context, changed);
    } on SupplierV21Exception catch (e) {
      if (!mounted) return;
      setState(
        () => error = switch (e.problem) {
          SupplierV21Problem.conflict =>
            context.splyzo.newerVersionExistsCloseAndRefreshListing,
          SupplierV21Problem.forbidden || SupplierV21Problem.notFound => context
              .splyzo.supplierPermissionChangedRecheckAccessBeforeContinuing,
          SupplierV21Problem.network =>
            context.splyzo.submissionOutcomeIsUncertainCloseAndRefresh,
          _ => context.splyzo.cannotSubmitThisListingVerifyProductAnd,
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() => error = context.splyzo.couldNotVerifySubmissionResponse);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  BuildToStatus get chip => switch (widget.listing.status) {
        CatalogListingStatus.approved => BuildToStatus.success,
        CatalogListingStatus.pending => BuildToStatus.pending,
        CatalogListingStatus.rejected => BuildToStatus.warning,
        CatalogListingStatus.suspended => BuildToStatus.danger,
        _ => BuildToStatus.neutral,
      };

  Widget item(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.bodySmall),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final listing = widget.listing;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
        children: [
          BuildToSectionHeading(
            title: SplyzoLanguageScope.of(context).listingDetails,
            subtitle: SplyzoLanguageScope.of(context).productPriceCustomersSee,
          ),
          const SizedBox(height: 16),
          if (listing.imageUrl != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network(
                widget.repository.client.origin
                    .resolve(listing.imageUrl!)
                    .toString(),
                height: 200,
                width: double.infinity,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 16),
          ],
          BuildToCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  listing.productName ?? listing.sku,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  '${catalogInr(listing.unitPrice)} / ${listing.unitCode}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                BuildToStatusChip(
                  label: SplyzoLanguageScope.of(
                    context,
                  ).catalogListingStatusLabel(listing.status.name),
                  status: chip,
                ),
                if (widget.canWrite && listing.status.canEdit) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: BuildToPrimaryButton(
                      label: SplyzoLanguageScope.of(context).editProduct,
                      icon: Icons.edit_outlined,
                      onPressed: busy ? null : () => unawaited(edit()),
                    ),
                  ),
                ],
                if (widget.canWrite && listing.status.canSubmit) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : () => unawaited(submit()),
                      icon: const Icon(Icons.send_outlined),
                      label: Text(context.splyzo.submitForApproval),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 15),
          BuildToCard(
            child: Column(
              children: [
                item(
                    SplyzoLanguageScope.of(context).packSize, listing.packSize),
                item(SplyzoLanguageScope.of(context).minimumOrder2,
                    listing.minOrderQty),
                item(SplyzoLanguageScope.of(context).quantityStep,
                    listing.stepQty),
                item(
                    SplyzoLanguageScope.of(context).maximumOrder,
                    listing.maxOrderQty ??
                        SplyzoLanguageScope.of(context).notSet),
                if (listing.mrpPaise != null)
                  item(
                    SplyzoLanguageScope.of(context).mrp,
                    '₹${catalogRupeesFromPaise(listing.mrpPaise!)}',
                  ),
                item(
                  SplyzoLanguageScope.of(context).gstRate2,
                  '${catalogPercentFromBps(listing.taxRateBps)}%',
                ),
                item(
                  SplyzoLanguageScope.of(context).gstIncludedPrice,
                  listing.taxInclusive
                      ? SplyzoLanguageScope.of(context).yes
                      : SplyzoLanguageScope.of(context).no,
                ),
                item(
                  SplyzoLanguageScope.of(context).visibleCustomers,
                  listing.active &&
                          listing.status == CatalogListingStatus.approved
                      ? SplyzoLanguageScope.of(context).yes
                      : SplyzoLanguageScope.of(context).no,
                ),
              ],
            ),
          ),
          const SizedBox(height: 17),
          BuildToSectionHeading(
            title: SplyzoLanguageScope.of(context).bulkDiscounts,
            subtitle: SplyzoLanguageScope.of(
              context,
            ).offerLowerPriceCustomersBuyMore,
          ),
          const SizedBox(height: 10),
          if (listing.tiers.isEmpty)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).bulkDiscountsYet,
              message: SplyzoLanguageScope.of(context).customersPayRegularPrice,
              icon: Icons.view_list_outlined,
            )
          else
            BuildToCard(
              child: Column(
                children: [
                  for (final tier in listing.tiers)
                    item(
                      SplyzoLanguageScope.of(context)
                          .fromTierLine(tier.minQty, listing.unitCode),
                      catalogInr(tier.pricePerUnit),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          if (listing.status == CatalogListingStatus.pending)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).visibleCustomersYet,
              message: SplyzoLanguageScope.of(
                context,
              ).productAwaitingIndependentCatalogApproval,
              icon: Icons.fact_check_outlined,
            ),
          if (widget.canWrite) ...[
            const SizedBox(height: 16),
            if (photoReviewSupported &&
                listing.status != CatalogListingStatus.archived)
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          builder: (_) => FractionallySizedBox(
                            heightFactor: .9,
                            child: SupplierPhotoReviewView(
                              repository: widget.repository,
                              listing: listing,
                            ),
                          ),
                        ),
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(
                  SplyzoLanguageScope.of(context).manageProductPhotos,
                ),
              ),
            const SizedBox(height: 10),
            if (listing.status.canPrice) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: busy ? null : () => unawaited(prices()),
                icon: const Icon(Icons.price_change_outlined),
                label: Text(
                  SplyzoLanguageScope.of(context).editBulkDiscounts,
                ),
              ),
            ],
          ],
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(
              error!,
              key: const Key('catalog-detail-error'),
              style: const TextStyle(color: BuildToPalette.danger),
            ),
          ],
          if (busy) const Center(child: BuildToLoadingIndicator()),
        ],
      ),
    );
  }
}

class _TierFields {
  _TierFields({String minimum = '', String price = ''})
      : min = TextEditingController(text: minimum),
        cost = TextEditingController(text: price);
  final TextEditingController min, cost;
  void dispose() {
    min.dispose();
    cost.dispose();
  }
}

class SupplierTierEditor extends StatefulWidget {
  const SupplierTierEditor({
    super.key,
    required this.supplierId,
    required this.listing,
    required this.repository,
  });
  final String supplierId;
  final CatalogListing listing;
  final SupplierCatalogRepository repository;
  @override
  State<SupplierTierEditor> createState() => _SupplierTierEditorState();
}

class _SupplierTierEditorState extends State<SupplierTierEditor> {
  late final List<_TierFields> rows = [
    for (final tier in widget.listing.tiers)
      _TierFields(minimum: tier.minQty, price: tier.pricePerUnit),
  ];
  bool busy = false, uncertain = false;
  String? error;

  @override
  void dispose() {
    for (final row in rows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (busy || uncertain) return;
    List<CatalogTier> tiers;
    try {
      tiers = rows
          .map((r) => CatalogTier(r.min.text.trim(), r.cost.text.trim()))
          .toList(growable: false);
      validateCatalogTiers(
        tiers,
        minOrderQty: widget.listing.minOrderQty,
        unitPrice: widget.listing.unitPrice,
      );
    } catch (_) {
      setState(
        () => error = context.splyzo.checkExactQuantityAndPriceValuesMinimums,
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final changed = await widget.repository.replaceTiers(
        supplierId: widget.supplierId,
        listing: widget.listing,
        tiers: tiers,
      );
      if (mounted) Navigator.pop(context, changed);
    } on SupplierV21Exception catch (e) {
      if (!mounted) return;
      setState(() {
        uncertain = e.problem == SupplierV21Problem.network;
        error = switch (e.problem) {
          SupplierV21Problem.conflict =>
            context.splyzo.newerListingVersionExistsCloseAndRefresh,
          SupplierV21Problem.network =>
            context.splyzo.pricingOutcomeIsUncertainCloseAndRefresh,
          SupplierV21Problem.forbidden ||
          SupplierV21Problem.notFound =>
            context.splyzo.supplierPermissionsChangedCloseAndRecheckAccess,
          _ => context.splyzo.pricingWasNotConfirmedReviewTierRules,
        };
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = context.splyzo.unableToSavePriceTiers);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          children: [
            BuildToSectionHeading(
              title: SplyzoLanguageScope.of(context).quantityPricing,
              subtitle:
                  SplyzoLanguageScope.of(context).setLowerPriceLargerOrders,
            ),
            const SizedBox(height: 14),
            BuildToCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    SplyzoLanguageScope.of(context).baseLine(
                      catalogInr(widget.listing.unitPrice),
                      widget.listing.unitCode,
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 7),
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).minimumOrderLine(widget.listing.minOrderQty),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            for (var index = 0; index < rows.length; index++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: BuildToCard(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              SplyzoLanguageScope.of(
                                context,
                              ).discountLine(index + 1),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip:
                                '${context.splyzo.removeItem} ${index + 1}',
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                      final row = rows.removeAt(index);
                                      row.dispose();
                                    }),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: BuildToPalette.danger,
                            ),
                          ),
                        ],
                      ),
                      TextField(
                        key: ValueKey('catalog-tier-min-$index'),
                        controller: rows[index].min,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: SplyzoLanguageScope.of(
                            context,
                          ).minimumQuantity,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: ValueKey('catalog-tier-price-$index'),
                        controller: rows[index].cost,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: SplyzoLanguageScope.of(context).unitPrice,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            OutlinedButton.icon(
              onPressed: busy || rows.length >= 12
                  ? null
                  : () => setState(() => rows.add(_TierFields())),
              icon: const Icon(Icons.add_rounded),
              label: Text(SplyzoLanguageScope.of(context).addBulkDiscount),
            ),
            const SizedBox(height: 8),
            Text(
              SplyzoLanguageScope.of(context)
                  .upDiscountsMustStartLargerQuantity,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(
                error!,
                key: const Key('catalog-tier-error'),
                style: const TextStyle(color: BuildToPalette.danger),
              ),
            ],
            const SizedBox(height: 20),
            BuildToPrimaryButton(
              label: rows.isEmpty
                  ? SplyzoLanguageScope.of(context).removeTiers
                  : SplyzoLanguageScope.of(context).saveQuantityPricing,
              busy: busy,
              icon: Icons.save_outlined,
              onPressed: busy || uncertain ? null : () => unawaited(save()),
            ),
          ],
        ),
      );
}
