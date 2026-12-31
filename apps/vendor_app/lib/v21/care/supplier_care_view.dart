import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import '../orders/supplier_orders_repository.dart';
import 'supplier_care_repository.dart';

/// Supplier care: independent return approval and moderated customer feedback.
/// Receiving goods never refunds the customer or restocks a warehouse.
class SupplierCareView extends StatefulWidget {
  const SupplierCareView({
    super.key,
    required this.supplierId,
    required this.repository,
    required this.ordersRepository,
    required this.canReceive,
    this.onRecheckAccess,
  });
  final String supplierId;
  final SupplierCareRepository repository;
  final SupplierOrdersRepository ordersRepository;
  final bool canReceive;
  final VoidCallback? onRecheckAccess;

  @override
  State<SupplierCareView> createState() => _SupplierCareViewState();
}

class _SupplierCareViewState extends State<SupplierCareView> {
  List<SupplierOrder> orders = const [];
  List<SupplierReturn> returns = const [];
  List<SupplierCustomerReview> reviews = const [];
  bool ordersTruncated = false;
  bool reviewsTruncated = false;
  String? selectedOrder;
  String? error;
  bool loading = true;
  int generation = 0;
  int section = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void didUpdateWidget(SupplierCareView old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId ||
        old.repository != widget.repository ||
        old.ordersRepository != widget.ordersRepository ||
        old.canReceive != widget.canReceive) {
      selectedOrder = null;
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  Future<void> refresh({String? orderId}) async {
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = null;
      orders = const [];
      returns = const [];
      reviews = const [];
      ordersTruncated = false;
      reviewsTruncated = false;
    });
    try {
      final base = await Future.wait<Object>([
        widget.ordersRepository.ordersPage(widget.supplierId),
        widget.repository.reviewsPage(widget.supplierId),
      ]);
      if (!mounted || ticket != generation) return;
      final orderPage = base[0] as ({
        List<SupplierOrder> items,
        String? nextCursor,
        bool truncated,
      });
      final reviewPage = base[1] as SupplierListPage<SupplierCustomerReview>;
      final recent = orderPage.items;
      final feedback = reviewPage.items;
      final preferred = orderId ?? selectedOrder;
      final next = recent.any((o) => o.id == preferred)
          ? preferred
          : (recent.isEmpty ? null : recent.first.id);
      final claims = next == null
          ? <SupplierReturn>[]
          : await widget.repository.returns(widget.supplierId, next);
      if (!mounted || ticket != generation) return;
      setState(() {
        orders = recent;
        ordersTruncated = orderPage.truncated;
        reviews = feedback;
        reviewsTruncated = reviewPage.truncated;
        returns = claims;
        selectedOrder = next;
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
            context.splyzo.supplierMembershipOrThisOrderIsNo,
          _ => SplyzoLanguageScope.of(
              context,
            ).returnsReviewsCouldVerifiedOldData,
        };
      });
    }
  }

  Future<void> receive(SupplierReturn item) async {
    if (!widget.canReceive || !item.status.canReceive) return;
    final quantities = {
      for (final line in item.items)
        line.orderItemId: TextEditingController(
          text: line.receivedQuantity ?? '0',
        ),
    };
    final conditions = {
      for (final line in item.items)
        line.orderItemId: TextEditingController(text: line.condition ?? ''),
    };
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.splyzo.confirmReturnedGoods),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.splyzo
                    .enterCumulativeQuantitiesActuallyReceivedIncludingZero,
              ),
              for (final line in item.items) ...[
                const SizedBox(height: 12),
                Text(
                  context.splyzo.materialApprovedLine(
                    line.orderItemId.substring(line.orderItemId.length - 8),
                    line.quantity,
                  ),
                ),
                TextField(
                  controller: quantities[line.orderItemId],
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: SplyzoLanguageScope.of(context).totalReceived,
                  ),
                ),
                TextField(
                  controller: conditions[line.orderItemId],
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: SplyzoLanguageScope.of(
                      context,
                    ).conditionMissingGoods,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.splyzo.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(context.splyzo.goodsPhysicallyReceived),
          ),
        ],
      ),
    );
    final actual = quantities.map((id, c) => MapEntry(id, c.text.trim()));
    final notes = conditions.map((id, c) => MapEntry(id, c.text.trim()));
    for (final c in [...quantities.values, ...conditions.values]) {
      c.dispose();
    }
    if (!mounted || yes != true) return;
    try {
      await widget.repository.receive(
        supplierId: widget.supplierId,
        item: item,
        quantities: actual,
        conditions: notes,
      );
      if (mounted) await refresh();
    } catch (e) {
      if (!mounted) return;
      final message = switch (e) {
        SupplierV21Exception(problem: SupplierV21Problem.conflict) =>
          SplyzoLanguageScope.of(
            context,
          ).returnCurrentlyApprovedReceiptRefreshReview,
        SupplierV21Exception(problem: SupplierV21Problem.network) =>
          context.splyzo.receiptOutcomeIsUncertainRefreshBeforeAttempting,
        SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
        SupplierV21Exception(
          problem: SupplierV21Problem.notFound,
        ) =>
          context.splyzo.supplierPermissionWasChangedRecheckAccess,
        _ => context.splyzo.physicalReceiptNotConfirmedRefreshBeforeTrying,
      };
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: const [BuildToSkeleton(height: 145), BuildToSkeleton()],
      );
    }
    if (error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          BuildToStatePanel(
            title: SplyzoLanguageScope.of(context).supplierCareUnavailable,
            message: error!,
            actionLabel: SplyzoLanguageScope.of(context).retry,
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
        key: const Key('supplier-care-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
        children: [
          Text(
            SplyzoLanguageScope.of(context).returnsReviews2,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          BuildToCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.assignment_return_outlined,
                  color: BuildToPalette.navy,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        SplyzoLanguageScope.of(context).returnsRefunds,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).splyzoApprovesReturnsReceivingGoodsAutomatically,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(SplyzoLanguageScope.of(context).returnClaims),
                selected: section == 0,
                onSelected: (_) => setState(() => section = 0),
              ),
              ChoiceChip(
                label: Text(
                  SplyzoLanguageScope.of(context).customerReviews,
                ),
                selected: section == 1,
                onSelected: (_) => setState(() => section = 1),
              ),
            ],
          ),
          const SizedBox(height: 15),
          if (section == 0) ...[
            BuildToSectionHeading(
              title: SplyzoLanguageScope.of(context).returnClaims,
              subtitle: SplyzoLanguageScope.of(
                context,
              ).chooseOrderSeeReturnRequests,
            ),
            const SizedBox(height: 10),
            if (orders.isEmpty)
              BuildToStatePanel(
                title: SplyzoLanguageScope.of(context).supplierOrders,
                message: SplyzoLanguageScope.of(
                  context,
                ).returnsBecomeVisibleAgainstCustomerOrder,
                icon: Icons.assignment_return_outlined,
              )
            else
              DropdownButtonFormField<String>(
                key: ValueKey(selectedOrder),
                initialValue: selectedOrder,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: SplyzoLanguageScope.of(context).supplierOrder,
                ),
                items: orders
                    .map(
                      (o) => DropdownMenuItem(
                        value: o.id,
                        child: Text(
                          SplyzoLanguageScope.of(context).orderLine(
                            o.id.substring(o.id.length - 8).toUpperCase(),
                            SplyzoLanguageScope.of(
                              context,
                            ).dashboardOrderStatusLabel(o.status.name),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (id) {
                  if (id != null) unawaited(refresh(orderId: id));
                },
              ),
            const SizedBox(height: 14),
            if (orders.isNotEmpty && returns.isEmpty)
              BuildToStatePanel(
                title: SplyzoLanguageScope.of(context).returnClaimsOrder,
                message: SplyzoLanguageScope.of(
                  context,
                ).viewContainsServerVerifiedSupplierOwned,
              ),
            ...returns.map(
              (claim) => BuildToCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            SplyzoLanguageScope.of(context).returnLine(
                              claim.id
                                  .substring(claim.id.length - 8)
                                  .toUpperCase(),
                            ),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        BuildToStatusChip(
                          label: SplyzoLanguageScope.of(
                            context,
                          ).returnStatusLabel(claim.status.name),
                          status: claim.status == SupplierReturnStatus.received
                              ? BuildToStatus.success
                              : claim.status == SupplierReturnStatus.rejected
                                  ? BuildToStatus.danger
                                  : BuildToStatus.pending,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(claim.reason),
                    ...claim.items.map(
                      (line) => Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).requestedReceivedItemLine(
                          line.quantity,
                          line.receivedQuantity ??
                              SplyzoLanguageScope.of(context).verified2,
                          line.condition ?? '',
                          line.orderItemId.substring(
                            line.orderItemId.length - 8,
                          ),
                        ),
                      ),
                    ),
                    if (claim.resolutionNote != null)
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).supportNoteLine(claim.resolutionNote),
                      ),
                    if (claim.evidenceCount > 0)
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).privateEvidenceItemsFileLine(claim.evidenceCount),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      SplyzoLanguageScope.of(context).financeREFUNDED,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: BuildToPalette.warning,
                      ),
                    ),
                    if (widget.canReceive && claim.status.canReceive) ...[
                      const Divider(),
                      BuildToPrimaryButton(
                        label: SplyzoLanguageScope.of(
                          context,
                        ).confirmGoodsReceived,
                        icon: Icons.inventory_2_outlined,
                        onPressed: () => unawaited(receive(claim)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (ordersTruncated) Text(context.splyzo.moreListItemsExist),
          ] else ...[
            BuildToSectionHeading(
              title: SplyzoLanguageScope.of(context).customerFeedback,
              subtitle: SplyzoLanguageScope.of(
                context,
              ).splyzoSupportReviewsCustomerFeedback,
            ),
            const SizedBox(height: 12),
            if (reviews.isEmpty)
              BuildToStatePanel(
                title: SplyzoLanguageScope.of(context).customerReviewsYet,
                message: SplyzoLanguageScope.of(
                  context,
                ).verifiedSupplierFeedbackAppearHere,
              ),
            ...reviews.map(
              (review) => BuildToCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            SplyzoLanguageScope.of(
                              context,
                            ).starsLine(review.rating),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        BuildToStatusChip(
                          label: SplyzoLanguageScope.of(
                            context,
                          ).reviewStatusLabel(review.status.name),
                          status:
                              review.status == SupplierReviewStatus.published
                                  ? BuildToStatus.success
                                  : BuildToStatus.pending,
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    if (review.comment != null) Text(review.comment!),
                    const SizedBox(height: 5),
                    Text(
                      SplyzoLanguageScope.of(context).orderLine2(
                        review.supplierOrderId
                            .substring(review.supplierOrderId.length - 8)
                            .toUpperCase(),
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            if (reviewsTruncated) Text(context.splyzo.moreListItemsExist),
          ],
        ],
      ),
    );
  }
}
