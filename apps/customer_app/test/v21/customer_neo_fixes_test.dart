import 'dart:convert';

import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_app.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_checkout.dart';
import 'package:customer_app/v21/customer_deals.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:customer_app/v21/customer_location.dart';
import 'package:customer_app/v21/customer_merchandising.dart';
import 'package:customer_app/v21/customer_orders.dart';
import 'package:customer_app/v21/customer_sourcing.dart';
import 'package:customer_app/v21/customer_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import 'customer_fixture.dart';

class _NeoFixture extends CustomerFixture {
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
      child: MaterialApp(
        theme: customerTheme(),
        home: Scaffold(body: child),
      ),
    );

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

Data _offer(int n, {int product = 2}) => {
      'id': id(n),
      'supplierId': id(6),
      'supplierName': 'Shree Shyam Enterprises',
      'productId': id(product),
      'unitCode': 'BAG',
      'unitPrice': '390.00',
      'packSize': '1',
      'minOrderQty': '10',
      'stepQty': '5',
      'maxOrderQty': '1000',
      'taxInclusive': true,
      'priceTiers': [],
    };

Data _cartItem({String unitPrice = '390.00'}) => {
      'listingId': id(12),
      'quantity': '10',
      'displayName': 'UltraTech Cement 50 kg',
      'supplierId': id(6),
      'supplierName': 'Shree Shyam Enterprises',
      'unitCode': 'BAG',
      'unitPrice': unitPrice,
      'available': true,
      'minOrderQty': '10',
      'stepQty': '5',
      'maxOrderQty': '1000',
    };

Data _quote({bool required = false}) => {
      'id': id(15),
      'status': 'OPEN',
      'subtotalPaise': '390000',
      'discountPaise': '0',
      'taxPaise': '0',
      'deliveryPaise': '5000',
      'totalPaise': '395000',
      'breakdown': {
        'deliveryConfirmationRequired': required,
        'suppliers': [
          {'supplierId': id(6)}
        ],
        'items': [],
      },
      'deliveryConfirmations': [],
      'expiresAt': DateTime.now()
          .add(const Duration(minutes: 10))
          .toUtc()
          .toIso8601String(),
    };

void main() {
  group('strict page validator', () {
    test('capped page is explicit, malformed rows fail', () {
      final capped = page({
        'items': [
          {'id': id(1)}
        ],
        'nextCursor': null,
        'truncated': true,
      });
      expect(capped.capped, isTrue);
      expect(page({'items': [], 'nextCursor': null, 'truncated': false}).capped,
          isFalse);
      expect(
          () => page({
                'items': [42],
                'nextCursor': null
              }),
          throwsA(isA<CustomerProblem>()));
      expect(() => page({'items': [], 'nextCursor': null, 'hasMore': 'yes'}),
          throwsA(isA<CustomerProblem>()));
    });
  });

  group('cart shape and version helper', () {
    test('valid empty cart is empty, corrupt cart throws', () {
      expect(cartVersion({'version': 0, 'items': []}), 0);
      expect(cartItems({'version': 3, 'items': []}), isEmpty);
      for (final corrupt in <Data>[
        {'version': '3', 'items': []},
        {'version': -1, 'items': []},
        {'version': 3},
        {'version': 3, 'items': 'none'},
        {
          'version': 3,
          'items': [
            {'listingId': id(12)}
          ]
        },
        {
          'version': 3,
          'items': [
            {'listingId': '', 'supplierId': id(6)}
          ]
        },
      ]) {
        expect(() => cartVersion(corrupt), throwsA(isA<CustomerProblem>()),
            reason: '$corrupt');
      }
    });

    test('estimatedLinePaise malformed is a handled problem', () {
      expect(estimatedLinePaise({'unitPrice': '390.00', 'quantity': '10'}),
          BigInt.from(390000));
      for (final line in <Data>[
        {'unitPrice': 'abc', 'quantity': '10'},
        {'unitPrice': '390.00', 'quantity': 'ten'},
        {'quantity': '10'},
        {'unitPrice': 390, 'quantity': '10'},
      ]) {
        expect(() => estimatedLinePaise(line), throwsA(isA<CustomerProblem>()),
            reason: '$line');
      }
    });
  });

  group('validateQuote', () {
    test('valid quotes pass, every fail-open shape fails', () {
      expect(validateQuote(_quote()), isTrue);
      expect(validateQuote(_quote(required: true)), isTrue);
      expect(validateQuote(_quote(), expectedId: id(15)), isTrue);
      expect(validateQuote(_quote(), expectedId: id(99)), isFalse);
      expect(validateQuote(null), isFalse);

      Data mutated(void Function(Data) change) {
        final q = _quote(required: true);
        change(q);
        return q;
      }

      final invalid = <Data>[
        mutated((q) => q['id'] = ''),
        mutated((q) => q['status'] = 'EXPIRED'),
        mutated((q) => q.remove('status')),
        mutated((q) => q['totalPaise'] = '-1'),
        mutated((q) => q['totalPaise'] = '3950.00'),
        mutated((q) => q.remove('taxPaise')),
        mutated((q) => q.remove('breakdown')),
        mutated((q) =>
            (q['breakdown'] as Map).remove('deliveryConfirmationRequired')),
        mutated((q) =>
            (q['breakdown'] as Map)['deliveryConfirmationRequired'] = 'yes'),
        mutated((q) => (q['breakdown'] as Map)['suppliers'] = []),
        mutated((q) => (q['breakdown'] as Map)['suppliers'] = [
              {'supplierId': ''}
            ]),
        mutated((q) => q['deliveryConfirmations'] = 'none'),
      ];
      for (final q in invalid) {
        expect(validateQuote(q), isFalse, reason: '$q');
      }
      final intTotals = _quote()..['totalPaise'] = 395000;
      expect(validateQuote(intTotals), isTrue);
    });

    test('confirmation ids must be complete non-empty strings', () {
      expect(
          validConfirmationIds({
            'confirmationIds': [id(1), id(2)],
            'confirmationCount': 2,
          }, expectedCount: 2),
          [id(1), id(2)]);
      for (final attempt in <Data>[
        {'confirmationIds': 'x'},
        {
          'confirmationIds': [id(1), 42]
        },
        {
          'confirmationIds': [id(1), '']
        },
        {
          'confirmationIds': [id(1), id(1)]
        },
        {
          'confirmationIds': [id(1)],
          'confirmationCount': 2,
        },
      ]) {
        expect(validConfirmationIds(attempt), isNull, reason: '$attempt');
      }
      expect(
          validConfirmationIds({
            'confirmationIds': [id(1)]
          }, expectedCount: 2),
          isNull);
      expect(validConfirmationIds({'confirmationIds': []}, expectedCount: 0),
          isEmpty);
    });

    test('empty deal and confirmation ids never reach the API', () async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      await expectLater(
        f.api.preview(id(7), 3, 'k', dailyDealIds: ['']),
        throwsA(isA<CustomerProblem>()),
      );
      await expectLater(
        f.api.place(id(15), 'k', deliveryConfirmationIds: ['']),
        throwsA(isA<CustomerProblem>()),
      );
      expect(f.requests, isEmpty);
    });
  });

  testWidgets('deep-link capped single offer: incomplete, no auto-select',
      (tester) async {
    final f = _NeoFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.overrides['/api/v2/me/catalog/products/${id(2)}/offers'] = (_) => {
          'items': [_offer(12)],
          'nextCursor': null,
          'truncated': true,
        };
    await tester.pumpWidget(
        _wrap(f, ProductPage(f.products.first, initialOfferId: id(99))));
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(const Key('offers-incomplete')));
    expect(find.byKey(const Key('offers-incomplete')), findsOneWidget);
    expect(find.textContaining('saved supplier offer is unavailable'),
        findsNothing);
    expect(find.text('Add to cart'), findsNothing);
    // Explicit choice still works.
    final tile = find.byKey(ValueKey('select-offer-${id(12)}'));
    await _reveal(tester, tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Add to cart'), findsOneWidget);
  });

  testWidgets('deep-link search caps at 20 pages without false unavailable',
      (tester) async {
    final f = _NeoFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.overrides['/api/v2/me/catalog/products/${id(2)}/offers'] = (r) {
      final cursor = r.url.queryParameters['cursor'];
      final n = cursor == null ? 0 : int.parse(cursor.substring(1));
      return {
        'items': [_offer(12)],
        'nextCursor': 'c${n + 1}',
        'truncated': true,
      };
    };
    await tester.pumpWidget(
        _wrap(f, ProductPage(f.products.first, initialOfferId: id(99))));
    await tester.pumpAndSettle();
    final offerRequests =
        f.requests.where((r) => r.url.path.endsWith('/offers')).length;
    expect(offerRequests, 21); // first page + 20 followed pages
    await _reveal(tester, find.byKey(const Key('offers-incomplete')));
    expect(find.textContaining('saved supplier offer is unavailable'),
        findsNothing);
  });

  testWidgets('deep-link offer on the 20th followed page is selected',
      (tester) async {
    final f = _NeoFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.overrides['/api/v2/me/catalog/products/${id(2)}/offers'] = (r) {
      final cursor = r.url.queryParameters['cursor'];
      final n = cursor == null ? 0 : int.parse(cursor.substring(1));
      if (n >= 20) {
        return {
          'items': [_offer(99)],
          'nextCursor': null,
          'truncated': false,
        };
      }
      return {
        'items': [_offer(12)],
        'nextCursor': 'c${n + 1}',
        'truncated': true,
      };
    };
    await tester.pumpWidget(
        _wrap(f, ProductPage(f.products.first, initialOfferId: id(99))));
    await tester.pumpAndSettle();
    expect(find.text('Add to cart'), findsOneWidget);
    expect(find.byKey(const Key('offers-incomplete')), findsNothing);
  });

  testWidgets('complete single offer still auto-selects', (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    await tester.pumpWidget(_wrap(f, ProductPage(f.products.first)));
    await tester.pumpAndSettle();
    expect(find.text('Add to cart'), findsOneWidget);
  });

  testWidgets('capped list surfaces disclose more items', (tester) async {
    // Catalog load-more surface, capped with items.
    var f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/catalog/products'] = (_) => {
          'items': [f.products.first],
          'nextCursor': null,
          'truncated': true,
        };
    await tester.pumpWidget(_wrap(f, const CatalogPage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);
    expect(find.text('Load more'), findsNothing);

    // Nearby suppliers, capped and empty: no false empty claim.
    f = _NeoFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.overrides['/api/v2/me/catalog/nearby-suppliers'] =
        (_) => {'items': [], 'nextCursor': null, 'truncated': true};
    await tester.pumpWidget(_wrap(f, const NearbySupplierBrowser()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);
    expect(find.text('No matching suppliers'), findsNothing);

    // Similar materials, capped and empty.
    f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/catalog/products/${id(2)}/similar'] =
        (_) => {'items': [], 'nextCursor': null, 'truncated': true};
    await tester.pumpWidget(_wrap(f, SimilarMaterials(productId: id(2))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);

    // Merchandising feed page, capped.
    f = _NeoFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.overrides['/api/v2/me/home/featured'] = (_) => {
          'items': [f.products.first],
          'nextCursor': null,
          'truncated': true,
        };
    await tester.pumpWidget(_wrap(
        f,
        HomeFeedPage(
            kind: 'featured',
            title: 'Featured Products',
            address: id(7),
            area: id(80))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);
    expect(find.text('More materials'), findsNothing);

    // Sourcing suggestions, capped and empty.
    f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/me/product-suggestions'] =
        (_) => {'items': [], 'nextCursor': null, 'truncated': true};
    await tester.pumpWidget(_wrap(f, const SuggestionsPage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);
    expect(find.text('No suggestions yet'), findsNothing);

    // RFQ material picker, capped and empty.
    f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/catalog/products'] =
        (_) => {'items': [], 'nextCursor': null, 'truncated': true};
    await tester.pumpWidget(_wrap(f, const MaterialPicker()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);
    expect(find.text('No materials found'), findsNothing);

    // Workspace notifications, capped and empty.
    f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/me/notifications'] = (_) => {
          'items': [],
          'nextCursor': null,
          'truncated': true,
          'unreadCount': 0,
        };
    await tester.pumpWidget(_wrap(f, const NotificationsPage()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);

    // Payment attempts, capped map page and empty.
    f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/orders/${id(9)}/payments'] =
        (_) => {'items': [], 'nextCursor': null, 'truncated': true};
    await tester.pumpWidget(_wrap(f, PaymentAttemptsPage(id(9))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);
    expect(find.text('No payment attempts yet'), findsNothing);

    // Shipments, capped map page and empty.
    f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/orders/${id(9)}/shipments'] =
        (_) => {'items': [], 'nextCursor': null, 'truncated': true};
    await tester.pumpWidget(_wrap(f, ShipmentsPage(id(9))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-items-disclosure')), findsOneWidget);
    expect(find.text('Preparing your delivery'), findsNothing);
  });

  testWidgets('options capped page discloses instead of ending silently',
      (tester) async {
    final f = _NeoFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.overrides['/api/v2/catalog/products/${id(2)}/options'] = (_) => {
          'items': [
            {...f.products.first, 'optionLabel': '50 kg'},
            {
              ...f.products.first,
              'id': id(22),
              'name': 'UltraTech Cement 25 kg',
              'optionLabel': '25 kg',
            },
          ],
          'nextCursor': null,
          'truncated': true,
        };
    await tester.pumpWidget(_wrap(f, ProductPage(f.products.first)));
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(const Key('more-items-disclosure')));
    expect(find.text('More sizes or types'), findsNothing);
  });

  testWidgets('corrupt cart is an error, malformed price is handled',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.cartItems = [
      {'listingId': id(12), 'quantity': '10', 'unitPrice': '390.00'}
    ];
    await tester.pumpWidget(_wrap(f, const CartPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your cart could not be read'), findsOneWidget);
    expect(find.text('Your cart is empty'), findsNothing);

    final g = CustomerFixture();
    addTearDown(g.dispose);
    g.session.chooseAddress(g.address);
    g.cartItems = [_cartItem(unitPrice: 'not-a-price')];
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_wrap(g, const CartPage()));
    await tester.pumpAndSettle();
    expect(find.text('Price unavailable'), findsOneWidget);
    expect(find.textContaining('cart price could not be read'), findsWidgets);
    final review = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Review checkout'));
    expect(review.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('canCheckout requires a chosen address', (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.cartItems = [_cartItem()];
    await tester.pumpWidget(_wrap(f, const CartPage()));
    await tester.pumpAndSettle();
    var review = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Review checkout'));
    expect(review.onPressed, isNull);
    expect(find.text('Choose delivery address'), findsOneWidget);

    f.session.chooseAddress(f.address);
    await tester.pumpAndSettle();
    review = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Review checkout'));
    expect(review.onPressed, isNotNull);
  });

  testWidgets('malformed saved attempt is cleared, never placed',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.cartItems = [_cartItem()];
    f.session.pendingCheckout = {
      'quoteId': id(15),
      'key': 'saved-key',
      'confirmationIds': [id(44), 42],
      'confirmationCount': 2,
    };
    await tester.pumpWidget(_wrap(f, const CartPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check previous order'));
    await tester.pumpAndSettle();
    expect(f.session.pendingCheckout, isNull);
    expect(find.textContaining('Saved checkout could not be verified'),
        findsOneWidget);
    expect(f.requests.where((r) => r.url.path.endsWith('/place')), isEmpty);
  });

  testWidgets('invalid quote disables Place with a clear message',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    final invalid = _quote()..['breakdown'] = {'suppliers': [], 'items': []};
    await tester.pumpWidget(_wrap(
        f,
        CheckoutPage(
            cartVersion: 3, initialQuote: invalid, initialAddressId: id(7))));
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(const Key('quote-invalid')));
    await _reveal(tester, find.textContaining('Place order'));
    final place = tester.widget<FilledButton>(find.ancestor(
        of: find.textContaining('Place order'),
        matching: find.byType(FilledButton)));
    expect(place.onPressed, isNull);
  });

  testWidgets('checkout site picker caps at 20 pages', (tester) async {
    final f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/me/sites'] = (r) {
      final cursor = r.url.queryParameters['cursor'];
      final n = cursor == null ? 0 : int.parse(cursor.substring(1));
      return {
        'items': [
          {
            'id': id(95),
            'name': 'Block A',
            'active': true,
            'addressAvailable': true,
            'addressId': id(7),
          }
        ],
        'nextCursor': 'c${n + 1}',
        'truncated': true,
      };
    };
    await tester.pumpWidget(_wrap(f, const CheckoutPage(cartVersion: 3)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New home site'));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('Link a construction site (optional)'));
    await tester.tap(find.text('Link a construction site (optional)'));
    await tester.pumpAndSettle();
    expect(
        f.requests.where((r) => r.url.path == '/api/v2/me/sites').length, 20);
    expect(find.textContaining('Could not load all sites'), findsOneWidget);
    expect(find.text('Choose a construction site'), findsNothing);
  });

  testWidgets('site without explicit addressAvailable is not eligible',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.sites = [
      {
        'id': id(95),
        'name': 'Unknown availability site',
        'active': true,
        'addressId': id(7),
      },
      {
        'id': id(96),
        'name': 'Verified site',
        'active': true,
        'addressAvailable': true,
        'addressId': id(7),
      },
    ];
    await tester.pumpWidget(_wrap(f, const CheckoutPage(cartVersion: 3)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New home site'));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('Link a construction site (optional)'));
    await tester.tap(find.text('Link a construction site (optional)'));
    await tester.pumpAndSettle();
    expect(find.text('Verified site'), findsOneWidget);
    expect(find.text('Unknown availability site'), findsNothing);
  });

  testWidgets('RFQ place guards double tap and empty order id', (tester) async {
    final f = _NeoFixture();
    addTearDown(f.dispose);
    f.overrides['/api/v2/rfqs/${id(18)}/quotes/${id(19)}/order'] =
        (_) => <String, dynamic>{};
    await tester.pumpWidget(_wrap(f,
        CheckoutPage(cartVersion: 0, rfqId: id(18), acceptedQuoteId: id(19))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New home site'));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('Place quoted order'));
    await tester.tap(find.text('Place quoted order'));
    await tester.tap(find.text('Place quoted order'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(f.requests.where((r) => r.url.path.endsWith('/order')).length, 1);
    expect(find.textContaining('Order not confirmed'), findsOneWidget);
  });

  testWidgets('language double-pick double-fail reverts to saved',
      (tester) async {
    SharedPreferences.setMockInitialValues({'splyzo_customer_language': 'en'});
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await tester.pumpWidget(SplyzoCustomerApp(
      session: f.session,
      promptForLocation: false,
      showLaunchArtwork: false,
      promptForLanguage: true,
      languageSaver:
          SerializedLanguageSaver((_) async => throw StateError('no save')),
    ));
    await tester.pumpAndSettle();
    // Saved English skips the picker; drive picks through the scope
    // callback the profile language row uses.
    final scope = tester
        .widget<SplyzoLanguageScope>(find.byType(SplyzoLanguageScope).first);
    scope.onLanguageChanged!(SplyzoLanguage.hindi);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<SplyzoLanguageScope>(find.byType(SplyzoLanguageScope).first)
            .language,
        SplyzoLanguage.english);
    scope.onLanguageChanged!(SplyzoLanguage.hinglish);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<SplyzoLanguageScope>(find.byType(SplyzoLanguageScope).first)
            .language,
        SplyzoLanguage.english,
        reason: 'second failure must not revert to the first unsaved pick');
  });

  testWidgets('From price only when options or offers exceed one',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    Future<void> pumpCard(Data product) async {
      await tester.pumpWidget(_wrap(
          f, SizedBox(width: 180, height: 340, child: ProductCard(product))));
      await tester.pumpAndSettle();
    }

    await pumpCard({...f.products.first, 'optionCount': 2, 'offerCount': 1});
    expect(find.textContaining('From ₹390'), findsOneWidget);
    await pumpCard({...f.products.first, 'optionCount': 1, 'offerCount': 2});
    expect(find.textContaining('From ₹390'), findsOneWidget);
    await pumpCard({...f.products.first, 'optionCount': 1, 'offerCount': 1});
    expect(find.textContaining('From ₹390'), findsNothing);
    expect(find.textContaining('₹390'), findsWidgets);
  });

  testWidgets('daily deal other sizes and unknown tax make no claim',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    Data deal({int options = 2, Object? tax}) => {
          'name': 'UltraTech Cement 50 kg',
          'supplierName': 'Shree Shyam Enterprises',
          'dealPrice': '350.00',
          'referencePrice': '390.00',
          'unitCode': 'BAG',
          'minOrderQty': '10',
          'maxOrderQty': '100',
          'endsAt': DateTime.now()
              .add(const Duration(days: 1))
              .toUtc()
              .toIso8601String(),
          'optionCount': options,
          if (tax != null) 'taxInclusive': tax,
        };
    await tester.pumpWidget(_wrap(
        f,
        ListView(children: [
          DailyDealCard(deal: deal(), address: id(7), area: id(80))
        ])));
    await tester.pumpAndSettle();
    expect(find.textContaining('Other sizes or types are available'),
        findsOneWidget);
    expect(find.text('Tax included'), findsNothing);
    expect(find.text('Tax calculated at checkout'), findsNothing);

    await tester.pumpWidget(_wrap(
        f,
        ListView(children: [
          DailyDealCard(
              deal: deal(options: 1, tax: false), address: id(7), area: id(80))
        ])));
    await tester.pumpAndSettle();
    expect(find.textContaining('Other sizes or types'), findsNothing);
    expect(find.text('Tax calculated at checkout'), findsOneWidget);
  });

  testWidgets('location area matches disclose beyond five', (tester) async {
    for (final count in [5, 6]) {
      final f = _NeoFixture();
      addTearDown(f.dispose);
      f.overrides['/api/v2/delivery/cities'] = (_) => paged([
            {'id': id(8), 'name': 'Hyderabad'}
          ]);
      f.overrides['/api/v2/delivery/areas'] = (_) => paged([
            for (var i = 1; i <= count; i++)
              {
                'id': id(80 + i),
                'name': 'Area $i',
                'postalCodes': ['50000$i'],
              }
          ]);
      await tester.pumpWidget(MaterialApp(
        theme: customerTheme(),
        home: Scaffold(
          body: DeliveryLocationDialog(
            api: f.api,
            signedIn: true,
            lookup: () async => {
              'city': 'Hyderabad',
              'locality': 'Area',
              'postalCode': '',
              'latitude': '17.430000',
              'longitude': '78.410000',
              'gpsAccuracyM': '10.0',
              'gpsCapturedAt': '2026-12-28T00:00:00Z',
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use current location'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('area-matches-truncated')),
          count > 5 ? findsOneWidget : findsNothing,
          reason: '$count areas');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
