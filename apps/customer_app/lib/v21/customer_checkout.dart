import 'package:flutter/material.dart';

import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_return_terms.dart';
import 'customer_orders.dart';
import 'customer_workspace.dart';

// --- BuildZap-style quick-commerce presentation (Splyzo branding) ---
// Presentation only: existing state, callbacks and navigation are reused
// unchanged. Local colour literals are used on purpose so these screens do
// not depend on design constants that are being updated separately.
const _zapYellow = Color(0xFFFFC400);
const _zapYellowSoft = Color(0xFFFFF3C4);
const _zapBg = Color(0xFFFFF6D8);
const _zapGreen = Color(0xFF0B4F3A);
const _zapBorder = Color(0xFFF0DFAC);
const _zapTitle = TextStyle(
  fontSize: 23,
  fontWeight: FontWeight.w800,
  color: ink,
  height: 1.15,
);

/// White compact card (radius 12) used across cart, orders and profile.
class _ZapCard extends StatelessWidget {
  const _ZapCard({
    required this.child,
    this.color = Colors.white,
    this.padding = 14,
  });
  final Widget child;
  final Color color;
  final double padding;
  @override
  Widget build(BuildContext context) => Material(
        color: color,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: color == Colors.white ? _zapBorder : Colors.transparent,
          ),
        ),
        child: Padding(padding: EdgeInsets.all(padding), child: child),
      );
}

/// Compact section header with a yellow accent bar.
class _ZapSection extends StatelessWidget {
  const _ZapSection(this.title)
      : action = null,
        onTap = null,
        padding = const EdgeInsets.only(top: 20, bottom: 10);
  final String title;
  final String? action;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(
          children: [
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: _zapYellow,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
            ),
            if (action != null)
              TextButton(onPressed: onTap, child: Text(action!)),
          ],
        ),
      );
}

/// Empty state on a white card with a soft-yellow icon disc.
class _ZapEmpty extends StatelessWidget {
  const _ZapEmpty(
    this.title,
    this.message, {
    this.icon = Icons.inventory_2_outlined,
    this.action,
  });
  final String title, message;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => _ZapCard(
        padding: 20,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: CircleAvatar(
                radius: 30,
                backgroundColor: _zapYellowSoft,
                child: Icon(icon, size: 27, color: ink),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, fontSize: 13, height: 1.5),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      );
}

/// Big navy primary CTA (tonal = white outlined secondary), reusing the
/// existing ActionButton busy/error behaviour exactly.
class _ZapActionButton extends StatelessWidget {
  const _ZapActionButton(
    this.text,
    this.action, {
    this.icon,
    this.tonal = false,
  });
  final String text;
  final Future<void> Function()? action;
  final IconData? icon;
  final bool tonal;
  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    const textStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w800,
      fontFamily: 'packages/kraveo_ui/Jakarta',
    );
    return Theme(
      data: Theme.of(context).copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: ink,
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFFC9CEDA),
            disabledForegroundColor: Colors.white,
            minimumSize: const Size(0, 54),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            shape: shape,
            textStyle: textStyle,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: ink,
            side: const BorderSide(color: ink, width: 1.2),
            minimumSize: const Size(0, 50),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            shape: shape,
            textStyle: textStyle,
          ),
        ),
      ),
      child: ActionButton(text, action, icon: icon, tonal: tonal),
    );
  }
}

/// "Price Details" card wrapping the existing totals rows unchanged.
class _ZapPriceDetails extends StatelessWidget {
  const _ZapPriceDetails(this.data);
  final Data data;
  @override
  Widget build(BuildContext context) => _ZapCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: _zapYellowSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(
                    Icons.receipt_long_outlined,
                    color: ink,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Price Details',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            totals(data),
          ],
        ),
      );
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
        title: embedded ? null : 'Your cart',
        load: session.api.cart,
        builder: (cart, reload) => _CartContents(
          cart: cart,
          reload: reload,
          embedded: embedded,
          onBrowse: onBrowse,
        ),
      ),
    );
    return embedded
        ? ColoredBox(color: _zapBg, child: body)
        : Scaffold(
            backgroundColor: _zapBg,
            body: SafeArea(child: body),
          );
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
    if ((widget.cart['version'] as int) >= (cart['version'] as int)) {
      updated = null;
    }
  }

  Future<void> change(Data item, {String? quantity}) async {
    if (pending != null) return;
    final id = field(item, 'listingId');
    final session = CustomerScope.of(context);
    final api = session.api;
    final version = cart['version'] as int;
    setState(() {
      pending = id;
      error = null;
    });
    try {
      final result = quantity == null
          ? await api.removeLine(id, version)
          : await api.setLine(id, quantity, version);
      if (mounted) {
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
        setState(() => error = 'Couldn’t update your cart. Try again.');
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
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => QuantitySheet(item),
    );
    if (mounted &&
        quantity != null &&
        scaled(quantity, 3) != scaled(field(item, 'quantity'), 3)) {
      await change(item, quantity: quantity);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = CustomerScope.of(context);
    final items = rows(cart);
    final groups = <String, List<Data>>{};
    for (final item in items) {
      (groups[field(item, 'supplierId')] ??= []).add(item);
    }
    final subtotal = items.fold<BigInt>(
      BigInt.zero,
      (sum, item) => sum + estimatedLinePaise(item),
    );
    final canCheckout = pending == null &&
        session.pendingCheckout == null &&
        items.every((item) => item['available'] == true);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (widget.embedded) const Text('Your cart', style: _zapTitle),
              if (items.isNotEmpty) ...[
                Text(
                  '${items.length} ${items.length == 1 ? 'item' : 'items'} · '
                  '${groups.length} ${groups.length == 1 ? 'supplier' : 'suppliers'}',
                  style: const TextStyle(color: muted),
                ),
                const SizedBox(height: 16),
                _ZapCard(
                  color: _zapYellowSoft,
                  padding: 12,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.local_shipping_outlined,
                        color: _zapGreen,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          session.address == null
                              ? 'Choose a delivery address at checkout'
                              : 'Deliver to ${field(session.address!, 'label')}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (session.shoppingNotice != null) Text(session.shoppingNotice!),
              if (session.pendingCheckout != null)
                _ZapActionButton('Check previous order', () async {
                  final attempt = session.pendingCheckout!;
                  final saved = await session.api.checkoutQuote(
                    field(attempt, 'quoteId'),
                  );
                  if (!context.mounted) return;
                  String orderId = field(saved, 'placedOrderId');
                  if (orderId.isEmpty) {
                    if (!await confirm(
                      context,
                      'Recover previous checkout?',
                      'Check the same order request for ${money(saved['totalPaise'])}. No new order request will be created.',
                    )) {
                      return;
                    }
                    if (!context.mounted) return;
                    try {
                      final order = await session.api.place(
                        field(attempt, 'quoteId'),
                        field(attempt, 'key'),
                        deliveryConfirmationIds:
                            (attempt['confirmationIds'] as List)
                                .whereType<String>()
                                .toList(),
                      );
                      orderId = field(order, 'id');
                    } on CustomerProblem catch (problem) {
                      final checked = await session.api.checkoutQuote(
                        field(attempt, 'quoteId'),
                      );
                      orderId = field(checked, 'placedOrderId');
                      if (orderId.isEmpty &&
                          [
                            'CHECKOUT_QUOTE_EXPIRED',
                            'CHECKOUT_CHANGED',
                            'DELIVERY_CONFIRMATION_REQUIRED',
                            'DEAL_UNAVAILABLE',
                            'DEAL_CUSTOMER_LIMIT',
                            'DEAL_GLOBAL_LIMIT',
                          ].contains(problem.code)) {
                        await session.clearPendingCheckout();
                        if (context.mounted) {
                          notice(
                            context,
                            'No order was placed. Review a new price and delivery confirmation.',
                          );
                        }
                        return;
                      }
                      if (orderId.isEmpty) rethrow;
                    }
                  }
                  if (orderId.isEmpty) {
                    throw const CustomerProblem(
                      'Order not confirmed. Check again.',
                    );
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
                _ZapEmpty(
                  'Your cart is empty',
                  'Browse materials to get started.',
                  icon: Icons.shopping_bag_outlined,
                  action: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: ink,
                      side: const BorderSide(color: ink, width: 1.2),
                      minimumSize: const Size(0, 50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: widget.onBrowse ??
                        () => Navigator.of(context).maybePop(),
                    child: const Text('Browse materials'),
                  ),
                ),
              for (final group in groups.values) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 10),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: _zapYellowSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.storefront_outlined,
                          color: ink,
                          size: 17,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          field(group.first, 'supplierName', 'Supplier'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final item in group) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ZapCard(
                      padding: 12,
                      child: _CartItem(
                        item: item,
                        enabled: pending == null,
                        saving: pending == field(item, 'listingId'),
                        onQuantity: (quantity) =>
                            change(item, quantity: quantity),
                        onEdit: () => edit(item),
                        onRemove: () => change(item),
                      ),
                    ),
                  ),
                  if (session.selectedDeals.containsKey(
                    field(item, 'listingId'),
                  ))
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Text(
                        'Deal selected. Final discount checked at checkout.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
        if (items.isNotEmpty)
          Material(
            color: Colors.white,
            elevation: 3,
            child: Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: _zapBorder)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AmountRow('Materials subtotal', subtotal, total: true),
                  const Text(
                    'Delivery, taxes and any active deal discounts are confirmed in the final price. Only discounts shown at checkout apply.',
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                  const SizedBox(height: 10),
                  _ZapActionButton(
                    'Review checkout',
                    canCheckout
                        ? () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => CheckoutPage(
                                  cartVersion: cart['version'] as int,
                                  deals: [
                                    for (final item in items)
                                      if (session.selectedDeals.containsKey(
                                        field(item, 'listingId'),
                                      ))
                                        session.selectedDeals[field(
                                          item,
                                          'listingId',
                                        )]!,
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
    final available = item['available'] == true;
    String? next(int direction) {
      final minimum = item['minOrderQty'];
      final step = item['stepQty'];
      if (minimum == null || step == null) return null;
      final value = quantityStep(
        quantity,
        '$minimum',
        '$step',
        item['maxOrderQty']?.toString(),
        direction,
      );
      return scaled(value, 3) == scaled(quantity, 3) ? null : value;
    }

    final less = next(-1), more = next(1);
    final uri =
        CustomerScope.of(context).api.imageUri(item['imageUrl']?.toString());
    const fallback = Icon(Icons.inventory_2_outlined, color: ink);
    // Dark-green quantity stepper pill: - qty + (same callbacks as before).
    final stepper = Container(
      decoration: BoxDecoration(
        color: available ? _zapGreen : const Color(0xFF9AA3B5),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Decrease quantity',
            onPressed: enabled && available && less != null
                ? () => onQuantity(less)
                : null,
            icon: const Icon(Icons.remove_rounded, size: 18),
            color: Colors.white,
            disabledColor: Colors.white38,
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            padding: EdgeInsets.zero,
          ),
          Flexible(
            child: TextButton(
              onPressed: enabled && available ? onEdit : null,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                disabledForegroundColor: Colors.white70,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '$quantity $unit',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Increase quantity',
            onPressed: enabled && available && more != null
                ? () => onQuantity(more)
                : null,
            icon: const Icon(Icons.add_rounded, size: 18),
            color: Colors.white,
            disabledColor: Colors.white38,
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 72,
              height: 72,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: _zapYellowSoft,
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
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${price(item['unitPrice'])} / $unit',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                  if (!available)
                    Text(
                      'Currently unavailable',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove item',
              onPressed: enabled ? onRemove : null,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              color: muted,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: EdgeInsets.zero,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Flexible(
              child: Align(alignment: Alignment.centerLeft, child: stepper),
            ),
            const SizedBox(width: 12),
            if (saving)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Text(
                money(estimatedLinePaise(item)),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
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
                'Update quantity',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                field(item, 'displayName'),
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  label: const RequiredLabel('Quantity'),
                  suffixText: unit,
                  errorMaxLines: 3,
                ),
                onFieldSubmitted: (_) => submit(),
                validator: (value) {
                  try {
                    final amount = scaled(value?.trim() ?? '', 3);
                    if (amount <= BigInt.zero) {
                      return 'Enter a quantity greater than zero.';
                    }
                    if (minimum != null && amount < scaled(minimum, 3)) {
                      return 'Minimum order is $minimum $unit.';
                    }
                    if (maximum != null && amount > scaled(maximum, 3)) {
                      return 'Maximum order is $maximum $unit.';
                    }
                    if (minimum != null &&
                        step != null &&
                        (amount - scaled(minimum, 3)) % scaled(step, 3) !=
                            BigInt.zero) {
                      return 'Start at $minimum and add $step $unit at a time.';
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
                style: FilledButton.styleFrom(
                  backgroundColor: ink,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                child: const Text('Save quantity'),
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
  final control = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: control,
        autofocus: true,
        maxLines: numeric ? 1 : 3,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(label: RequiredLabel(hint)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: ink,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () {
            if (control.text.trim().length < min) {
              notice(c, 'Enter at least $min characters.');
              return;
            }
            Navigator.pop(c, control.text.trim());
          },
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  return result;
}

class CheckoutPage extends StatefulWidget {
  const CheckoutPage({
    super.key,
    required this.cartVersion,
    this.rfqId,
    this.acceptedQuoteId,
    this.deals = const [],
  });
  final int cartVersion;
  final String? rfqId, acceptedQuoteId;
  final List<Data> deals;
  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  Data? quote;
  String? addressId, siteId, siteName;
  String previewKey = requestKey(), placeKey = requestKey();
  final promo = TextEditingController();
  bool applyDeals = true, deliveryAccepted = false, placing = false;
  String? deliveryNotice;
  bool freightRequired = false;
  List<Data> get eligibleDeals =>
      widget.deals.where((d) => d['addressId'] == addressId).toList();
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
      deliverySuppliers.every(
        (s) =>
            currentConfirmations
                .where((c) => c['supplierId'] == s['supplierId'])
                .length ==
            1,
      );

  bool get deliveryRestartRequired => rows(quote?['deliveryConfirmations']).any(
        (c) =>
            c['revokedAt'] != null ||
            (DateTime.tryParse(field(c, 'deliveryFrom'))
                    ?.isAfter(DateTime.now()) ==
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
    if (date == null) return 'Not confirmed';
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
      title: 'Checkout',
      load: s.api.addresses,
      builder: (addresses, reload) => ColoredBox(
        color: _zapBg,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            const Text('Review your order', style: _zapTitle),
            const SizedBox(height: 10),
            const Text(
              'Confirm your delivery site and review your order.',
              style: TextStyle(color: muted),
            ),
            const _ZapSection('Delivery address'),
            if (addresses.isEmpty)
              const _ZapEmpty(
                'Add your delivery address',
                'Choose an active delivery city and save your site details.',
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
                        child: _ZapCard(
                          color: addressId == field(a, 'id')
                              ? _zapYellowSoft
                              : Colors.white,
                          padding: 4,
                          child: RadioListTile<String>(
                            value: field(a, 'id'),
                            activeColor: _zapGreen,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            title: Text(
                              field(a, 'label'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              '${a['recipientName']}\n${a['line1']}, ${a['locality']}\n${a['cityName']} ${a['postalCode']}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: muted,
                              ),
                            ),
                            isThreeLine: true,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            _ZapActionButton(
              'Add address',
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
                _ZapCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Linked construction site',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        siteName ?? 'Selected site',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextButton(
                        onPressed: placing
                            ? null
                            : () => setState(() {
                                  siteId = null;
                                  siteName = null;
                                  invalidateQuote();
                                }),
                        child: const Text('Remove site link'),
                      ),
                    ],
                  ),
                ),
              _ZapActionButton(
                siteId == null
                    ? 'Link a construction site (optional)'
                    : 'Change linked site',
                () async {
                  if (placing) return;
                  final chosenAddress = addressId!;
                  final epoch = s.epoch;
                  final sites = <Data>[];
                  final seen = <String>{};
                  String? cursor;
                  do {
                    final page = object(
                      await s.api.call(
                        '/api/v2/me/sites',
                        query: {
                          'addressId': chosenAddress,
                          if (cursor != null) 'cursor': cursor,
                        },
                      ),
                    );
                    if (!context.mounted ||
                        addressId != chosenAddress ||
                        epoch != s.epoch) {
                      return;
                    }
                    sites.addAll(rows(page));
                    cursor = page['nextCursor']?.toString();
                    if (cursor != null && !seen.add(cursor)) {
                      throw const CustomerProblem(
                        'Could not load all sites. Try again.',
                      );
                    }
                  } while (cursor != null);
                  final eligibleSites = sites
                      .where(
                        (a) =>
                            a['active'] == true &&
                            a['addressId'] == chosenAddress &&
                            a['addressAvailable'] != false,
                      )
                      .toList();
                  final selected = await showDialog<Data>(
                    context: context,
                    builder: (c) => SimpleDialog(
                      title: const Text('Choose a construction site'),
                      children: [
                        SimpleDialogOption(
                          onPressed: () =>
                              Navigator.pop(c, <String, dynamic>{}),
                          child: const Text('No linked site'),
                        ),
                        ...eligibleSites.map(
                          (a) => SimpleDialogOption(
                            onPressed: () => Navigator.pop(c, a),
                            child: Text(field(a, 'name')),
                          ),
                        ),
                        if (eligibleSites.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(20),
                            child: Text('Create sites from your profile.'),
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
                      siteName =
                          siteId == null ? null : field(selected, 'name');
                      invalidateQuote();
                    });
                  }
                },
                tonal: true,
              ),
            ],
            if (widget.rfqId == null) ...[
              if (widget.deals.isNotEmpty) ...[
                const _ZapSection('Daily deals'),
                if (eligibleDeals.isEmpty)
                  const Text(
                    'Selected deals apply only to their original delivery address.',
                  )
                else
                  _ZapCard(
                    padding: 4,
                    child: SwitchListTile(
                      activeThumbColor: _zapGreen,
                      title: const Text('Apply selected daily deals'),
                      subtitle: const Text(
                        'Final price and quantity limits are verified at checkout. Coupons cannot be combined.',
                      ),
                      value: applyDeals,
                      onChanged: placing
                          ? null
                          : (value) => setState(() {
                                applyDeals = value;
                                if (value) promo.clear();
                                invalidateQuote();
                              }),
                    ),
                  ),
              ],
              const _ZapSection('Promotion'),
              TextField(
                controller: promo,
                enabled: !placing && (!applyDeals || eligibleDeals.isEmpty),
                onChanged: (_) => setState(invalidateQuote),
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Promotion code (optional)',
                  prefixIcon: Icon(Icons.local_offer_outlined, color: ink),
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),
              const SizedBox(height: 20),
              if (quote == null)
                _ZapActionButton(
                  'Check delivery & final price',
                  addressId == null || placing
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
                                  : const [],
                            );
                          } on CustomerProblem catch (problem) {
                            if (!context.mounted ||
                                requestedKey != previewKey) {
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
                              throw const CustomerProblem(
                                'Checkout is temporarily unavailable. Your cart is saved.',
                              );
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
                _ZapCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.local_shipping_outlined,
                        color: ink,
                        size: 26,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Delivery price needs confirmation',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'A supplier cannot provide an automatic delivery price for this address. Your cart is saved. Choose another address or request a freight-inclusive quotation.',
                      ),
                      const SizedBox(height: 16),
                      _ZapActionButton('Request a freight quote', () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const NewRfqPage()),
                        );
                      }, tonal: true),
                      const SizedBox(height: 8),
                      const Text(
                        'Add the required materials and select your delivery site in the quotation request.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
              if (quote != null) ...[
                const SizedBox(height: 20),
                _ZapPriceDetails(quote!),
                for (final item in rows(object(quote!['breakdown'])['items']))
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _ZapCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            field(item, 'productName'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          ReturnTerms(
                            policy: object(
                              object(item['returnTerms'])['policy'],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'Price quote valid until ${DateTime.tryParse(field(quote!, 'expiresAt'))?.toLocal().toString().substring(0, 16) ?? field(quote!, 'expiresAt')}. Payment is selected after placing your order.',
                  style: const TextStyle(fontSize: 11, color: muted),
                ),
                const SizedBox(height: 20),
                if (requiresDelivery) ...[
                  const _ZapSection('Confirm delivery'),
                  const Text(
                    'Each supplier must confirm a delivery window before you can place the order.',
                  ),
                  if (deliveryRestartRequired)
                    const _ZapCard(
                      child: Text(
                        'A delivery window was withdrawn or has expired. '
                        'Check the price again. Each supplier will need to confirm '
                        'a new delivery window.',
                      ),
                    ),
                  if (deliveryNotice != null)
                    _ZapCard(child: Text(deliveryNotice!)),
                  for (final supplier in deliverySuppliers)
                    Builder(
                      builder: (context) {
                        final matches = currentConfirmations
                            .where(
                              (c) => c['supplierId'] == supplier['supplierId'],
                            )
                            .toList();
                        final confirmation =
                            matches.length == 1 ? matches.single : null;
                        final materials =
                            rows(object(quote!['breakdown'])['items'])
                                .where(
                                  (i) =>
                                      i['supplierId'] == supplier['supplierId'],
                                )
                                .map((i) => field(i, 'productName'))
                                .where((name) => name.isNotEmpty)
                                .join(', ');
                        return _ZapCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                materials.isEmpty
                                    ? 'Supplier delivery'
                                    : materials,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (confirmation == null)
                                Text(
                                  rows(quote!['deliveryConfirmations']).any(
                                    (c) =>
                                        c['supplierId'] ==
                                            supplier['supplierId'] &&
                                        c['revokedAt'] != null,
                                  )
                                      ? 'Delivery window withdrawn by supplier'
                                      : rows(quote!['deliveryConfirmations'])
                                              .any(
                                          (c) =>
                                              c['supplierId'] ==
                                              supplier['supplierId'],
                                        )
                                          ? 'Delivery window no longer valid'
                                          : 'Waiting for supplier confirmation',
                                )
                              else
                                Text(
                                  '${deliveryDate(context, confirmation['deliveryFrom'])} – ${deliveryDate(context, confirmation['deliveryUntil'])}',
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  _ZapActionButton(
                    'Check delivery windows',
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
                            if (field(fresh, 'id') != id ||
                                fresh['status'] != 'OPEN') {
                              setState(invalidateQuote);
                              throw const CustomerProblem(
                                'Checkout is no longer open. Check the latest price.',
                              );
                            }
                            setState(() {
                              quote = fresh;
                              deliveryAccepted = false;
                              deliveryNotice = null;
                            });
                          },
                    tonal: deliveryReady || deliveryRestartRequired,
                  ),
                  const SizedBox(height: 10),
                  _ZapCard(
                    padding: 4,
                    child: CheckboxListTile(
                      activeColor: _zapGreen,
                      title: const Text(
                        'I accept the confirmed delivery windows',
                      ),
                      value: deliveryAccepted && deliveryReady,
                      onChanged: deliveryReady && !placing
                          ? (value) =>
                              setState(() => deliveryAccepted = value == true)
                          : null,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (deliveryRestartRequired)
                  _ZapActionButton(
                    'Check a new price',
                    placing
                        ? null
                        : () async {
                            setState(invalidateQuote);
                          },
                  )
                else
                  TextButton(
                    onPressed: placing ? null : () => setState(invalidateQuote),
                    child: const Text('Check a new price'),
                  ),
                const SizedBox(height: 16),
                _ZapActionButton(
                  'Place order · ${money(quote!['totalPaise'])}',
                  placing ||
                          deliveryRestartRequired ||
                          (requiresDelivery &&
                              (!deliveryReady || !deliveryAccepted))
                      ? null
                      : () async {
                          final activeQuote = quote!;
                          final expiry = DateTime.tryParse(
                            field(activeQuote, 'expiresAt'),
                          );
                          if (expiry == null ||
                              !expiry.isAfter(DateTime.now())) {
                            setState(invalidateQuote);
                            throw const CustomerProblem(
                              'Your price quote expired. Check the latest price.',
                            );
                          }
                          final ids = requiresDelivery
                              ? currentConfirmations
                                  .map((c) => field(c, 'id'))
                                  .toList()
                              : <String>[];
                          if (requiresDelivery &&
                              (!deliveryReady || !deliveryAccepted)) {
                            throw const CustomerProblem(
                              'Check and accept the current delivery windows.',
                            );
                          }
                          setState(() => placing = true);
                          try {
                            await s.savePendingCheckout({
                              'quoteId': field(activeQuote, 'id'),
                              'key': placeKey,
                              'confirmationIds': ids,
                            });
                            if (!context.mounted) return;
                            final order = await s.api.place(
                              field(activeQuote, 'id'),
                              placeKey,
                              deliveryConfirmationIds: ids,
                            );
                            if (context.mounted) {
                              await s.clearPendingCheckout(placed: true);
                              if (!context.mounted) return;
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute(
                                  builder: (_) => OrderPage(field(order, 'id')),
                                ),
                              );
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
                              final existingId = field(
                                recovered ?? {},
                                'placedOrderId',
                              );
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
                                  'DEAL_GLOBAL_LIMIT',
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
                                      latest['status'] == 'OPEN' &&
                                      field(latest, 'id') ==
                                          field(activeQuote, 'id')) {
                                    quote = latest;
                                  }
                                  deliveryNotice =
                                      'Delivery confirmation is no longer valid. '
                                      'Check the latest windows. If a window was '
                                      'withdrawn or expired, check the price '
                                      'again and confirm new delivery windows.';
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
              const _ZapSection('Accepted supplier quotation'),
              const _ZapCard(
                child: Text(
                  'The accepted quotation fixes the material and freight amounts. Delivery eligibility is rechecked for this address.',
                ),
              ),
              const SizedBox(height: 20),
              _ZapActionButton(
                'Place quoted order',
                addressId == null
                    ? null
                    : () async {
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
                        if (context.mounted) {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => OrderPage(field(order, 'id')),
                            ),
                          );
                        }
                      },
              ),
            ],
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}
