import 'dart:convert';

import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_checkout.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:splyzo_ui/splyzo_ui.dart';

import 'customer_fixture.dart';

class _Batch9Fixture extends CustomerFixture {
  final overrides = <String, Data Function(http.Request)>{};

  @override
  Future<http.Response> handle(http.Request r) async {
    final fn = overrides[r.url.path];
    if (fn != null) {
      requests.add(r);
      return http.Response(
        jsonEncode({'data': fn(r)}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return super.handle(r);
  }
}

Widget _wrap(CustomerFixture fixture, Widget child) => CustomerScope(
      session: fixture.session,
      child: SplyzoLanguageScope(
        language: SplyzoLanguage.english,
        child: MaterialApp(
          theme: customerTheme(),
          home: Scaffold(body: child),
        ),
      ),
    );

Data _offer(int n, String supplier, String price) => {
      'id': id(n),
      'listingId': id(n),
      'supplierId': id(n + 100),
      'supplierName': supplier,
      'productId': id(2),
      'unitCode': 'BAG',
      'unitPrice': price,
      'packSize': '1',
      'minOrderQty': '10',
      'stepQty': '5',
      'maxOrderQty': '1000',
      'taxInclusive': true,
      'priceTiers': [],
      'deliveryFeePaise': '5000',
      'minimumPaise': '100000',
      'stockStatus': 'SUFFICIENT',
    };

Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    250,
    scrollable: find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'ADD sheet shows only nearby offer with price, fee, minimums, stock',
      (tester) async {
    final fixture = _Batch9Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    final product = <String, dynamic>{
      ...fixture.products.first,
      'eligibleOffers': [_offer(21, 'Nearby Supplier', '390.00')],
    };
    await tester.pumpWidget(_wrap(fixture,
        SizedBox(width: 180, height: 340, child: ProductCard(product))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('add-${id(2)}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-supplier-sheet')), findsOneWidget);
    expect(find.text('Nearby Supplier'), findsOneWidget);
    expect(find.textContaining('₹390 / bag'), findsWidgets);
    expect(find.textContaining('Delivery charge: ₹50'), findsOneWidget);
    expect(find.textContaining('Minimum order: ₹1,000'), findsOneWidget);
    expect(find.textContaining('Minimum 10 BAG'), findsOneWidget);
    expect(find.textContaining('Some materials in stock'), findsOneWidget);
  });

  testWidgets('ADD with address but no nearby supplier gives next actions',
      (tester) async {
    final fixture = _Batch9Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    final product = <String, dynamic>{
      ...fixture.products.first,
      'eligibleOffers': <Data>[],
    };
    await tester.pumpWidget(_wrap(fixture,
        SizedBox(width: 180, height: 340, child: ProductCard(product))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('add-${id(2)}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('no-nearby-supplier-sheet')), findsOneWidget);
    // Card behind the sheet also says no-nearby instead of a stale price.
    final sheet = find.byKey(const Key('no-nearby-supplier-sheet'));
    expect(
        find.descendant(
            of: sheet,
            matching: find.text('No nearby supplier for this address')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Change address')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Suggest a product')),
        findsOneWidget);
    // No global supplier is leaked into the empty state.
    expect(find.text('Shree Shyam Enterprises'), findsNothing);
  });

  testWidgets('detail lists nearby offers with fee, minimum and stock',
      (tester) async {
    final fixture = _Batch9Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    fixture.overrides['/api/v2/me/catalog/products/${id(2)}/offers'] = (_) => {
          'items': [
            _offer(12, 'Nearby Supplier', '390.00'),
            _offer(26, 'Second Nearby Supplier', '395.00'),
          ],
          'nextCursor': null,
        };
    await tester
        .pumpWidget(_wrap(fixture, ProductPage(fixture.products.first)));
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(ValueKey('select-offer-${id(26)}')));
    expect(find.text('Nearby Supplier'), findsWidgets);
    expect(find.text('Second Nearby Supplier'), findsOneWidget);
    expect(find.textContaining('Delivery charge: ₹50'), findsWidgets);
    expect(find.textContaining('Minimum order: ₹1,000'), findsWidgets);
    expect(find.textContaining('Some materials in stock'), findsWidgets);
  });

  testWidgets('detail with no nearby offers shows message and next actions',
      (tester) async {
    final fixture = _Batch9Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    fixture.overrides['/api/v2/me/catalog/products/${id(2)}/offers'] = (_) => {
          'items': <Data>[],
          'nextCursor': null,
        };
    await tester
        .pumpWidget(_wrap(fixture, ProductPage(fixture.products.first)));
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(const Key('no-nearby-offers')));
    // Sticky bar also says no-nearby with a Change address action.
    final empty = find.byKey(const Key('no-nearby-offers'));
    expect(
        find.descendant(
            of: empty,
            matching: find.text('No nearby supplier for this address')),
        findsOneWidget);
    expect(find.descendant(of: empty, matching: find.text('Change address')),
        findsOneWidget);
    expect(find.descendant(of: empty, matching: find.text('Suggest a product')),
        findsOneWidget);
    expect(find.text('Shree Shyam Enterprises'), findsNothing);
  });
  testWidgets('legacy no-photo product is not buyable on card or ADD',
      (tester) async {
    final fixture = _Batch9Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    final product = <String, dynamic>{
      ...fixture.products.first,
      'images': <Data>[],
      'imageUrl': null,
      'hasApprovedPhoto': false,
      // Legacy approved listing still attached: must not become buyable.
      'eligibleOffers': [_offer(21, 'Legacy Supplier', '390.00')],
    };
    await tester.pumpWidget(_wrap(fixture,
        SizedBox(width: 180, height: 340, child: ProductCard(product))));
    await tester.pumpAndSettle();
    expect(find.text('Photo pending'), findsOneWidget);
    expect(find.text('Currently unavailable'), findsNothing);
    // Unavailable is said once and there is no ADD control at all, so
    // the supplier sheet can never be opened for this product.
    expect(find.byKey(ValueKey('add-${id(2)}')), findsNothing);
    expect(find.text('ADD'), findsNothing);
    expect(find.byKey(const Key('add-supplier-sheet')), findsNothing);
    expect(find.text('Legacy Supplier'), findsNothing);
  });

  testWidgets('ADD sheet collapses duplicates and drops archived offers',
      (tester) async {
    final fixture = _Batch9Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    final duplicate = _offer(22, 'Nearby Supplier', '395.00')
      ..['supplierId'] = id(121);
    final archived = _offer(23, 'Archived Supplier', '300.00')
      ..['status'] = 'ARCHIVED';
    final deactivated = _offer(24, 'Deactivated Supplier', '310.00')
      ..['active'] = false;
    final product = <String, dynamic>{
      ...fixture.products.first,
      'eligibleOffers': [
        _offer(21, 'Nearby Supplier', '390.00'),
        duplicate,
        archived,
        deactivated,
      ],
    };
    await tester.pumpWidget(_wrap(fixture,
        SizedBox(width: 180, height: 340, child: ProductCard(product))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('add-${id(2)}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-supplier-sheet')), findsOneWidget);
    expect(find.text('Nearby Supplier'), findsOneWidget);
    expect(find.textContaining('₹390 / bag'), findsWidgets);
    expect(find.textContaining('₹395'), findsNothing);
    expect(find.text('Archived Supplier'), findsNothing);
    expect(find.text('Deactivated Supplier'), findsNothing);
  });

  testWidgets('detail drops deactivated selected offer and duplicates',
      (tester) async {
    final fixture = _Batch9Fixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    final duplicate = _offer(26, 'Nearby Supplier', '395.00')
      ..['supplierId'] = id(112);
    fixture.overrides['/api/v2/me/catalog/products/${id(2)}/offers'] = (_) => {
          'items': [
            _offer(12, 'Nearby Supplier', '390.00'),
            duplicate,
            _offer(27, 'Archived Supplier', '300.00')..['status'] = 'ARCHIVED',
          ],
          'nextCursor': null,
        };
    await tester.pumpWidget(_wrap(
        fixture, ProductPage(fixture.products.first, initialOfferId: id(27))));
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(ValueKey('select-offer-${id(12)}')));
    expect(find.text('Nearby Supplier'), findsWidgets);
    expect(find.text('Archived Supplier'), findsNothing);
    expect(find.byKey(ValueKey('select-offer-${id(26)}')), findsNothing);
    expect(find.textContaining('saved supplier offer is unavailable'),
        findsOneWidget);
  });

  test('legacy any-image is not photo proof; gallery only', () {
    // Legacy imageUrl + empty gallery: not sellable, no cover.
    final legacy = <String, dynamic>{
      'images': <Data>[],
      'imageUrl': '/api/v2/catalog/images/${id(99)}',
      'eligibleOffers': [_offer(21, 'Legacy Supplier', '390.00')],
    };
    expect(productHasApprovedPhoto(legacy), isFalse);
    expect(productIsSellable(legacy), isFalse);
    expect(galleryCoverPath(legacy), isNull);
    // No gallery list and no explicit flag: imageUrl alone still no.
    expect(productHasApprovedPhoto({'imageUrl': '/api/v2/catalog/images/x'}),
        isFalse);
    expect(galleryCoverPath({'imageUrl': '/api/v2/catalog/images/x'}), isNull);
    // Gallery image is proof and wins over a legacy imageUrl.
    final gallery = <String, dynamic>{
      'images': [
        {'id': id(30), 'position': 0}
      ],
      'imageUrl': '/api/v2/catalog/images/${id(99)}',
    };
    expect(productHasApprovedPhoto(gallery), isTrue);
    expect(galleryCoverPath(gallery), '/api/v2/catalog/images/${id(30)}');
  });

  test('dedupe offers: one per supplier across units, first wins', () {
    final bag = _offer(21, 'Nearby Supplier', '390.00');
    final kg = _offer(22, 'Nearby Supplier', '8.00')
      ..['supplierId'] = bag['supplierId']
      ..['unitCode'] = 'KG';
    final other = _offer(23, 'Other Supplier', '395.00');
    final deduped = dedupeOffers([bag, kg, other]);
    expect(deduped.map((o) => o['id']), [bag['id'], other['id']]);
    expect(sellableOffers([kg, bag]).single['unitCode'], 'KG');
    // Same display name, different suppliers: never collapsed.
    final namesake = _offer(24, 'Nearby Supplier', '392.00');
    expect(dedupeOffers([bag, namesake]).length, 2);
    // No supplier id at all: dedupe must not guess by name.
    final anonA = _offer(25, 'Nearby Supplier', '391.00')..remove('supplierId');
    final anonB = _offer(26, 'Nearby Supplier', '393.00')..remove('supplierId');
    expect(dedupeOffers([anonA, anonB]).length, 2);
  });

  test('priceIsFrom: deduped eligible offers raise, never lower', () {
    final bag = _offer(31, 'Nearby Supplier', '390.00');
    final kg = _offer(32, 'Nearby Supplier', '8.00')
      ..['supplierId'] = bag['supplierId']
      ..['unitCode'] = 'KG';
    final other = _offer(33, 'Other Supplier', '395.00');
    // Backend counts missing/understated: two deduped suppliers = from.
    expect(
        priceIsFrom({
          'optionCount': 1,
          'offerCount': 1,
          'eligibleOffers': [bag, kg, other],
        }),
        isTrue);
    // One supplier across units is one offer: exact price.
    expect(
        priceIsFrom({
          'optionCount': 1,
          'offerCount': 1,
          'eligibleOffers': [bag, kg],
        }),
        isFalse);
    // Truncated eligible subset cannot lower the backend count.
    expect(
        priceIsFrom({
          'optionCount': 1,
          'offerCount': 2,
          'eligibleOffers': [bag],
        }),
        isTrue);
  });

  test('cart line truth: explicit archived/no-photo flags win', () {
    expect(cartLineAvailable({'available': true}), isTrue);
    expect(
        cartLineAvailable({'available': true, 'status': 'ARCHIVED'}), isFalse);
    expect(cartLineAvailable({'available': true, 'active': false}), isFalse);
    expect(cartLineAvailable({'available': true, 'hasApprovedPhoto': false}),
        isFalse);
    expect(cartLineAvailable({'available': false}), isFalse);
  });
}
