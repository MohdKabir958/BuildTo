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
import 'package:splyzo_ui/splyzo_ui.dart';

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
            context.splyzo.clerkSessionExpired,
          SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
          SupplierV21Exception(
            problem: SupplierV21Problem.notFound,
          ) =>
            context.splyzo.supplierAccessWasRevokedOrThisOrder,
          _ => context.splyzo.couldNotVerifyLiveShipmentsStaleData,
        };
      });
    }
  }

  String actionError(Object e) => switch (e) {
        SupplierV21Exception(problem: SupplierV21Problem.conflict) =>
          context.splyzo.shipmentStateOrStockAllocationChangedRefresh,
        SupplierV21Exception(problem: SupplierV21Problem.network) =>
          context.splyzo.outcomeUncertainRefreshShipmentsBeforeTryingAgain,
        SupplierV21Exception(problem: SupplierV21Problem.rateLimited) =>
          context.splyzo.tooManyAttemptsCustomerOtpMayBe,
        SupplierV21Exception(problem: SupplierV21Problem.validation) =>
          context.splyzo.backendRejectedThisHandoverOrQuantityCheck,
        SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
        SupplierV21Exception(
          problem: SupplierV21Problem.notFound,
        ) =>
          context.splyzo.supplierAccessChangedRecheckCurrentPermissions,
        FormatException() =>
          context.splyzo.checkExactQuantityWarehouseAndFormDetails,
        _ => context.splyzo.shipmentActionNotConfirmedRefreshBeforeTrying,
      };

  void report(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(actionError(e))));
    unawaited(refresh());
  }

  bool get rejectionReviewRequired =>
      shipments.any((s) => s.rejectionReviewRequired);

  Future<void> plan() async {
    if (!widget.canFulfill || rejectionReviewRequired) return;
    final available = warehouses.where((w) => w.active).toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.splyzo.noActiveWarehouseFoundPleaseActivateWarehouse,
          ),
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
                    20,
                    8,
                    20,
                    MediaQuery.viewInsetsOf(sheet).bottom + 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        SplyzoLanguageScope.of(context).planDelivery,
                        style: Theme.of(sheet).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          children: [
                            Text(
                              SplyzoLanguageScope.of(
                                context,
                              ).chooseWarehouseEnterHowMuchProduct,
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              initialValue: chosenWarehouse,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: SplyzoLanguageScope.of(
                                  context,
                                ).sendWarehouse,
                              ),
                              items: available
                                  .map(
                                    (w) => DropdownMenuItem(
                                      value: w.id,
                                      child: Text(w.name),
                                    ),
                                  )
                                  .toList(),
                              onChanged: busy || uncertain
                                  ? null
                                  : (value) => change(
                                        () => chosenWarehouse =
                                            value ?? chosenWarehouse,
                                      ),
                            ),
                            const SizedBox(height: 10),
                            for (final line in widget.order.items)
                              BuildToCard(
                                child: Column(
                                  children: [
                                    CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(
                                        line.name ??
                                            SplyzoLanguageScope.of(
                                              context,
                                            ).material,
                                      ),
                                      subtitle: Text(
                                        SplyzoLanguageScope.of(
                                          context,
                                        ).orderedLine(
                                          line.quantity,
                                          line.unitCode,
                                        ),
                                      ),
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
                                          'shipment-plan-quantity-${line.id}',
                                        ),
                                        controller: quantity[line.id],
                                        enabled: !busy && !uncertain,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(
                                          decimal: true,
                                        ),
                                        decoration: InputDecoration(
                                          labelText: SplyzoLanguageScope.of(
                                            context,
                                          ).quantityShipLine(line.unitCode),
                                          helperText: SplyzoLanguageScope.of(
                                            context,
                                          ).enterAmountPlanSend,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 9),
                            TextField(
                              controller: carrier,
                              enabled: !busy && !uncertain,
                              maxLength: 160,
                              decoration: InputDecoration(
                                labelText: SplyzoLanguageScope.of(
                                  context,
                                ).carrierNameOptional,
                              ),
                            ),
                            const SizedBox(height: 9),
                            TextField(
                              controller: tracking,
                              enabled: !busy && !uncertain,
                              maxLength: 100,
                              decoration: InputDecoration(
                                labelText: SplyzoLanguageScope.of(
                                  context,
                                ).trackingReferenceOptional,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (notice != null)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 76),
                          child: SingleChildScrollView(
                            child: Text(
                              notice!,
                              style: const TextStyle(
                                color: BuildToPalette.danger,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      if (!uncertain)
                        TextButton(
                          onPressed:
                              busy ? null : () => Navigator.pop(sheet, false),
                          child: Text(context.splyzo.cancel),
                        ),
                      BuildToPrimaryButton(
                        label: uncertain
                            ? SplyzoLanguageScope.of(
                                context,
                              ).closeCheckDeliveries
                            : SplyzoLanguageScope.of(context).createDelivery,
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
                                          for (final line
                                              in widget.order.items.where(
                                            (line) =>
                                                selected.contains(line.id),
                                          )) {
                                            final amount = catalogScaled(
                                              quantity[line.id]!.text.trim(),
                                              whole: 15,
                                              scale: 3,
                                            );
                                            if (amount >
                                                catalogScaled(
                                                  line.quantity,
                                                  whole: 15,
                                                  scale: 3,
                                                )) {
                                              throw FormatException(
                                                SplyzoLanguageScope.of(context)
                                                    .quantityExceedsOrder,
                                              );
                                            }
                                          }
                                        } on FormatException {
                                          change(
                                            () => notice = context.splyzo
                                                .enterValidQuantityGreaterThanZeroFor,
                                          );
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
                                                SupplierShipmentPlanLine(
                                                  id,
                                                  quantity[id]!.text.trim(),
                                                ),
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
                                                  ? SplyzoLanguageScope.of(
                                                          context)
                                                      .weCouldNotConfirmDeliveryClose
                                                  : SplyzoLanguageScope.of(
                                                          context)
                                                      .checkQuantityAvailableStockThenTry;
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
    final expected = context.splyzo.shipmentStageLabel(stage);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.splyzo.shipmentConfirmTitle(expected)),
        content: Text(
          context.splyzo.onlySplyzoCanConfirmNextShipmentStatus +
              context.splyzo.shipmentNumberLine(shipment.shipmentNumber),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.splyzo.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(expected),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.repository.progress(
        supplierId: widget.supplierId,
        shipment: shipment,
        stage: stage,
      );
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
        item.orderItemId: TextEditingController(text: item.quantity),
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
                title: Text(context.splyzo.customerDeliveryOtp),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.splyzo.askCustomerToIssueFreshOtpFrom),
                      const SizedBox(height: 14),
                      TextField(
                        controller: code,
                        enabled: !busy && !uncertain,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: SplyzoLanguageScope.of(
                            context,
                          ).customerIssuedDigitCode,
                        ),
                      ),
                      TextField(
                        controller: recipient,
                        enabled: !busy && !uncertain,
                        maxLength: 160,
                        decoration: InputDecoration(
                          labelText: SplyzoLanguageScope.of(
                            context,
                          ).receivedOptional,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        context.splyzo
                            .enterQuantityActuallyAcceptedForEachMaterial,
                      ),
                      for (final item in shipment.items) ...[
                        TextField(
                          controller: accepted[item.orderItemId],
                          enabled: !busy && !uncertain,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: SplyzoLanguageScope.of(context)
                                .acceptedShippedLine(
                              widget.order.items
                                  .firstWhere(
                                    (line) => line.id == item.orderItemId,
                                  )
                                  .name,
                              item.quantity,
                            ),
                          ),
                        ),
                        DropdownButtonFormField<String>(
                          initialValue: rejectionReasons[item.orderItemId],
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: SplyzoLanguageScope.of(
                              context,
                            ).reasonQuantityRejected,
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'DAMAGED',
                              child: Text(
                                SplyzoLanguageScope.of(context).damaged,
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'WRONG_MATERIAL',
                              child: Text(
                                SplyzoLanguageScope.of(context).wrongMaterial,
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'SHORT_DELIVERY',
                              child: Text(
                                SplyzoLanguageScope.of(context).shortDelivery,
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'CUSTOMER_REFUSED',
                              child: Text(
                                SplyzoLanguageScope.of(context).customerRefused,
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'OTHER',
                              child: Text(
                                SplyzoLanguageScope.of(context).other,
                              ),
                            ),
                          ],
                          onChanged: busy || uncertain
                              ? null
                              : (value) {
                                  if (value != null) {
                                    change(
                                      () => rejectionReasons[item.orderItemId] =
                                          value,
                                    );
                                  }
                                },
                        ),
                      ],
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
                    child: Text(
                      uncertain
                          ? SplyzoLanguageScope.of(context).closeCheck
                          : SplyzoLanguageScope.of(context).cancel,
                    ),
                  ),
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
                                      MapEntry(id, controller.text.trim()),
                                ),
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
                                      ? context.splyzo
                                          .outcomeUncertainCloseAndRefreshBeforeAny
                                      : e is FormatException
                                          ? e.message.toString()
                                          : SplyzoLanguageScope.of(context)
                                              .verificationFailedExpiredLockedUseValid;
                                });
                              }
                            }
                          },
                    child: Text(context.splyzo.confirmDelivery),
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
            title: Text(context.splyzo.cancelShipment),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.splyzo
                      .cancellingReleasesAllocatedWarehouseStockBackTo1230,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonController,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 200,
                  decoration: InputDecoration(
                    labelText: SplyzoLanguageScope.of(
                      context,
                    ).cancellationReasonMinCharacters,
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
                onPressed: () =>
                    Navigator.pop(dialog, reasonController.text.trim()),
                child: Text(context.splyzo.confirmCancel),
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
        .where(
          (s) =>
              s.id == original.replacementShipmentId &&
              s.replacementForShipmentId == original.id,
        )
        .firstOrNull;
    return switch (replacement?.status) {
      SupplierShipmentStatus.cancelled =>
        context.splyzo.replacementCancelledCaseReference,
      SupplierShipmentStatus.planned =>
        context.splyzo.replacementPlannedOpenShipment,
      SupplierShipmentStatus.packed =>
        context.splyzo.replacementPackedOpenShipment,
      SupplierShipmentStatus.dispatched ||
      SupplierShipmentStatus.outForDelivery =>
        context.splyzo.replacementOnItsWayFollowStatus,
      SupplierShipmentStatus.delivered =>
        context.splyzo.replacementDeliveredCheckRecorded,
      SupplierShipmentStatus.partiallyDelivered ||
      SupplierShipmentStatus.failed ||
      SupplierShipmentStatus.returned =>
        context.splyzo.replacementNeedsFurtherReview,
      null => context.splyzo.replacementStatusUnavailableRefresh,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: const [BuildToSkeleton(height: 120), BuildToSkeleton()],
      );
    }
    if (error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          BuildToStatePanel(
            title: SplyzoLanguageScope.of(context).shipmentDataUnavailable,
            message: error!,
            actionLabel: SplyzoLanguageScope.of(context).retryShipments,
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
    final eligible = widget.canFulfill &&
        !rejectionReviewRequired &&
        !{
          DashboardOrderStatus.pendingAcceptance,
          DashboardOrderStatus.cancelled,
          DashboardOrderStatus.rejected,
          DashboardOrderStatus.delivered,
        }.contains(widget.order.status) &&
        warehouses.any((w) => w.active);
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-shipments-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
        children: [
          Text(
            SplyzoLanguageScope.of(context).orderShipments,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          BuildToCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(
                  Icons.local_shipping_outlined,
                  color: BuildToPalette.navy,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    SplyzoLanguageScope.of(context).deliveriesPlannedLine(
                      shipments.length >= 100 ? '100+' : shipments.length,
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (eligible)
            BuildToPrimaryButton(
              label: SplyzoLanguageScope.of(context).planDelivery,
              icon: Icons.add_road_rounded,
              onPressed: () => unawaited(plan()),
            ),
          if (widget.canFulfill && !warehouses.any((w) => w.active))
            Text(
              SplyzoLanguageScope.of(
                context,
              ).activateWarehouseStockAllocatingShipments,
            ),
          const SizedBox(height: 15),
          if (rejectionReviewRequired)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).shipmentReviewRequired,
              message: SplyzoLanguageScope.of(
                context,
              ).newShipmentsHoldContactSupportCase,
            ),
          if (shipments.isEmpty)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).shipmentsPlanned,
              message: SplyzoLanguageScope.of(
                context,
              ).backendConfirmedWarehouseAllocationsAppearHere,
              icon: Icons.local_shipping_outlined,
            ),
          ...shipments.map(
            (shipment) => BuildToCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          shipment.shipmentNumber,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      BuildToStatusChip(
                        label: SplyzoLanguageScope.of(
                          context,
                        ).shipmentStatusLabel(shipment.status.name),
                        status: shipment.status ==
                                SupplierShipmentStatus.delivered
                            ? BuildToStatus.success
                            : shipment.status == SupplierShipmentStatus.failed
                                ? BuildToStatus.danger
                                : BuildToStatus.pending,
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(
                    SplyzoLanguageScope.of(context).warehouseLine(
                      warehouses
                              .where((w) => w.id == shipment.warehouseId)
                              .map((w) => w.name)
                              .firstOrNull ??
                          SplyzoLanguageScope.of(context).unavailable,
                    ),
                  ),
                  if (shipment.carrierName != null)
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).carrierLine(shipment.carrierName),
                    ),
                  if (shipment.trackingReference != null)
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).trackingLine(shipment.trackingReference),
                    ),
                  const Divider(),
                  ...shipment.items.map(
                    (line) => Text(
                      '${widget.order.items.where((e) => e.id == line.orderItemId).map((e) => e.name).firstOrNull ?? SplyzoLanguageScope.of(context).material} • ${line.quantity} ${widget.order.items.where((e) => e.id == line.orderItemId).map((e) => e.unitCode).firstOrNull ?? ''}',
                    ),
                  ),
                  if (shipment.events.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      SplyzoLanguageScope.of(context).deliveryHistory,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ...(expandedEventShipments.contains(shipment.id)
                            ? shipment.events
                            : shipment.events.take(5))
                        .map(
                      (event) => Text(
                        '${SplyzoLanguageScope.of(context).shipmentStatusLabel(event.to.name)} · ${event.at.toLocal().toString().split('.').first}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (shipment.events.length > 5)
                      TextButton(
                        key: Key('shipment-events-toggle-${shipment.id}'),
                        onPressed: () => setState(() {
                          if (!expandedEventShipments.remove(shipment.id)) {
                            expandedEventShipments.add(shipment.id);
                          }
                        }),
                        child: Text(
                          expandedEventShipments.contains(shipment.id)
                              ? SplyzoLanguageScope.of(
                                  context,
                                ).showFewerDeliveryEvents
                              : SplyzoLanguageScope.of(
                                  context,
                                ).showDeliveryEventsLine(
                                  shipment.events.length,
                                ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 9),
                  if (widget.canFulfill && shipment.status.nextStep != null)
                    OutlinedButton.icon(
                      onPressed: () => unawaited(
                        progress(shipment, shipment.status.nextStep!),
                      ),
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text(switch (shipment.status.nextStep!) {
                        'pack' => SplyzoLanguageScope.of(context).confirmPacked,
                        'dispatch' => SplyzoLanguageScope.of(
                            context,
                          ).confirmDispatch,
                        _ => SplyzoLanguageScope.of(context).outDelivery,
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
                        icon: const Icon(
                          Icons.cancel_outlined,
                          color: BuildToPalette.danger,
                        ),
                        label: Text(
                          SplyzoLanguageScope.of(context).cancelShipment2,
                          style: const TextStyle(color: BuildToPalette.danger),
                        ),
                      ),
                    ),
                  if (widget.canFulfill &&
                      shipment.status == SupplierShipmentStatus.outForDelivery)
                    BuildToPrimaryButton(
                      label: SplyzoLanguageScope.of(context).confirmDeliveryOTP,
                      icon: Icons.verified_user_outlined,
                      onPressed: () => unawaited(handover(shipment)),
                    ),
                  if (shipment.replacementForShipmentId != null)
                    Text(
                      shipment.status == SupplierShipmentStatus.cancelled
                          ? SplyzoLanguageScope.of(
                              context,
                            ).replacementCancelledContactSupportNextSteps
                          : SplyzoLanguageScope.of(
                              context,
                            ).authorizedReplacementFollowCurrentShipmentStatus,
                    ),
                  if (shipment.failureCaseNumber != null) ...[
                    Text(
                      shipment.status == SupplierShipmentStatus.failed
                          ? SplyzoLanguageScope.of(
                              context,
                            ).materialsRejectedDeliveryRecorded
                          : SplyzoLanguageScope.of(
                              context,
                            ).replacementPartiallyRejected,
                      style: const TextStyle(color: BuildToPalette.danger),
                    ),
                    for (final line in shipment.items)
                      Text(
                        SplyzoLanguageScope.of(context).acceptedRejectedLine(
                          line.deliveredQty,
                          line.rejectedQty,
                        ),
                      ),
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).supportCaseLine(shipment.failureCaseNumber),
                    ),
                    Text(switch (shipment.rejectionDisposition) {
                      'REPLACE' => replacementNextStep(shipment),
                      'LEAVE_UNDELIVERED' => context.splyzo
                          .reviewedRejectedQuantitiesRemainUndeliveredContactSupport,
                      _ => context
                          .splyzo.keepRejectedGoodsSeparateFromSellableStock,
                    }),
                  ] else if (shipment.handoverVerified &&
                      shipment.status != SupplierShipmentStatus.failed)
                    Text(
                      SplyzoLanguageScope.of(context).deliveryConfirmed,
                      style: const TextStyle(color: BuildToPalette.success),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            SplyzoLanguageScope.of(
              context,
            ).deliveryExceptionRequiresIndependentAdminApproval,
          ),
          if (shipments.length >= 100)
            Text(
              SplyzoLanguageScope.of(context).showingMostShipmentsOrder,
            ),
        ],
      ),
    );
  }
}
