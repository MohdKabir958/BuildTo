import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../care/supplier_care_repository.dart';
import '../catalog/supplier_catalog_models.dart';
import '../dashboard/supplier_dashboard_models.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import '../inventory/supplier_inventory_repository.dart';
import '../orders/supplier_orders_repository.dart';
import '../shipments/supplier_shipments_repository.dart';
import 'supplier_finance_repository.dart';

/// The supplier has no permissions to approve finance or mark funds bank-paid.
/// Every projection is server-owned, and access changes clear old data.
class SupplierFinanceView extends StatefulWidget {
  const SupplierFinanceView({
    super.key,
    required this.supplierId,
    required this.finance,
    required this.orders,
    required this.shipments,
    required this.care,
    required this.canRead,
    required this.canIssue,
    required this.canRecordCod,
    this.onRecheckAccess,
  });
  final String supplierId;
  final SupplierFinanceRepository finance;
  final SupplierOrdersRepository orders;
  final SupplierShipmentsRepository shipments;
  final SupplierCareRepository care;
  final bool canRead, canIssue, canRecordCod;
  final VoidCallback? onRecheckAccess;
  @override
  State<SupplierFinanceView> createState() => _SupplierFinanceViewState();
}

class _SupplierFinanceViewState extends State<SupplierFinanceView> {
  SupplierFinanceStatement? statement;
  List<SupplierBeneficiary> beneficiaries = const [];
  List<SupplierPayout> payouts = const [];
  bool payoutsTruncated = false;
  bool ordersTruncated = false;
  List<SupplierOrder> orders = const [];
  List<SupplierInvoice> invoices = const [];
  List<SupplierCodReceipt> cod = const [];
  List<SupplierReturn> returns = const [];
  List<SupplierShipment> shipments = const [];
  String? chosenOrder;
  String? error;
  bool loading = true, orderLoading = false, actionBusy = false;
  bool invoicesVerified = false;
  final orderErrors = <String, String>{};
  int generation = 0, orderGeneration = 0, tab = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void didUpdateWidget(SupplierFinanceView old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId ||
        old.finance != widget.finance ||
        old.canRead != widget.canRead ||
        old.canIssue != widget.canIssue ||
        old.canRecordCod != widget.canRecordCod) {
      chosenOrder = null;
      tab = 0;
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    generation++;
    orderGeneration++;
    super.dispose();
  }

  Future<void> refresh() async {
    final ticket = ++generation;
    ++orderGeneration;
    setState(() {
      loading = true;
      error = null;
      orders = const [];
      invoices = const [];
      cod = const [];
      returns = const [];
      shipments = const [];
      statement = null;
      beneficiaries = const [];
      payouts = const [];
      payoutsTruncated = false;
      ordersTruncated = false;
    });
    try {
      final read = widget.canRead;
      final data = await Future.wait<Object>([
        widget.orders.ordersPage(widget.supplierId),
        if (read) widget.finance.statement(widget.supplierId),
        if (read) widget.finance.beneficiaries(widget.supplierId),
        if (read) widget.finance.payoutsPage(widget.supplierId),
      ]);
      if (!mounted || ticket != generation) return;
      final orderPage = data[0] as ({
        List<SupplierOrder> items,
        String? nextCursor,
        bool truncated,
      });
      final nextOrders = orderPage.items;
      final payoutPage =
          read ? data[3] as SupplierListPage<SupplierPayout> : null;
      final id = nextOrders.any((order) => order.id == chosenOrder)
          ? chosenOrder
          : nextOrders.firstOrNull?.id;
      setState(() {
        orders = nextOrders;
        ordersTruncated = orderPage.truncated;
        statement = read ? data[1] as SupplierFinanceStatement : null;
        beneficiaries = read ? data[2] as List<SupplierBeneficiary> : const [];
        payouts = payoutPage?.items ?? const [];
        payoutsTruncated = payoutPage?.truncated ?? false;
        chosenOrder = id;
        loading = false;
      });
      if (id != null) await loadOrder(id);
    } catch (e) {
      if (!mounted || ticket != generation) return;
      setState(() {
        loading = false;
        statement = null;
        orders = const [];
        beneficiaries = const [];
        payouts = const [];
        payoutsTruncated = false;
        ordersTruncated = false;
        error = switch (e) {
          SupplierV21Exception(problem: SupplierV21Problem.authentication) =>
            context.splyzo.clerkSessionExpiredSignInToContinue,
          SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
          SupplierV21Exception(
            problem: SupplierV21Problem.notFound,
          ) =>
            context.splyzo.supplierFinancePermissionOrBusinessAccessChanged,
          _ => context.splyzo.financeRecordsCouldNotBeVerifiedOld,
        };
      });
    }
  }

  Future<void> loadOrder(String orderId) async {
    final ticket = ++orderGeneration;
    final supplierId = widget.supplierId;
    setState(() {
      chosenOrder = orderId;
      orderLoading = true;
      invoicesVerified = false;
      orderErrors.clear();
      invoices = const [];
      cod = const [];
      returns = const [];
      shipments = const [];
    });

    bool current() =>
        mounted && ticket == orderGeneration && supplierId == widget.supplierId;

    Future<void> read<T>(
      String section,
      Future<T> Function() request,
      void Function(T) apply,
    ) async {
      try {
        final result = await request();
        if (current()) setState(() => apply(result));
      } catch (e) {
        if (current()) {
          setState(() => orderErrors[section] = _failure(e));
        }
      }
    }

    await Future.wait<void>([
      if (widget.canRead)
        read('Invoices', () => widget.finance.invoices(supplierId, orderId), (
          value,
        ) {
          invoices = value;
          invoicesVerified = true;
        }),
      if (widget.canRead)
        read(
          'Cash receipts',
          () => widget.finance.codReceipts(supplierId, orderId),
          (value) => cod = value,
        ),
      if (widget.canRead)
        read(
          'Returns',
          () => widget.care.returns(supplierId, orderId),
          (value) => returns = value,
        ),
      if (widget.canRecordCod)
        read(
          'Shipments',
          () => widget.shipments.list(supplierId, orderId),
          (value) => shipments = value,
        ),
    ]);
    if (current()) setState(() => orderLoading = false);
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _failure(Object error) => switch (error) {
        SupplierV21Exception(problem: SupplierV21Problem.conflict) =>
          context.splyzo.backendStateConflictPaymentTaxRegistrationOr,
        SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
        SupplierV21Exception(
          problem: SupplierV21Problem.notFound,
        ) =>
          context.splyzo.supplierPermissionChangedRecheckYourRole,
        SupplierV21Exception(problem: SupplierV21Problem.network) =>
          context.splyzo.outcomeUnknownRefreshBeforeTryingAgainDo,
        FormatException() =>
          context.splyzo.checkReceiptReferenceAndEnteredDetails,
        _ => context.splyzo.actionWasNotConfirmedRefreshServerRecords,
      };

  Future<void> _issueInvoice(SupplierOrder order) async {
    if (!widget.canIssue || actionBusy || !invoicesVerified) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.splyzo.issueGstDocument),
        content: Text(
          context.splyzo.splyzoCreatesInvoiceNumberGstTaxableAmounts,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.splyzo.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.splyzo.issueServerCalculatedDocument),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => actionBusy = true);
    try {
      final invoice = await widget.finance.issueInvoice(
        widget.supplierId,
        order.id,
      );
      _notice('Document ${invoice.number} issued by Splyzo.');
    } catch (e) {
      _notice(_failure(e));
    } finally {
      if (mounted) {
        setState(() => actionBusy = false);
        await loadOrder(order.id);
      }
    }
  }

  Future<void> _issueCredit(SupplierReturn item) async {
    if (!widget.canIssue ||
        actionBusy ||
        item.status != SupplierReturnStatus.received) {
      return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.splyzo.issueFullReturnGstCreditNote),
        content: Text(
          context.splyzo.onlyCompletePhysicallyReceivedReturnQualifiesAnd,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.splyzo.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.splyzo.askBackendToIssue),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => actionBusy = true);
    try {
      final note = await widget.finance.issueCreditNote(
        supplierId: widget.supplierId,
        returnId: item.id,
      );
      _notice(
        'GST credit note ${note.invoiceNumber} issued; refund not processed.',
      );
    } catch (e) {
      _notice(_failure(e));
    } finally {
      if (mounted) {
        setState(() => actionBusy = false);
        final id = chosenOrder;
        if (id != null) await loadOrder(id);
      }
    }
  }

  Future<void> _recordCod(SupplierOrder order) async {
    if (!widget.canRecordCod ||
        actionBusy ||
        order.status != DashboardOrderStatus.delivered) {
      return;
    }
    final delivered = shipments
        .where(
          (s) =>
              s.status == SupplierShipmentStatus.delivered &&
              s.handoverVerified,
        )
        .toList();
    if (delivered.isEmpty) {
      _notice('A verified delivered shipment is required to record COD.');
      return;
    }
    final receipt = TextEditingController();
    final note = TextEditingController();
    var selected = delivered.first.id;
    final intent = supplierInventoryIntent();
    bool busy = false, uncertain = false;
    String? error;
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, change) => AlertDialog(
            title: Text(context.splyzo.recordCashFromDelivery),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.splyzo.thisRecordsCashCollectionClaimNotVerified,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selected,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(
                        context,
                      ).verifiedDeliveredShipment,
                    ),
                    items: delivered
                        .map(
                          (s) => DropdownMenuItem(
                            value: s.id,
                            child: Text(s.shipmentNumber),
                          ),
                        )
                        .toList(),
                    onChanged: busy || uncertain
                        ? null
                        : (value) => change(() => selected = value ?? selected),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: receipt,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(
                        context,
                      ).cashReceiptNumber,
                    ),
                  ),
                  const SizedBox(height: 5),
                  TextField(
                    controller: note,
                    maxLength: 300,
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(context).noteOptional,
                    ),
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: const TextStyle(color: BuildToPalette.danger),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx, false),
                child: Text(context.splyzo.cancel),
              ),
              FilledButton(
                onPressed: busy || uncertain
                    ? null
                    : () async {
                        change(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          await widget.finance.recordCod(
                            supplierId: widget.supplierId,
                            orderId: order.id,
                            shipmentId: selected,
                            receiptNumber: receipt.text,
                            note: note.text,
                            intent: intent,
                          );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          if (!ctx.mounted) return;
                          change(() {
                            busy = false;
                            uncertain = e is SupplierV21Exception &&
                                e.problem == SupplierV21Problem.network;
                            error = uncertain
                                ? context.splyzo
                                    .outcomeUncertainCloseAndRefreshNeverSubmit
                                : SplyzoLanguageScope.of(
                                    context,
                                  ).receiptAcceptedConfirmCustomerCODSelection;
                          });
                        }
                      },
                child: Text(
                  SplyzoLanguageScope.of(context).submitCashRecord,
                ),
              ),
            ],
          ),
        ),
      );
      if (saved == true) {
        _notice(
          'COD recorded as unverified. Await independent finance review.',
        );
      }
    } finally {
      receipt.dispose();
      note.dispose();
      if (mounted) await loadOrder(order.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.canRead && !widget.canRecordCod) {
      return BuildToStatePanel(
        title: SplyzoLanguageScope.of(context).financeAccessRestricted,
        message: SplyzoLanguageScope.of(
          context,
        ).approvedFinanceFulfillmentRolesMayView,
        icon: Icons.lock_outline,
      );
    }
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
            title: SplyzoLanguageScope.of(context).financeUnavailable,
            message: error!,
            actionLabel: SplyzoLanguageScope.of(context).retry,
            onAction: () => unawaited(refresh()),
          ),
          if (widget.onRecheckAccess != null)
            OutlinedButton(
              onPressed: widget.onRecheckAccess,
              child: Text(SplyzoLanguageScope.of(context).recheckAccess),
            ),
        ],
      );
    }

    final order = orders.where((o) => o.id == chosenOrder).firstOrNull;
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-finance-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
        children: [
          Text(
            context.splyzo.finance,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 14),
          BuildToCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.account_balance_wallet_outlined,
                  color: BuildToPalette.navy,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.splyzo.financeHelp,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.canRead
                            ? SplyzoLanguageScope.of(
                                context,
                              ).transferMarkedProcessedMayReachedBank
                            : SplyzoLanguageScope.of(
                                context,
                              ).cashCollectedDeliveryNeedsFinanceApproval,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          if (widget.canRead)
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (final item in [
                  'Statements',
                  'Invoices & credit',
                  SplyzoLanguageScope.of(context).codReceipts,
                ])
                  ChoiceChip(
                    label: Text(item),
                    selected: tab ==
                        [
                          'Statements',
                          'Invoices & credit',
                          SplyzoLanguageScope.of(context).codReceipts,
                        ].indexOf(item),
                    onSelected: (_) => setState(
                      () => tab = [
                        'Statements',
                        'Invoices & credit',
                        SplyzoLanguageScope.of(context).codReceipts,
                      ].indexOf(item),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          if (widget.canRead && tab == 0) ...[
            BuildToSectionHeading(
              title: SplyzoLanguageScope.of(context).settlementStatements,
              subtitle: SplyzoLanguageScope.of(
                context,
              ).latestApprovedPaymentStatements,
            ),
            const SizedBox(height: 10),
            if (statement!.settlements.isEmpty)
              BuildToStatePanel(
                title: SplyzoLanguageScope.of(context).settlementStatements2,
                message: SplyzoLanguageScope.of(
                  context,
                ).independentlyApprovedFinanceStatementsAppear,
              ),
            ...statement!.settlements.map(
              (s) => BuildToCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            financeMoney(s.payablePaise),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        BuildToStatusChip(
                          label: SplyzoLanguageScope.of(context)
                              .statusLabel(s.status),
                          status: s.status == 'PAID'
                              ? BuildToStatus.warning
                              : BuildToStatus.neutral,
                        ),
                      ],
                    ),
                    Text(
                      SplyzoLanguageScope.of(context).grossCommissionLine(
                        financeMoney(s.grossPaise),
                        financeMoney(s.commissionPaise),
                      ),
                    ),
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).refundAllocationLine(financeMoney(s.refundPaise)),
                    ),
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).transferStatusLine(s.payoutState.replaceAll('_', ' ')),
                    ),
                    Text(
                      SplyzoLanguageScope.of(context).bankDepositConfirmedYet,
                      style: const TextStyle(color: BuildToPalette.warning),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            BuildToSectionHeading(
              title: SplyzoLanguageScope.of(context).commissionDueCashOrders,
            ),
            if (statement!.receivables.isEmpty)
              Text(
                SplyzoLanguageScope.of(context).commissionDueCashOrdersReported,
              ),
            ...statement!.receivables.map(
              (c) => BuildToCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).commissionLine(financeMoney(c.commissionPaise)),
                    ),
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).offsetLine(financeMoney(c.offsetPaise), c.status),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            BuildToSectionHeading(
              title: SplyzoLanguageScope.of(context).savedBankAccounts,
            ),
            if (beneficiaries.isEmpty)
              Text(
                SplyzoLanguageScope.of(context).verifiedBankAccountRecord,
              ),
            ...beneficiaries.map(
              (b) => BuildToCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      SplyzoLanguageScope.of(context).bankLine(
                        b.maskedBank ??
                            SplyzoLanguageScope.of(
                              context,
                            ).maskedAccountUnavailable,
                      ),
                    ),
                    Text(
                      b.active && b.verified
                          ? SplyzoLanguageScope.of(
                              context,
                            ).validatedBankVerification
                          : SplyzoLanguageScope.of(context).approvedPayouts,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            BuildToSectionHeading(
              title: SplyzoLanguageScope.of(context).bankTransferStatus,
            ),
            if (payouts.isEmpty)
              Text(
                SplyzoLanguageScope.of(context).bankTransferRequestsRecorded,
              ),
            ...payouts.map(
              (p) => BuildToCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      financeMoney(p.amountPaise),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      SplyzoLanguageScope.of(context).providerStatusLine(
                        SplyzoLanguageScope.of(context).statusLabel(p.status),
                      ),
                    ),
                    Text(
                      SplyzoLanguageScope.of(context).evidenceLine(
                        SplyzoLanguageScope.of(context).statusLabel(p.meaning),
                      ),
                    ),
                    Text(
                      SplyzoLanguageScope.of(context).destinationLine(
                        p.maskedBank ??
                            SplyzoLanguageScope.of(
                              context,
                            ).maskedAccountUnavailable,
                      ),
                    ),
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).providerStatusBankStatement,
                      style: const TextStyle(color: BuildToPalette.warning),
                    ),
                  ],
                ),
              ),
            ),
            if (statement!.truncated || payoutsTruncated)
              Text(context.splyzo.moreListItemsExist),
          ],
          if ((!widget.canRead || tab == 1 || tab == 2)) ...[
            BuildToSectionHeading(
              title: SplyzoLanguageScope.of(context).orderPayments,
              subtitle: SplyzoLanguageScope.of(
                context,
              ).actualSupplierOrdersVerifiedFinancialDocuments,
            ),
            const SizedBox(height: 12),
            if (orders.isEmpty)
              BuildToStatePanel(
                title: SplyzoLanguageScope.of(context).supplierOrders,
                message: SplyzoLanguageScope.of(
                  context,
                ).eligibleOrderRecordsAvailable,
              )
            else
              DropdownButtonFormField<String>(
                key: ValueKey(chosenOrder),
                initialValue: chosenOrder,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: SplyzoLanguageScope.of(context).selectOrder,
                ),
                items: orders
                    .map(
                      (o) => DropdownMenuItem<String>(
                        value: o.id,
                        child: Text(
                          SplyzoLanguageScope.of(context).orderLine(
                            o.id.substring(o.id.length - 8).toUpperCase(),
                            SplyzoLanguageScope.of(
                              context,
                            ).dashboardOrderStatusLabel(o.status.name),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: actionBusy
                    ? null
                    : (id) {
                        if (id != null) unawaited(loadOrder(id));
                      },
              ),
            if (ordersTruncated) Text(context.splyzo.moreListItemsExist),
            const SizedBox(height: 14),
            if (orderLoading) const BuildToSkeleton(height: 130),
            for (final entry in orderErrors.entries)
              BuildToCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      SplyzoLanguageScope.of(context).couldLoadLine2(entry.key),
                    ),
                    Text(entry.value),
                    TextButton(
                      onPressed:
                          orderLoading || actionBusy || chosenOrder == null
                              ? null
                              : () => unawaited(loadOrder(chosenOrder!)),
                      child: Text(
                        SplyzoLanguageScope.of(context).retryOrderRecords,
                      ),
                    ),
                  ],
                ),
              ),
            if (!orderLoading &&
                order != null &&
                widget.canRead &&
                tab == 1) ...[
              Text(
                SplyzoLanguageScope.of(context).gstInvoices,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (!invoicesVerified)
                OutlinedButton(
                  onPressed: () => unawaited(loadOrder(order.id)),
                  child: Text(
                    SplyzoLanguageScope.of(context).couldCheckInvoicesTryAgain,
                  ),
                )
              else if (invoices.isEmpty)
                Text(
                  SplyzoLanguageScope.of(context).issuedGSTDocumentYet,
                ),
              ...invoices.map(
                (invoice) => BuildToCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        invoice.number,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${invoice.kind.replaceAll('_', ' ')} · ${invoice.status}',
                      ),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).taxableLine(financeMoney(invoice.taxablePaise)),
                      ),
                      Text('GST: ${financeMoney(invoice.taxPaise)}'),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).totalLine(financeMoney(invoice.totalPaise)),
                      ),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).legalInvoiceDataBackendIssuedPDF,
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.canIssue &&
                  invoicesVerified &&
                  invoices.isEmpty &&
                  {
                    DashboardOrderStatus.dispatched,
                    DashboardOrderStatus.partiallyDelivered,
                    DashboardOrderStatus.delivered,
                  }.contains(order.status))
                BuildToPrimaryButton(
                  label: SplyzoLanguageScope.of(context).issueGSTInvoice,
                  icon: Icons.receipt_long_outlined,
                  busy: actionBusy,
                  onPressed: () => unawaited(_issueInvoice(order)),
                ),
              const SizedBox(height: 14),
              Text(
                SplyzoLanguageScope.of(context).creditNotesReceivedReturns,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              ...returns
                  .where((r) => r.status == SupplierReturnStatus.received)
                  .map(
                    (r) => BuildToCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            SplyzoLanguageScope.of(context).returnLine(
                              r.id.substring(r.id.length - 8).toUpperCase(),
                            ),
                          ),
                          Text(
                            SplyzoLanguageScope.of(
                              context,
                            ).fullReturnIndependentIssuerRequired,
                          ),
                          if (widget.canIssue)
                            OutlinedButton(
                              onPressed: actionBusy
                                  ? null
                                  : () => unawaited(_issueCredit(r)),
                              child: Text(
                                SplyzoLanguageScope.of(
                                  context,
                                ).requestStatutoryGSTCreditNote,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
            ],
            if (!orderLoading &&
                order != null &&
                (!widget.canRead || tab == 2)) ...[
              if (widget.canRead) ...[
                Text(
                  SplyzoLanguageScope.of(context).recordedCODCollections,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (cod.isEmpty &&
                    !orderErrors.containsKey(
                        SplyzoLanguageScope.of(context).cashReceipts))
                  Text(
                    SplyzoLanguageScope.of(context).codCashReceiptRecorded,
                  ),
                ...cod.map(
                  (c) => BuildToCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.receiptNumber,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          SplyzoLanguageScope.of(
                            context,
                          ).supplierHeldLine(financeMoney(c.collectedPaise)),
                        ),
                        Text(
                          SplyzoLanguageScope.of(context).independentReviewLine(
                            SplyzoLanguageScope.of(
                              context,
                            ).statusLabel(c.status),
                          ),
                        ),
                        if (c.status == 'RECORDED')
                          Text(
                            SplyzoLanguageScope.of(
                              context,
                            ).claimRecordedCashYetVerified,
                            style:
                                const TextStyle(color: BuildToPalette.warning),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              if (widget.canRecordCod &&
                  order.status == DashboardOrderStatus.delivered)
                BuildToPrimaryButton(
                  label: SplyzoLanguageScope.of(
                    context,
                  ).recordCashCollectedDelivery,
                  icon: Icons.payments_outlined,
                  busy: actionBusy,
                  onPressed: () => unawaited(_recordCod(order)),
                ),
              if (!widget.canRecordCod)
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).staffDeliveryPermissionsRecordCashCollection,
                ),
            ],
          ],
        ],
      ),
    );
  }
}
