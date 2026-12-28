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

String customerPaymentLabel(String status, String orderStatus) =>
    switch (status) {
      'NOT_STARTED' =>
        orderStatus == 'CANCELLED' ? 'No payment made' : 'Payment required',
      'NOT_CAPTURED' => 'Payment not completed',
      'PENDING' || 'AUTHORIZED' => 'Payment being verified',
      'CAPTURED_NEEDS_REVIEW' => 'Payment under review',
      'CAPTURED' => 'Paid',
      'COD_DUE' => 'Cash on delivery',
      'COD_RECORDED_UNVERIFIED' => 'Cash payment being verified',
      'COD_VERIFIED' => 'Cash payment confirmed',
      _ => status.isEmpty ? 'Payment status unavailable' : label(status),
    };

class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    return SignedIn(
      child: RemotePage<List<Data>>(
        load: s.api.orders,
        builder: (orders, reload) => ListView(
          padding: const EdgeInsets.all(22),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text(
              SplyzoLanguageScope.of(context).yourOrders,
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 10),
            const Text(
              'Every order. Every shipment. All in one place.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 24),
            if (orders.isEmpty)
              const EmptyState(
                'Your first order awaits',
                'Orders placed from your cart or an accepted quotation will appear here.',
              ),
            ...orders.map(
              (o) => Padding(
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
                            const Icon(
                              Icons.inventory_2_outlined,
                              color: accent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                shortOrderNumber(o),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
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
                            Text(customerPaymentLabel(
                                field(o, 'paymentStatus'), field(o, 'status'))),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${rows(o['suppliers']).length} supplier orders',
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                ),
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
          ],
        ),
      ),
    );
  }
}

Future<void> launchCustomerPayment(Data payment) async {
  if (kIsWeb) {
    throw const CustomerProblem('Open the Android app to use secure checkout.');
  }
  if (payment['providerOrderId'] == null || field(payment, 'keyId').isEmpty) {
    throw const CustomerProblem(
      'Payment not confirmed yet. Check status before trying again.',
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
      'description': 'Construction materials',
      'theme': {'color': '#152A3A'},
    }),
    (_, st) {
      if (!result.isCompleted) {
        sdk.clear();
        result.completeError(
          const CustomerProblem(
            'Unable to open secure payment. Refresh your order before retrying.',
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
      title: 'Order details',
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
            ? 'Cash on delivery is not available right now.'
            : !codLimitValid
                ? 'Cash on delivery is not available right now.'
                : codOverLimit
                    ? 'Cash on delivery is available only up to '
                        '${money(codLimit)}. Pay online for this order.'
                    : null;
        if (!codEnabled && method == 'COD') method = 'UPI';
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
                      const Icon(Icons.inventory_2_outlined,
                          color: accent, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(shortOrderNumber(o),
                            key: const Key('order-display-reference'),
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      IconButton(
                        tooltip: 'Full order reference',
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: const Text('Order reference'),
                            content: SelectableText(field(o, 'publicNumber')),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(c),
                                  child: const Text('Close'))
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
                  Text(customerPaymentLabel(payStatus, orderStatus),
                      style: const TextStyle(
                          color: muted, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(money(o['totalPaise']),
                      style: const TextStyle(
                          fontSize: 25, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
            if ([
              'PENDING',
              'AUTHORIZED',
              'CAPTURED_NEEDS_REVIEW',
            ].contains(payStatus))
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Payment is being verified. Refresh this order before starting another payment.',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
            if (payStatus == 'PENDING' && field(o, 'status') == 'PLACED') ...[
              const SizedBox(height: 16),
              ActionButton('Resume existing payment', () async {
                final attempts = rows(
                  await api.call('/api/v2/orders/${widget.id}/payments'),
                );
                final active = attempts
                    .where((p) => ['CREATED', 'PENDING'].contains(p['status']))
                    .toList();
                if (active.isEmpty) {
                  throw const CustomerProblem(
                    'No active payment window was found. Refresh this order for its latest status.',
                  );
                }
                if (active.length != 1) {
                  throw const CustomerProblem(
                    'Payment status is unclear. Contact support before paying again.',
                  );
                }
                final payment = object(await api.call(
                  '/api/v2/orders/${widget.id}/payments/${field(active.single, 'id')}/resume',
                  method: 'POST',
                  body: {},
                ));
                if (!context.mounted) return;
                await launchCustomerPayment(payment);
                if (context.mounted) refresh();
              }, icon: Icons.lock_outline),
            ],
            if (canPay) ...[
              const Section('Complete your order'),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: method,
                decoration: InputDecoration(
                  label: RequiredLabel(
                      SplyzoLanguageScope.of(context).paymentMethod),
                ),
                items: [
                  const DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                  const DropdownMenuItem(value: 'CARD', child: Text('Card')),
                  const DropdownMenuItem(
                    value: 'NET_BANKING',
                    child: Text('Net banking'),
                  ),
                  DropdownMenuItem(
                    value: 'COD',
                    enabled: codEnabled,
                    child: Text(
                      codEnabled
                          ? SplyzoLanguageScope.of(context).cashOnDelivery
                          : '${SplyzoLanguageScope.of(context).cashOnDelivery} '
                              '(not available)',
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
                Text(codReason,
                    style: const TextStyle(color: muted, fontSize: 12)),
              ],
              const SizedBox(height: 12),
              ActionButton(
                method == 'COD'
                    ? SplyzoLanguageScope.of(context).cashOnDelivery
                    : SplyzoLanguageScope.of(context).payOnline,
                () async {
                  if (method == 'COD' && !codEnabled) {
                    throw CustomerProblem(codReason ??
                        'Cash on delivery is not available right now.');
                  }
                  if (method == 'COD') {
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
                      body: {'paymentMethod': method},
                      key: paymentKey,
                    ),
                  );
                  await launchCustomerPayment(p);
                  if (!context.mounted) return;
                  refresh();
                  notice(
                    context,
                    'Payment window closed. Your server-confirmed payment status is shown on this order.',
                  );
                },
                icon: Icons.lock_outline,
              ),
            ],
            const Section('Materials & suppliers'),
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
                                  : 'Supplier order ${entry.key + 1}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          StatusPill(field(child, 'status')),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Builder(builder: (context) {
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
                      }),
                      const SizedBox(height: 10),
                      Builder(builder: (context) {
                        final strings = SplyzoLanguageScope.of(context);
                        final contact = object(child['supplierContact']);
                        final phone = field(contact, 'phone');
                        if (phone.isEmpty) {
                          return Text(strings.supplierNumberAfterAccept,
                              style:
                                  const TextStyle(color: muted, fontSize: 12));
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(strings.supplierContact,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 6),
                            SplyzoContactActions(phone: phone),
                          ],
                        );
                      }),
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
                                                            policy: object(i[
                                                                'returnPolicySnapshot']),
                                                            saved: true)),
                                                    actions: [
                                                      TextButton(
                                                          onPressed: () =>
                                                              Navigator.pop(c),
                                                          child: const Text(
                                                              'Close'))
                                                    ])),
                                        child: const Text('Return terms')),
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
                          'Quoted freight: ${money(object(child['freightSnapshot'])['amountPaise'])}',
                          style: const TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                      if ([
                        'DELIVERED',
                        'PARTIALLY_DELIVERED',
                      ].contains(child['status']))
                        ActionButton(
                          'Request a return',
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
            if (suppliers.any((s) =>
                s['status'] == 'DELIVERED' && s['reviewStatus'] == null)) ...[
              ActionButton(
                'Review a supplier',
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
                'Track shipments',
                () async => push(context, ShipmentsPage(widget.id)),
                icon: Icons.local_shipping_outlined,
                tonal: true,
              ),
            const Section('Price breakdown'),
            Panel(child: totals(o)),
            const Section('Delivery address'),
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
                whatsappMessage: 'Order ${field(o, 'publicNumber')}',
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
                              'Cancel this order?',
                              'Only eligible unpaid orders can be cancelled here. Active payment sessions must be reconciled first.',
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
              ActionButton('Review items for reorder', () async {
                // Atomic reorder: preview/check EVERY item first and mutate
                // nothing unless all can be added. If applying still fails
                // midway (race), roll the cart back to its snapshot so the
                // user never gets a silently partial reorder.
                final addressId = s.address?['id']?.toString() ?? '';
                if (addressId.isEmpty) {
                  throw const CustomerProblem(
                      'Choose your delivery address first, then reorder.');
                }
                final epoch = s.epoch;
                final addressEpoch = s.addressEpoch;
                bool scopeCurrent() =>
                    s.epoch == epoch && s.addressEpoch == addressEpoch;
                // Aggregate duplicate listings into one target quantity.
                final wanted = <String, Data>{};
                for (final child in suppliers) {
                  for (final item in rows(child['items'])) {
                    final listingId = field(item, 'listingId');
                    final quantity = field(item, 'quantity');
                    if (listingId.isEmpty ||
                        !RegExp(r'^\d+(?:\.\d{1,3})?$').hasMatch(quantity) ||
                        scaled(quantity, 3) <= BigInt.zero) {
                      throw const CustomerProblem(
                          'Some items from this order cannot be reordered. '
                          'Nothing was added to your cart.');
                    }
                    final existing = wanted[listingId];
                    wanted[listingId] = {
                      'listingId': listingId,
                      'name': field(item, 'name', 'Material'),
                      'unitCode': field(item, 'unitCode'),
                      'quantity': existing == null
                          ? quantity
                          : decimal(
                              scaled(field(existing, 'quantity'), 3) +
                                  scaled(quantity, 3),
                              3),
                    };
                  }
                }
                if (wanted.isEmpty) {
                  throw const CustomerProblem(
                      'This order has no items to reorder.');
                }
                final cart = await api.cart();
                if (!scopeCurrent()) return;
                final original = <String, String>{
                  for (final line in rows(cart))
                    if (field(line, 'listingId').isNotEmpty)
                      field(line, 'listingId'): field(line, 'quantity'),
                };
                // Preview: availability for all items, no mutation yet.
                // Legacy backends without the availability endpoint rely
                // on the rollback below instead of blocking reorder.
                final canPreview =
                    await api.supports('catalog.offer-availability');
                if (!scopeCurrent()) return;
                final unavailable = <String>[];
                for (final item
                    in canPreview ? wanted.values : const <Data>[]) {
                  try {
                    final current = await api.offerAvailability(
                      field(item, 'listingId'),
                      addressId,
                      field(item, 'quantity'),
                    );
                    if (current['canAdd'] != true) {
                      unavailable.add(field(item, 'name'));
                    }
                  } on CustomerProblem {
                    unavailable.add(field(item, 'name'));
                  }
                  if (!scopeCurrent()) return;
                }
                if (!context.mounted) return;
                if (unavailable.isNotEmpty) {
                  await showDialog<void>(
                    context: context,
                    builder: (d) => AlertDialog(
                      title: Text(SplyzoLanguageScope.of(d).cannotReorderTitle),
                      content: SingleChildScrollView(
                        child: Text(
                            'These items are not available for your address '
                            'at the ordered quantity:\n'
                            '${unavailable.map((n) => '• $n').join('\n')}\n\n'
                            'Nothing was added to your cart.'),
                      ),
                      actions: [
                        FilledButton(
                            onPressed: () => Navigator.pop(d),
                            child: Text(SplyzoLanguageScope.of(d).ok)),
                      ],
                    ),
                  );
                  return;
                }
                final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title:
                            Text(SplyzoLanguageScope.of(d).addMaterialsTitle),
                        content: SingleChildScrollView(
                          child: Text(
                              '${wanted.values.map((i) => '• ${field(i, 'name')} — ${field(i, 'quantity')} ${field(i, 'unitCode')}').join('\n')}\n\n'
                              'Current prices will apply. Matching cart '
                              'quantities will be replaced.'),
                        ),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(d, false),
                              child: Text(SplyzoLanguageScope.of(d).goBack)),
                          FilledButton(
                              onPressed: () => Navigator.pop(d, true),
                              child: Text(SplyzoLanguageScope.of(d).addAll)),
                        ],
                      ),
                    ) ??
                    false;
                if (!ok || !context.mounted || !scopeCurrent()) return;
                var current = cart;
                final applied = <String>[];
                try {
                  for (final item in wanted.values) {
                    if (!scopeCurrent()) {
                      throw const CustomerProblem(
                          'Delivery address changed during reorder.');
                    }
                    current = await api.setLine(
                      field(item, 'listingId'),
                      field(item, 'quantity'),
                      current['version'] as int,
                      addressId: addressId,
                    );
                    applied.add(field(item, 'listingId'));
                  }
                } catch (error) {
                  // Roll back every applied line to the snapshot.
                  var rolledBack = true;
                  for (final listingId in applied.reversed) {
                    try {
                      final previous = original[listingId];
                      current = previous == null
                          ? await api.removeLine(
                              listingId, current['version'] as int)
                          : await api.setLine(
                              listingId,
                              previous,
                              current['version'] as int,
                              addressId: addressId,
                            );
                    } catch (_) {
                      rolledBack = false;
                    }
                  }
                  throw CustomerProblem(rolledBack
                      ? 'Reorder could not be completed, so your cart was '
                          'left unchanged. Please check and try again.'
                      : 'Reorder could not be completed and your cart '
                          'could not be fully restored. Please check your '
                          'cart before ordering.');
                }
                if (context.mounted) push(context, const CartPage());
              }, tonal: true),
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
  const _OrderRecordLinks(
      {required this.order, required this.orderId, this.onCancel});
  final Data order;
  final String orderId;
  final Future<void> Function()? onCancel;

  @override
  State<_OrderRecordLinks> createState() => _OrderRecordLinksState();
}

class _OrderRecordLinksState extends State<_OrderRecordLinks> {
  Future<List<List<Data>?>>? _records;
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

  Future<List<List<Data>?>> _load(CustomerApi api) async {
    Future<List<Data>?> read(String kind) async {
      try {
        final response =
            await api.call('/api/v2/orders/${widget.orderId}/$kind');
        if (response is List ||
            (response is Map && response['items'] is List)) {
          return rows(response);
        }
      } catch (_) {
        // Keep an explicit unavailable link; do not infer a record is absent.
      }
      return null;
    }

    return Future.wait(
        [read('refunds'), read('returns'), read('invoices'), read('payments')]);
  }

  @override
  Widget build(BuildContext context) {
    final pay = field(widget.order, 'paymentStatus');
    final delivered = rows(widget.order['suppliers']).any((supplier) =>
        ['DELIVERED', 'PARTIALLY_DELIVERED'].contains(supplier['status']));
    Widget link(String title, Widget page, {String? subtitle}) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => push(context, page),
        );

    return Column(
      children: [
        FutureBuilder<List<List<Data>?>>(
          future: _records,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Checking order records…',
                    style: TextStyle(color: muted, fontSize: 12)),
              );
            }
            final records = snapshot.data ?? [null, null, null, null];
            final attempts = records[3];
            final canCancel = widget.onCancel != null &&
                (pay == 'NOT_STARTED' &&
                        (attempts == null || attempts.isEmpty) ||
                    pay == 'NOT_CAPTURED' &&
                        attempts != null &&
                        attempts.isNotEmpty &&
                        attempts.every((attempt) => ['FAILED', 'CANCELLED']
                            .contains(attempt['status'])));

            return Column(children: [
              if (attempts?.isNotEmpty == true ||
                  (attempts == null && pay != 'NOT_STARTED') ||
                  ['PENDING', 'AUTHORIZED', 'CAPTURED_NEEDS_REVIEW']
                      .contains(pay))
                link('Review payment attempts',
                    PaymentAttemptsPage(widget.orderId),
                    subtitle:
                        attempts == null ? 'Could not check records' : null),
              if (canCancel)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: ActionButton('Cancel unpaid order', widget.onCancel,
                      tonal: true),
                ),
              if (records[0]?.isNotEmpty != false)
                link('Refund status', RefundsPage(widget.orderId),
                    subtitle:
                        records[0] == null ? 'Could not check records' : null),
              if (delivered || records[1]?.isNotEmpty != false)
                link('Return requests', ReturnsPage(widget.orderId),
                    subtitle:
                        records[1] == null ? 'Could not check records' : null),
              if (records[2]?.isNotEmpty != false)
                link('Invoices & credit notes', InvoicesPage(widget.orderId),
                    subtitle:
                        records[2] == null ? 'Could not check records' : null),
            ]);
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
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

class PaymentAttemptsPage extends StatelessWidget {
  const PaymentAttemptsPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return RemotePage<List<Data>>(
      title: 'Payment attempts',
      load: () async {
        final result = await api.call('/api/v2/orders/$id/payments');
        if (result is List || (result is Map && result['items'] is List)) {
          return rows(result);
        }
        throw const CustomerProblem(
            'Payment history could not be read. Try again.');
      },
      retainDuringRefresh: true,
      builder: (list, reload) => ListView(
        padding: const EdgeInsets.all(22),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const Text(
            'A payment-window response is not confirmation. Only provider-verified payments update your order.',
            style: TextStyle(color: muted),
          ),
          if (list.isEmpty)
            const EmptyState(
              'No payment attempts yet',
              'Payment history will appear here after a payment is attempted.',
            ),
          ...list.map(
            (p) => Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StatusPill(field(p, 'status')),
                    const SizedBox(height: 12),
                    Text(
                      '${label(p['paymentMethod'])} · ${money(p['amountPaise'])}',
                    ),
                    if (['CREATED', 'PENDING'].contains(p['status'])) ...[
                      const SizedBox(height: 12),
                      ActionButton('Cancel payment session', () async {
                        if (!await confirm(
                          c,
                          'Close this payment session?',
                          'The provider will be checked before cancellation.',
                        )) {
                          return;
                        }
                        await api.call(
                          '/api/v2/orders/$id/payments/${p['id']}/cancel',
                          method: 'POST',
                          body: {},
                        );
                        reload();
                      }, tonal: true),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _replacementTrackingMessage(Data original, List<Data> shipments) {
  const unknown =
      'Replacement status unavailable. Refresh shipment tracking or contact Support.';
  final originalId = original['id'];
  final replacementId =
      object(original['failureReview'])['replacementShipmentId'];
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
  const cancelledMessage =
      'Replacement cancelled. Contact Support with your case reference for next steps.';
  const preparedMessage =
      'Replacement is being prepared. Check shipment tracking for updates.';
  const onTheWayMessage =
      'Replacement is on its way. Track the linked shipment here.';
  const deliveredMessage =
      'Replacement delivered. Check the recorded delivery details.';
  const reviewMessage =
      'Replacement needs further review. Check the shipment and contact Support.';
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
    return RemotePage<List<Data>>(
      title: 'Shipment tracking',
      load: () async => rows(await api.call('/api/v2/orders/$id/shipments')),
      builder: (list, reload) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const Text(
            'Your supplier manages delivery. Each shipment below has its own progress.',
            style: TextStyle(color: muted),
          ),
          if (list.isEmpty)
            const EmptyState(
              'Preparing your delivery',
              'Shipment details will appear once your supplier creates a shipment.',
            ),
          ...list.map(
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
                            Expanded(child: Text(label(e['toStatus']))),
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
                      Text('Vehicle: ${p['vehicleLabel']}'),
                    if (p['carrierName'] != null)
                      Text('Carrier: ${p['carrierName']}'),
                    if (p['carrierPhoneE164'] != null)
                      SelectableText(field(p, 'carrierPhoneE164')),
                    if (p['trackingReference'] != null)
                      SelectableText(
                        'Tracking reference: ${p['trackingReference']}',
                      ),
                    if (p['replacementForShipmentId'] != null)
                      const Text('Authorized replacement shipment'),
                    if (p['failureReview'] is Map) ...[
                      Text(p['status'] == 'FAILED'
                          ? 'All materials rejected. No delivery recorded.'
                          : 'Replacement partially rejected.'),
                      for (final item in rows(p['items']))
                        Text(
                            'Accepted: ${item['deliveredQty']} · Rejected: ${item['rejectedQty']}'),
                      Text(
                          'Support case: ${field(object(p['failureReview']), 'caseNumber')}'),
                      Text(switch (object(p['failureReview'])['disposition']) {
                        'REPLACE' => _replacementTrackingMessage(p, list),
                        'LEAVE_UNDELIVERED' =>
                          'Reviewed: rejected quantities remain undelivered. Contact Support for separate financial review.',
                        _ =>
                          'Awaiting explicit Support disposition. No refund or replacement has been automatically issued.',
                      }),
                      ActionButton(
                        'Open shipment support case',
                        () async => push(
                          c,
                          ConversationPage(
                              field(object(p['failureReview']), 'caseId')),
                        ),
                        tonal: true,
                      ),
                    ],
                    if (p['status'] == 'OUT_FOR_DELIVERY') ...[
                      const SizedBox(height: 15),
                      ActionButton('Get delivery confirmation code', () async {
                        final path =
                            '/api/v2/orders/$id/shipments/${p['id']}/otp';
                        Data otp;
                        try {
                          otp = object(
                              await api.call(path, method: 'POST', body: {}));
                        } on CustomerProblem catch (error) {
                          if (error.code != 'OTP_ALREADY_ISSUED') rethrow;
                          if (!c.mounted) return;
                          if (!await confirm(
                            c,
                            'Replace lost delivery code?',
                            'The previous code will stop working. You can replace a code one minute after it was issued.',
                          )) {
                            return;
                          }
                          otp = object(await api.call(path,
                              method: 'POST', body: {'replace': true}));
                        }
                        if (!c.mounted) return;
                        await showDialog<void>(
                          context: c,
                          builder: (d) => AlertDialog(
                            title: const Text('Verify actual handover'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'Check the materials and confirm the actual accepted quantities and rejection reasons before sharing this code. All rejected means failed handover, not delivery.',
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
                                    'Expires: ${DateTime.tryParse(field(otp, 'expiresAt'))?.toLocal().toString().split('.').first ?? '5 minutes after issue'}'),
                              ],
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(d),
                                child: const Text('Done'),
                              ),
                            ],
                          ),
                        );
                      }, tonal: true),
                    ],
                  ],
                ),
              ),
            ),
          ),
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
    return RemotePage<List<Data>>(
      title: 'Invoices & credit notes',
      load: () async => rows(await api.call('/api/v2/orders/$id/invoices')),
      builder: (list, reload) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          if (list.isEmpty)
            const EmptyState(
              'No invoices issued yet',
              'Your supplier-issued invoices and credit notes will appear here.',
            ),
          ...list.map(
            (p) => Padding(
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
                    AmountRow('Taxable amount', p['taxablePaise']),
                    AmountRow('Tax', p['taxPaise']),
                    AmountRow('Total', p['totalPaise'], total: true),
                    for (final l in rows(p['lines'] is List
                        ? p['lines']
                        : object(p['lines'])['items'])) ...[
                      const Divider(),
                      Text(
                          '${l['name'] ?? l['description'] ?? ''} · ${l['quantity'] ?? ''} ${l['unitCode'] ?? ''}'),
                      if (l['unitPrice'] != null)
                        Text('Unit price: ₹${l['unitPrice']}'),
                      if (l['discountPaise'] != null)
                        AmountRow('Discount', l['discountPaise']),
                      if (l['taxPaise'] != null)
                        AmountRow('Tax', l['taxPaise']),
                      if (l['lineTotalPaise'] != null)
                        AmountRow('Line total', l['lineTotalPaise']),
                    ],
                    if (object(object(p['lines'])['delivery'])['amountPaise'] !=
                        null)
                      AmountRow(
                          'Delivery charge',
                          object(
                              object(p['lines'])['delivery'])['amountPaise']),
                  ],
                ),
              ),
            ),
          ),
        ],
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
    return RemotePage<List<Data>>(
      title: 'Return requests',
      load: () async => rows(await api.call('/api/v2/orders/$id/returns')),
      builder: (list, reload) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          if (list.isEmpty)
            const EmptyState(
              'No returns requested',
              'Eligible delivered materials can be selected from your order details.',
            ),
          ...list.map(
            (r) => Padding(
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
                    const Text(
                      'Return approval and refund processing are separate. Contact support for payment reconciliation.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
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
      appBar: AppBar(title: const Text('Request a return')),
      body: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const Text(
            'Select the materials and quantities you want reviewed. Eligibility is checked against delivered quantities.',
          ),
          DropdownButtonFormField<String>(
            initialValue: claimKind,
            decoration: const InputDecoration(labelText: 'Reason for return'),
            items: const [
              DropdownMenuItem(
                  value: 'STANDARD', child: Text('Standard return')),
              DropdownMenuItem(
                  value: 'DAMAGED_OR_WRONG',
                  child: Text('Damaged or incorrect materials')),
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
                      policy: object(i['returnPolicySnapshot']), saved: true),
                if (selected.contains(i['id']))
                  TextField(
                    controller: quantities[i['id']],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Return quantity (${i['unitCode']})',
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
            decoration: const InputDecoration(
              label: RequiredLabel('What went wrong? (12+ characters)'),
            ),
          ),
          const SizedBox(height: 20),
          ActionButton(
            'Attach photo or PDF',
            evidence.length >= 8
                ? null
                : () async {
                    final file = await openFile(
                      acceptedTypeGroups: [
                        const XTypeGroup(
                          label: 'Photos and PDFs',
                          extensions: ['jpg', 'jpeg', 'png', 'pdf'],
                          mimeTypes: [
                            'image/jpeg',
                            'image/png',
                            'application/pdf',
                          ],
                        ),
                      ],
                    );
                    if (file == null) return;
                    if (await file.length() > 10 * 1024 * 1024) {
                      throw const CustomerProblem(
                        'Choose a file smaller than 10 MiB.',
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
                      throw const CustomerProblem('Choose a JPEG, PNG or PDF.');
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
                tooltip: 'Remove attachment',
                onPressed: () => setState(() => evidence.remove(e)),
                icon: const Icon(Icons.close),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ActionButton('Submit return request', () async {
            if (selected.isEmpty || reason.text.trim().length < 12) {
              throw const CustomerProblem(
                'Choose materials and explain the issue in at least 12 characters.',
              );
            }
            for (final id in selected) {
              if (scaled(quantities[id]!.text.trim(), 3) <= BigInt.zero) {
                throw const CustomerProblem(
                  'Return quantity must be positive.',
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
          }),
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
      title: 'Review your supplier',
      beforeRefresh: () => supplierOrder = null,
      load: () async {
        final order = await api.order(widget.orderId);
        final delivered = rows(order['suppliers'])
            .where((s) => s['status'] == 'DELIVERED')
            .toList();
        if (delivered.any((s) => !s.containsKey('reviewStatus'))) {
          final reviews = rows(
            await api.call('/api/v2/orders/${widget.orderId}/reviews'),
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
              'Supplier order ${delivered.indexOf(supplier) + 1}',
            );
        return ListView(
          padding: const EdgeInsets.all(22),
          children: [
            Text(
              'Help others build better.',
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            const SizedBox(height: 18),
            for (final supplier in delivered)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(shop(supplier)),
                subtitle: Text(
                  supplier['reviewStatus'] == null
                      ? 'Ready to review'
                      : 'Review submitted · ${field(supplier, 'reviewStatus')}',
                ),
              ),
            if (eligible.isEmpty)
              const EmptyState(
                'No new reviews available',
                'Only delivered supplier orders that have not been reviewed '
                    'can be reviewed.',
              )
            else ...[
              DropdownButtonFormField<String>(
                isExpanded: true,
                decoration: const InputDecoration(
                  label: RequiredLabel('Delivered supplier order'),
                ),
                items: eligible
                    .map(
                      (supplier) => DropdownMenuItem(
                        value: field(supplier, 'id'),
                        child: Text(shop(supplier)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => supplierOrder = v,
              ),
              const SizedBox(height: 20),
              Wrap(
                children: List.generate(
                  5,
                  (i) => IconButton(
                    tooltip: '${i + 1} stars',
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
                decoration: const InputDecoration(
                  labelText: 'Your experience (optional, 8+ characters)',
                ),
              ),
              const SizedBox(height: 20),
              ActionButton('Submit review', () async {
                if (!eligible.any((s) => s['id'] == supplierOrder)) {
                  throw const CustomerProblem(
                    'Choose an unreviewed delivered supplier order.',
                  );
                }
                if (comment.text.trim().isNotEmpty &&
                    comment.text.trim().length < 8) {
                  throw const CustomerProblem(
                    'Use at least 8 characters for your review.',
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
                  notice(c, 'Review submitted for moderation.');
                  Navigator.pop(c);
                }
              }),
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
    final api = CustomerScope.of(c).api;
    return RemotePage<List<Data>>(
      title: 'Refund status',
      load: () async => rows(await api.call('/api/v2/orders/$id/refunds')),
      builder: (list, reload) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const Text(
            'Refunds are shown when recorded by the payment and reconciliation workflow. Return approval does not mean a refund is complete.',
            style: TextStyle(color: muted),
          ),
          if (list.isEmpty)
            const EmptyState(
              'No refunds recorded',
              'Contact support if you need help with a payment or return.',
            ),
          ...list.map(
            (r) => Padding(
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
                      const Text(
                        'Bank credit awaiting confirmation',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    if (r['providerRefundId'] != null)
                      SelectableText('Reference: ${r['providerRefundId']}'),
                    if (r['providerCompletedAt'] != null)
                      Text(
                        'Processed by payment provider: ${field(r, 'providerCompletedAt').split('T').first}',
                        style: const TextStyle(fontSize: 12, color: muted),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
