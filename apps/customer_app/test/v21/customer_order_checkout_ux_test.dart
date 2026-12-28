import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:customer_app/v21/customer_checkout.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:customer_app/v21/customer_orders.dart';

import 'customer_fixture.dart';

Future<void> showPage(WidgetTester tester, CustomerFixture fixture, Widget page,
    {Size size = const Size(393, 852), double scale = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(CustomerScope(
    session: fixture.session,
    child: MaterialApp(
      theme: customerTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: page),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'long order reference is compact with exact reference accessible at narrow width',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    const reference = 'BT-2026-012345678901234567890123456';
    f.order['publicNumber'] = reference;
    f.order['paymentStatus'] = 'NOT_STARTED';
    await showPage(tester, f, OrderPage(id(9)),
        size: const Size(320, 640), scale: 1.5);
    expect(find.byKey(const Key('order-display-reference')), findsOneWidget);
    expect(find.text(shortOrderNumber(f.order)), findsOneWidget);
    expect(find.text(reference), findsNothing);
    expect(find.text('Payment required'), findsOneWidget);
    await tester.tap(find.byTooltip('Full order reference'));
    await tester.pumpAndSettle();
    expect(find.text(reference), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'unpaid order only shows eligible actions with no empty history links',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.order['paymentStatus'] = 'NOT_STARTED';
    await showPage(tester, f, OrderPage(id(9)));
    await reveal(tester, find.text('Get help with this order'));
    await reveal(tester, find.text('Cancel unpaid order'));
    expect(find.text('Review payment attempts'), findsNothing);
    expect(find.text('Refund status'), findsNothing);
    expect(find.text('Return requests'), findsNothing);
    expect(find.text('Invoices & credit notes'), findsNothing);
    expect(find.text('Review items for reorder'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'paid delivered order exposes actual refunds and returns without cancellation',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.order['status'] = 'FULFILLED';
    f.order['paymentStatus'] = 'CAPTURED';
    (f.order['suppliers'] as List).first['status'] = 'DELIVERED';
    f.orderRefunds = [
      {'id': id(40), 'status': 'REQUESTED', 'amountPaise': '10000'}
    ];
    f.orderReturns = [
      {'id': id(41), 'status': 'REQUESTED'}
    ];
    f.orderInvoices = [
      {'id': id(42), 'invoiceNumber': 'INV-1'}
    ];
    f.paymentAttempts = [
      {
        'id': id(43),
        'status': 'CAPTURED',
        'amountPaise': '395000',
        'paymentMethod': 'UPI'
      }
    ];
    await showPage(tester, f, OrderPage(id(9)));
    await reveal(tester, find.text('Refund status'));
    await reveal(tester, find.text('Return requests'));
    await reveal(tester, find.text('Invoices & credit notes'));
    await reveal(tester, find.text('Review items for reorder'));
    expect(find.text('Cancel unpaid order'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'active payment cannot expose unpaid cancellation; reconciled failed attempt can',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.order['paymentStatus'] = 'NOT_CAPTURED';
    f.paymentAttempts = [
      {'id': id(44), 'status': 'AUTHORIZED'}
    ];
    await showPage(tester, f, OrderPage(id(9)));
    await reveal(tester, find.text('Review payment attempts'));
    expect(find.text('Cancel unpaid order'), findsNothing);
    f.paymentAttempts = [
      {'id': id(44), 'status': 'FAILED'}
    ];
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Cancel unpaid order'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'payment history 404 is not mistaken for an empty history and retry reloads',
      (tester) async {
    final f = CustomerFixture()..paymentHistoryUnavailable = true;
    addTearDown(f.dispose);
    await showPage(tester, f, PaymentAttemptsPage(id(9)));
    expect(find.text('Payment attempts unavailable'), findsOneWidget);
    expect(find.text('No payment attempts yet'), findsNothing);
    expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
    f.paymentHistoryUnavailable = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No payment attempts yet'), findsOneWidget);
    expect(f.requests.where((r) => r.url.path.endsWith('/payments')).length, 2);
    f.paymentAttempts = [
      {
        'id': id(44),
        'status': 'FAILED',
        'paymentMethod': 'UPI',
        'amountPaise': '395000'
      }
    ];
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('No payment attempts yet'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'checkout shows one next-step price action, then spaced final actions',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await showPage(tester, f, const CheckoutPage(cartVersion: 3),
        size: const Size(320, 680));
    await reveal(tester, find.text('New home site'));
    await tester.tap(find.text('New home site'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Check delivery & final price'));
    expect(find.text('Place order · ₹3,950'), findsNothing);
    await tester.tap(find.text('Check delivery & final price'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Place order · ₹3,950'));
    expect(find.text('Check delivery & final price'), findsNothing);
    final fresh = find.widgetWithText(TextButton, 'Check a new price');
    final place = find.widgetWithText(FilledButton, 'Place order · ₹3,950');
    expect(fresh, findsOneWidget);
    expect(place, findsOneWidget);
    expect(tester.getTopLeft(place).dy - tester.getBottomLeft(fresh).dy,
        greaterThanOrEqualTo(12));
    await tester.tap(find.text('Check a new price'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Check delivery & final price'));
    expect(find.text('Place order · ₹3,950'), findsNothing);
    expect(f.requests.where((r) => r.url.path.endsWith('/place')), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unsupported delivery keeps cart and opens real quotation screen',
      (tester) async {
    final f = CustomerFixture()..freightUnavailable = true;
    addTearDown(f.dispose);
    await f.api.setLine(id(12), '10', 3, addressId: id(99));
    await showPage(tester, f, const CheckoutPage(cartVersion: 4));
    await reveal(tester, find.text('New home site'));
    await tester.tap(find.text('New home site'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Check delivery & final price'));
    await tester.tap(find.text('Check delivery & final price'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Request a freight quote'));
    expect(find.text('Delivery price needs confirmation'), findsOneWidget);
    expect(find.text('Place order · ₹3,950'), findsNothing);
    expect(f.cartItems.single['quantity'], '10');
    await tester.tap(find.text('Request a freight quote'));
    await tester.pumpAndSettle();
    expect(find.text('Request a quotation'), findsOneWidget);
    expect(find.text('Add material'), findsOneWidget);
    expect(f.requests.where((r) => r.url.path.endsWith('/place')), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
