import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:customer_app/v21/customer_api.dart' show Data;
import 'package:customer_app/v21/customer_app.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_checkout.dart';
import 'package:customer_app/v21/customer_orders.dart';
import 'package:customer_app/v21/customer_workspace.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'customer_fixture.dart';

Future<void> fonts() async {
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
  for (final entry in {
    'packages/kraveo_ui/Jakarta': 'PlusJakartaSans.ttf',
    'packages/kraveo_ui/Bricolage': 'BricolageGrotesque.ttf',
  }.entries) {
    final loader = FontLoader(entry.key)
      ..addFont(
        rootBundle.load('packages/kraveo_ui/assets/fonts/${entry.value}'),
      );
    await loader.load();
  }
}

Future<void> page(
  WidgetTester t,
  CustomerFixture f,
  Widget child, {
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    CustomerScope(
      session: f.session,
      child: MaterialApp(
        theme: customerTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
          ),
          child: child,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> capture(WidgetTester t, String name) async {
  final dir = Platform.environment['SPLYZO_CUSTOMER_CAPTURE_DIR'];
  if (dir == null) return;
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  final image = await boundary.toImage(pixelRatio: 2);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await Directory(dir).create(recursive: true);
  await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  image.dispose();
}

void main() {
  setUpAll(fonts);
  testWidgets(
    'home uses catalog and supplier directory, and offers add an exact minimum quantity to cart',
    (t) async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      // Real flow: prices/offers/ADD are address-scoped, so a delivery
      // address is chosen before shopping (guest global price is hidden).
      f.session.chooseAddress(f.address);
      await page(t, f, const Scaffold(body: SafeArea(child: CustomerHome())));
      expect(find.textContaining('Good materials'), findsWidgets);
      // Supplier strip is below the products in the lazy home list:
      // scroll to it so it builds and loads the directory, then back.
      await t.scrollUntilVisible(
        find.text('Your material partners'),
        400,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await t.pumpAndSettle();
      expect(
        f.requests.any((r) => r.url.path == '/api/v2/catalog/suppliers'),
        isTrue,
      );
      await t.scrollUntilVisible(
        find.text('UltraTech Cement 50 kg'),
        -400,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await t.ensureVisible(find.text('UltraTech Cement 50 kg').first);
      await t.pumpAndSettle();
      await t.tap(find.text('UltraTech Cement 50 kg').first);
      await t.pumpAndSettle();
      // Single eligible offer auto-selects; if the supplier list is shown
      // instead, pick the supplier explicitly like a user would.
      if (find.text('Add to cart').evaluate().isEmpty) {
        final tile = find.byKey(ValueKey('select-offer-${id(12)}'));
        await t.scrollUntilVisible(tile, 300,
            scrollable: find
                .byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                )
                .first);
        await t.ensureVisible(tile);
        await t.pumpAndSettle();
        await t.tap(tile);
        await t.pumpAndSettle();
      }
      expect(find.text('Add to cart').hitTestable(), findsOneWidget);
      expect(find.text('Quantity: 10'), findsOneWidget);
      await t.scrollUntilVisible(
        find.byTooltip('Increase quantity'),
        400,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      expect(find.text('10'), findsOneWidget);
      await t.drag(find.byType(ListView).last, const Offset(0, -700));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Add to cart'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add to cart'));
      await t.pumpAndSettle();
      expect(f.cartItems.single['quantity'], '10');
      expect(f.version, 4);
      expect(find.text('Review checkout'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('existing offer quantity is never silently replaced', (t) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await f.api.setLine(id(12), '25', 3, addressId: id(99));
    await page(
        t,
        f,
        Scaffold(
            body: OfferCard({
          'id': id(12),
          'supplierName': 'Shree Shyam Enterprises',
          'unitCode': 'BAG',
          'unitPrice': '390.00',
          'minOrderQty': '10',
          'stepQty': '5',
          'maxOrderQty': '1000',
          'taxInclusive': true,
        })));
    int cartWrites() => f.requests
        .where((r) => r.url.path.startsWith('/api/v2/cart/lines/'))
        .length;

    Future<void> openQuantity() async {
      await t.tap(find.text('Add to cart'));
      await t.pump();
      // The action stays busy while the modal awaits a result. Settle only
      // the route transition, not the intentionally indeterminate spinner.
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(QuantitySheet), findsOneWidget);
      expect(
        t.widget<TextFormField>(find.byType(TextFormField)).controller!.text,
        '25',
      );
    }

    expect(cartWrites(), 1);
    await openQuantity();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(QuantitySheet), findsNothing);
    expect(find.text('Add to cart').hitTestable(), findsOneWidget);
    expect(f.cartItems.single['quantity'], '25');
    expect(f.version, 4);
    expect(cartWrites(), 1);
    await openQuantity();
    await t.enterText(find.byType(TextFormField), '17');
    await t.pump();
    await t.ensureVisible(find.text('Save quantity'));
    await t.tap(find.text('Save quantity'));
    await t.pump();
    expect(find.byType(QuantitySheet), findsOneWidget);
    expect(find.text('Start at 10 and add 5 bag at a time.'), findsOneWidget);
    expect(f.cartItems.single['quantity'], '25');
    expect(f.version, 4);
    expect(cartWrites(), 1);
    await t.enterText(find.byType(TextFormField), '30');
    await t.pump();
    expect(f.cartItems.single['quantity'], '25');
    expect(cartWrites(), 1);
    await t.ensureVisible(find.text('Save quantity'));
    await t.tap(find.text('Save quantity'));
    await t.pumpAndSettle();
    expect(find.byType(QuantitySheet), findsNothing);
    expect(f.cartItems.single['quantity'], '30');
    expect(f.version, 5);
    expect(cartWrites(), 2);
    expect(find.text('Review checkout'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('failed handover exposes the existing shipment support case', (
    t,
  ) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.shipments = [
      {
        'id': id(91),
        'shipmentNumber': 'SH-REJECTED',
        'status': 'FAILED',
        'deliveredAt': null,
        'failureReview': {
          'caseId': id(92),
          'caseNumber': 'SUP-SH-91',
          'disposition': 'LEAVE_UNDELIVERED',
        },
        'items': [
          {'deliveredQty': '0', 'rejectedQty': '10'}
        ],
        'events': <Data>[],
      }
    ];
    f.shipmentSupportCase = {
      'id': id(92),
      'subject': 'All materials rejected: SH-REJECTED',
      'status': 'IN_PROGRESS',
      'messages': <Data>[],
    };
    await page(t, f, ShipmentsPage(id(90)));
    expect(find.text('All materials rejected. No delivery recorded.'),
        findsOneWidget);
    expect(find.text('Accepted: 0 · Rejected: 10'), findsOneWidget);
    expect(find.text('Support case: SUP-SH-91'), findsOneWidget);
    expect(
        find.text(
            'Reviewed: rejected quantities remain undelivered. Contact Support for separate financial review.'),
        findsOneWidget);
    expect(find.text('Get delivery confirmation code'), findsNothing);
    final action = find.text('Open shipment support case');
    await t.ensureVisible(action);
    await t.tap(action);
    await t.pumpAndSettle();
    expect(find.text('All materials rejected: SH-REJECTED'), findsOneWidget);
    expect(
      f.requests.any((r) => r.url.path == '/api/v2/support/cases/${id(92)}'),
      isTrue,
    );
    expect(t.takeException(), isNull);
  });

  for (final scenario in [
    'CANCELLED',
    'PLANNED',
    'OUT_FOR_DELIVERY',
    'DELIVERED',
    'FAILED',
    'MISSING',
    'MISMATCHED',
    'UNKNOWN',
  ]) {
    testWidgets('replacement tracking reflects $scenario', (t) async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      f.shipments = [
        {
          'id': id(91),
          'shipmentNumber': 'SH-REJECTED',
          'status': 'FAILED',
          'failureReview': {
            'caseId': id(92),
            'caseNumber': 'SUP-SH-91',
            'disposition': 'REPLACE',
            'replacementShipmentId': id(93),
            'note': 'Private staff note',
            'custody': 'Private custody note',
          },
          'items': [
            {'deliveredQty': '0', 'rejectedQty': '10'}
          ],
          'events': <Data>[],
        },
        if (scenario != 'MISSING')
          {
            'id': id(93),
            'shipmentNumber': 'SH-REPLACEMENT',
            'status': scenario == 'MISMATCHED' ? 'PLANNED' : scenario,
            'replacementForShipmentId':
                scenario == 'MISMATCHED' ? id(94) : id(91),
            'events': <Data>[],
          },
      ];
      await page(t, f, ShipmentsPage(id(90)));
      final message = find.text(switch (scenario) {
        'CANCELLED' =>
          'Replacement cancelled. Contact Support with your case reference for next steps.',
        'PLANNED' =>
          'Replacement is being prepared. Check shipment tracking for updates.',
        'OUT_FOR_DELIVERY' =>
          'Replacement is on its way. Track the linked shipment here.',
        'DELIVERED' =>
          'Replacement delivered. Check the recorded delivery details.',
        'FAILED' =>
          'Replacement needs further review. Check the shipment and contact Support.',
        _ =>
          'Replacement status unavailable. Refresh shipment tracking or contact Support.',
      });
      await t.ensureVisible(message);
      await t.pumpAndSettle();
      expect(message.hitTestable(), findsOneWidget);
      expect(find.text('Support case: SUP-SH-91'), findsOneWidget);
      expect(find.text('Accepted: 0 · Rejected: 10'), findsOneWidget);
      expect(find.textContaining('Private staff note'), findsNothing);
      expect(find.textContaining('Private custody note'), findsNothing);
      expect(find.text('Open shipment support case'), findsOneWidget);
      if (scenario != 'MISSING') {
        final card = find.text('SH-REPLACEMENT');
        await t.scrollUntilVisible(card, 150);
        await t.pumpAndSettle();
      }
      final otp = find.text('Get delivery confirmation code');
      if (scenario == 'OUT_FOR_DELIVERY') {
        await t.ensureVisible(otp);
        await t.pumpAndSettle();
        expect(otp.hitTestable(), findsOneWidget);
      } else {
        expect(otp, findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'cart steppers persist quantity and use the returned cart version',
    (t) async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      await f.api.setLine(id(12), '10', 3, addressId: id(99));
      f.session.chooseAddress(f.address);
      await page(
        t,
        f,
        const CartPage(),
        size: const Size(320, 740),
        scale: 1.4,
      );
      await t.ensureVisible(find.byTooltip('Increase quantity'));
      await t.tap(find.byTooltip('Increase quantity'));
      await t.pumpAndSettle();
      expect(f.cartItems.single['quantity'], '15');
      expect(find.text('15 bag'), findsOneWidget);
      await t.ensureVisible(find.text('15 bag'));
      await t.tap(find.text('15 bag'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), '17');
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Save quantity'));
      await t.tap(find.text('Save quantity'));
      await t.pumpAndSettle();
      expect(f.version, 5);
      expect(find.text('Start at 10 and add 5 bag at a time.'), findsOneWidget);
      await t.enterText(find.byType(TextFormField), '25');
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Save quantity'));
      await t.tap(find.text('Save quantity'));
      await t.pumpAndSettle();
      expect(f.cartItems.single['quantity'], '25');
      expect(f.version, 6);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'staging commission error never displays false order confirmation',
    (t) async {
      final f = CustomerFixture(
        origin: 'https://buildto-v21-staging.onrender.com',
        commissionBlocked: true,
      );
      addTearDown(f.dispose);
      await page(t, f, const CheckoutPage(cartVersion: 3));
      await t.tap(find.text('New home site'));
      await t.pumpAndSettle();
      final check = find.text('Check delivery & final price');
      await t.ensureVisible(check);
      await t.tap(check);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('STAGING PREVIEW'), findsNothing);
      expect(find.text('Order placed'), findsNothing);
      expect(
        find.text('Checkout is temporarily unavailable. Your cart is saved.'),
        findsOneWidget,
      );
      expect(
        f.requests.where((request) => request.url.path.endsWith('/place')),
        isEmpty,
      );
      expect(find.text('Checkout'), findsOneWidget);
    },
  );

  testWidgets('address form submits an Indian number without coordinates', (
    t,
  ) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await page(t, f, const AddressEditor());
    expect(find.textContaining('Latitude'), findsNothing);
    await t.tap(find.text('Delivery city *'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hyderabad').last);
    await t.pumpAndSettle();
    final labels = {
      'Address label': 'Home site',
      'Recipient name': 'Customer Test',
      'Mobile number': '98765 43210',
      'Building, plot or street': '12 Market Street',
      'Area or locality': 'Kondapur',
      'PIN code': '500084',
    };
    for (final entry in labels.entries) {
      final input = find.ancestor(
        of: find.widgetWithText(RequiredLabel, '${entry.key} *'),
        matching: find.byType(TextFormField),
      );
      if (input.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          input,
          110,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await t.ensureVisible(input);
      await t.enterText(input, entry.value);
      await t.pump();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    final save = find.text('Save address');
    await t.ensureVisible(save);
    await t.tap(save);
    await t.pumpAndSettle();
    final request = f.requests.lastWhere((request) => request.method == 'POST');
    final body = jsonDecode(request.body) as Map;
    expect(body['phoneE164'], '+919876543210');
    expect(body.containsKey('latitude'), isFalse);
    expect(body.containsKey('longitude'), isFalse);
  });

  testWidgets(
    'cart checkout previews server total and places once with an idempotency key',
    (t) async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      await f.api.setLine(id(12), '10', 3, addressId: id(99));
      // Checkout requires a chosen delivery address.
      f.session.chooseAddress(f.address);
      await page(t, f, const CartPage());
      await t.tap(find.text('Review checkout'));
      await t.pumpAndSettle();
      await t.tap(find.text('New home site'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Check delivery & final price'),
        300,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await t.tap(find.text('Check delivery & final price'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Place order · ₹3,950'),
        300,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await t.tap(find.text('Place order · ₹3,950'));
      await t.pumpAndSettle();
      final placement =
          f.requests.where((r) => r.url.path.endsWith('/place')).toList();
      expect(placement.length, 1);
      expect(placement.single.headers['idempotency-key'], isNotEmpty);
      expect(find.text('SP-2026-1042'), findsOneWidget);
      expect(find.text('Payment being verified'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('review picker excludes reviewed and undelivered suppliers',
      (t) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.order['suppliers'] = [
      {
        'id': id(10),
        'supplierName': 'Reviewed shop',
        'status': 'DELIVERED',
        'reviewStatus': 'PENDING',
      },
      {
        'id': id(14),
        'supplierName': 'Eligible shop',
        'status': 'DELIVERED',
        'reviewStatus': null,
      },
      {
        'id': id(15),
        'supplierName': 'Undelivered shop',
        'status': 'PENDING',
        'reviewStatus': null,
      },
    ];
    await page(t, f, ReviewPage(orderId: id(9), suppliers: const []));
    expect(find.text('Reviewed shop'), findsOneWidget);
    expect(find.text('Review submitted · PENDING'), findsOneWidget);
    expect(find.text('Undelivered shop'), findsNothing);
    final picker = t.widget<DropdownButton<String>>(
      find.byType(DropdownButton<String>),
    );
    expect(picker.items!.map((item) => item.value).toList(), [id(14)]);
    expect(find.text('Submit review'), findsOneWidget);
    (f.order['suppliers'] as List)[1]['reviewStatus'] = 'PUBLISHED';
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    expect(find.text('Review submitted · PUBLISHED'), findsOneWidget);
    expect(find.text('No new reviews available'), findsOneWidget);
    expect(find.text('Submit review'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('support sends the actual backend message field', (t) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await page(t, f, ConversationPage(id(16)));
    await t.enterText(
      find.byType(TextField),
      'Please confirm the delivery date.',
    );
    await t.ensureVisible(find.text('Send reply'));
    await t.tap(find.text('Send reply'));
    await t.pumpAndSettle();
    expect(
      f.requests.lastWhere((r) => r.url.path.endsWith('/messages')).body,
      contains('"message":"Please confirm the delivery date."'),
    );
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'sign-out disposes private detail routes and clears saved address',
    (t) async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(SplyzoCustomerApp(session: f.session));
      await t.pumpAndSettle();
      await t.tap(find.text('Orders'));
      await t.pumpAndSettle();
      await t.tap(find.text('SP-2026-1042'));
      await t.pumpAndSettle();
      expect(find.text('Order details'), findsOneWidget);
      f.session.chooseAddress(f.address);
      await f.session.signOut();
      await t.pumpAndSettle();
      expect(find.text('Order details'), findsNothing);
      expect(f.session.user, isNull);
      expect(f.session.address, isNull);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'home, cart and order screens render at phone sizes with large text',
    (t) async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      await f.api.setLine(id(12), '10', 3, addressId: id(99));
      for (final child in [
        const Scaffold(body: SafeArea(child: CustomerHome())),
        const CartPage(),
        OrderPage(id(9)),
        const Scaffold(body: ProfilePage()),
      ]) {
        await page(t, f, child, size: const Size(320, 740), scale: 1.4);
        expect(t.takeException(), isNull);
      }
    },
  );
  testWidgets(
    'category departments and long product prices fit narrow screens',
    (t) async {
      final fixture = CustomerFixture();
      addTearDown(fixture.dispose);
      final categories = [
        {'id': id(3), 'slug': 'tmt-steel-rebars', 'name': 'TMT Steel & Rebars'},
        {'id': id(5), 'slug': 'steel-tmt-bars', 'name': 'Steel & TMT Bars'},
        {
          'id': id(6),
          'slug': 'ready-mix-concrete',
          'name': 'Structural Ready Mix Concrete',
        },
      ];
      String? selection;
      for (final scale in [1.0, 1.4, 2.0]) {
        await page(
          t,
          fixture,
          Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                CategoryGrid(
                  categories: categories,
                  selected: selection,
                  onChanged: (value) => selection = value,
                ),
                ProductGrid(
                  products: [
                    for (final product in fixture.products)
                      {
                        ...product,
                        'fromPrice': '12345678.9876',
                        'fromUnit': 'CUBIC METRE',
                      },
                  ],
                  empty: '',
                ),
              ],
            ),
          ),
          size: const Size(320, 740),
          scale: scale,
        );
        expect(find.text('Steel & rebar'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.tap(find.text('Steel & rebar'));
        await t.pumpAndSettle();
        await t.tap(find.text('Steel & TMT Bars'));
        await t.pumpAndSettle();
        expect(selection, id(5));
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets('bulk request opens and invites a chosen supplier', (t) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await page(t, f, NewRfqPage(product: f.products.first));
    await t.tap(find.text('Add material'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('BAG'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    await t.tap(find.text('Saved delivery address *'));
    await t.pumpAndSettle();
    await t.tap(find.text('New home site · 500033').last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Shree Shyam Enterprises'));
    await t.tap(find.text('Shree Shyam Enterprises'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Send to suppliers'));
    await t.tap(find.text('Send to suppliers'));
    await t.pumpAndSettle();
    final request = f.requests.firstWhere(
      (r) => r.url.path == '/api/v2/rfqs' && r.method == 'POST',
    );
    expect(jsonDecode(request.body)['siteSnapshot']['postalCode'], '500033');
    expect(jsonDecode(request.body)['items'].single['quantity'], '10');
    expect(
      f.requests.any((r) => r.url.path == '/api/v2/rfqs/${id(18)}/open'),
      isTrue,
    );
    expect(
      f.requests.any(
        (r) => r.url.path == '/api/v2/rfqs/${id(18)}/invitations/${id(6)}',
      ),
      isTrue,
    );
    expect(find.text('Waiting for supplier quotations'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('capture home cart and order UI using isolated fixtures', (
    t,
  ) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await f.api.setLine(id(12), '10', 3, addressId: id(99));
    for (final entry in <String, Widget>{
      'customer-home': const CustomerShell(),
      'customer-cart': const CartPage(),
      'customer-order': OrderPage(id(9)),
      'customer-notifications': const NotificationsPage(),
    }.entries) {
      await page(
        t,
        f,
        RepaintBoundary(key: const ValueKey('capture'), child: entry.value),
      );
      await t.runAsync(() => capture(t, entry.key));
      expect(t.takeException(), isNull);
    }
  });
}
