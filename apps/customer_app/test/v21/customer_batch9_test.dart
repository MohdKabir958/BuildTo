import 'dart:convert';

import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_catalog.dart';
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
    expect(find.text('No nearby supplier for this address'), findsOneWidget);
    expect(find.text('Change address'), findsOneWidget);
    expect(find.text('Suggest a product'), findsOneWidget);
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
    expect(find.text('No nearby supplier for this address'), findsOneWidget);
    expect(find.text('Change address'), findsOneWidget);
    expect(find.text('Suggest a product'), findsOneWidget);
    expect(find.text('Shree Shyam Enterprises'), findsNothing);
  });
}
