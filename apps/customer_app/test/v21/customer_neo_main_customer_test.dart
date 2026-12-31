import 'dart:convert';

import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_checkout.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:customer_app/v21/customer_reference_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:splyzo_ui/splyzo_ui.dart';

import 'customer_fixture.dart';

class _Fixture extends CustomerFixture {
  final overrides = <String, Data Function(http.Request)>{};

  @override
  Future<http.Response> handle(http.Request r) async {
    final fn = overrides[r.url.path];
    if (fn != null) {
      requests.add(r);
      return http.Response(jsonEncode({'data': fn(r)}), 200,
          headers: {'content-type': 'application/json'});
    }
    return super.handle(r);
  }
}

Future<void> _pump(
  WidgetTester tester,
  CustomerFixture fixture,
  Widget child, {
  Size size = const Size(393, 852),
  double textScale = 1,
  SplyzoLanguage language = SplyzoLanguage.english,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    CustomerScope(
      session: fixture.session,
      child: SplyzoLanguageScope(
        language: language,
        child: MaterialApp(
          theme: customerTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(body: SafeArea(child: child)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Data _offer(int n, String supplier, {String stock = 'SUFFICIENT'}) => {
      'id': id(n),
      'listingId': id(n),
      'supplierId': id(n + 100),
      'supplierName': supplier,
      'productId': id(2),
      'unitCode': 'BAG',
      'unitPrice': '390.00',
      'packSize': '1',
      'minOrderQty': '10',
      'stepQty': '5',
      'maxOrderQty': '1000',
      'taxInclusive': true,
      'deliveryFeePaise': '5000',
      'minimumPaise': '100000',
      'stockStatus': stock,
    };

void main() {
  testWidgets('home categories show roots (parentId null), not leaves',
      (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    fixture.categories = [
      {'id': id(30), 'name': 'Building materials', 'parentId': null},
      {'id': id(3), 'name': 'Cement', 'parentId': id(30)},
      {'id': id(5), 'name': 'Steel', 'parentId': id(30)},
      {'id': id(31), 'name': 'Finishes'},
      {'id': id(13), 'name': 'Paint', 'parentId': id(31)},
      // Orphan whose parent is not published still shows as a root.
      {'id': id(40), 'name': 'Orphan root', 'parentId': id(99)},
    ];
    await _pump(tester, fixture, const SplyzoReferenceHome(),
        size: const Size(393, 1600));
    expect(find.byKey(Key('reference-category-${id(30)}')), findsOneWidget);
    expect(find.byKey(Key('reference-category-${id(31)}')), findsOneWidget);
    expect(find.byKey(Key('reference-category-${id(40)}')), findsOneWidget);
    expect(find.byKey(Key('reference-category-${id(3)}')), findsNothing);
    expect(find.byKey(Key('reference-category-${id(5)}')), findsNothing);
    expect(find.byKey(Key('reference-category-${id(13)}')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'explore card reuses sellable gate and ADD sheet with min-qty label',
      (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    fixture.products[0] = {
      ...fixture.products.first,
      'eligibleOffers': [_offer(21, 'Nearby Supplier')],
    };
    fixture.products[1] = {
      ...fixture.products[1],
      'images': <Data>[],
      'imageUrl': null,
      'hasApprovedPhoto': false,
    };
    await _pump(tester, fixture, const SplyzoReferenceHome());
    final add = find.byKey(ValueKey('explore-add-${id(2)}'));
    await tester.scrollUntilVisible(add, 250,
        scrollable: find
            .descendant(
                of: find.byKey(const Key('reference-home-scroll')),
                matching: find.byType(Scrollable))
            .first);
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    // No-photo explore product: photo pending, no ADD, no stale price.
    expect(find.byKey(ValueKey('explore-add-${id(4)}')), findsNothing);
    expect(find.text('Photo pending'), findsWidgets);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-supplier-sheet')), findsOneWidget);
    expect(find.text('Nearby Supplier'), findsOneWidget);
    // Minimum quantity is on the button itself, terms include tax/stock.
    expect(find.text('ADD 10 BAG'), findsOneWidget);
    expect(find.textContaining('Tax included'), findsOneWidget);
    expect(find.textContaining('Some materials in stock'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ADD with no address explains first, offers address/suggest',
      (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    final product = <String, dynamic>{
      ...fixture.products.first,
      'eligibleOffers': <Data>[],
    };
    await _pump(
        tester,
        fixture,
        SizedBox(width: 180, height: 340, child: ProductCard(product)));
    await tester.tap(find.byKey(ValueKey('add-${id(2)}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('no-nearby-supplier-sheet')), findsOneWidget);
    expect(find.text('Choose your delivery address first.'), findsOneWidget);
    expect(find.text('Choose address'), findsOneWidget);
    expect(find.text('Suggest a product'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('sellableOffers drops out-of-stock and honours the product gate', () {
    final product = <String, dynamic>{
      'id': id(2),
      'images': [
        {'id': id(30)}
      ],
      'hasApprovedPhoto': true,
    };
    final offers = [
      _offer(21, 'In stock'),
      _offer(22, 'Out of stock', stock: 'OUT_OF_STOCK'),
      _offer(23, 'Archived')..['status'] = 'ARCHIVED',
    ];
    expect(
      sellableOffers(offers, product: product)
          .map((o) => o['supplierName'])
          .toList(),
      ['In stock'],
    );
    // No-photo product: no offer is sellable through it.
    expect(
      sellableOffers(offers,
          product: {...product, 'hasApprovedPhoto': false}),
      isEmpty,
    );
    expect(
      productKnownNoNearby(
          {...product, 'eligibleOffers': [_offer(22, 'Out', stock: 'OUT_OF_STOCK')]},
          hasAddress: true),
      isTrue,
    );
    expect(productKnownNoNearby(product, hasAddress: true), isFalse);
  });

  testWidgets(
      'detail supplier choice is above tabs; sticky empty state is actionable',
      (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    fixture.overrides['/api/v2/me/catalog/products/${id(2)}/offers'] =
        (_) => {'items': <Data>[], 'nextCursor': null};
    await _pump(tester, fixture, ProductPage(fixture.products.first),
        size: const Size(393, 1600));
    final supplier = find.text('Choose a supplier offer');
    final description = find.text('Description');
    expect(supplier, findsOneWidget);
    expect(description, findsOneWidget);
    expect(tester.getTopLeft(supplier).dy,
        lessThan(tester.getTopLeft(description).dy));
    expect(find.byKey(const Key('no-nearby-offers')), findsOneWidget);
    final bar = find.byKey(const Key('sticky-product-actions'));
    // No stale from-price and no dead disabled sticky button.
    expect(find.descendant(of: bar, matching: find.textContaining('₹390')),
        findsNothing);
    expect(
        find.descendant(
            of: bar,
            matching: find.text('No nearby supplier for this address')),
        findsOneWidget);
    final action = find.byKey(const Key('sticky-empty-action'));
    expect(action, findsOneWidget);
    expect(tester.widget<OutlinedButton>(action).onPressed, isNotNull);
    expect(find.descendant(of: bar, matching: find.text('Change address')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quantity sheet shows minimum, step and maximum up front',
      (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _pump(
      tester,
      fixture,
      const Align(
        alignment: Alignment.bottomCenter,
        child: QuantitySheet({
          'quantity': '10',
          'displayName': 'UltraTech Cement 50 kg',
          'minOrderQty': '10',
          'stepQty': '5',
          'maxOrderQty': '1000',
          'unitCode': 'BAG',
        }),
      ),
    );
    expect(find.textContaining('Minimum 10 bag'), findsOneWidget);
    expect(find.textContaining('increments of 5'), findsOneWidget);
    expect(find.textContaining('Maximum order is 1000 bag'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explore rail does not clip at 320px, Hindi, 200% text',
      (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await _pump(tester, fixture, const SplyzoReferenceHome(),
        size: const Size(320, 680),
        textScale: 2,
        language: SplyzoLanguage.hindi);
    final add = find.byKey(ValueKey('explore-add-${id(2)}'));
    await tester.scrollUntilVisible(add, 250,
        scrollable: find
            .descendant(
                of: find.byKey(const Key('reference-home-scroll')),
                matching: find.byType(Scrollable))
            .first);
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    expect(add.hitTestable(), findsOneWidget);
    expect(tester.getSize(add).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets('similar rail does not clip at 320px, Hindi, 200% text',
      (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    fixture.similar = [fixture.products[1]];
    await _pump(
      tester,
      fixture,
      const SingleChildScrollView(
        child: SimilarMaterials(productId: 'x'),
      ),
      size: const Size(320, 680),
      textScale: 2,
      language: SplyzoLanguage.hindi,
    );
    final rail = find.byKey(const Key('similar-materials-rail'));
    expect(rail, findsOneWidget);
    final add = find.descendant(
        of: rail, matching: find.byKey(ValueKey('add-${id(4)}')));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    expect(add.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
