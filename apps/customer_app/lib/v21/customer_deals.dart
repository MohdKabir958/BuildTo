import 'package:flutter/material.dart';
import 'customer_api.dart';
import 'customer_catalog.dart';
import 'customer_checkout.dart';
import 'customer_design.dart';
import 'customer_orders.dart' show confirm;
import 'package:splyzo_ui/splyzo_ui.dart';

class DailyDealCard extends StatelessWidget {
  const DailyDealCard(
      {super.key,
      required this.deal,
      required this.address,
      required this.area});
  final Data deal;
  final String address, area;

  @override
  Widget build(BuildContext context) {
    final end = DateTime.tryParse(field(deal, 'endsAt'));
    final ist = end?.toUtc().add(const Duration(hours: 5, minutes: 30));
    final labels = MaterialLocalizations.of(context);
    final expired = end == null || !end.isAfter(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProductPhoto(deal, height: 100),
            Text(field(deal, 'name'),
                style: Theme.of(context).textTheme.titleMedium),
            Text(field(deal, 'supplierName')),
            Text(
                '${price(deal['dealPrice'])} / ${field(deal, 'unitCode').toLowerCase()}',
                style:
                    const TextStyle(fontWeight: FontWeight.w800, color: green)),
            Text('Regular price: ${price(deal['referencePrice'])}'),
            Text(
                'Minimum ${field(deal, 'minOrderQty')} · Maximum ${field(deal, 'maxOrderQty')}'),
            if (ist != null)
              Text(
                  'Ends ${labels.formatMediumDate(ist)}, ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(ist))} IST'),
            if (deal['optionCount'] is int && (deal['optionCount'] as int) > 1)
              const Text(
                  'Other sizes or types are available. This deal price is for the size shown.'),
            if (deal['taxInclusive'] is bool)
              Text(deal['taxInclusive'] == true
                  ? 'Tax included'
                  : 'Tax calculated at checkout'),
            if (deal['supplierMinimumPaise'] != null &&
                field(deal, 'supplierMinimumPaise') != '0')
              Text(
                  'Supplier minimum order: ${money(deal['supplierMinimumPaise'])}'),
            const Text('Final discount and delivery confirmed at checkout.'),
            const SizedBox(height: 8),
            ActionButton(
                expired ? 'Deal ended' : 'Choose deal quantity',
                expired
                    ? null
                    : () async {
                        final session = CustomerScope.of(context);
                        final epoch = session.epoch;
                        final quantity = await showModalBottomSheet<String>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          builder: (_) => QuantitySheet({
                            ...deal,
                            'quantity': deal['minOrderQty'],
                            'displayName': deal['name']
                          }),
                        );
                        if (!context.mounted || quantity == null) return;
                        if (session.epoch != epoch ||
                            session.address?['id'] != address) {
                          throw const CustomerProblem.of(CustomerProblemKind
                              .deliveryAddressOrAccountChangedOpenDeals);
                        }
                        final listing = field(deal, 'listingId');
                        if (listing.trim().isEmpty ||
                            field(deal, 'dailyDealId').trim().isEmpty) {
                          throw const CustomerProblem.of(CustomerProblemKind
                              .thisDealCouldNotBeVerifiedRefresh);
                        }
                        final cart = await session.api.cart();
                        final existing = cartItems(cart)
                            .where((item) => item['listingId'] == listing);
                        if (!context.mounted) return;
                        if (existing.isNotEmpty &&
                            !await confirm(
                                context,
                                context.splyzo.updateCartQuantity,
                                context.splyzo.replaceQuantityDeal(quantity))) {
                          return;
                        }
                        if (!context.mounted ||
                            session.epoch != epoch ||
                            session.address?['id'] != address) {
                          return;
                        }
                        final current = await session.api.offerAvailability(
                            listing, address, quantity,
                            areaId: area);
                        if (!context.mounted ||
                            session.epoch != epoch ||
                            session.address?['id'] != address) {
                          return;
                        }
                        if (!end.isAfter(DateTime.now()) ||
                            current['canAdd'] != true ||
                            current['areaId'] != area) {
                          throw const CustomerProblem.of(CustomerProblemKind
                              .thisDealIsNoLongerAvailableFor);
                        }
                        await session.api.setLine(
                            listing, quantity, cartVersion(cart),
                            addressId: address);
                        if (!context.mounted ||
                            session.epoch != epoch ||
                            session.address?['id'] != address) {
                          return;
                        }
                        session.selectedDeals[listing] = {
                          ...deal,
                          'addressId': address
                        };
                        await session.persistShopping();
                        if (!context.mounted) return;
                        push(context, const CartPage());
                      }),
          ],
        ),
      ),
    );
  }
}
