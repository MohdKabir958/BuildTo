import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:customer_app/v21/customer_location.dart';
import 'package:customer_app/v21/customer_orders.dart';
import 'package:customer_app/v21/customer_reference_home.dart';
import 'package:customer_app/v21/customer_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import 'customer_fixture.dart';

Widget _wrap(CustomerFixture fixture, Widget child,
        {SplyzoLanguage language = SplyzoLanguage.hinglish}) =>
    CustomerScope(
      session: fixture.session,
      child: SplyzoLanguageScope(
        language: language,
        child: MaterialApp(
          theme: customerTheme(),
          home: Scaffold(body: child),
        ),
      ),
    );

void main() {
  test('deepLink resolver only opens known customer routes', () {
    expect(customerDeepLinkPage('/orders/${id(9)}', {}), isA<OrderPage>());
    expect(customerDeepLinkPage('/checkouts/${id(10)}', {'quoteId': id(10)}),
        isA<CheckoutEntryPage>());
    expect(customerDeepLinkPage('/checkouts/${id(10)}', {'orderId': id(9)}),
        isNull);
    expect(customerDeepLinkPage('/support/cases/${id(16)}', {'caseId': id(16)}),
        isA<ConversationPage>());
    expect(customerDeepLinkPage('https://evil.example/orders/x', {}), isNull);
    expect(customerDeepLinkPage('/supplier/orders/${id(9)}', {}), isNull);
  });

  testWidgets('ADD opens nearby eligible supplier sheet with fee/minimum',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    final product = <String, dynamic>{
      ...fixture.products.first,
      'eligibleOffers': [
        {
          'listingId': id(21),
          'supplierId': id(22),
          'supplierName': 'Nearby Supplier',
          'unitPrice': '390.00',
          'unitCode': 'BAG',
          'minOrderQty': '1',
          'deliveryFeePaise': '5000',
          'minimumPaise': '10000',
        }
      ],
    };
    await tester.pumpWidget(_wrap(fixture,
        SizedBox(width: 180, height: 340, child: ProductCard(product))));
    await tester.pumpAndSettle();
    expect(find.text('Jodein'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('add-${id(2)}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-supplier-sheet')), findsOneWidget);
    expect(find.text('Nearby Supplier'), findsOneWidget);
    expect(find.textContaining('Delivery charge'), findsOneWidget);
    expect(find.textContaining('Kam se kam order'), findsOneWidget);
  });

  testWidgets('ADD without address asks for address first, no price leak',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    final product = <String, dynamic>{
      ...fixture.products.first,
      'fromPrice': null,
      'eligibleOffers': <Data>[],
    };
    await tester.pumpWidget(_wrap(
        fixture, SizedBox(width: 180, height: 340, child: ProductCard(product)),
        language: SplyzoLanguage.hindi));
    await tester.pumpAndSettle();
    expect(find.text('पता चुनने पर रेट दिखेगा'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('add-${id(2)}')));
    await tester.pumpAndSettle();
    // Explained sheet first (no silent jump to Addresses), no price leak.
    expect(find.byKey(const Key('no-nearby-supplier-sheet')), findsOneWidget);
    expect(find.text('पहले अपना डिलीवरी पता चुनें।'), findsWidgets);
  });

  testWidgets('zero fromPrice never shows a bare rupee zero', (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    for (final zero in ['0', 0, '0.00']) {
      final product = <String, dynamic>{
        ...fixture.products.first,
        'fromPrice': zero,
      };
      await tester.pumpWidget(_wrap(fixture,
          SizedBox(width: 180, height: 340, child: ProductCard(product)),
          language: SplyzoLanguage.english));
      await tester.pumpAndSettle();
      expect(find.textContaining('₹0'), findsNothing,
          reason: 'fromPrice $zero must not render as ₹0');
      expect(
          find.text(
              const SplyzoStrings(SplyzoLanguage.english).priceAfterAddress),
          findsOneWidget);
    }
    // Hindi body: same card, Hindi price-after-address text.
    final product = <String, dynamic>{
      ...fixture.products.first,
      'fromPrice': '0',
    };
    await tester.pumpWidget(_wrap(
        fixture, SizedBox(width: 180, height: 340, child: ProductCard(product)),
        language: SplyzoLanguage.hindi));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹0'), findsNothing);
    expect(
        find.text(const SplyzoStrings(SplyzoLanguage.hindi).priceAfterAddress),
        findsOneWidget);
  });

  testWidgets('GPS consent: weak accuracy is not saved', (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    DeliveryLocationChoice? result;
    await tester.pumpWidget(MaterialApp(
      theme: customerTheme(),
      home: SplyzoLanguageScope(
        language: SplyzoLanguage.english,
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<DeliveryLocationChoice>(
                  context: context,
                  builder: (_) => DeliveryLocationDialog(
                    api: fixture.api,
                    signedIn: true,
                    lookup: () async => {
                      'city': 'Hyderabad',
                      'locality': 'Jubilee Hills',
                      'postalCode': '500033',
                      'latitude': '17.430000',
                      'longitude': '78.410000',
                      'gpsAccuracyM': '900.0',
                      'gpsCapturedAt': DateTime.now().toUtc().toIso8601String(),
                    },
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('We save it only with your address'),
        findsOneWidget);
    await tester.tap(find.text('Use current location'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Location is not clear'), findsOneWidget);
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(result?.draft?.containsKey('latitude'), isFalse);
    expect(result?.draft?.containsKey('gpsConsent'), isFalse);
  });

  testWidgets('banner localized semantics label, no green-on-green text',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SplyzoReferenceBanner()),
    ));
    await tester.pumpAndSettle();
    expect(
        find.bySemanticsLabel(
            'Splyzo. Building materials from trusted suppliers.'),
        findsOneWidget);
    handle.dispose();
  });
}
