import 'dart:async';
import 'package:flutter/material.dart';
import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import '../dashboard/supplier_dashboard_models.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import '../inventory/supplier_inventory_models.dart';
import '../inventory/supplier_inventory_repository.dart';
import '../orders/supplier_orders_repository.dart';
import 'supplier_shipments_repository.dart';

/// S10: supplier fulfils its own construction order. This screen never
/// creates an OTP, marks local delivery or bypasses the customer handover.
class SupplierShipmentsView extends StatefulWidget {
  const SupplierShipmentsView({
    super.key,
    required this.supplierId,
    required this.order,
    required this.repository,
    required this.inventory,
    required this.canFulfill,
    this.onRecheckAccess,
  });
  final String supplierId;
  final SupplierOrder order;
  final SupplierShipmentsRepository repository;
  final SupplierInventoryRepository inventory;
  final bool canFulfill;
  final VoidCallback? onRecheckAccess;

  @override
  State<SupplierShipmentsView> createState() => _SupplierShipmentsViewState();
}

class _SupplierShipmentsViewState extends State<SupplierShipmentsView> {
  List<SupplierShipment> shipments = const [];
  List<SupplierWarehouse> warehouses = const [];
  bool loading = true;
  String? error;
  int generation = 0;
  final expandedEventShipments = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void didUpdateWidget(SupplierShipmentsView old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId ||
        old.order.id != widget.order.id ||
        old.repository != widget.repository ||
        old.canFulfill != widget.canFulfill) {
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  Future<void> refresh() async {
    final current = ++generation;
    setState(() {
      loading = true;
      error = null;
      shipments = const [];
      warehouses = const [];
    });
    try {
      final results = await Future.wait<Object>([
        widget.repository.list(widget.supplierId, widget.order.id),
        widget.inventory.warehouses(widget.supplierId),
      ]);
      if (!mounted || current != generation) return;
      setState(() {
        shipments = results[0] as List<SupplierShipment>;
        warehouses = results[1] as List<SupplierWarehouse>;
        loading = false;
      });
    } catch (e) {
      if (!mounted || current != generation) return;
      setState(() {
        loading = false;
        error = switch (e) {
          SupplierV21Exception(problem: SupplierV21Problem.authentication) =>
            'Clerk session expired.',
          SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
          SupplierV21Exception(problem: SupplierV21Problem.notFound) =>
            'Supplier access was revoked or this order is unavailable.',
          _ => 'Could not verify live shipments. Stale data is hidden.',
        };
      });
    }
  }

  String actionError(Object e) => switch (e) {
        SupplierV21Exception(problem: SupplierV21Problem.conflict) =>
          'Shipment state or stock allocation changed. Refresh before a new action.',
        SupplierV21Exception(problem: SupplierV21Problem.network) =>
          'Outcome uncertain. Refresh shipments before trying again.',
        SupplierV21Exception(problem: SupplierV21Problem.rateLimited) =>
          'Too many attempts. Customer OTP may be temporarily locked.',
        SupplierV21Exception(problem: SupplierV21Problem.validation) =>
          'The backend rejected this handover or quantity. Check the details.',
        SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
        SupplierV21Exception(problem: SupplierV21Problem.notFound) =>
          'Supplier access changed. Recheck current permissions.',
        FormatException() =>
          'Check the exact quantity, warehouse and form details.',
        _ => 'Shipment action not confirmed. Refresh before trying again.',
      };

  void report(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(actionError(e))),
    );
    unawaited(refresh());
  }

  bool get rejectionReviewRequired =>
      shipments.any((s) => s.rejectionReviewRequired);

  Future<void> plan() async {
    if (!widget.canFulfill || rejectionReviewRequired) return;
    final available = warehouses.where((w) => w.active).toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'No active warehouse found. Please activate a warehouse in the Stock tab first.'),
        ),
      );
      return;
    }
    final selected = <String>{};
    final quantity = {
      for (final line in widget.order.items) line.id: TextEditingController(),
    };
    final carrier = TextEditingController();
    final tracking = TextEditingController();
    String? chosenWarehouse =
        available.length == 1 ? available.single.id : null;
    String intent = supplierInventoryIntent();
    bool busy = false;
    bool uncertain = false;
    String? notice;
    Future<dynamic>? routeCompleted;
    try {
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        isDismissible: false,
        enableDrag: false,
        builder: (sheet) {
          routeCompleted = ModalRoute.of(sheet)?.completed;
          return StatefulBuilder(
            builder: (sheet, change) => PopScope(
              canPop: !busy,
              child: FractionallySizedBox(
                heightFactor: .92,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      20, 8, 20, MediaQuery.viewInsetsOf(sheet).bottom + 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Plan a delivery',
                          style: Theme.of(sheet).textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          children: [
                            const Text(
                                'Choose a warehouse and enter how much of each product you will send.'),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              initialValue: chosenWarehouse,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                  labelText: 'Send from warehouse'),
                              items: available
                                  .map((w) => DropdownMenuItem(
                                        value: w.id,
                                        child: Text(w.name),
                                      ))
                                  .toList(),
                              onChanged: busy || uncertain
                                  ? null
                                  : (value) => change(() => chosenWarehouse =
                                      value ?? chosenWarehouse),
                            ),
                            const SizedBox(height: 10),
                            for (final line in widget.order.items)
                              BuildToCard(
                                  child: Column(children: [
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(line.name ?? 'Material'),
                                  subtitle: Text(
                                      'Ordered ${line.quantity} ${line.unitCode}'),
                                  value: selected.contains(line.id),
                                  onChanged: busy || uncertain
                                      ? null
                                      : (value) => change(() {
                                            if (value == true) {
                                              selected.add(line.id);
                                            } else {
                                              selected.remove(line.id);
                                            }
                                          }),
                                ),
                                if (selected.contains(line.id))
                                  TextField(
                                    key: ValueKey(
                                        'shipment-plan-quantity-${line.id}'),
                                    controller: quantity[line.id],
                                    enabled: !busy && !uncertain,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: InputDecoration(
                                      labelText:
                                          'Quantity to ship (${line.unitCode})',
                                      helperText:
                                          'Enter only the amount you plan to send',
                                    ),
                                  ),
                              ])),
                            const SizedBox(height: 9),
                            TextField(
                                controller: carrier,
                                enabled: !busy && !uncertain,
                                maxLength: 160,
                                decoration: const InputDecoration(
                                    labelText: 'Carrier name (optional)')),
                            const SizedBox(height: 9),
                            TextField(
                                controller: tracking,
                                enabled: !busy && !uncertain,
                                maxLength: 100,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Tracking reference (optional)')),
                          ],
                        ),
                      ),
                      if (notice != null)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 76),
                          child: SingleChildScrollView(
                            child: Text(notice!,
                                style: const TextStyle(
                                    color: BuildToPalette.danger)),
                          ),
                        ),
                      const SizedBox(height: 10),
                      if (!uncertain)
                        TextButton(
                          onPressed:
                              busy ? null : () => Navigator.pop(sheet, false),
                          child: const Text('Cancel'),
                        ),
                      BuildToPrimaryButton(
                        label: uncertain
                            ? 'Close and check deliveries'
                            : 'Create delivery',
                        busy: busy,
                        onPressed: busy
                            ? null
                            : uncertain
                                ? () => Navigator.pop(sheet, false)
                                : selected.isEmpty || chosenWarehouse == null
                                    ? null
                                    : () async {
                                        // Validate before sending. Never silently use the full order quantity.
                                        try {
                                          for (final line in widget.order.items
                                              .where((line) =>
                                                  selected.contains(line.id))) {
                                            final amount = catalogScaled(
                                                quantity[line.id]!.text.trim(),
                                                whole: 15,
                                                scale: 3);
                                            if (amount >
                                                catalogScaled(line.quantity,
                                                    whole: 15, scale: 3)) {
                                              throw const FormatException(
                                                  'Quantity exceeds the order.');
                                            }
                                          }
                                        } on FormatException {
                                          change(() => notice =
                                              'Enter a valid quantity greater than zero for every selected product, no more than ordered.');
                                          return;
                                        }
                                        change(() {
                                          busy = true;
                                          notice = null;
                                        });
                                        try {
                                          await widget.repository.plan(
                                            supplierId: widget.supplierId,
                                            order: widget.order,
                                            warehouseId: chosenWarehouse!,
                                            lines: [
                                              for (final id in selected)
                                                SupplierShipmentPlanLine(id,
                                                    quantity[id]!.text.trim()),
                                            ],
                                            carrierName: carrier.text,
                                            trackingReference: tracking.text,
                                            intent: intent,
                                          );
                                          if (sheet.mounted) {
                                            Navigator.pop(sheet, true);
                                          }
                                        } catch (e) {
                                          if (sheet.mounted) {
                                            change(() {
                                              busy = false;
                                              // Only a definitive validation response permits editing
                                              // this new intent. Any ambiguous result requires reconciliation.
                                              // A FormatException may come from parsing a
                                              // successful response, not just local validation.
                                              uncertain =
                                                  !(e is SupplierV21Exception &&
                                                      e.problem ==
                                                          SupplierV21Problem
                                                              .validation);
                                              if (!uncertain) {
                                                intent =
                                                    supplierInventoryIntent();
                                              }
                                              notice = uncertain
                                                  ? 'We could not confirm this delivery. Close and check the delivery list before trying again.'
                                                  : 'Check the quantity and available stock, then try again.';
                                            });
                                          }
                                        }
                                      },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
      await routeCompleted;
      if (mounted && (saved == true || uncertain)) await refresh();
    } finally {
      for (final controller in [...quantity.values, carrier, tracking]) {
        controller.dispose();
      }
    }
  }

  Future<void> progress(SupplierShipment shipment, String stage) async {
    if (!widget.canFulfill || shipment.status.nextStep != stage) return;
    final expected = switch (stage) {
      'pack' => 'Pack',
      'dispatch' => 'Dispatch',
      'out-for-delivery' => 'Mark out for delivery',
      _ => 'Change shipment',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('$expected shipment?'),
        content: Text('Only Splyzo can confirm the next shipment status. '
            'Shipment: ${shipment.shipmentNumber}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(expected)),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.repository.progress(
          supplierId: widget.supplierId, shipment: shipment, stage: stage);
      if (mounted) await refresh();
    } catch (e) {
      report(e);
    }
  }

  Future<void> handover(SupplierShipment shipment) async {
    if (!widget.canFulfill ||
        shipment.status != SupplierShipmentStatus.outForDelivery) {
      return;
    }
    final code = TextEditingController();
    final recipient = TextEditingController();
    final accepted = {
      for (final item in shipment.items)
        item.orderItemId: TextEditingController(text: item.quantity)
    };
    final rejectionReasons = <String, String>{};
    bool busy = false;
    bool uncertain = false;
    String? notice;
    Future<dynamic>? routeCompleted;
    try {
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) {
          routeCompleted = ModalRoute.of(dialog)?.completed;
          return StatefulBuilder(
            builder: (dialog, change) => PopScope(
              canPop: !busy,
              child: AlertDialog(
                title: const Text('Customer delivery OTP'),
                content: SingleChildScrollView(
                    child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                        'Ask the customer to issue a fresh OTP from their own order. Never generate it here. OTP expires after five minutes.'),
                    const SizedBox(height: 14),
                    TextField(
                      controller: code,
                      enabled: !busy && !uncertain,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      obscureText: true,
                      decoration: const InputDecoration(
                          labelText: 'Customer-issued 6-digit code'),
                    ),
                    TextField(
                        controller: recipient,
                        enabled: !busy && !uncertain,
                        maxLength: 160,
                        decoration: const InputDecoration(
                            labelText: 'Received by (optional)')),
                    const SizedBox(height: 12),
                    const Text(
                        'Enter the quantity actually accepted for each material. If all quantities are zero, this records a failed handover and opens a support review, not a delivery.'),
                    for (final item in shipment.items) ...[
                      TextField(
                          controller: accepted[item.orderItemId],
                          enabled: !busy && !uncertain,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                              labelText:
                                  'Accepted: ${widget.order.items.firstWhere((line) => line.id == item.orderItemId).name} (shipped ${item.quantity})')),
                      DropdownButtonFormField<String>(
                        initialValue: rejectionReasons[item.orderItemId],
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Reason if any quantity rejected'),
                        items: const [
                          DropdownMenuItem(
                              value: 'DAMAGED', child: Text('Damaged')),
                          DropdownMenuItem(
                              value: 'WRONG_MATERIAL',
                              child: Text('Wrong material')),
                          DropdownMenuItem(
                              value: 'SHORT_DELIVERY',
                              child: Text('Short delivery')),
                          DropdownMenuItem(
                              value: 'CUSTOMER_REFUSED',
                              child: Text('Customer refused')),
                          DropdownMenuItem(
                              value: 'OTHER', child: Text('Other')),
                        ],
                        onChanged: busy || uncertain
                            ? null
                            : (value) {
                                if (value != null) {
                                  change(() =>
                                      rejectionReasons[item.orderItemId] =
                                          value);
                                }
                              },
                      ),
                    ],
                    if (notice != null)
                      Text(notice!,
                          style: const TextStyle(color: BuildToPalette.danger)),
                  ],
                )),
                actions: [
                  TextButton(
                      onPressed:
                          busy ? null : () => Navigator.pop(dialog, false),
                      child: Text(uncertain ? 'Close and check' : 'Cancel')),
                  FilledButton(
                    onPressed: busy || uncertain
                        ? null
                        : () async {
                            change(() {
                              busy = true;
                              notice = null;
                            });
                            try {
                              await widget.repository.verifyCustomerOtp(
                                supplierId: widget.supplierId,
                                shipment: shipment,
                                otp: code.text.trim(),
                                receivedBy: recipient.text,
                                acceptedQuantities: accepted.map(
                                    (id, controller) =>
                                        MapEntry(id, controller.text.trim())),
                                rejectionReasons: rejectionReasons,
                              );
                              if (dialog.mounted) Navigator.pop(dialog, true);
                            } catch (e) {
                              if (dialog.mounted) {
                                change(() {
                                  busy = false;
                                  uncertain = e is SupplierV21Exception &&
                                      const {
                                        SupplierV21Problem.network,
                                        SupplierV21Problem.server,
                                        SupplierV21Problem.invalidResponse,
                                      }.contains(e.problem);
                                  notice = uncertain
                                      ? 'Outcome uncertain. Close and refresh before any retry.'
                                      : e is FormatException
                                          ? e.message.toString()
                                          : 'Verification failed, expired or locked. Use a valid customer-issued code. Never guess.';
                                });
                              }
                            }
                          },
                    child: const Text('Confirm delivery'),
                  ),
                ],
              ),
            ),
          );
        },
      );
      await routeCompleted;
      if (mounted && (saved == true || uncertain)) await refresh();
    } finally {
      code.dispose();
      recipient.dispose();
      for (final controller in accepted.values) {
        controller.dispose();
      }
    }
  }

  Future<void> cancel(SupplierShipment shipment) async {
    if (!widget.canFulfill ||
        (shipment.status != SupplierShipmentStatus.planned &&
            shipment.status != SupplierShipmentStatus.packed)) {
      return;
    }
    final reasonController = TextEditingController();
    String? reason;
    Future<dynamic>? routeCompleted;
    try {
      reason = await showDialog<String>(
        context: context,
        builder: (dialog) {
          routeCompleted = ModalRoute.of(dialog)?.completed;
          return AlertDialog(
            title: const Text('Cancel shipment?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Cancelling releases the allocated warehouse stock back to inventory. '
                  'Only shipments before dispatch can be cancelled.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonController,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'Cancellation reason (min 8 characters)',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Back'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialog, reasonController.text.trim()),
                child: const Text('Confirm cancel'),
              ),
            ],
          );
        },
      );
      await routeCompleted;
    } finally {
      reasonController.dispose();
    }
    if (reason == null || reason.length < 8 || !mounted) return;
    try {
      await widget.repository.cancel(
        supplierId: widget.supplierId,
        shipment: shipment,
        reason: reason,
      );
      if (mounted) await refresh();
    } catch (e) {
      report(e);
    }
  }

  String replacementNextStep(SupplierShipment original) {
    final replacement = shipments
        .where((s) =>
            s.id == original.replacementShipmentId &&
            s.replacementForShipmentId == original.id)
        .firstOrNull;
    return switch (replacement?.status) {
      SupplierShipmentStatus.cancelled =>
        'Replacement cancelled. Contact Support with this case reference for next steps.',
      SupplierShipmentStatus.planned =>
        'Replacement planned. Open the assigned shipment to confirm packing.',
      SupplierShipmentStatus.packed =>
        'Replacement packed. Open the assigned shipment to confirm dispatch.',
      SupplierShipmentStatus.dispatched ||
      SupplierShipmentStatus.outForDelivery =>
        'Replacement on its way. Follow the current shipment status.',
      SupplierShipmentStatus.delivered =>
        'Replacement delivered. Check the recorded delivery details.',
      SupplierShipmentStatus.partiallyDelivered ||
      SupplierShipmentStatus.failed ||
      SupplierShipmentStatus.returned =>
        'Replacement needs further review. Check its shipment and contact Support.',
      null =>
        'Replacement status unavailable. Refresh shipments or contact Support with this case reference.',
    };
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
          padding: const EdgeInsets.all(20),
          children: const [BuildToSkeleton(height: 120), BuildToSkeleton()]);
    }
    if (error != null) {
      return ListView(padding: const EdgeInsets.all(20), children: [
        BuildToStatePanel(
            title: 'Shipment data unavailable',
            message: error!,
            actionLabel: 'Retry shipments',
            onAction: () => unawaited(refresh())),
        if (widget.onRecheckAccess != null)
          OutlinedButton(
              onPressed: widget.onRecheckAccess,
              child: const Text('Recheck supplier access')),
      ]);
    }
    final eligible = widget.canFulfill &&
        !rejectionReviewRequired &&
        !{
          DashboardOrderStatus.pendingAcceptance,
          DashboardOrderStatus.cancelled,
          DashboardOrderStatus.rejected,
          DashboardOrderStatus.delivered
        }.contains(widget.order.status) &&
        warehouses.any((w) => w.active);
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-shipments-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
        children: [
          Text('Order shipments',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 12),
          BuildToCard(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              const Icon(Icons.local_shipping_outlined,
                  color: BuildToPalette.navy),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${shipments.length >= 100 ? '100+' : shipments.length} deliveries planned',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          if (eligible)
            BuildToPrimaryButton(
              label: 'Plan a delivery',
              icon: Icons.add_road_rounded,
              onPressed: () => unawaited(plan()),
            ),
          if (widget.canFulfill && !warehouses.any((w) => w.active))
            const Text(
                'Activate a warehouse in Stock before allocating shipments.'),
          const SizedBox(height: 15),
          if (rejectionReviewRequired)
            const BuildToStatePanel(
                title: 'Shipment review required',
                message:
                    'New shipments are on hold. Contact Support with the case reference below. Existing assigned shipments may continue.'),
          if (shipments.isEmpty)
            const BuildToStatePanel(
                title: 'No shipments planned',
                message:
                    'Only backend-confirmed warehouse allocations will appear here.',
                icon: Icons.local_shipping_outlined),
          ...shipments.map((shipment) => BuildToCard(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(shipment.shipmentNumber,
                            style: Theme.of(context).textTheme.titleMedium)),
                    BuildToStatusChip(
                        label: shipment.status.label,
                        status: shipment.status ==
                                SupplierShipmentStatus.delivered
                            ? BuildToStatus.success
                            : shipment.status == SupplierShipmentStatus.failed
                                ? BuildToStatus.danger
                                : BuildToStatus.pending),
                  ]),
                  const SizedBox(height: 9),
                  Text(
                      'Warehouse: ${warehouses.where((w) => w.id == shipment.warehouseId).map((w) => w.name).firstOrNull ?? 'Unavailable'}'),
                  if (shipment.carrierName != null)
                    Text('Carrier: ${shipment.carrierName}'),
                  if (shipment.trackingReference != null)
                    Text('Tracking: ${shipment.trackingReference}'),
                  const Divider(),
                  ...shipment.items.map((line) => Text(
                      '${widget.order.items.where((e) => e.id == line.orderItemId).map((e) => e.name).firstOrNull ?? 'Material'} • ${line.quantity} ${widget.order.items.where((e) => e.id == line.orderItemId).map((e) => e.unitCode).firstOrNull ?? ''}')),
                  if (shipment.events.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text('Delivery history',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    ...(expandedEventShipments.contains(shipment.id)
                            ? shipment.events
                            : shipment.events.take(5))
                        .map((event) => Text(
                            '${event.to.label} · ${event.at.toLocal().toString().split('.').first}',
                            style: Theme.of(context).textTheme.bodySmall)),
                    if (shipment.events.length > 5)
                      TextButton(
                        key: Key('shipment-events-toggle-${shipment.id}'),
                        onPressed: () => setState(() {
                          if (!expandedEventShipments.remove(shipment.id)) {
                            expandedEventShipments.add(shipment.id);
                          }
                        }),
                        child: Text(expandedEventShipments.contains(shipment.id)
                            ? 'Show fewer delivery events'
                            : 'Show all ${shipment.events.length} delivery events'),
                      ),
                  ],
                  const SizedBox(height: 9),
                  if (widget.canFulfill && shipment.status.nextStep != null)
                    OutlinedButton.icon(
                      onPressed: () => unawaited(
                          progress(shipment, shipment.status.nextStep!)),
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text(switch (shipment.status.nextStep!) {
                        'pack' => 'Confirm packed',
                        'dispatch' => 'Confirm dispatch',
                        _ => 'Out for delivery',
                      }),
                    ),
                  if (widget.canFulfill &&
                      shipment.replacementForShipmentId == null &&
                      (shipment.status == SupplierShipmentStatus.planned ||
                          shipment.status == SupplierShipmentStatus.packed))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: OutlinedButton.icon(
                        onPressed: () => unawaited(cancel(shipment)),
                        icon: const Icon(Icons.cancel_outlined,
                            color: BuildToPalette.danger),
                        label: const Text('Cancel shipment',
                            style: TextStyle(color: BuildToPalette.danger)),
                      ),
                    ),
                  if (widget.canFulfill &&
                      shipment.status == SupplierShipmentStatus.outForDelivery)
                    BuildToPrimaryButton(
                      label: 'Confirm delivery with OTP',
                      icon: Icons.verified_user_outlined,
                      onPressed: () => unawaited(handover(shipment)),
                    ),
                  if (shipment.replacementForShipmentId != null)
                    Text(shipment.status == SupplierShipmentStatus.cancelled
                        ? 'Replacement cancelled. Contact Support for next steps.'
                        : 'Authorized replacement. Follow the current shipment status and available actions.'),
                  if (shipment.failureCaseNumber != null) ...[
                    Text(
                        shipment.status == SupplierShipmentStatus.failed
                            ? 'All materials rejected. No delivery recorded.'
                            : 'Replacement partially rejected.',
                        style: const TextStyle(color: BuildToPalette.danger)),
                    for (final line in shipment.items)
                      Text(
                          'Accepted: ${line.deliveredQty} · Rejected: ${line.rejectedQty}'),
                    Text('Support case: ${shipment.failureCaseNumber}'),
                    Text(switch (shipment.rejectionDisposition) {
                      'REPLACE' => replacementNextStep(shipment),
                      'LEAVE_UNDELIVERED' =>
                        'Reviewed: rejected quantities remain undelivered. Contact Support for separate financial review.',
                      _ =>
                        'Keep rejected goods separate from sellable stock. Await explicit Support disposition.',
                    }),
                  ] else if (shipment.handoverVerified &&
                      shipment.status != SupplierShipmentStatus.failed)
                    const Text('Delivery confirmed.',
                        style: TextStyle(color: BuildToPalette.success)),
                ],
              ))),
          const SizedBox(height: 16),
          const Text(
              'Delivery exception requires independent admin approval. No supplier bypass is offered.'),
          if (shipments.length >= 100)
            const Text('Showing at most 100 shipments for this order.'),
        ],
      ),
    );
  }
}
