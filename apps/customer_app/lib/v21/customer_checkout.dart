import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_session.dart' show CustomerNoticeText;
import 'customer_return_terms.dart';
import 'customer_orders.dart';
import 'customer_workspace.dart';

bool _nonNegativePaise(Object? value) =>
    (value is int && value >= 0) ||
    (value is String && RegExp(r'^\d+$').hasMatch(value));

/// Fail-closed quote validation. Place stays disabled until the quote
/// identity, OPEN status, non-negative integer totals, an explicit
/// delivery-confirmation flag, and (when confirmation is required) a
/// non-empty supplier list are all verified. A malformed breakdown must
/// never read as "no delivery confirmation needed".
bool validateQuote(Data? quote, {String? expectedId}) {
  if (quote == null) return false;
  final id = quote['id'];
  if (id is! String || id.trim().isEmpty) return false;
  if (expectedId != null && id != expectedId) return false;
  if (quote['status'] != 'OPEN') return false;
  for (final key in [
    'subtotalPaise',
    'discountPaise',
    'taxPaise',
    'deliveryPaise',
    'totalPaise',
  ]) {
    if (!_nonNegativePaise(quote[key])) return false;
  }
  final breakdown = quote['breakdown'];
  if (breakdown is! Map) return false;
  final required = breakdown['deliveryConfirmationRequired'];
  if (required is! bool) return false;
  final suppliers = breakdown['suppliers'];
  if (suppliers is! List) return false;
  if (required) {
    if (suppliers.isEmpty) return false;
    for (final supplier in suppliers) {
      if (supplier is! Map ||
          supplier['supplierId'] is! String ||
          (supplier['supplierId'] as String).trim().isEmpty) {
        return false;
      }
    }
  }
  final confirmations = quote['deliveryConfirmations'];
  if (confirmations != null && confirmations is! List) return false;
  return true;
}

/// Saved-attempt confirmation ids are usable only as a complete list of
/// non-empty strings whose count matches the suppliers that must
/// confirm (or the count recorded when the attempt was saved). Anything
/// else must be cleared with a notice, never placed with ids dropped.
List<String>? validConfirmationIds(Data attempt, {int? expectedCount}) {
  final raw = attempt['confirmationIds'];
  if (raw is! List) return null;
  final ids = <String>[];
  for (final value in raw) {
    if (value is! String || value.trim().isEmpty) return null;
    ids.add(value);
  }
  if (ids.toSet().length != ids.length) return null;
  final recorded = attempt['confirmationCount'];
  if (recorded != null && (recorded is! int || recorded != ids.length)) {
    return null;
  }
  if (expectedCount != null && ids.length != expectedCount) return null;
  return ids;
}

/// A cart line is buyable only when the backend says available AND no
/// explicit deactivated/archived/no-photo flag contradicts it (legacy
/// lines can carry a stale available=true). Missing flags are not
/// invented: the backend available flag remains the base truth.
bool cartLineAvailable(Data item) {
  if (item['available'] != true) return false;
  final status = field(item, 'listingStatus', field(item, 'status'));
  if (status.isNotEmpty && status != 'APPROVED') return false;
  return item['active'] != false &&
      item['archivedAt'] == null &&
      item['deletedAt'] == null &&
      item['productActive'] != false &&
      item['hasApprovedPhoto'] != false &&
      item['supplierSuspended'] != true;
}

class CartPage extends StatelessWidget {
  const CartPage({super.key, this.embedded = false, this.onBrowse});
  final bool embedded;
  final VoidCallback? onBrowse;

  @override
  Widget build(BuildContext context) {
    final session = CustomerScope.of(context);
    final body = SignedIn(
      child: RemotePage<Data>(
        // Availability/prices in the cart are address-scoped: reload from
        // scratch on address change instead of showing the old address's
        // cart state.
        key: ValueKey(session.addressScope),
        title: embedded ? null : SplyzoLanguageScope.of(context).cart,
        load: session.api.cart,
        builder: (cart, reload) => _CartContents(
          cart: cart,
          reload: reload,
          embedded: embedded,
          onBrowse: onBrowse,
        ),
      ),
    );
    return embedded ? body : Scaffold(body: SafeArea(child: body));
  }
}

class _CartContents extends StatefulWidget {
  const _CartContents({
    required this.cart,
    required this.reload,
    required this.embedded,
    required this.onBrowse,
  });
  final Data cart;
  final VoidCallback reload;
  final bool embedded;
  final VoidCallback? onBrowse;

  @override
  State<_CartContents> createState() => _CartContentsState();
}

class _CartContentsState extends State<_CartContents> {
  Data? updated;
  String? pending;
  String? error;

  Data get cart => updated ?? widget.cart;

  @override
  void didUpdateWidget(covariant _CartContents oldWidget) {
    super.didUpdateWidget(oldWidget);
    try {
      if (cartVersion(widget.cart) >= cartVersion(cart)) updated = null;
    } on CustomerProblem {
      // Corrupt incoming cart: keep the last readable one; the build
      // error state handles a corrupt current cart.
    }
  }

  Future<void> change(Data item, {String? quantity}) async {
    if (pending != null) return;
    final id = field(item, 'listingId');
    final session = CustomerScope.of(context);
    final api = session.api;
    final addressEpoch = session.addressEpoch;
    final int version;
    try {
      version = cartVersion(cart);
    } on CustomerProblem catch (problem) {
      setState(() => error = problem.message);
      return;
    }
    setState(() {
      pending = id;
      error = null;
    });
    try {
      final result = quantity == null
          ? await api.removeLine(id, version)
          : await api.setLine(id, quantity, version,
              addressId: session.address?['id']?.toString() ?? '');
      if (mounted && session.addressEpoch == addressEpoch) {
        if (quantity == null) session.selectedDeals.remove(id);
        setState(() => updated = result);
        await session.persistShopping();
      }
    } on CustomerProblem catch (problem) {
      if (!mounted) return;
      setState(() => error = problem.message);
      if (problem.code == 'CART_VERSION_CONFLICT') widget.reload();
    } catch (_) {
      if (mounted) {
        setState(() => error = context.splyzo.couldnTUpdateYourCartTryAgain);
      }
    } finally {
      if (mounted) setState(() => pending = null);
    }
  }

  Future<void> edit(Data item) async {
    final quantity = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => QuantitySheet(item),
    );
    if (!mounted || quantity == null) return;
    try {
      if (scaled(quantity, 3) != scaled(field(item, 'quantity'), 3)) {
        await change(item, quantity: quantity);
      }
    } on FormatException {
      if (mounted) {
        setState(
            () => error = context.splyzo.cartQuantityCouldNotBeReadRefresh);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = CustomerScope.of(context);
    final List<Data> items;
    try {
      items = cartItems(cart);
    } on CustomerProblem catch (problem) {
      // Corrupt cart is an error state, never an empty cart.
      return ListView(
        padding: const EdgeInsets.all(22),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          EmptyState(
            context.splyzo.cartCouldNotBeRead,
            problem.localizedMessage(context.splyzo),
            icon: Icons.cloud_off_outlined,
            action: ActionButton(SplyzoLanguageScope.of(context).retry,
                () async => widget.reload()),
          ),
        ],
      );
    }
    final groups = <String, List<Data>>{};
    for (final item in items) {
      (groups[field(item, 'supplierId')] ??= []).add(item);
    }
    BigInt? subtotal;
    String? priceError;
    try {
      // Unavailable lines cannot be checked out, so they must not
      // inflate the materials subtotal the customer reads as payable.
      subtotal = items.where(cartLineAvailable).fold<BigInt>(
            BigInt.zero,
            (sum, item) => sum + estimatedLinePaise(item),
          );
    } on CustomerProblem catch (problem) {
      priceError = problem.localizedMessage(context.splyzo);
    }
    final addressId = session.address?['id'];
    final addressReady = addressId is String && addressId.trim().isNotEmpty;
    final canCheckout = pending == null &&
        session.pendingCheckout == null &&
        priceError == null &&
        items.isNotEmpty &&
        addressReady &&
        items.every((item) =>
            cartLineAvailable(item) &&
            item['listingId'] is String &&
            (item['listingId'] as String).trim().isNotEmpty &&
            item['supplierId'] is String &&
            (item['supplierId'] as String).trim().isNotEmpty);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (widget.embedded)
                Text(
                  SplyzoLanguageScope.of(context).cart2,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
              if (items.isNotEmpty) ...[
                Text(
                  SplyzoLanguageScope.of(context)
                      .cartItemsSuppliersLine(items.length, groups.length),
                  style: const TextStyle(color: muted),
                ),
                const SizedBox(height: 16),
                Panel(
                  color: SplyzoColors.mintSoft,
                  padding: 14,
                  child: Row(
                    children: [
                      const Icon(Icons.local_shipping_outlined, color: green),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          !addressReady
                              ? SplyzoLanguageScope.of(context)
                                  .chooseDeliveryAddressCheckout
                              : SplyzoLanguageScope.of(context).deliverLine(
                                  field(session.address!, 'label')),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (session.shoppingNotice != null)
                Text(session.shoppingNotice!.localized(context.splyzo)),
              if (session.pendingCheckout != null)
                ActionButton(SplyzoLanguageScope.of(context).checkPreviousOrder,
                    () async {
                  final attempt = session.pendingCheckout!;
                  final saved = await session.api
                      .checkoutQuote(field(attempt, 'quoteId'));
                  if (!context.mounted) return;
                  String orderId = field(saved, 'placedOrderId');
                  if (orderId.isEmpty) {
                    final breakdown = object(saved['breakdown']);
                    final expected =
                        breakdown['deliveryConfirmationRequired'] == true
                            ? rows(breakdown['suppliers']).length
                            : 0;
                    final ids = validateQuote(saved,
                            expectedId: field(attempt, 'quoteId'))
                        ? validConfirmationIds(attempt, expectedCount: expected)
                        : null;
                    if (ids == null || field(attempt, 'key').trim().isEmpty) {
                      await session.clearPendingCheckout();
                      if (context.mounted) {
                        notice(context,
                            context.splyzo.savedCheckoutCouldNotBeVerifiedAnd);
                      }
                      return;
                    }
                    if (!await confirm(
                        context,
                        context.splyzo.recoverPreviousCheckout,
                        context.splyzo
                            .recoverCheckoutBody(money(saved['totalPaise'])))) {
                      return;
                    }
                    if (!context.mounted) return;
                    try {
                      final order = await session.api.place(
                          field(attempt, 'quoteId'), field(attempt, 'key'),
                          deliveryConfirmationIds: ids);
                      orderId = field(order, 'id');
                    } on CustomerProblem catch (problem) {
                      final checked = await session.api
                          .checkoutQuote(field(attempt, 'quoteId'));
                      orderId = field(checked, 'placedOrderId');
                      if (orderId.isEmpty &&
                          [
                            'CHECKOUT_QUOTE_EXPIRED',
                            'CHECKOUT_CHANGED',
                            'DELIVERY_CONFIRMATION_REQUIRED',
                            'DEAL_UNAVAILABLE',
                            'DEAL_CUSTOMER_LIMIT',
                            'DEAL_GLOBAL_LIMIT'
                          ].contains(problem.code)) {
                        await session.clearPendingCheckout();
                        if (context.mounted) {
                          notice(context,
                              context.splyzo.noOrderWasPlacedReviewNewPrice);
                        }
                        return;
                      }
                      if (orderId.isEmpty) rethrow;
                    }
                  }
                  if (orderId.isEmpty) {
                    throw const CustomerProblem.of(
                        CustomerProblemKind.orderNotConfirmedCheckAgain);
                  }
                  await session.clearPendingCheckout(placed: true);
                  if (context.mounted) push(context, OrderPage(orderId));
                }),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              if (items.isEmpty)
                EmptyState(
                  SplyzoLanguageScope.of(context).cartEmpty,
                  SplyzoLanguageScope.of(context).browseMaterialsGetStarted,
                  icon: Icons.shopping_bag_outlined,
                  action: OutlinedButton(
                    onPressed: widget.onBrowse ??
                        () => Navigator.of(context).maybePop(),
                    child:
                        Text(SplyzoLanguageScope.of(context).browseMaterials),
                  ),
                ),
              for (final group in groups.values)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Panel(
                    padding: 14,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.storefront_outlined,
                              color: green,
                              size: 19,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                field(
                                    group.first,
                                    'supplierName',
                                    SplyzoLanguageScope.of(context)
                                        .supplierLabel),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        for (final item in group) ...[
                          const Divider(height: 22, color: line),
                          _CartItem(
                            item: item,
                            enabled: pending == null,
                            saving: pending == field(item, 'listingId'),
                            onQuantity: (quantity) =>
                                change(item, quantity: quantity),
                            onEdit: () => edit(item),
                            onRemove: () => change(item),
                          ),
                          if (session.selectedDeals
                              .containsKey(field(item, 'listingId')))
                            Text(SplyzoLanguageScope.of(context)
                                .dealSelectedFinalDiscountCheckedCheckout),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (items.isNotEmpty)
          Material(
            color: Colors.white,
            elevation: 3,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (priceError case final message?)
                    Text(message,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error))
                  else
                    AmountRow(SplyzoLanguageScope.of(context).materialsSubtotal,
                        subtotal,
                        total: true),
                  if (!addressReady)
                    TextButton(
                      onPressed: () => push(context, const AddressesPage()),
                      child: Text(SplyzoLanguageScope.of(context)
                          .chooseDeliveryAddress2),
                    ),
                  Text(
                    SplyzoLanguageScope.of(context)
                        .deliveryTaxesActiveDealDiscountsConfirmed,
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                  const SizedBox(height: 10),
                  ActionButton(
                    SplyzoLanguageScope.of(context).reviewCheckout,
                    canCheckout
                        ? () async {
                            final int version;
                            try {
                              version = cartVersion(cart);
                            } on CustomerProblem catch (problem) {
                              notice(context,
                                  problem.localizedMessage(context.splyzo));
                              return;
                            }
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => CheckoutPage(
                                  cartVersion: version,
                                  deals: [
                                    for (final item in items)
                                      if (session.selectedDeals.containsKey(
                                          field(item, 'listingId')))
                                        session.selectedDeals[
                                            field(item, 'listingId')]!
                                  ],
                                ),
                              ),
                            );
                            if (mounted) widget.reload();
                          }
                        : null,
                    icon: Icons.arrow_forward_rounded,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CartItem extends StatelessWidget {
  const _CartItem({
    required this.item,
    required this.enabled,
    required this.saving,
    required this.onQuantity,
    required this.onEdit,
    required this.onRemove,
  });
  final Data item;
  final bool enabled, saving;
  final ValueChanged<String> onQuantity;
  final VoidCallback onEdit, onRemove;

  @override
  Widget build(BuildContext context) {
    final quantity = field(item, 'quantity');
    final unit = field(item, 'unitCode').toLowerCase();
    final available = cartLineAvailable(item);
    String? next(int direction) {
      final minimum = item['minOrderQty'];
      final step = item['stepQty'];
      if (minimum == null || step == null) return null;
      try {
        final value = quantityStep(
          quantity,
          '$minimum',
          '$step',
          item['maxOrderQty']?.toString(),
          direction,
        );
        return scaled(value, 3) == scaled(quantity, 3) ? null : value;
      } on FormatException {
        return null;
      }
    }

    final less = next(-1), more = next(1);
    // Gallery-only: a revoked/no-photo line never shows its legacy
    // imageUrl, even though the line itself stays visible to remove.
    final uri = item['hasApprovedPhoto'] == false
        ? null
        : CustomerScope.of(context).api.imageUri(item['imageUrl']?.toString());
    const fallback = Icon(Icons.inventory_2_outlined, color: muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 64,
              height: 64,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: paper,
                borderRadius: BorderRadius.circular(12),
              ),
              child: uri == null
                  ? fallback
                  : Image.network(
                      uri.toString(),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => fallback,
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    field(item, 'displayName'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${price(item['unitPrice'], SplyzoLanguageScope.of(context))} / $unit',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                  if (!available)
                    Text(
                      SplyzoLanguageScope.of(context).currentlyUnavailable,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: SplyzoLanguageScope.of(context).removeItem,
              onPressed: enabled ? onRemove : null,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: paper,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: SplyzoLanguageScope.of(context).decreaseQuantity2,
                    onPressed: enabled && available && less != null
                        ? () => onQuantity(less)
                        : null,
                    icon: const Icon(Icons.remove_rounded, size: 18),
                  ),
                  Flexible(
                    child: TextButton(
                      onPressed: enabled && available ? onEdit : null,
                      child: Text(
                        '$quantity $unit',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: SplyzoLanguageScope.of(context).increaseQuantity2,
                    onPressed: enabled && available && more != null
                        ? () => onQuantity(more)
                        : null,
                    icon: const Icon(Icons.add_rounded, size: 18),
                  ),
                ],
              ),
            ),
            if (saving)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Builder(builder: (context) {
                try {
                  return Text(
                    money(estimatedLinePaise(item)),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  );
                } on CustomerProblem {
                  return Text(SplyzoLanguageScope.of(context).priceUnavailable,
                      style: const TextStyle(fontWeight: FontWeight.w800));
                }
              }),
          ],
        ),
      ],
    );
  }
}

class QuantitySheet extends StatefulWidget {
  const QuantitySheet(this.item, {super.key});
  final Data item;

  @override
  State<QuantitySheet> createState() => _QuantitySheetState();
}

class _QuantitySheetState extends State<QuantitySheet> {
  final form = GlobalKey<FormState>();
  late final controller = TextEditingController(
    text: field(widget.item, 'quantity'),
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final minimum = item['minOrderQty']?.toString();
    final step = item['stepQty']?.toString();
    final maximum = item['maxOrderQty']?.toString();
    final unit = field(item, 'unitCode').toLowerCase();
    void submit() {
      if (!form.currentState!.validate()) return;
      Navigator.pop(context, decimal(scaled(controller.text.trim(), 3), 3));
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          22,
          0,
          22,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                SplyzoLanguageScope.of(context).updateQuantity,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                field(item, 'displayName'),
                style: const TextStyle(color: muted),
              ),
              // Minimum/step/maximum up front, not only as an error
              // after typing a smaller quantity.
              if (minimum != null && minimum != '0') ...[
                const SizedBox(height: 6),
                Text(
                  step != null && step != '0'
                      ? SplyzoLanguageScope.of(context)
                          .minimumIncrementsLine(minimum, unit, step)
                      : SplyzoLanguageScope.of(context)
                          .minimumOrderLine2(minimum, unit),
                  style: const TextStyle(color: muted),
                ),
              ],
              if (maximum != null) ...[
                const SizedBox(height: 2),
                Text(
                  SplyzoLanguageScope.of(context)
                      .maximumOrderLine(maximum, unit),
                  style: const TextStyle(color: muted),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  label:
                      RequiredLabel(SplyzoLanguageScope.of(context).quantity),
                  suffixText: unit,
                  errorMaxLines: 3,
                ),
                onFieldSubmitted: (_) => submit(),
                validator: (value) {
                  try {
                    final amount = scaled(value?.trim() ?? '', 3);
                    if (amount <= BigInt.zero) {
                      return SplyzoLanguageScope.of(context)
                          .enterQuantityGreaterThanZero;
                    }
                    if (minimum != null && amount < scaled(minimum, 3)) {
                      return SplyzoLanguageScope.of(context)
                          .minimumOrderLine2(minimum, unit);
                    }
                    if (maximum != null && amount > scaled(maximum, 3)) {
                      return SplyzoLanguageScope.of(context)
                          .maximumOrderLine(maximum, unit);
                    }
                    if (minimum != null &&
                        step != null &&
                        (amount - scaled(minimum, 3)) % scaled(step, 3) !=
                            BigInt.zero) {
                      return SplyzoLanguageScope.of(context)
                          .startAddTimeLine(minimum, step, unit);
                    }
                    return null;
                  } on FormatException catch (problem) {
                    return problem.message;
                  }
                },
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: submit,
                child: Text(SplyzoLanguageScope.of(context).saveQuantity),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> ask(
  BuildContext context,
  String title,
  String hint, {
  String initial = '',
  bool numeric = false,
  int min = 1,
}) async {
  return showDialog<String>(
    context: context,
    builder: (c) => _AskDialog(
      title: title,
      hint: hint,
      initial: initial,
      numeric: numeric,
      min: min,
    ),
  );
}

class _AskDialog extends StatefulWidget {
  const _AskDialog({
    required this.title,
    required this.hint,
    required this.initial,
    required this.numeric,
    required this.min,
  });
  final String title;
  final String hint;
  final String initial;
  final bool numeric;
  final int min;
  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  late final TextEditingController control =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: control,
          autofocus: true,
          maxLines: widget.numeric ? 1 : 3,
          keyboardType: widget.numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(label: RequiredLabel(widget.hint)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(context.splyzo.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (control.text.trim().length < widget.min) {
                notice(c, c.splyzo.enterAtLeastChars(widget.min));
                return;
              }
              Navigator.pop(c, control.text.trim());
            },
            child: Text(c.splyzo.continueLabel),
          ),
        ],
      );
}

class CheckoutPage extends StatefulWidget {
  const CheckoutPage({
    super.key,
    required this.cartVersion,
    this.rfqId,
    this.acceptedQuoteId,
    this.deals = const [],
    this.initialQuote,
    this.initialAddressId,
    this.embedded = false,
  });
  final int cartVersion;
  final String? rfqId, acceptedQuoteId;

  /// Existing open quote to continue (e.g. delivery-confirmed notice).
  final Data? initialQuote;
  final String? initialAddressId;
  final bool embedded;
  final List<Data> deals;
  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  Data? quote;
  String? addressId, siteId, siteName;
  @override
  void initState() {
    super.initState();
    quote = widget.initialQuote;
    addressId = widget.initialAddressId;
  }

  String previewKey = requestKey(), placeKey = requestKey();
  final promo = TextEditingController();
  bool applyDeals = true, deliveryAccepted = false, placing = false;
  String? deliveryNotice;
  bool freightRequired = false;
  List<Data> get eligibleDeals =>
      widget.deals.where((d) => d['addressId'] == addressId).toList();
  bool get dealsValid => eligibleDeals.every((d) =>
      d['dailyDealId'] is String &&
      (d['dailyDealId'] as String).trim().isNotEmpty);
  bool get quoteValid => validateQuote(quote);
  List<Data> get deliverySuppliers =>
      rows(object(quote?['breakdown'])['suppliers']);
  bool get requiresDelivery =>
      object(quote?['breakdown'])['deliveryConfirmationRequired'] == true;
  List<Data> get currentConfirmations =>
      rows(quote?['deliveryConfirmations']).where((c) {
        final from = DateTime.tryParse(field(c, 'deliveryFrom'));
        final until = DateTime.tryParse(field(c, 'deliveryUntil'));
        return field(c, 'id').isNotEmpty &&
            c['revokedAt'] == null &&
            from != null &&
            from.isAfter(DateTime.now()) &&
            until != null &&
            until.isAfter(from);
      }).toList();
  bool get deliveryReady =>
      deliverySuppliers.isNotEmpty &&
      currentConfirmations.length == deliverySuppliers.length &&
      deliverySuppliers.every((s) =>
          currentConfirmations
              .where((c) => c['supplierId'] == s['supplierId'])
              .length ==
          1);

  bool get deliveryRestartRequired => rows(quote?['deliveryConfirmations']).any(
        (c) =>
            c['revokedAt'] != null ||
            (DateTime.tryParse(field(c, 'deliveryFrom'))?.isAfter(
                  DateTime.now(),
                ) ==
                false),
      );

  void invalidateQuote() {
    quote = null;
    freightRequired = false;
    deliveryNotice = null;
    deliveryAccepted = false;
    previewKey = requestKey();
    placeKey = requestKey();
  }

  String deliveryDate(BuildContext context, Object? raw) {
    final date = DateTime.tryParse('$raw');
    if (date == null) return SplyzoLanguageScope.of(context).notConfirmed;
    final ist = date.toUtc().add(const Duration(hours: 5, minutes: 30));
    final labels = MaterialLocalizations.of(context);
    return '${labels.formatMediumDate(ist)}, ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(ist))} IST';
  }

  @override
  void dispose() {
    promo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    return RemotePage<List<Data>>(
      title: widget.embedded ? null : SplyzoLanguageScope.of(context).checkout,
      load: s.api.addresses,
      builder: (addresses, reload) => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          Text(
            SplyzoLanguageScope.of(context).reviewOrder,
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 10),
          Text(
            SplyzoLanguageScope.of(context).confirmDeliverySiteReviewOrder,
            style: const TextStyle(color: muted),
          ),
          Section(SplyzoLanguageScope.of(context).deliveryAddress),
          if (addresses.isEmpty)
            EmptyState(
              SplyzoLanguageScope.of(context).addDeliveryAddress,
              SplyzoLanguageScope.of(context).chooseActiveDeliveryCitySaveSite,
            ),
          RadioGroup<String>(
            groupValue: addressId,
            onChanged: (value) {
              if (placing) return;
              setState(() {
                addressId = value;
                siteId = null;
                siteName = null;
                invalidateQuote();
              });
            },
            child: Column(
              children: addresses
                  .map(
                    (a) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Panel(
                        padding: 4,
                        child: RadioListTile<String>(
                          value: field(a, 'id'),
                          title: Text(
                            field(a, 'label'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${a['recipientName']}\n${a['line1']}, ${a['locality']}\n${a['cityName']} ${a['postalCode']}',
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                          isThreeLine: true,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          ActionButton(
            SplyzoLanguageScope.of(context).addAddress,
            () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AddressEditor()),
              );
              reload();
            },
            icon: Icons.add,
            tonal: true,
          ),
          if (addressId != null && widget.rfqId == null) ...[
            const SizedBox(height: 12),
            if (siteId != null)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(SplyzoLanguageScope.of(context).linkedConstructionSite,
                        style: const TextStyle(color: muted, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                        siteName ??
                            SplyzoLanguageScope.of(context).selectedSite,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextButton(
                        onPressed: placing
                            ? null
                            : () => setState(() {
                                  siteId = null;
                                  siteName = null;
                                  invalidateQuote();
                                }),
                        child: Text(
                            SplyzoLanguageScope.of(context).removeSiteLink)),
                  ],
                ),
              ),
            ActionButton(
              siteId == null
                  ? SplyzoLanguageScope.of(context).linkConstructionSiteOptional
                  : SplyzoLanguageScope.of(context).changeLinkedSite,
              () async {
                if (placing) return;
                final chosenAddress = addressId!;
                final epoch = s.epoch;
                final sites = <Data>[];
                final seen = <String>{};
                String? cursor;
                var complete = false;
                for (var pageNo = 0; pageNo < 20; pageNo++) {
                  final result =
                      page(await s.api.call('/api/v2/me/sites', query: {
                    'addressId': chosenAddress,
                    if (cursor != null) 'cursor': cursor,
                  }));
                  if (!context.mounted ||
                      addressId != chosenAddress ||
                      epoch != s.epoch) {
                    return;
                  }
                  sites.addAll(result.items);
                  if (!result.truncated) {
                    complete = true;
                    break;
                  }
                  cursor = result.nextCursor;
                  if (cursor == null || !seen.add(cursor)) break;
                }
                if (!complete) {
                  throw const CustomerProblem.of(
                      CustomerProblemKind.couldNotLoadAllSitesTryAgain);
                }
                final eligibleSites = sites
                    .where((a) =>
                        a['active'] == true &&
                        a['addressId'] == chosenAddress &&
                        a['addressAvailable'] == true &&
                        a['id'] is String &&
                        (a['id'] as String).trim().isNotEmpty)
                    .toList();
                final selected = await showDialog<Data>(
                  context: context,
                  builder: (c) => SimpleDialog(
                    title: Text(
                        SplyzoLanguageScope.of(context).chooseConstructionSite),
                    children: [
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(c, <String, dynamic>{}),
                        child: Text(SplyzoLanguageScope.of(context).linkedSite),
                      ),
                      ...eligibleSites.map(
                        (a) => SimpleDialogOption(
                          onPressed: () => Navigator.pop(c, a),
                          child: Text(field(a, 'name')),
                        ),
                      ),
                      if (eligibleSites.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(SplyzoLanguageScope.of(context)
                              .createSitesProfile),
                        ),
                    ],
                  ),
                );
                if (selected != null) {
                  if (placing ||
                      !mounted ||
                      addressId != chosenAddress ||
                      epoch != s.epoch) {
                    return;
                  }
                  setState(() {
                    siteId = selected['id']?.toString();
                    siteName = siteId == null ? null : field(selected, 'name');
                    invalidateQuote();
                  });
                }
              },
              tonal: true,
            ),
          ],
          if (widget.rfqId == null) ...[
            if (widget.deals.isNotEmpty) ...[
              Section(SplyzoLanguageScope.of(context).dailyDeals),
              if (eligibleDeals.isEmpty)
                Text(SplyzoLanguageScope.of(context)
                    .selectedDealsApplyOriginalDeliveryAddress)
              else if (!dealsValid)
                Text(SplyzoLanguageScope.of(context)
                    .selectedDealCouldVerifiedTurnDeals)
              else
                SwitchListTile(
                  title: Text(
                      SplyzoLanguageScope.of(context).applySelectedDailyDeals),
                  subtitle: Text(SplyzoLanguageScope.of(context)
                      .finalPriceQuantityLimitsVerifiedCheckout),
                  value: applyDeals,
                  onChanged: placing
                      ? null
                      : (value) => setState(() {
                            applyDeals = value;
                            if (value) promo.clear();
                            invalidateQuote();
                          }),
                ),
            ],
            Section(SplyzoLanguageScope.of(context).promotion),
            TextField(
              controller: promo,
              enabled: !placing && (!applyDeals || eligibleDeals.isEmpty),
              onChanged: (_) => setState(invalidateQuote),
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText:
                    SplyzoLanguageScope.of(context).promotionCodeOptional,
                prefixIcon: const Icon(Icons.local_offer_outlined),
              ),
            ),
            const SizedBox(height: 20),
            if (quote == null)
              ActionButton(
                SplyzoLanguageScope.of(context).checkPrice,
                addressId == null ||
                        addressId!.trim().isEmpty ||
                        placing ||
                        (applyDeals && !dealsValid)
                    ? null
                    : () async {
                        final requestedKey = previewKey;
                        final Data result;
                        try {
                          result = await s.api.preview(
                            addressId!,
                            widget.cartVersion,
                            requestedKey,
                            site: siteId,
                            promotion: applyDeals && eligibleDeals.isNotEmpty
                                ? null
                                : promo.text.trim(),
                            dailyDealIds: applyDeals
                                ? eligibleDeals
                                    .map((d) => field(d, 'dailyDealId'))
                                    .toList()
                                : [],
                          );
                        } on CustomerProblem catch (problem) {
                          if (!context.mounted || requestedKey != previewKey) {
                            return;
                          }
                          if (problem.code == 'DELIVERY_UNAVAILABLE') {
                            setState(() {
                              freightRequired = true;
                              quote = null;
                            });
                            return;
                          }
                          if (problem.code ==
                              'COMMISSION_POLICY_NOT_CONFIGURED') {
                            setState(() => quote = null);
                            throw const CustomerProblem.of(CustomerProblemKind
                                .checkoutIsTemporarilyUnavailableYourCartIs);
                          }
                          rethrow;
                        }
                        if (mounted && requestedKey == previewKey) {
                          setState(() {
                            if (quote?['id'] != result['id']) {
                              placeKey = requestKey();
                            }
                            quote = result;
                            freightRequired = false;
                            deliveryAccepted = false;
                          });
                        }
                      },
              ),
            if (freightRequired && quote == null) ...[
              const SizedBox(height: 16),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.local_shipping_outlined,
                        color: accent, size: 26),
                    const SizedBox(height: 10),
                    Text(
                        SplyzoLanguageScope.of(context)
                            .deliveryPriceNeedsConfirmation,
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(SplyzoLanguageScope.of(context)
                        .supplierCannotProvideAutomaticDeliveryPrice),
                    const SizedBox(height: 16),
                    ActionButton(
                        SplyzoLanguageScope.of(context).requestFreightQuote,
                        () async {
                      await Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const NewRfqPage(),
                      ));
                    }, tonal: true),
                    const SizedBox(height: 8),
                    Text(
                        SplyzoLanguageScope.of(context)
                            .addRequiredMaterialsSelectDeliverySite,
                        style: const TextStyle(color: muted, fontSize: 12)),
                  ],
                ),
              ),
            ],
            if (quote != null) ...[
              Section(SplyzoLanguageScope.of(context).orderSummary),
              if (!quoteValid)
                Panel(
                  child: Text(
                    SplyzoLanguageScope.of(context)
                        .priceQuoteCouldVerifiedCheckNew,
                    key: const Key('quote-invalid'),
                  ),
                ),
              Panel(child: totals(context, quote!)),
              for (final item in rows(object(quote!['breakdown'])['items']))
                Panel(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(field(item, 'productName')),
                      ReturnTerms(
                          policy: object(object(item['returnTerms'])['policy']))
                    ])),
              const SizedBox(height: 10),
              if (DateTime.tryParse(field(quote!, 'expiresAt')) != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: CustomerCountdown(
                    key: ValueKey(
                        '${field(quote!, 'id')}|${field(quote!, 'expiresAt')}'),
                    deadline: DateTime.parse(field(quote!, 'expiresAt')),
                    label: SplyzoLanguageScope.of(context).quoteTimeLeft,
                    onExpired: () {
                      if (mounted) setState(invalidateQuote);
                    },
                  ),
                ),
              const SizedBox(height: 20),
              if (requiresDelivery) ...[
                Section(context.splyzo.confirmDelivery),
                Text(SplyzoLanguageScope.of(context)
                    .supplierMustConfirmDeliveryWindowPlace),
                if (deliveryRestartRequired)
                  Panel(
                    child: Text(
                      SplyzoLanguageScope.of(context)
                          .deliveryWindowWasWithdrawnExpiredCheck,
                    ),
                  ),
                if (deliveryNotice != null) Panel(child: Text(deliveryNotice!)),
                for (final supplier in deliverySuppliers)
                  Builder(builder: (context) {
                    final matches = currentConfirmations
                        .where((c) => c['supplierId'] == supplier['supplierId'])
                        .toList();
                    final confirmation =
                        matches.length == 1 ? matches.single : null;
                    final materials = rows(object(quote!['breakdown'])['items'])
                        .where((i) => i['supplierId'] == supplier['supplierId'])
                        .map((i) => field(i, 'productName'))
                        .where((name) => name.isNotEmpty)
                        .join(', ');
                    return Panel(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(
                              materials.isEmpty
                                  ? SplyzoLanguageScope.of(context)
                                      .supplierDelivery
                                  : materials,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          if (confirmation == null)
                            Text(
                              rows(quote!['deliveryConfirmations']).any(
                                (c) =>
                                    c['supplierId'] == supplier['supplierId'] &&
                                    c['revokedAt'] != null,
                              )
                                  ? SplyzoLanguageScope.of(context)
                                      .deliveryWindowWithdrawnSupplier
                                  : rows(quote!['deliveryConfirmations']).any(
                                      (c) =>
                                          c['supplierId'] ==
                                          supplier['supplierId'],
                                    )
                                      ? SplyzoLanguageScope.of(context)
                                          .deliveryWindowLongerValid
                                      : SplyzoLanguageScope.of(context)
                                          .waitingSupplierConfirmation,
                            )
                          else
                            Text(
                                '${SplyzoLanguageScope.of(context).deliveryTime}: ${splyzoHumanDeliveryWindow(DateTime.tryParse(field(confirmation, 'deliveryFrom')), DateTime.tryParse(field(confirmation, 'deliveryUntil')), SplyzoLanguageScope.of(context)) ?? '${deliveryDate(context, confirmation['deliveryFrom'])} – ${deliveryDate(context, confirmation['deliveryUntil'])}'}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                        ]));
                  }),
                ActionButton(
                    SplyzoLanguageScope.of(context).checkDeliveryWindows,
                    placing
                        ? null
                        : () async {
                            final id = field(quote!, 'id');
                            final key = previewKey;
                            final fresh = await s.api.checkoutQuote(id);
                            if (!mounted ||
                                placing ||
                                key != previewKey ||
                                field(quote ?? {}, 'id') != id) {
                              return;
                            }
                            if (!context.mounted) return;
                            if (field(fresh, 'id') == id &&
                                field(fresh, 'placedOrderId').isNotEmpty) {
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      OrderPage(field(fresh, 'placedOrderId')),
                                ),
                              );
                              return;
                            }
                            if (!validateQuote(fresh, expectedId: id)) {
                              setState(() {
                                quote = fresh;
                                deliveryAccepted = false;
                              });
                              throw const CustomerProblem.of(CustomerProblemKind
                                  .checkoutCouldNotBeVerifiedCheckLatest);
                            }
                            setState(() {
                              quote = fresh;
                              deliveryAccepted = false;
                              deliveryNotice = null;
                            });
                          },
                    tonal: deliveryReady || deliveryRestartRequired),
                CheckboxListTile(
                  title: Text(SplyzoLanguageScope.of(context).deliveryTime),
                  value: deliveryAccepted && deliveryReady,
                  onChanged: deliveryReady && !placing
                      ? (value) =>
                          setState(() => deliveryAccepted = value == true)
                      : null,
                ),
              ],
              const SizedBox(height: 16),
              if (deliveryRestartRequired)
                ActionButton(
                    SplyzoLanguageScope.of(context).checkNewPrice,
                    placing
                        ? null
                        : () async {
                            setState(invalidateQuote);
                          })
              else
                TextButton(
                  onPressed: placing ? null : () => setState(invalidateQuote),
                  child: Text(SplyzoLanguageScope.of(context).checkNewPrice),
                ),
              const SizedBox(height: 16),
              ActionButton(
                '${SplyzoLanguageScope.of(context).placeOrder} · ${money(quote!['totalPaise'])}',
                placing ||
                        !quoteValid ||
                        deliveryRestartRequired ||
                        (requiresDelivery &&
                            (!deliveryReady || !deliveryAccepted))
                    ? null
                    : () async {
                        final activeQuote = quote!;
                        if (!validateQuote(activeQuote)) {
                          throw const CustomerProblem.of(CustomerProblemKind
                              .thisPriceQuoteCouldNotBeVerified);
                        }
                        final expiry =
                            DateTime.tryParse(field(activeQuote, 'expiresAt'));
                        if (expiry == null || !expiry.isAfter(DateTime.now())) {
                          setState(invalidateQuote);
                          throw const CustomerProblem.of(CustomerProblemKind
                              .yourPriceQuoteExpiredCheckLatestPrice);
                        }
                        final ids = requiresDelivery
                            ? currentConfirmations
                                .map((c) => field(c, 'id'))
                                .toList()
                            : <String>[];
                        if (requiresDelivery &&
                            (!deliveryReady || !deliveryAccepted)) {
                          throw const CustomerProblem.of(CustomerProblemKind
                              .checkAndAcceptCurrentDeliveryWindows);
                        }
                        setState(() => placing = true);
                        try {
                          await s.savePendingCheckout({
                            'quoteId': field(activeQuote, 'id'),
                            'key': placeKey,
                            'confirmationIds': ids,
                            'confirmationCount': ids.length,
                          });
                          if (!context.mounted) return;
                          final order = await s.api.place(
                              field(activeQuote, 'id'), placeKey,
                              deliveryConfirmationIds: ids);
                          if (context.mounted) {
                            await s.clearPendingCheckout(placed: true);
                            if (!context.mounted) return;
                            Navigator.of(context)
                                .pushReplacement(MaterialPageRoute(
                              builder: (_) => OrderPage(field(order, 'id')),
                            ));
                          }
                        } on CustomerProblem catch (problem) {
                          Data? recovered;
                          if (mounted) {
                            // The server may already have placed the order.
                            // Never infer failure from a lost response.
                            try {
                              recovered = await s.api.checkoutQuote(
                                field(activeQuote, 'id'),
                              );
                            } catch (_) {
                              // Keep the original request identity for retry.
                            }
                            if (!context.mounted) return;
                            final existingId =
                                field(recovered ?? {}, 'placedOrderId');
                            if (existingId.isNotEmpty) {
                              await s.clearPendingCheckout(placed: true);
                              if (!context.mounted) return;
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute(
                                  builder: (_) => OrderPage(existingId),
                                ),
                              );
                              return;
                            }
                          }
                          if (mounted &&
                              [
                                'CHECKOUT_CHANGED',
                                'CHECKOUT_QUOTE_EXPIRED',
                                'DEAL_UNAVAILABLE',
                                'DEAL_CUSTOMER_LIMIT',
                                'DEAL_GLOBAL_LIMIT'
                              ].contains(problem.code)) {
                            await s.clearPendingCheckout();
                            if (mounted) setState(invalidateQuote);
                          } else if (mounted &&
                              problem.code ==
                                  'DELIVERY_CONFIRMATION_REQUIRED') {
                            await s.clearPendingCheckout();
                            if (mounted) {
                              setState(() {
                                deliveryAccepted = false;
                                final latest = recovered;
                                if (latest != null &&
                                    validateQuote(latest,
                                        expectedId: field(activeQuote, 'id'))) {
                                  quote = latest;
                                }
                                deliveryNotice = SplyzoLanguageScope.of(
                                      context,
                                    ).deliveryConfirmationLongerValid +
                                    SplyzoLanguageScope.of(
                                      context,
                                    ).checkLatestWindowsWindowWas +
                                    SplyzoLanguageScope.of(
                                      context,
                                    ).withdrawnExpiredCheckPrice +
                                    SplyzoLanguageScope.of(
                                      context,
                                    ).againConfirmNewDeliveryWindows;
                              });
                            }
                          }
                          rethrow;
                        } finally {
                          if (mounted) setState(() => placing = false);
                        }
                      },
                icon: Icons.lock_outline_rounded,
              ),
            ],
          ] else ...[
            Section(SplyzoLanguageScope.of(context).acceptedSupplierQuotation),
            Panel(
              child: Text(
                SplyzoLanguageScope.of(context)
                    .acceptedQuotationFixesMaterialFreightAmounts,
              ),
            ),
            const SizedBox(height: 20),
            ActionButton(
              SplyzoLanguageScope.of(context).placeQuotedOrder,
              placing ||
                      addressId == null ||
                      addressId!.trim().isEmpty ||
                      (widget.rfqId ?? '').trim().isEmpty ||
                      (widget.acceptedQuoteId ?? '').trim().isEmpty
                  ? null
                  : () async {
                      if (placing) return;
                      setState(() => placing = true);
                      try {
                        final order = object(
                          await s.api.call(
                            '/api/v2/rfqs/${widget.rfqId}/quotes/${widget.acceptedQuoteId}/order',
                            method: 'POST',
                            key: placeKey,
                            body: {
                              'addressId': addressId,
                              'clientRequestId': placeKey,
                            },
                          ),
                        );
                        final orderId = order['id'];
                        if (orderId is! String || orderId.trim().isEmpty) {
                          throw const CustomerProblem.of(CustomerProblemKind
                              .orderNotConfirmedCheckYourOrdersBefore);
                        }
                        if (context.mounted) {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => OrderPage(orderId),
                            ),
                          );
                        }
                      } finally {
                        if (mounted) setState(() => placing = false);
                      }
                    },
            ),
          ],
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}
