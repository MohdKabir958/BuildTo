import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_return_terms.dart';
import 'customer_checkout.dart';
import 'customer_workspace.dart';

/// Keep the full server-issued reference available; never substitute an order ID.
String shortOrderNumber(Data order) {
  final number = field(order, 'publicNumber');
  return number.length <= 18
      ? number
      : '${number.substring(0, 9)}…${number.substring(number.length - 7)}';
}

/// COD cash row for one supplier child: pay / recorded / verified /
/// no-cash-due, localised, exact BigInt money. Hidden when the child
/// carries no COD fields at all.
class CodChildRow extends StatelessWidget {
  const CodChildRow(this.child, {super.key});
  final Data child;
  @override
  Widget build(BuildContext context) {
    final strings = SplyzoLanguageScope.of(context);
    final status = field(child, 'codStatus').toUpperCase();
    BigInt amount(String key) =>
        BigInt.tryParse('${child[key] ?? ''}') ?? BigInt.zero;
    final due = amount('codCollectionDuePaise');
    final obligation = amount('codObligationAmountPaise');
    final recordedAmount = amount('codRecordedPaise');
    final verifiedAmount = amount('codVerifiedPaise');
    final verified = child['codVerified'] == true ||
        verifiedAmount > BigInt.zero ||
        status.contains('VERIFIED');
    final recorded = child['codRecorded'] == true ||
        recordedAmount > BigInt.zero ||
        status.contains('RECORDED');
    final hasCod = status.isNotEmpty ||
        child.containsKey('codCollectionDuePaise') ||
        child.containsKey('codObligationAmountPaise') ||
        child.containsKey('codRecorded') ||
        child.containsKey('codVerified');
    if (!hasCod) return const SizedBox.shrink();
    final String text;
    final IconData icon;
    if (verified) {
      final value = verifiedAmount > BigInt.zero
          ? verifiedAmount
          : (obligation > BigInt.zero ? obligation : due);
      text = strings.codVerifiedAmount(money(value));
      icon = Icons.check_circle_outline;
    } else if (recorded) {
      final value = recordedAmount > BigInt.zero
          ? recordedAmount
          : (obligation > BigInt.zero ? obligation : due);
      text = strings.codRecordedAmount(money(value));
      icon = Icons.schedule_rounded;
    } else if (due > BigInt.zero) {
      text = strings.codPayAmount(money(due));
      icon = Icons.payments_outlined;
    } else {
      text = strings.codNoCashDue;
      icon = Icons.money_off_outlined;
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: green),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    return SignedIn(
      child: CustomerPagedList(
        key: ValueKey(s.epoch),
        loadPage: (cursor) => s.api.ordersPage(cursor: cursor),
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              SplyzoLanguageScope.of(context).yourOrders,
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 10),
            Text(
              SplyzoLanguageScope.of(context).everyOrderEveryShipmentOnePlace,
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 24),
          ],
        ),
        empty: EmptyState(
          SplyzoLanguageScope.of(context).firstOrderAwaits,
          SplyzoLanguageScope.of(context)
              .ordersPlacedCartAcceptedQuotationAppear,
        ),
        itemBuilder: (o) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => push(context, OrderPage(field(o, 'id'))),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.inventory_2_outlined, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          shortOrderNumber(o),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const Icon(Icons.arrow_forward_rounded, size: 18),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatusPill(field(o, 'status')),
                      Text(
                        SplyzoLanguageScope.of(context).paymentStatusLabel(
                          field(o, 'paymentStatus'),
                          field(o, 'status'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          SplyzoLanguageScope.of(
                            context,
                          ).supplierOrdersLine(rows(o['suppliers']).length),
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                      Text(
                        money(o['totalPaise']),
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> launchCustomerPayment(Data payment, SplyzoStrings strings) async {
  if (kIsWeb) {
    throw const CustomerProblem.of(
      CustomerProblemKind.openAndroidAppToUseSecureCheckout,
    );
  }
  if (payment['providerOrderId'] == null || field(payment, 'keyId').isEmpty) {
    throw const CustomerProblem.of(
      CustomerProblemKind.paymentNotConfirmedYetCheckStatusBefore,
    );
  }
  final result = Completer<void>();
  final sdk = Razorpay();
  void finish() {
    if (!result.isCompleted) {
      result.complete();
      sdk.clear();
    }
  }

  sdk.on(Razorpay.EVENT_PAYMENT_SUCCESS, (_) => finish());
  sdk.on(Razorpay.EVENT_PAYMENT_ERROR, (_) => finish());
  sdk.on(Razorpay.EVENT_EXTERNAL_WALLET, (_) => finish());
  runZonedGuarded(
    () => sdk.open({
      'key': payment['keyId'],
      'order_id': payment['providerOrderId'],
      'amount': int.parse(field(payment, 'amountPaise')),
      'currency': 'INR',
      'name': 'Splyzo',
      'description': strings.constructionMaterials,
      'theme': {'color': '#152A3A'},
    }),
    (_, st) {
      if (!result.isCompleted) {
        sdk.clear();
        result.completeError(
          const CustomerProblem.of(
            CustomerProblemKind.unableToOpenSecurePaymentRefreshYour,
          ),
        );
      }
    },
  );
  await result.future;
}

class OrderPage extends StatefulWidget {
  const OrderPage(this.id, {super.key});
  final String id;
  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> with WidgetsBindingObserver {
  String paymentKey = requestKey(), codKey = requestKey();
  VoidCallback? reload;
  String method = 'COD';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) reload?.call();
  }

  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    final api = s.api;
    return RemotePage<Data>(
      title: SplyzoLanguageScope.of(context).orderDetails,
      load: () => api.order(widget.id),
      builder: (o, refresh) {
        reload = refresh;
        final suppliers = rows(o['suppliers']);
        final payStatus = field(o, 'paymentStatus');
        final orderStatus = field(o, 'status');
        final canPay = orderStatus == 'PLACED' &&
            ['NOT_STARTED', 'NOT_CAPTURED'].contains(payStatus);
        final settings = object(o['marketplaceSettings']);
        // Fail closed: COD only when the settings DTO explicitly enables
        // it and the order total is within the configured limit. Missing
        // or malformed settings must never offer COD.
        final codLimit = settings['codLimitPaise'];
        final totalPaise = int.tryParse('${o['totalPaise'] ?? ''}');
        final codLimitValid =
            codLimit == null || (codLimit is int && codLimit >= 0);
        final codOverLimit =
            codLimit is int && (totalPaise == null || totalPaise > codLimit);
        final codEnabled =
            settings['codEnabled'] == true && codLimitValid && !codOverLimit;
        final codReason = settings['codEnabled'] != true
            ? SplyzoLanguageScope.of(context).cashDeliveryAvailableRightNow
            : !codLimitValid
                ? SplyzoLanguageScope.of(context).cashDeliveryAvailableRightNow
                : codOverLimit
                    ? SplyzoLanguageScope.of(context)
                        .cashDeliveryAvailableOnlyUpToLine(money(codLimit))
                    : null;
        final effectiveMethod = !codEnabled && method == 'COD' ? 'UPI' : method;
        return ListView(
          padding: const EdgeInsets.all(22),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.inventory_2_outlined,
                        color: accent,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          shortOrderNumber(o),
                          key: const Key('order-display-reference'),
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        tooltip: SplyzoLanguageScope.of(
                          context,
                        ).fullOrderReference,
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: Text(context.splyzo.orderReference),
                            content: SelectableText(field(o, 'publicNumber')),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c),
                                child: Text(context.splyzo.close),
                              ),
                            ],
                          ),
                        ),
                        icon: const Icon(Icons.info_outline, size: 20),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [StatusPill(orderStatus)],
                  ),
                  const SizedBox(height: 14),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).paymentStatusLabel(payStatus, orderStatus),
                    style: const TextStyle(
                      color: muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    money(o['totalPaise']),
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            if ([
              'PENDING',
              'AUTHORIZED',
              'CAPTURED_NEEDS_REVIEW',
            ].contains(payStatus))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  context.splyzo.paymentIsBeingVerifiedRefreshThisOrder,
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ),
            if (payStatus == 'PENDING' && field(o, 'status') == 'PLACED') ...[
              const SizedBox(height: 16),
              ActionButton(
                SplyzoLanguageScope.of(context).resumeExistingPayment,
                () async {
                  final strings = SplyzoLanguageScope.of(context);
                  final attempts = rows(
                    await api.call('/api/v2/orders/${widget.id}/payments'),
                  );
                  final active = attempts
                      .where(
                        (p) => ['CREATED', 'PENDING'].contains(p['status']),
                      )
                      .toList();
                  if (active.isEmpty) {
                    throw const CustomerProblem.of(
                      CustomerProblemKind.noActivePaymentWindowWasFoundRefresh,
                    );
                  }
                  if (active.length != 1) {
                    throw const CustomerProblem.of(
                      CustomerProblemKind
                          .paymentStatusIsUnclearContactSupportBefore,
                    );
                  }
                  final payment = object(
                    await api.call(
                      '/api/v2/orders/${widget.id}/payments/${field(active.single, 'id')}/resume',
                      method: 'POST',
                      body: {},
                    ),
                  );
                  if (!context.mounted) return;
                  await launchCustomerPayment(payment, strings);
                  if (context.mounted) refresh();
                },
                icon: Icons.lock_outline,
              ),
            ],
            if (canPay) ...[
              Section(SplyzoLanguageScope.of(context).completeOrder),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: effectiveMethod,
                decoration: InputDecoration(
                  label: RequiredLabel(
                    SplyzoLanguageScope.of(context).paymentMethod,
                  ),
                ),
                items: [
                  const DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                  DropdownMenuItem(
                    value: 'CARD',
                    child: Text(SplyzoLanguageScope.of(context).card),
                  ),
                  DropdownMenuItem(
                    value: 'NET_BANKING',
                    child: Text(SplyzoLanguageScope.of(context).netBanking),
                  ),
                  DropdownMenuItem(
                    value: 'COD',
                    enabled: codEnabled,
                    child: Text(
                      codEnabled
                          ? SplyzoLanguageScope.of(context).cashOnDelivery
                          : SplyzoLanguageScope.of(context).availableLine(
                              SplyzoLanguageScope.of(context).cashOnDelivery,
                            ),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() {
                  method = v!;
                  paymentKey = requestKey();
                }),
              ),
              if (!codEnabled && codReason != null) ...[
                const SizedBox(height: 8),
                Text(
                  codReason,
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              ActionButton(
                effectiveMethod == 'COD'
                    ? SplyzoLanguageScope.of(context).cashOnDelivery
                    : SplyzoLanguageScope.of(context).payOnline,
                () async {
                  final strings = SplyzoLanguageScope.of(context);
                  if (effectiveMethod == 'COD' && !codEnabled) {
                    throw CustomerProblem(
                      codReason ??
                          SplyzoLanguageScope.of(
                            context,
                          ).cashDeliveryAvailableRightNow,
                    );
                  }
                  if (effectiveMethod == 'COD') {
                    await api.call(
                      '/api/v2/orders/${widget.id}/cod',
                      method: 'POST',
                      body: {},
                      key: codKey,
                    );
                    refresh();
                    return;
                  }
                  final p = object(
                    await api.call(
                      '/api/v2/orders/${widget.id}/payments',
                      method: 'POST',
                      body: {'paymentMethod': effectiveMethod},
                      key: paymentKey,
                    ),
                  );
                  await launchCustomerPayment(p, strings);
                  if (!context.mounted) return;
                  refresh();
                  notice(
                    context,
                    SplyzoLanguageScope.of(
                      context,
                    ).paymentWindowClosedServerConfirmedPayment,
                  );
                },
                icon: Icons.lock_outline,
              ),
            ],
            Section(SplyzoLanguageScope.of(context).materialsSuppliers),
            ...suppliers.asMap().entries.map((entry) {
              final child = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              field(child, 'supplierName').isNotEmpty
                                  ? field(child, 'supplierName')
                                  : SplyzoLanguageScope.of(
                                      context,
                                    ).supplierOrderLine(entry.key + 1),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          StatusPill(field(child, 'status')),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Builder(
                        builder: (context) {
                          final strings = SplyzoLanguageScope.of(context);
                          final window = object(child['deliveryWindow']);
                          final human = splyzoHumanDeliveryWindow(
                            DateTime.tryParse(field(window, 'deliveryFrom')),
                            DateTime.tryParse(field(window, 'deliveryUntil')),
                            strings,
                          );
                          return Text(
                            human == null
                                ? '${strings.deliveryTime}: ${strings.waitingSupplier}'
                                : '${strings.deliveryTime}: $human',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      Builder(
                        builder: (context) {
                          final strings = SplyzoLanguageScope.of(context);
                          final contact = object(child['supplierContact']);
                          final phone = field(contact, 'phone');
                          if (phone.isEmpty) {
                            return Text(
                              strings.supplierNumberAfterAccept,
                              style: const TextStyle(
                                color: muted,
                                fontSize: 12,
                              ),
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.supplierContact,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              SplyzoContactActions(phone: phone),
                            ],
                          );
                        },
                      ),
                      CodChildRow(child),
                      const SizedBox(height: 14),
                      ...rows(child['items']).map(
                        (i) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      field(i, 'name'),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '${i['quantity']} ${i['unitCode']}',
                                      style: const TextStyle(
                                        color: muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => showDialog<void>(
                                        context: context,
                                        builder: (c) => AlertDialog(
                                          title: Text(field(i, 'name')),
                                          content: SingleChildScrollView(
                                            child: ReturnTerms(
                                              policy: object(
                                                i['returnPolicySnapshot'],
                                              ),
                                              saved: true,
                                            ),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(c),
                                              child: Text(
                                                SplyzoLanguageScope.of(
                                                  context,
                                                ).close,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      child: Text(context.splyzo.returnTerms),
                                    ),
                                  ],
                                ),
                              ),
                              Text(money(i['lineTotalPaise'])),
                            ],
                          ),
                        ),
                      ),
                      if (child['freightSnapshot'] != null) ...[
                        const Divider(),
                        Text(
                          SplyzoLanguageScope.of(context).quotedFreightLine(
                            money(
                              object(child['freightSnapshot'])['amountPaise'],
                            ),
                          ),
                          style: const TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                      if ([
                        'DELIVERED',
                        'PARTIALLY_DELIVERED',
                      ].contains(child['status']))
                        ActionButton(
                          SplyzoLanguageScope.of(context).requestReturn,
                          () async => push(
                            context,
                            ReturnEditor(order: o, supplier: child),
                          ),
                          tonal: true,
                        ),
                    ],
                  ),
                ),
              );
            }),
            if (suppliers.any(
              (s) => s['status'] == 'DELIVERED' && s['reviewStatus'] == null,
            )) ...[
              ActionButton(
                SplyzoLanguageScope.of(context).reviewSupplier,
                () async => push(
                  context,
                  ReviewPage(orderId: widget.id, suppliers: suppliers),
                ),
                icon: Icons.star_border,
                tonal: true,
              ),
              const SizedBox(height: 10),
            ],
            if (!['PLACED', 'CANCELLED'].contains(orderStatus))
              ActionButton(
                SplyzoLanguageScope.of(context).trackShipments,
                () async => push(context, ShipmentsPage(widget.id)),
                icon: Icons.local_shipping_outlined,
                tonal: true,
              ),
            Section(SplyzoLanguageScope.of(context).priceBreakdown),
            Panel(child: totals(context, o)),
            Section(SplyzoLanguageScope.of(context).deliveryAddress2),
            Panel(child: Text(addressText(object(o['addressSnapshot'])))),
            const SizedBox(height: 18),
            Section(SplyzoLanguageScope.of(context).helpSupport),
            if (field(settings, 'supportPhone').isNotEmpty ||
                field(settings, 'supportWhatsapp').isNotEmpty) ...[
              SplyzoContactActions(
                phone: field(settings, 'supportPhone').isEmpty
                    ? null
                    : field(settings, 'supportPhone'),
                whatsapp: field(settings, 'supportWhatsapp').isEmpty
                    ? null
                    : field(settings, 'supportWhatsapp'),
                whatsappMessage: SplyzoLanguageScope.of(context)
                    .orderLine4(field(o, 'publicNumber')),
              ),
              const SizedBox(height: 12),
            ] else ...[
              const SupportContactActions(),
              const SizedBox(height: 12),
            ],
            Panel(
              padding: 8,
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: const Icon(Icons.support_agent, color: accent),
                    title: Text(SplyzoLanguageScope.of(context).orderHelp),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => push(context, SupportPage(orderId: widget.id)),
                  ),
                  _OrderRecordLinks(
                    order: o,
                    orderId: widget.id,
                    onCancel: orderStatus == 'PLACED'
                        ? () async {
                            final ok = await confirm(
                              context,
                              SplyzoLanguageScope.of(context)
                                  .cancelThisOrderQuestion,
                              SplyzoLanguageScope.of(context)
                                  .onlyEligibleUnpaidOrdersCanBe,
                            );
                            if (!ok) return;
                            await api.call(
                              '/api/v2/orders/${widget.id}/cancel',
                              method: 'POST',
                              body: {},
                            );
                            refresh();
                          }
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (['FULFILLED', 'CLOSED', 'CANCELLED'].contains(orderStatus))
              ActionButton(
                SplyzoLanguageScope.of(context).reviewItemsReorder,
                () async {
                  // Atomic server reorder replaces the WHOLE cart or leaves
                  // it unchanged — no client preview/rollback dance.
                  final addressId = s.address?['id']?.toString() ?? '';
                  if (addressId.isEmpty) {
                    throw const CustomerProblem.of(
                      CustomerProblemKind
                          .chooseYourDeliveryAddressFirstThenReorder,
                    );
                  }
                  final epoch = s.epoch;
                  final addressEpoch = s.addressEpoch;
                  bool scopeCurrent() =>
                      s.epoch == epoch && s.addressEpoch == addressEpoch;
                  final items = <String>[
                    for (final child in suppliers)
                      for (final item in rows(child['items']))
                        '• ${field(item, 'name', 'Material')} — '
                            '${field(item, 'quantity')} ${field(item, 'unitCode')}',
                  ];
                  if (items.isEmpty) {
                    throw const CustomerProblem.of(
                      CustomerProblemKind.thisOrderHasNoItemsToReorder,
                    );
                  }
                  Future<bool> confirmReplace(
                    Data cart, {
                    bool changed = false,
                  }) async {
                    final strings = SplyzoLanguageScope.of(context);
                    final currentCount = cartItems(cart).length;
                    return await showDialog<bool>(
                          context: context,
                          builder: (d) => AlertDialog(
                            title: Text(strings.reorderReplaceTitle),
                            content: SingleChildScrollView(
                              child: Text(
                                '${items.join('\n')}\n\n'
                                '${changed ? '${strings.reorderCartChangedBody}\n\n' : ''}'
                                '${strings.reorderReplaceBody}'
                                '${currentCount == 0 ? '' : '\n($currentCount)'}',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(d, false),
                                child: Text(strings.goBack),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(d, true),
                                child: Text(strings.reorderReplaceButton),
                              ),
                            ],
                          ),
                        ) ??
                        false;
                  }

                  // Fresh cart before confirming: the version we send is
                  // the one the user just saw.
                  var cart = await api.cart();
                  if (!context.mounted || !scopeCurrent()) return;
                  var version = cartVersion(cart);
                  if (!await confirmReplace(cart)) return;
                  if (!context.mounted || !scopeCurrent()) return;
                  try {
                    await api.reorder(
                      widget.id,
                      expectedVersion: version,
                      addressId: addressId,
                    );
                  } on CustomerProblem catch (problem) {
                    if (problem.code != 'CART_VERSION_CONFLICT') rethrow;
                    // Cart changed under us: re-fetch and re-confirm once.
                    cart = await api.cart();
                    if (!context.mounted || !scopeCurrent()) return;
                    version = cartVersion(cart);
                    if (!await confirmReplace(cart, changed: true)) {
                      return;
                    }
                    if (!context.mounted || !scopeCurrent()) return;
                    await api.reorder(
                      widget.id,
                      expectedVersion: version,
                      addressId: addressId,
                    );
                  }
                  if (context.mounted) push(context, const CartPage());
                },
                tonal: true,
              ),
            const SizedBox(height: 28),
          ],
        );
      },
    );
  }
}

/// Independently load records so an unavailable history endpoint never hides
/// the order itself. A failed read is unknown, not an empty history.
class _OrderRecordLinks extends StatefulWidget {
  const _OrderRecordLinks({
    required this.order,
    required this.orderId,
    this.onCancel,
  });
  final Data order;
  final String orderId;
  final Future<void> Function()? onCancel;

  @override
  State<_OrderRecordLinks> createState() => _OrderRecordLinksState();
}

class _OrderRecordLinksState extends State<_OrderRecordLinks> {
  Future<List<CustomerPage?>>? _records;
  String? _scopeKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = CustomerScope.of(context);
    final key = '${scope.epoch}|${widget.orderId}';
    if (_scopeKey != key) {
      _scopeKey = key;
      _records = _load(scope.api);
    }
  }

  @override
  void didUpdateWidget(covariant _OrderRecordLinks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.order, widget.order)) {
      _records = _load(CustomerScope.of(context).api);
    }
  }

  Future<List<CustomerPage?>> _load(CustomerApi api) async {
    Future<CustomerPage?> read(String kind) async {
      try {
        return await _orderListPage(
          api,
          '/api/v2/orders/${widget.orderId}/$kind',
        );
      } catch (_) {
        // Keep an explicit unavailable link; do not infer a record is absent.
      }
      return null;
    }

    return Future.wait([
      read('refunds'),
      read('returns'),
      read('invoices'),
      read('payments'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final pay = field(widget.order, 'paymentStatus');
    final delivered = rows(widget.order['suppliers']).any(
      (supplier) =>
          ['DELIVERED', 'PARTIALLY_DELIVERED'].contains(supplier['status']),
    );
    Widget link(String title, Widget page, {String? subtitle}) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => push(context, page),
        );

    return Column(
      children: [
        FutureBuilder<List<CustomerPage?>>(
          future: _records,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  SplyzoLanguageScope.of(context).checkingOrderRecords,
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              );
            }
            final records = snapshot.data ?? [null, null, null, null];
            final attempts = records[3];
            // A truncated attempts list cannot prove every attempt failed
            // or that none exists, so it never enables cancellation.
            final attemptsComplete = attempts != null && !attempts.truncated;
            final canCancel = widget.onCancel != null &&
                attemptsComplete &&
                (pay == 'NOT_STARTED' && attempts.items.isEmpty ||
                    pay == 'NOT_CAPTURED' &&
                        attempts.items.isNotEmpty &&
                        attempts.items.every(
                          (attempt) => [
                            'FAILED',
                            'CANCELLED',
                          ].contains(attempt['status']),
                        ));

            return Column(
              children: [
                if (attempts?.items.isNotEmpty == true ||
                    (attempts == null && pay != 'NOT_STARTED') ||
                    [
                      'PENDING',
                      'AUTHORIZED',
                      'CAPTURED_NEEDS_REVIEW',
                    ].contains(pay))
                  link(
                    SplyzoLanguageScope.of(context).reviewPaymentAttempts,
                    PaymentAttemptsPage(widget.orderId),
                    subtitle: attempts == null
                        ? SplyzoLanguageScope.of(context).couldCheckRecords
                        : null,
                  ),
                if (canCancel)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: ActionButton(
                      SplyzoLanguageScope.of(context).cancelUnpaidOrder,
                      widget.onCancel,
                      tonal: true,
                    ),
                  ),
                if (records[0]?.items.isNotEmpty != false)
                  link(
                    SplyzoLanguageScope.of(context).refundStatus,
                    RefundsPage(widget.orderId),
                    subtitle: records[0] == null
                        ? SplyzoLanguageScope.of(context).couldCheckRecords
                        : null,
                  ),
                if (delivered || records[1]?.items.isNotEmpty != false)
                  link(
                    SplyzoLanguageScope.of(context).returnRequests,
                    ReturnsPage(widget.orderId),
                    subtitle: records[1] == null
                        ? SplyzoLanguageScope.of(context).couldCheckRecords
                        : null,
                  ),
                if (records[2]?.items.isNotEmpty != false)
                  link(
                    SplyzoLanguageScope.of(context).invoicesCreditNotes,
                    InvoicesPage(widget.orderId),
                    subtitle: records[2] == null
                        ? SplyzoLanguageScope.of(context).couldCheckRecords
                        : null,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

String addressText(Data a) => [
      'recipientName',
      'line1',
      'line2',
      'locality',
      'city',
      'cityName',
      'stateCode',
      'postalCode',
    ].map((k) => field(a, k)).where((s) => s.isNotEmpty).join(', ');
Future<bool> confirm(BuildContext c, String title, String text) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(c.splyzo.goBack),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(c.splyzo.confirm),
          ),
        ],
      ),
    ) ??
    false;

/// Order sub-lists may be a bare list or a cursor page. A page goes
/// through the strict validator so truncation is never ignored.
Future<CustomerPage> _orderListPage(CustomerApi api, String path) async {
  final result = await api.call(path);
  if (result is List) {
    if (result.any((row) => row is! Map)) {
      throw const CustomerProblem.of(
        CustomerProblemKind.orderRecordsCouldNotBeReadTry,
      );
    }
    // Bare array at/above the server cap may hide more rows: disclose
    // truncation instead of presenting the partial list as complete.
    return CustomerPage(
      rows(result),
      null,
      truncated: result.length >= customerBareArrayCap,
    );
  }
  if (result is Map) {
    return page(Map<String, dynamic>.from(result));
  }
  throw const CustomerProblem.of(
    CustomerProblemKind.orderRecordsCouldNotBeReadTry,
  );
}

class PaymentAttemptsPage extends StatelessWidget {
  const PaymentAttemptsPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return RemotePage<CustomerPage>(
      title: SplyzoLanguageScope.of(c).paymentAttempts,
      load: () => _orderListPage(api, '/api/v2/orders/$id/payments'),
      retainDuringRefresh: true,
      builder: (result, reload) => ListView(
        padding: const EdgeInsets.all(22),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Text(
            SplyzoLanguageScope.of(
              c,
            ).paymentWindowResponseConfirmationProviderVerified,
            style: const TextStyle(color: muted),
          ),
          if (result.items.isEmpty && !result.capped)
            EmptyState(
              SplyzoLanguageScope.of(c).paymentAttemptsYet,
              SplyzoLanguageScope.of(c).paymentHistoryAppearHereAfterPayment,
            ),
          ...result.items.map(
            (p) => Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StatusPill(field(p, 'status')),
                    const SizedBox(height: 12),
                    Text(
                      '${SplyzoLanguageScope.of(c).paymentMethodLabel('${p['paymentMethod']}')} · ${money(p['amountPaise'])}',
                    ),
                    if (['CREATED', 'PENDING'].contains(p['status'])) ...[
                      const SizedBox(height: 12),
                      ActionButton(
                        SplyzoLanguageScope.of(c).cancelPaymentSession,
                        () async {
                          if (!await confirm(
                            c,
                            SplyzoLanguageScope.of(c)
                                .closeThisPaymentSessionQuestion,
                            SplyzoLanguageScope.of(c)
                                .providerWillBeCheckedBeforeCancellation,
                          )) {
                            return;
                          }
                          await api.call(
                            '/api/v2/orders/$id/payments/${p['id']}/cancel',
                            method: 'POST',
                            body: {},
                          );
                          reload();
                        },
                        tonal: true,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          MoreItemsDisclosure(show: result.capped),
        ],
      ),
    );
  }
}

String _replacementTrackingMessage(
  Data original,
  List<Data> shipments,
  SplyzoStrings strings,
) {
  final unknown = strings.replacementStatusUnavailable;
  final originalId = original['id'];
  final replacementId = object(
    original['failureReview'],
  )['replacementShipmentId'];
  if (originalId is! String ||
      originalId.isEmpty ||
      replacementId is! String ||
      replacementId.isEmpty ||
      replacementId == originalId) {
    return unknown;
  }
  final matches = shipments.where((row) => row['id'] == replacementId);
  if (matches.length != 1 ||
      matches.single['replacementForShipmentId'] != originalId) {
    return unknown;
  }
  final cancelledMessage = strings.replacementCancelledContactSupport;
  final preparedMessage = strings.replacementBeingPrepared;
  final onTheWayMessage = strings.replacementOnItsWay;
  final deliveredMessage = strings.replacementDeliveredCheckDetails;
  final reviewMessage = strings.replacementNeedsReview;
  return switch (matches.single['status']) {
    'CANCELLED' => cancelledMessage,
    'PLANNED' || 'PACKED' => preparedMessage,
    'DISPATCHED' || 'OUT_FOR_DELIVERY' => onTheWayMessage,
    'DELIVERED' => deliveredMessage,
    'FAILED' || 'PARTIALLY_DELIVERED' || 'RETURNED' => reviewMessage,
    _ => unknown,
  };
}

class ShipmentsPage extends StatelessWidget {
  const ShipmentsPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return RemotePage<CustomerPage>(
      title: SplyzoLanguageScope.of(c).shipmentTracking,
      load: () => _orderListPage(api, '/api/v2/orders/$id/shipments'),
      builder: (result, reload) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          Text(
            SplyzoLanguageScope.of(
              c,
            ).supplierManagesDeliveryShipmentBelowOwn,
            style: const TextStyle(color: muted),
          ),
          if (result.items.isEmpty && !result.capped)
            EmptyState(
              SplyzoLanguageScope.of(c).preparingDelivery,
              SplyzoLanguageScope.of(c)
                  .shipmentDetailsAppearOnceSupplierCreates,
            ),
          ...result.items.map(
            (p) => Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      field(p, 'shipmentNumber'),
                      style: Theme.of(c).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    StatusPill(field(p, 'status')),
                    const SizedBox(height: 18),
                    ...rows(p['events']).map(
                      (e) => Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Row(
                          children: [
                            Icon(
                              e['toStatus'] == 'FAILED'
                                  ? Icons.error_outline
                                  : Icons.check_circle_outline_rounded,
                              color: e['toStatus'] == 'FAILED'
                                  ? SplyzoColors.danger
                                  : green,
                              size: 19,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                SplyzoLanguageScope.of(
                                  c,
                                ).statusLabel('${e['toStatus']}'),
                              ),
                            ),
                            Text(
                              field(e, 'at').split('T').first,
                              style: const TextStyle(
                                color: muted,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (p['vehicleLabel'] != null)
                      Text(
                        SplyzoLanguageScope.of(
                          c,
                        ).vehicleLine(p['vehicleLabel']),
                      ),
                    if (p['carrierName'] != null)
                      Text(
                        SplyzoLanguageScope.of(
                          c,
                        ).carrierLine(p['carrierName']),
                      ),
                    if (p['carrierPhoneE164'] != null)
                      SelectableText(field(p, 'carrierPhoneE164')),
                    if (p['trackingReference'] != null)
                      SelectableText(
                        SplyzoLanguageScope.of(
                          c,
                        ).trackingReferenceLine(p['trackingReference']),
                      ),
                    if (p['replacementForShipmentId'] != null)
                      Text(
                        SplyzoLanguageScope.of(
                          c,
                        ).authorizedReplacementShipment,
                      ),
                    if (p['failureReview'] is Map) ...[
                      Text(
                        p['status'] == 'FAILED'
                            ? SplyzoLanguageScope.of(
                                c,
                              ).materialsRejectedDeliveryRecorded
                            : SplyzoLanguageScope.of(
                                c,
                              ).replacementPartiallyRejected,
                      ),
                      for (final item in rows(p['items']))
                        Text(
                          SplyzoLanguageScope.of(c).acceptedRejectedLine(
                            item['deliveredQty'],
                            item['rejectedQty'],
                          ),
                        ),
                      Text(
                        SplyzoLanguageScope.of(c).supportCaseLine(
                          field(object(p['failureReview']), 'caseNumber'),
                        ),
                      ),
                      Text(switch (object(p['failureReview'])['disposition']) {
                        'REPLACE' => _replacementTrackingMessage(
                            p,
                            result.items,
                            SplyzoLanguageScope.of(c),
                          ),
                        'LEAVE_UNDELIVERED' => c.splyzo
                            .reviewedRejectedQuantitiesRemainUndeliveredContactSupport,
                        _ => SplyzoLanguageScope.of(
                            c,
                          ).awaitingExplicitSupportDispositionRefundReplacement,
                      }),
                      ActionButton(
                        SplyzoLanguageScope.of(c).openShipmentSupportCase,
                        () async => push(
                          c,
                          ConversationPage(
                            field(object(p['failureReview']), 'caseId'),
                          ),
                        ),
                        tonal: true,
                      ),
                    ],
                    if (p['status'] == 'OUT_FOR_DELIVERY') ...[
                      const SizedBox(height: 15),
                      ActionButton(
                        SplyzoLanguageScope.of(
                          c,
                        ).getDeliveryConfirmationCode,
                        () async {
                          final path =
                              '/api/v2/orders/$id/shipments/${p['id']}/otp';
                          Data otp;
                          try {
                            otp = object(
                              await api.call(path, method: 'POST', body: {}),
                            );
                          } on CustomerProblem catch (error) {
                            if (error.code != 'OTP_ALREADY_ISSUED') rethrow;
                            if (!c.mounted) return;
                            if (!await confirm(
                              c,
                              SplyzoLanguageScope.of(c)
                                  .replaceLostDeliveryCodeQuestion,
                              SplyzoLanguageScope.of(c)
                                  .previousCodeWillStopWorking,
                            )) {
                              return;
                            }
                            otp = object(
                              await api.call(
                                path,
                                method: 'POST',
                                body: {'replace': true},
                              ),
                            );
                          }
                          if (!c.mounted) return;
                          await showDialog<void>(
                            context: c,
                            builder: (d) => AlertDialog(
                              title: Text(c.splyzo.verifyActualHandover),
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    c.splyzo
                                        .checkMaterialsAndConfirmActualAcceptedQuantities,
                                  ),
                                  const SizedBox(height: 20),
                                  Text(
                                    field(otp, 'otp'),
                                    style: const TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 5,
                                    ),
                                  ),
                                  Text(
                                    c.splyzo.expiresLine(
                                      DateTime.tryParse(field(otp, 'expiresAt'))
                                              ?.toLocal()
                                              .toString()
                                              .split('.')
                                              .first ??
                                          SplyzoLanguageScope.of(
                                            c,
                                          ).minutesIssue,
                                    ),
                                  ),
                                ],
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(d),
                                  child: Text(c.splyzo.done),
                                ),
                              ],
                            ),
                          );
                        },
                        tonal: true,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          MoreItemsDisclosure(show: result.capped),
        ],
      ),
    );
  }
}

class InvoicesPage extends StatelessWidget {
  const InvoicesPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(c).invoicesCreditNotes),
      ),
      body: CustomerPagedList(
        loadPage: (cursor) =>
            api.pageOf('/api/v2/orders/$id/invoices', cursor: cursor),
        empty: EmptyState(
          SplyzoLanguageScope.of(c).invoicesIssuedYet,
          SplyzoLanguageScope.of(c).supplierIssuedInvoicesCreditNotesAppear,
        ),
        itemBuilder: (p) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  field(p, 'invoiceNumber'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                  ),
                ),
                const SizedBox(height: 10),
                StatusPill(field(p, 'kind')),
                const SizedBox(height: 16),
                Text(field(object(p['seller']), 'legalName')),
                Text(addressText(object(object(p['seller'])['address']))),
                AmountRow(
                    SplyzoLanguageScope.of(c).taxableAmount, p['taxablePaise']),
                AmountRow(SplyzoLanguageScope.of(c).tax, p['taxPaise']),
                AmountRow(SplyzoLanguageScope.of(c).total, p['totalPaise'],
                    total: true),
                for (final l in rows(
                  p['lines'] is List ? p['lines'] : object(p['lines'])['items'],
                )) ...[
                  const Divider(),
                  Text(
                    '${l['name'] ?? l['description'] ?? ''} · ${l['quantity'] ?? ''} ${l['unitCode'] ?? ''}',
                  ),
                  if (l['unitPrice'] != null)
                    Text(
                      SplyzoLanguageScope.of(
                        c,
                      ).unitPriceLine(l['unitPrice']),
                    ),
                  if (l['discountPaise'] != null)
                    AmountRow(
                        SplyzoLanguageScope.of(c).discount, l['discountPaise']),
                  if (l['taxPaise'] != null)
                    AmountRow(SplyzoLanguageScope.of(c).tax, l['taxPaise']),
                  if (l['lineTotalPaise'] != null)
                    AmountRow(SplyzoLanguageScope.of(c).lineTotal,
                        l['lineTotalPaise']),
                ],
                if (object(object(p['lines'])['delivery'])['amountPaise'] !=
                    null)
                  AmountRow(
                    SplyzoLanguageScope.of(c).deliveryCharge2,
                    object(object(p['lines'])['delivery'])['amountPaise'],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ReturnsPage extends StatelessWidget {
  const ReturnsPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(c).returnRequests),
      ),
      body: CustomerPagedList(
        loadPage: (cursor) =>
            api.pageOf('/api/v2/orders/$id/returns', cursor: cursor),
        empty: EmptyState(
          SplyzoLanguageScope.of(c).returnsRequested,
          SplyzoLanguageScope.of(c).eligibleDeliveredMaterialsSelectedOrderDet,
        ),
        itemBuilder: (r) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusPill(field(r, 'status')),
                const SizedBox(height: 12),
                Text(field(r, 'reason')),
                if (r['resolutionNote'] != null)
                  Text(field(r, 'resolutionNote')),
                const SizedBox(height: 8),
                Text(
                  SplyzoLanguageScope.of(
                    c,
                  ).returnApprovalRefundProcessingSeparateContact,
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ReturnEditor extends StatefulWidget {
  const ReturnEditor({super.key, required this.order, required this.supplier});
  final Data order, supplier;
  @override
  State<ReturnEditor> createState() => _ReturnEditorState();
}

class _ReturnEditorState extends State<ReturnEditor> {
  final reason = TextEditingController();
  final quantities = <String, TextEditingController>{};
  final selected = <String>{};
  final key = requestKey();
  final evidence = <Data>[];
  String claimKind = 'STANDARD';
  @override
  void initState() {
    super.initState();
    for (final i in rows(widget.supplier['items'])) {
      quantities[field(i, 'id')] = TextEditingController(
        text: field(i, 'quantity'),
      );
    }
  }

  @override
  void dispose() {
    reason.dispose();
    for (final c in quantities.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).requestReturn),
      ),
      body: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          Text(
            SplyzoLanguageScope.of(
              context,
            ).selectMaterialsQuantitiesWantReviewedEligibility,
          ),
          DropdownButtonFormField<String>(
            initialValue: claimKind,
            decoration: InputDecoration(
              labelText: SplyzoLanguageScope.of(context).reasonReturn,
            ),
            items: [
              DropdownMenuItem(
                value: 'STANDARD',
                child: Text(SplyzoLanguageScope.of(context).standardReturn),
              ),
              DropdownMenuItem(
                value: 'DAMAGED_OR_WRONG',
                child: Text(
                  SplyzoLanguageScope.of(context).damagedIncorrectMaterials,
                ),
              ),
            ],
            onChanged: (value) =>
                setState(() => claimKind = value ?? 'STANDARD'),
          ),
          const SizedBox(height: 20),
          ...rows(widget.supplier['items']).map(
            (i) => Column(
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(field(i, 'name')),
                  value: selected.contains(i['id']),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      selected.add(field(i, 'id'));
                    } else {
                      selected.remove(i['id']);
                    }
                  }),
                ),
                if (selected.contains(i['id']))
                  ReturnTerms(
                    policy: object(i['returnPolicySnapshot']),
                    saved: true,
                  ),
                if (selected.contains(i['id']))
                  TextField(
                    controller: quantities[i['id']],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(
                        context,
                      ).returnQuantityLine(i['unitCode']),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: reason,
            maxLines: 4,
            maxLength: 300,
            decoration: InputDecoration(
              label: RequiredLabel(
                  SplyzoLanguageScope.of(c).whatWentWrong12Characters),
            ),
          ),
          const SizedBox(height: 20),
          ActionButton(
            SplyzoLanguageScope.of(context).attachPhotoPDF,
            evidence.length >= 8
                ? null
                : () async {
                    final file = await openFile(
                      acceptedTypeGroups: [
                        XTypeGroup(
                          label: SplyzoLanguageScope.of(context).photosPDFs,
                          extensions: const ['jpg', 'jpeg', 'png', 'pdf'],
                          mimeTypes: const [
                            'image/jpeg',
                            'image/png',
                            'application/pdf',
                          ],
                        ),
                      ],
                    );
                    if (file == null) return;
                    if (await file.length() > 10 * 1024 * 1024) {
                      throw const CustomerProblem.of(
                        CustomerProblemKind.chooseFileSmallerThan10Mib,
                      );
                    }
                    final ext = file.name.split('.').last.toLowerCase();
                    final mime = ext == 'pdf'
                        ? 'application/pdf'
                        : ext == 'png'
                            ? 'image/png'
                            : ext == 'jpg' || ext == 'jpeg'
                                ? 'image/jpeg'
                                : null;
                    if (mime == null) {
                      throw const CustomerProblem.of(
                        CustomerProblemKind.chooseJpegPngOrPdf,
                      );
                    }
                    final asset = object(
                      await api.call(
                        '/api/v2/media',
                        method: 'POST',
                        body: {
                          'purpose': 'EVIDENCE',
                          'mimeType': mime,
                          'base64': base64Encode(await file.readAsBytes()),
                        },
                      ),
                    );
                    if (mounted) {
                      setState(
                        () => evidence.add({
                          'id': asset['id'],
                          'name': file.name,
                        }),
                      );
                    }
                  },
            icon: Icons.attach_file,
            tonal: true,
          ),
          ...evidence.map(
            (e) => ListTile(
              title: Text(field(e, 'name')),
              leading: const Icon(Icons.verified_user_outlined, color: green),
              trailing: IconButton(
                tooltip: SplyzoLanguageScope.of(context).removeAttachment,
                onPressed: () => setState(() => evidence.remove(e)),
                icon: const Icon(Icons.close),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ActionButton(
            SplyzoLanguageScope.of(context).submitReturnRequest,
            () async {
              if (selected.isEmpty || reason.text.trim().length < 12) {
                throw const CustomerProblem.of(
                  CustomerProblemKind.chooseMaterialsAndExplainIssueInAt,
                );
              }
              for (final id in selected) {
                if (scaled(quantities[id]!.text.trim(), 3) <= BigInt.zero) {
                  throw const CustomerProblem.of(
                    CustomerProblemKind.returnQuantityMustBePositive,
                  );
                }
              }
              await api.call(
                '/api/v2/orders/${widget.order['id']}/returns',
                method: 'POST',
                key: key,
                body: {
                  'supplierOrderId': widget.supplier['id'],
                  'claimKind': claimKind,
                  'evidenceMediaIds': evidence.map((e) => e['id']).toList(),
                  'reason': reason.text.trim(),
                  'items': selected
                      .map(
                        (id) => {
                          'orderItemId': id,
                          'quantity': quantities[id]!.text.trim(),
                        },
                      )
                      .toList(),
                },
              );
              if (c.mounted) {
                Navigator.of(c).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => ReturnsPage(field(widget.order, 'id')),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key, required this.orderId, required this.suppliers});
  final String orderId;
  final List<Data> suppliers;
  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  String? supplierOrder;
  int rating = 5;
  final comment = TextEditingController();
  @override
  void dispose() {
    comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return RemotePage<List<Data>>(
      title: SplyzoLanguageScope.of(context).reviewSupplier2,
      beforeRefresh: () => supplierOrder = null,
      load: () async {
        final order = await api.order(widget.orderId);
        final delivered = rows(
          order['suppliers'],
        ).where((s) => s['status'] == 'DELIVERED').toList();
        if (delivered.any((s) => !s.containsKey('reviewStatus'))) {
          final reviews = await api.allPages(
            '/api/v2/orders/${widget.orderId}/reviews',
          );
          final statuses = {
            for (final review in reviews)
              field(review, 'supplierOrderId'): field(review, 'status'),
          };
          return [
            for (final supplier in delivered)
              {
                ...supplier,
                'reviewStatus':
                    supplier['reviewStatus'] ?? statuses[field(supplier, 'id')],
              },
          ];
        }
        return delivered;
      },
      builder: (delivered, reload) {
        final eligible =
            delivered.where((s) => s['reviewStatus'] == null).toList();
        String shop(Data supplier) => field(
              supplier,
              'supplierName',
              SplyzoLanguageScope.of(
                context,
              ).supplierOrderLine(delivered.indexOf(supplier) + 1),
            );
        return ListView(
          padding: const EdgeInsets.all(22),
          children: [
            Text(
              SplyzoLanguageScope.of(context).helpOthersBuildBetter,
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            const SizedBox(height: 18),
            for (final supplier in delivered)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(shop(supplier)),
                subtitle: Text(
                  supplier['reviewStatus'] == null
                      ? SplyzoLanguageScope.of(context).readyReview
                      : SplyzoLanguageScope.of(
                          context,
                        ).reviewSubmittedLine(field(supplier, 'reviewStatus')),
                ),
              ),
            if (eligible.isEmpty)
              EmptyState(
                SplyzoLanguageScope.of(context).newReviewsAvailable,
                SplyzoLanguageScope.of(context)
                    .onlyDeliveredSupplierOrdersReviewed,
              )
            else ...[
              DropdownButtonFormField<String>(
                isExpanded: true,
                decoration: InputDecoration(
                  label: RequiredLabel(
                      SplyzoLanguageScope.of(c).deliveredSupplierOrder),
                ),
                items: eligible
                    .map(
                      (supplier) => DropdownMenuItem(
                        value: field(supplier, 'id'),
                        child: Text(shop(supplier)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => supplierOrder = v),
              ),
              const SizedBox(height: 20),
              Wrap(
                children: List.generate(
                  5,
                  (i) => IconButton(
                    tooltip:
                        SplyzoLanguageScope.of(context).ratingStarsLine(i + 1),
                    onPressed: () => setState(() => rating = i + 1),
                    icon: Icon(
                      i < rating
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      color: accent,
                      size: 32,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: comment,
                maxLength: 1500,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: SplyzoLanguageScope.of(
                    context,
                  ).experienceOptionalCharacters,
                ),
              ),
              const SizedBox(height: 20),
              ActionButton(
                SplyzoLanguageScope.of(context).submitReview,
                () async {
                  if (!eligible.any((s) => s['id'] == supplierOrder)) {
                    throw const CustomerProblem.of(
                      CustomerProblemKind
                          .chooseUnreviewedDeliveredSupplierOrder,
                    );
                  }
                  if (comment.text.trim().isNotEmpty &&
                      comment.text.trim().length < 8) {
                    throw const CustomerProblem.of(
                      CustomerProblemKind.useAtLeast8CharactersForYour,
                    );
                  }
                  await api.call(
                    '/api/v2/orders/${widget.orderId}/reviews',
                    method: 'POST',
                    body: {
                      'supplierOrderId': supplierOrder,
                      'rating': rating,
                      if (comment.text.trim().isNotEmpty)
                        'comment': comment.text.trim(),
                    },
                  );
                  if (c.mounted) {
                    notice(c, c.splyzo.reviewSubmittedForModeration);
                    Navigator.pop(c);
                  }
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

class RefundsPage extends StatelessWidget {
  const RefundsPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(c).refundStatus),
      ),
      body: SignedIn(
        child: CustomerPagedList(
          key: ValueKey('${s.epoch}|$id'),
          loadPage: (cursor) => s.api.refundsPage(id, cursor: cursor),
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                SplyzoLanguageScope.of(
                  c,
                ).refundsShownRecordedPaymentReconciliationWorkflow,
                style: const TextStyle(color: muted),
              ),
            ],
          ),
          empty: EmptyState(
            SplyzoLanguageScope.of(c).refundsRecorded,
            SplyzoLanguageScope.of(c).contactSupportIfNeedHelpPayment,
          ),
          itemBuilder: (r) => Padding(
            padding: const EdgeInsets.only(top: 15),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatusPill(field(r, 'status')),
                  const SizedBox(height: 15),
                  Text(
                    money(r['amountPaise']),
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 10),
                  Text(field(r, 'reason')),
                  if (r['customerBankCredit'] == 'NOT_VERIFIED')
                    Text(
                      SplyzoLanguageScope.of(
                        c,
                      ).bankCreditAwaitingConfirmation,
                      style: const TextStyle(fontSize: 12, color: muted),
                    ),
                  if (r['providerRefundId'] != null)
                    SelectableText(
                      SplyzoLanguageScope.of(
                        c,
                      ).referenceLine(r['providerRefundId']),
                    ),
                  if (r['providerCompletedAt'] != null)
                    Text(
                      SplyzoLanguageScope.of(
                        c,
                      ).processedPaymentProviderLine(
                        field(r, 'providerCompletedAt').split('T').first,
                      ),
                      style: const TextStyle(fontSize: 12, color: muted),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
