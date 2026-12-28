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
        final contact =
            await SupplierNotificationsRepository(widget.repository.client)
                .supportContact();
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

  Future<void> refresh() async {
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
      // Deep link: page (bounded, repeat-guarded) until the order is found.
      var hops = 0;
      while (widget.highlightOrderId != null &&
          next != null &&
          hops < 20 &&
          !items.any((o) => o.id == widget.highlightOrderId)) {
        final requested = next;
        page = await widget.repository
            .ordersPage(widget.supplierId, cursor: requested);
        final seen = items.map((o) => o.id).toSet();
        items = [...items, ...page.items.where((o) => seen.add(o.id))];
        next = page.nextCursor == requested ? null : page.nextCursor;
        more = page.truncated;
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
            'Your Clerk session has expired.',
          SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
          SupplierV21Exception(problem: SupplierV21Problem.notFound) =>
            'Your approved supplier membership could not be verified.',
          _ => 'Order queue unavailable. Previous order details were cleared.',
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
      final page = await widget.repository
          .ordersPage(widget.supplierId, cursor: requested);
      if (!mounted || ticket != generation) return;
      setState(() {
        final seen = orders.map((o) => o.id).toSet();
        orders = [...orders, ...page.items.where((o) => seen.add(o.id))];
        cursor = page.nextCursor == requested ? null : page.nextCursor;
        truncated = page.truncated;
      });
    } catch (e) {
      if (mounted && ticket == generation) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure(e))));
      }
    } finally {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  String failure(Object e) => switch (e) {
        SupplierV21Exception(problem: SupplierV21Problem.conflict) =>
          'Backend rejected the transition. Payment, COD selection, committed stock or order status may have changed.',
        SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
        SupplierV21Exception(problem: SupplierV21Problem.notFound) =>
          'Supplier permission changed. Recheck access before acting.',
        SupplierV21Exception(problem: SupplierV21Problem.network) =>
          'Outcome unknown. Refresh orders before attempting another action.',
        FormatException() => 'Check the rejection reason and try again.',
        _ => 'Could not confirm the order decision. Refresh the queue.',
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
          title: const Text('Accept supplier order?'),
          content: const Text(
              'Splyzo will check payment or cash-on-delivery eligibility and reserved stock before confirming this order.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Confirm acceptance')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
      try {
        await widget.repository.accept(widget.supplierId, order.id);
        if (mounted) await refresh();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure(e))));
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
            title: Text(context.splyzo.cancel),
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
                    decoration: const InputDecoration(
                      labelText: 'Reason (at least 12 characters)',
                    )),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Cancel')),
              TextButton(
                  onPressed: () => Navigator.pop(dialog, reason.text.trim()),
                  child: Text(context.splyzo.cancel)),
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure(e))),
        );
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
            child: ListView(padding: const EdgeInsets.all(20), children: [
              Text('Order materials and recorded terms',
                  style: Theme.of(context).textTheme.titleLarge),
              SelectableText('Purchase order: ${order.purchaseOrderId}'),
              if (order.siteAccessNotes?.trim().isNotEmpty == true)
                Text('Site access: ${order.siteAccessNotes}'),
              const Text(
                  'Terms are the original order snapshots, not current catalog policies.'),
              for (final line in order.items) ...[
                const Divider(),
                Text(line.name ?? line.sku,
                    style: Theme.of(context).textTheme.titleMedium),
                Text('${line.quantity} ${line.unitCode} · ${line.sku}'),
                if (line.unitPrice != null)
                  Text('Recorded unit price: ${catalogInr(line.unitPrice!)}'),
                if (line.dailyDealId != null) const Text('Daily deal applied'),
                if (line.discountPaise != null)
                  Text(
                      'Recorded discount: ${deliveryMoney(line.discountPaise!)}'),
                if (line.lineTotalPaise != null)
                  Text('Line total: ${deliveryMoney(line.lineTotalPaise!)}'),
                if (line.returnTerms == null)
                  const Text('Return terms not recorded — verify with support.')
                else ...[
                  Text(
                      '${line.returnTerms!.title} · Version ${line.returnTerms!.version}'),
                  Text(
                      'Returns: ${line.returnTerms!.returnsAllowed ? 'Allowed' : 'Not allowed'} · Exchanges: ${line.returnTerms!.exchangeAllowed ? 'Allowed' : 'Not allowed'}'),
                  if (line.returnTerms!.windowDays != null)
                    Text('Window: ${line.returnTerms!.windowDays} days'),
                  Text('Conditions: ${line.returnTerms!.conditions}'),
                  Text('Exclusions: ${line.returnTerms!.exclusions}'),
                  Text('Support: ${line.returnTerms!.supportInstructions}'),
                ],
              ],
            ])));
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
          padding: const EdgeInsets.all(20),
          children: const [BuildToSkeleton(height: 140), BuildToSkeleton()]);
    }
    if (error != null) {
      return ListView(padding: const EdgeInsets.all(20), children: [
        BuildToStatePanel(
            title: 'Orders unavailable',
            message: error!,
            actionLabel: 'Retry orders',
            onAction: () => unawaited(refresh())),
        if (widget.onRecheckAccess != null)
          OutlinedButton(
              onPressed: widget.onRecheckAccess,
              child: const Text('Recheck supplier access')),
      ]);
    }
    final visible = orders
        .where((o) =>
            filter == 'ALL' ||
            filter == 'PENDING' && o.pending ||
            filter == 'ACTIVE' && o.status.fulfillmentInProgress ||
            filter == 'CLOSED' && !o.pending && !o.status.fulfillmentInProgress)
        .toList();
    final pending = orders.where((o) => o.pending).length;
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-orders-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
        children: [
          Row(children: [
            Expanded(
                child: Text(context.splyzo.orders,
                    style: Theme.of(context).textTheme.headlineMedium)),
            IconButton(
                onPressed: () => unawaited(refresh()),
                icon: const Icon(Icons.refresh_rounded),
                tooltip: context.splyzo.refresh),
          ]),
          const SizedBox(height: 12),
          BuildToCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.receipt_long_outlined,
                    color: BuildToPalette.navy),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${cursor != null ? '$pending+' : pending} ${context.splyzo.newOrders}',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                          'Check payment and available stock before accepting an order.',
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 7, runSpacing: 5, children: [
            for (final entry in const {
              'ALL': 'All',
              'PENDING': 'New',
              'ACTIVE': 'In progress',
              'CLOSED': 'Closed'
            }.entries)
              ChoiceChip(
                  label: Text(entry.value),
                  selected: filter == entry.key,
                  onSelected: (_) => setState(() => filter = entry.key)),
          ]),
          const SizedBox(height: 14),
          if (visible.isEmpty)
            const BuildToStatePanel(
              title: 'No orders in this view',
              message: 'Pull to refresh your order list.',
              icon: Icons.receipt_long_outlined,
            ),
          ...visible.map((order) => Container(
                key: ValueKey('supplier-order-${order.id}'),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: order.id == widget.highlightOrderId
                    ? BoxDecoration(
                        border: Border.all(
                            color: SplyzoColors.orangeDark, width: 2),
                        borderRadius: BorderRadius.circular(16),
                      )
                    : null,
                child: Semantics(
                  selected: order.id == widget.highlightOrderId,
                  child: BuildToCard(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(
                                child: Text(
                                    'Order ${order.id.substring(order.id.length - 8).toUpperCase()}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium)),
                            BuildToStatusChip(
                              label: order.status.label,
                              status: order.pending
                                  ? BuildToStatus.pending
                                  : order.status ==
                                          DashboardOrderStatus.delivered
                                      ? BuildToStatus.success
                                      : order.status ==
                                              DashboardOrderStatus.rejected
                                          ? BuildToStatus.danger
                                          : BuildToStatus.neutral,
                            ),
                          ]),
                          const SizedBox(height: 9),
                          Text(
                              'Supplier total: ${deliveryMoney(order.totalPaise)}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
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
                          Builder(builder: (context) {
                            final strings = context.splyzo;
                            final window = splyzoHumanDeliveryWindow(
                                order.deliveryFrom,
                                order.deliveryUntil,
                                strings);
                            return Text(
                              window == null
                                  ? '${strings.deliveryTime}: ${strings.waitingSupplier}'
                                  : '${strings.deliveryTime}: $window',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            );
                          }),
                          const SizedBox(height: 8),
                          if (order.customerContact?.phone != null) ...[
                            Text(
                              '${context.splyzo.customerContact}'
                              '${order.customerContact!.name == null ? '' : ': ${order.customerContact!.name}'}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            SplyzoContactActions(
                                phone: order.customerContact!.phone),
                            const SizedBox(height: 8),
                          ],
                          ...order.items.take(4).map((line) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3),
                                child: Text(
                                    '${line.sku} • ${line.quantity} ${line.unitCode}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                              )),
                          if (order.items.length > 4)
                            Text(
                                '+ ${order.items.length - 4} additional material lines'),
                          OutlinedButton.icon(
                              onPressed:
                                  deciding ? null : () => showOrderTerms(order),
                              icon: const Icon(Icons.receipt_long_outlined),
                              label: const Text('View order details')),
                          if (order.items
                              .any((line) => line.dailyDealId != null))
                            const Text('Includes a special offer'),
                          const Divider(),
                          if (order.acceptanceBlockReason != null)
                            Text(order.acceptanceBlockReason!,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error)),
                          if (widget.canFulfill && order.pending)
                            Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  FilledButton.icon(
                                      onPressed:
                                          deciding || order.canAccept == false
                                              ? null
                                              : () => unawaited(accept(order)),
                                      icon: const Icon(
                                          Icons.check_circle_outline),
                                      label: Text(context.splyzo.acceptOrder)),
                                  const SizedBox(height: 8),
                                  OutlinedButton(
                                      onPressed: deciding ||
                                              (order.canReject ??
                                                      order.canRejectUnpaid) ==
                                                  false
                                          ? null
                                          : () => unawaited(reject(order)),
                                      child: Text(context.splyzo.cancel)),
                                ]),
                          if (!widget.canFulfill)
                            const Text(
                                'You can view orders, but cannot make changes.',
                                style: TextStyle(color: BuildToPalette.muted)),
                          if (widget.onOpenShipments != null &&
                              (order.status.fulfillmentInProgress ||
                                  order.status ==
                                      DashboardOrderStatus.delivered))
                            OutlinedButton.icon(
                              onPressed: deciding
                                  ? null
                                  : () => widget.onOpenShipments!(order),
                              icon: const Icon(Icons.local_shipping_outlined),
                              label: const Text('Shipments'),
                            ),
                        ]),
                  ),
                ),
              )),
          if (cursor != null)
            OutlinedButton(
              onPressed: loadingMore ? null : () => unawaited(loadMore()),
              child: loadingMore
                  ? const BuildToLoadingIndicator()
                  : const Text('Load more orders'),
            ),
          if (support?.phone != null || support?.whatsapp != null) ...[
            const SizedBox(height: 14),
            Text(context.splyzo.helpSupport,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SplyzoContactActions(
                phone: support?.phone, whatsapp: support?.whatsapp),
          ],
          if (cursor != null)
            const Text(
                'More orders are available. Counts above are a lower bound until every page is loaded.')
          else if (truncated)
            Text(context.splyzo.moreListItemsExist),
        ],
      ),
    );
  }
}
