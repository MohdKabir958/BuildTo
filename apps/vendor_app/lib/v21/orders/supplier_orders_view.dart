import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import '../dashboard/supplier_dashboard_models.dart';
import '../delivery/supplier_delivery_models.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_orders_repository.dart';
import '../notifications/supplier_notifications.dart';

class SupplierOrdersView extends StatefulWidget {
  const SupplierOrdersView({
    super.key,
    required this.supplierId,
    required this.repository,
    required this.canFulfill,
    this.onRecheckAccess,
    this.onOpenShipments,
    this.highlightOrderId,
  });
  final String supplierId;

  /// Deep-linked order: list opens unfiltered, pages until found (bounded),
  /// and the card is highlighted.
  final String? highlightOrderId;
  final SupplierOrdersRepository repository;
  final bool canFulfill;
  final VoidCallback? onRecheckAccess;
  final void Function(SupplierOrder)? onOpenShipments;

  @override
  State<SupplierOrdersView> createState() => _SupplierOrdersViewState();
}

class _SupplierOrdersViewState extends State<SupplierOrdersView> {
  List<SupplierOrder> orders = const [];
  String? cursor;
  bool truncated = false;
  bool loadingMore = false;
  bool loading = true;
  bool deciding = false;
  String? error;
  int generation = 0;
  String filter = 'ALL';
  ({String? phone, String? whatsapp})? support;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
    unawaited(() async {
      try {
        final contact = await SupplierNotificationsRepository(
          widget.repository.client,
        ).supportContact();
        if (mounted) setState(() => support = contact);
      } catch (_) {
        // Support buttons simply stay hidden until admin adds a number.
      }
    }());
  }

  @override
  void didUpdateWidget(SupplierOrdersView old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId ||
        old.repository != widget.repository ||
        old.canFulfill != widget.canFulfill ||
        old.highlightOrderId != widget.highlightOrderId) {
      if (widget.highlightOrderId != null) filter = 'ALL';
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  final _seenCursors = <String>{};

  Future<void> refresh() async {
    _seenCursors.clear();
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = null;
      orders = const [];
      cursor = null;
      truncated = false;
    });
    try {
      var page = await widget.repository.ordersPage(widget.supplierId);
      var items = page.items;
      var next = page.nextCursor;
      var more = page.truncated;
      if (next != null && !_seenCursors.add(next)) {
        next = null;
        more = true;
      }
      // Deep link: page (bounded, repeat-guarded) until the order is found.
      var hops = 0;
      while (widget.highlightOrderId != null &&
          next != null &&
          hops < 20 &&
          !items.any((o) => o.id == widget.highlightOrderId)) {
        final requested = next;
        page = await widget.repository.ordersPage(
          widget.supplierId,
          cursor: requested,
        );
        final seen = items.map((o) => o.id).toSet();
        items = [...items, ...page.items.where((o) => seen.add(o.id))];
        final candidate = page.nextCursor;
        final repeated = candidate != null &&
            (candidate == requested || !_seenCursors.add(candidate));
        next = repeated ? null : candidate;
        more = page.truncated || repeated;
        hops++;
      }
      if (!mounted || ticket != generation) return;
      setState(() {
        orders = items;
        cursor = next;
        truncated = more;
        loading = false;
      });
    } catch (exception) {
      if (!mounted || ticket != generation) return;
      setState(() {
        loading = false;
        error = switch (exception) {
          SupplierV21Exception(problem: SupplierV21Problem.authentication) =>
            context.splyzo.yourClerkSessionHasExpired,
          SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
          SupplierV21Exception(
            problem: SupplierV21Problem.notFound,
          ) =>
            context.splyzo.yourApprovedSupplierMembershipCouldNotBe,
          _ => context.splyzo.orderQueueUnavailablePreviousOrderDetailsWere,
        };
      });
    }
  }

  Future<void> loadMore() async {
    final requested = cursor;
    if (requested == null || loadingMore || loading) return;
    final ticket = generation;
    setState(() => loadingMore = true);
    try {
      final page = await widget.repository.ordersPage(
        widget.supplierId,
        cursor: requested,
      );
      if (!mounted || ticket != generation) return;
      setState(() {
        final seen = orders.map((o) => o.id).toSet();
        orders = [...orders, ...page.items.where((o) => seen.add(o.id))];
        final next = page.nextCursor;
        final repeated =
            next != null && (next == requested || !_seenCursors.add(next));
        cursor = repeated ? null : next;
        truncated = page.truncated || repeated;
      });
    } catch (e) {
      if (mounted && ticket == generation) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure(e))));
      }
    } finally {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  String failure(Object e) => switch (e) {
        SupplierV21Exception(problem: SupplierV21Problem.conflict) =>
          context.splyzo.backendRejectedTransitionPaymentCodSelectionCommitted,
        SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
        SupplierV21Exception(
          problem: SupplierV21Problem.notFound,
        ) =>
          context.splyzo.supplierPermissionChangedRecheckAccessBeforeActing,
        SupplierV21Exception(problem: SupplierV21Problem.network) =>
          context.splyzo.outcomeUnknownRefreshOrdersBeforeAttemptingAnother,
        FormatException() => context.splyzo.checkRejectionReasonAndTryAgain,
        _ => context.splyzo.couldNotConfirmOrderDecisionRefreshQueue,
      };

  Future<void> accept(SupplierOrder order) async {
    if (deciding ||
        !widget.canFulfill ||
        !order.pending ||
        order.canAccept == false) {
      return;
    }
    setState(() => deciding = true);
    try {
      final yes = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(context.splyzo.acceptSupplierOrder),
          content: Text(context.splyzo.splyzoWillCheckPaymentOrCashOn),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(context.splyzo.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(context.splyzo.confirmAcceptance),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
      try {
        await widget.repository.accept(widget.supplierId, order.id);
        if (mounted) await refresh();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure(e))));
        await refresh();
      }
    } finally {
      if (mounted) setState(() => deciding = false);
    }
  }

  Future<void> reject(SupplierOrder order) async {
    if (deciding ||
        !widget.canFulfill ||
        !order.pending ||
        (order.canReject ?? order.canRejectUnpaid) == false) {
      return;
    }
    setState(() => deciding = true);
    try {
      final reason = TextEditingController();
      String? result;
      try {
        result = await showDialog<String>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(context.splyzo.rejectThisOrderQuestion),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.splyzo.ordersHelp),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  minLines: 2,
                  maxLines: 3,
                  maxLength: 200,
                  decoration: InputDecoration(
                    labelText: SplyzoLanguageScope.of(
                      context,
                    ).reasonLeastCharacters,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: Text(context.splyzo.back),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, reason.text.trim()),
                child: Text(context.splyzo.rejectOrder),
              ),
            ],
          ),
        );
      } finally {
        reason.dispose();
      }
      if (result == null || !mounted) return;
      try {
        await widget.repository.rejectUnpaid(
          supplierId: widget.supplierId,
          supplierOrderId: order.id,
          reason: result,
        );
        if (mounted) await refresh();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure(e))));
        await refresh();
      }
    } finally {
      if (mounted) setState(() => deciding = false);
    }
  }

  void showOrderTerms(SupplierOrder order) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .9,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              SplyzoLanguageScope.of(context).orderMaterialsRecordedTerms,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            SelectableText(
              SplyzoLanguageScope.of(
                context,
              ).purchaseOrderLine(order.purchaseOrderId),
            ),
            if (order.siteAccessNotes?.trim().isNotEmpty == true)
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).siteAccessLine(order.siteAccessNotes),
              ),
            Text(
              SplyzoLanguageScope.of(
                context,
              ).termsOriginalOrderSnapshotsCurrentCatalog,
            ),
            for (final line in order.items) ...[
              const Divider(),
              Text(
                line.name ?? line.sku,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text('${line.quantity} ${line.unitCode} · ${line.sku}'),
              if (line.unitPrice != null)
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).recordedUnitPriceLine(catalogInr(line.unitPrice!)),
                ),
              if (line.dailyDealId != null)
                Text(SplyzoLanguageScope.of(context).dailyDealApplied),
              if (line.discountPaise != null)
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).recordedDiscountLine(deliveryMoney(line.discountPaise!)),
                ),
              if (line.lineTotalPaise != null)
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).lineTotalLine(deliveryMoney(line.lineTotalPaise!)),
                ),
              if (line.returnTerms == null)
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).returnTermsRecordedVerifySupport,
                )
              else ...[
                Text(
                  SplyzoLanguageScope.of(context).versionLine(
                    line.returnTerms!.title,
                    line.returnTerms!.version,
                  ),
                ),
                Text(
                  SplyzoLanguageScope.of(context).returnsExchangesLine(
                    line.returnTerms!.returnsAllowed
                        ? SplyzoLanguageScope.of(context).allowed
                        : SplyzoLanguageScope.of(context).allowed2,
                    line.returnTerms!.exchangeAllowed
                        ? SplyzoLanguageScope.of(context).allowed
                        : SplyzoLanguageScope.of(context).allowed2,
                  ),
                ),
                if (line.returnTerms!.windowDays != null)
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).windowDaysLine(line.returnTerms!.windowDays),
                  ),
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).conditionsLine(line.returnTerms!.conditions),
                ),
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).exclusionsLine(line.returnTerms!.exclusions),
                ),
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).supportLine(line.returnTerms!.supportInstructions),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: const [BuildToSkeleton(height: 140), BuildToSkeleton()],
      );
    }
    if (error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          BuildToStatePanel(
            title: SplyzoLanguageScope.of(context).ordersUnavailable,
            message: error!,
            actionLabel: SplyzoLanguageScope.of(context).retryOrders,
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
    final visible = orders
        .where(
          (o) =>
              filter == 'ALL' ||
              filter == 'PENDING' && o.pending ||
              filter == 'ACTIVE' && o.status.fulfillmentInProgress ||
              filter == 'CLOSED' &&
                  !o.pending &&
                  !o.status.fulfillmentInProgress,
        )
        .toList();
    final pending = orders.where((o) => o.pending).length;
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-orders-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.splyzo.orders,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              IconButton(
                onPressed: () => unawaited(refresh()),
                icon: const Icon(Icons.refresh_rounded),
                tooltip: context.splyzo.refresh,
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
                  Icons.receipt_long_outlined,
                  color: BuildToPalette.navy,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${cursor != null ? '$pending+' : pending} ${context.splyzo.newOrders}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).checkPaymentAvailableStockAcceptingOrder,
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
            spacing: 7,
            runSpacing: 5,
            children: [
              for (final entry in {
                'ALL': SplyzoLanguageScope.of(context).all,
                'PENDING': SplyzoLanguageScope.of(context).newLabel,
                'ACTIVE': SplyzoLanguageScope.of(context).progress,
                'CLOSED': SplyzoLanguageScope.of(context).closed,
              }.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: filter == entry.key,
                  onSelected: (_) => setState(() => filter = entry.key),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (visible.isEmpty)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).ordersView,
              message: SplyzoLanguageScope.of(context).pullRefreshOrderList,
              icon: Icons.receipt_long_outlined,
            ),
          ...visible.map(
            (order) => Container(
              key: ValueKey('supplier-order-${order.id}'),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: order.id == widget.highlightOrderId
                  ? BoxDecoration(
                      border: Border.all(
                        color: SplyzoColors.orangeDark,
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    )
                  : null,
              child: Semantics(
                selected: order.id == widget.highlightOrderId,
                child: BuildToCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              SplyzoLanguageScope.of(context).orderLine2(
                                order.id
                                    .substring(order.id.length - 8)
                                    .toUpperCase(),
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          BuildToStatusChip(
                            label: SplyzoLanguageScope.of(
                              context,
                            ).dashboardOrderStatusLabel(order.status.name),
                            status: order.pending
                                ? BuildToStatus.pending
                                : order.status == DashboardOrderStatus.delivered
                                    ? BuildToStatus.success
                                    : order.status ==
                                            DashboardOrderStatus.rejected
                                        ? BuildToStatus.danger
                                        : BuildToStatus.neutral,
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).supplierTotalLine(deliveryMoney(order.totalPaise)),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      if (order.pending && order.acceptBy != null) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SplyzoCountdown(
                            deadline: order.acceptBy!,
                            label: context.splyzo.acceptTimeLeft,
                            onExpired: () => unawaited(refresh()),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Builder(
                        builder: (context) {
                          final strings = context.splyzo;
                          final window = splyzoHumanDeliveryWindow(
                            order.deliveryFrom,
                            order.deliveryUntil,
                            strings,
                          );
                          return Text(
                            window == null
                                ? '${strings.deliveryTime}: ${strings.waitingSupplier}'
                                : '${strings.deliveryTime}: $window',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      if (order.customerContact?.phone != null) ...[
                        Text(
                          '${context.splyzo.customerContact}'
                          '${order.customerContact!.name == null ? '' : ': ${order.customerContact!.name}'}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        SplyzoContactActions(
                          phone: order.customerContact!.phone,
                        ),
                        const SizedBox(height: 8),
                      ],
                      ...order.items.take(4).map(
                            (line) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text(
                                '${line.sku} • ${line.quantity} ${line.unitCode}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                      if (order.items.length > 4)
                        Text(
                          SplyzoLanguageScope.of(
                            context,
                          ).additionalMaterialLinesLine(order.items.length - 4),
                        ),
                      OutlinedButton.icon(
                        onPressed:
                            deciding ? null : () => showOrderTerms(order),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: Text(
                          SplyzoLanguageScope.of(context).viewOrderDetails,
                        ),
                      ),
                      if (order.items.any((line) => line.dailyDealId != null))
                        Text(
                          SplyzoLanguageScope.of(context).includesSpecialOffer,
                        ),
                      const Divider(),
                      if (order.acceptanceBlockReason != null)
                        Text(
                          order.acceptanceBlockReason!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      if (widget.canFulfill && order.pending)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FilledButton.icon(
                              onPressed: deciding || order.canAccept == false
                                  ? null
                                  : () => unawaited(accept(order)),
                              icon: const Icon(Icons.check_circle_outline),
                              label: Text(context.splyzo.acceptOrder),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: deciding ||
                                      (order.canReject ??
                                              order.canRejectUnpaid) ==
                                          false
                                  ? null
                                  : () => unawaited(reject(order)),
                              child: Text(context.splyzo.rejectOrder),
                            ),
                          ],
                        ),
                      if (!widget.canFulfill)
                        Text(
                          SplyzoLanguageScope.of(
                            context,
                          ).viewOrdersButCannotMakeChanges,
                          style: const TextStyle(color: BuildToPalette.muted),
                        ),
                      if (widget.onOpenShipments != null &&
                          (order.status.fulfillmentInProgress ||
                              order.status == DashboardOrderStatus.delivered))
                        OutlinedButton.icon(
                          onPressed: deciding
                              ? null
                              : () => widget.onOpenShipments!(order),
                          icon: const Icon(Icons.local_shipping_outlined),
                          label: Text(
                            SplyzoLanguageScope.of(context).shipments,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (cursor != null)
            OutlinedButton(
              onPressed: loadingMore ? null : () => unawaited(loadMore()),
              child: loadingMore
                  ? const BuildToLoadingIndicator()
                  : Text(SplyzoLanguageScope.of(context).loadMoreOrders),
            ),
          if (support?.phone != null || support?.whatsapp != null) ...[
            const SizedBox(height: 14),
            Text(
              context.splyzo.helpSupport,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            SplyzoContactActions(
              phone: support?.phone,
              whatsapp: support?.whatsapp,
            ),
          ],
          if (cursor != null)
            Text(
              SplyzoLanguageScope.of(
                context,
              ).moreOrdersAvailableCountsAboveLower,
            )
          else if (truncated)
            Text(context.splyzo.moreListItemsExist),
        ],
      ),
    );
  }
}
