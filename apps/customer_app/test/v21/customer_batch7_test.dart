import 'dart:async';

import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_app.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:customer_app/v21/customer_location.dart';
import 'package:customer_app/v21/customer_orders.dart';
import 'package:customer_app/v21/customer_reference_home.dart';
import 'package:customer_app/v21/customer_session.dart';
import 'package:customer_app/v21/customer_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

import 'customer_fixture.dart';

Widget _wrap(CustomerFixture fixture, Widget child,
        {SplyzoLanguage language = SplyzoLanguage.english}) =>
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

Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

class _FailingPrefsStore extends SharedPreferencesStorePlatform {
  @override
  Future<Map<String, Object>> getAll() async => <String, Object>{};
  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
  @override
  Future<bool> remove(String key) async => true;
  @override
  Future<bool> clear() async => true;
}

void main() {
  test('typed page() fails when nextCursor is missing', () {
    expect(() => page({'items': []}), throwsA(isA<CustomerProblem>()));
    expect(() => page({'items': [], 'nextCursor': ''}),
        throwsA(isA<CustomerProblem>()));
    final ok = page({
      'items': [
        {'id': id(1)}
      ],
      'nextCursor': null
    });
    expect(ok.items.single['id'], id(1));
    expect(ok.nextCursor, isNull);
  });

  testWidgets('paged list dedupes and stops on repeated cursor',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CustomerPagedList(
          loadPage: (cursor) async {
            calls++;
            if (cursor == null) {
              return CustomerPage([
                {'id': id(1), 'name': 'One'}
              ], 'c1');
            }
            // Same item again + same cursor again: must dedupe and stop.
            return CustomerPage([
              {'id': id(1), 'name': 'One'},
              {'id': id(2), 'name': 'Two'},
            ], 'c1');
          },
          itemBuilder: (item) => Text(field(item, 'name')),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
    await tester.tap(find.byKey(const Key('customer-load-more')));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);
    expect(find.byKey(const Key('customer-load-more')), findsNothing);
    expect(calls, 2);
  });

  test('notices localise support, refund and sourcing real payloads', () {
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    Data notice(String event, {String deepLink = '', Data extra = const {}}) =>
        {
          'title': 'English server title',
          'body': 'English server body',
          'deepLink': deepLink,
          'payload': {'eventType': event, ...extra},
        };
    for (final event in [
      'ADMIN_SUPPORT_MESSAGE',
      'ADMIN_SUPPORT_ASSIGNED',
      'ADMIN_SUPPORT_IN_PROGRESS',
      'ADMIN_SUPPORT_WAITING_CUSTOMER',
      'ADMIN_SUPPORT_RESOLVED',
      'ADMIN_SUPPORT_CLOSED',
      'REFUND_INDEPENDENTLY_APPROVED',
      'RAZORPAY_REFUND_PROCESSED_CONFIRMED',
      'RAZORPAY_REFUND_PENDING',
      'RAZORPAY_REFUND_MANUAL_REVIEW',
    ]) {
      final text = customerNotificationText(notice(event), hi);
      expect(text.title, isNot('English server title'), reason: event);
      expect(text.body, isNot('English server body'), reason: event);
    }
    final sourced = customerNotificationText(
        notice('SOURCING_SOURCED', deepLink: '/product-suggestions/${id(3)}'),
        hi);
    expect(sourced.title, hi.sourcingSourcedTitle);
    final legacy = customerNotificationText({
      'title': 'Product suggestion under review',
      'body': 'x',
      'deepLink': '/product-suggestions/${id(3)}',
      'payload': {'sourcingRequestId': id(3), 'status': 'UNDER_REVIEW'},
    }, hi);
    expect(legacy.title, hi.sourcingReviewTitle);
  });

  test('deep link labels match target and checkout validates quoteId', () {
    const en = SplyzoStrings(SplyzoLanguage.english);
    expect(
        customerDeepLinkTarget(
                '/support/cases/${id(16)}', {'caseId': id(16)}, en)
            ?.label,
        en.viewSupport);
    expect(
        customerDeepLinkTarget('/product-suggestions/${id(3)}',
                {'sourcingRequestId': id(3)}, en)
            ?.label,
        en.viewSuggestion);
    final checkout =
        customerDeepLinkTarget('/checkouts/${id(15)}', {'quoteId': id(15)}, en);
    expect(checkout?.label, en.continueCheckout);
    expect(checkout?.page, isA<CheckoutEntryPage>());
    expect(
        customerDeepLinkTarget('/checkouts/${id(15)}', {'quoteId': id(9)}, en),
        isNull);
    expect(
        customerDeepLinkTarget(
            '/support/cases/${id(16)}', {'caseId': id(9)}, en),
        isNull);
  });

  testWidgets('COD child row states with exact BigInt money', (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    const huge = '900719925474099300'; // beyond double precision
    await tester.pumpWidget(_wrap(
        fixture,
        ListView(children: [
          CodChildRow({
            'codStatus': 'DUE',
            'codCollectionDuePaise': huge,
            'codObligationAmountPaise': huge,
          }),
          CodChildRow({
            'codStatus': 'RECORDED',
            'codRecorded': true,
            'codObligationAmountPaise': '395000',
          }),
          CodChildRow({
            'codStatus': 'VERIFIED',
            'codVerified': true,
            'codObligationAmountPaise': '395000',
          }),
          CodChildRow({
            'codStatus': 'NO_CASH_DUE',
            'codCollectionDuePaise': '0',
          }),
          const CodChildRow({'status': 'PENDING'}),
        ])));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹9,00,71,99,25,47,40,993'), findsOneWidget);
    expect(find.textContaining('cash recorded'), findsOneWidget);
    expect(find.textContaining('cash payment confirmed'), findsOneWidget);
    expect(find.textContaining('No cash due'), findsOneWidget);
  });

  testWidgets('ADD sheet exact amounts and backend ordering', (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    final product = <String, dynamic>{
      ...fixture.products.first,
      'eligibleOffers': [
        {
          'listingId': id(21),
          'supplierId': id(22),
          'supplierName': 'First Supplier',
          'unitPrice': '390.00',
          'unitCode': 'BAG',
          'minOrderQty': '1',
          'deliveryFeePaise': '5000',
          'minimumPaise': '10000',
        },
        {
          'listingId': id(23),
          'supplierId': id(24),
          'supplierName': 'Second Supplier',
          'unitPrice': '395.50',
          'unitCode': 'BAG',
          'minOrderQty': '1',
          'deliveryFeePaise': '0',
          'minimumPaise': '0',
        },
      ],
    };
    await tester.pumpWidget(_wrap(fixture,
        SizedBox(width: 180, height: 340, child: ProductCard(product))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('add-${id(2)}')));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹390 / bag'), findsOneWidget);
    expect(find.textContaining('Delivery charge: ₹50'), findsOneWidget);
    expect(find.textContaining('Minimum order: ₹100'), findsOneWidget);
    expect(find.textContaining('₹395.50 / bag'), findsOneWidget);
    expect(tester.getTopLeft(find.text('First Supplier')).dy,
        lessThan(tester.getTopLeft(find.text('Second Supplier')).dy));
  });

  testWidgets('notification badge 0, 99 and 100', (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    for (final (count, label) in [(0, null), (99, '99'), (100, '99+')]) {
      fixture.unreadCount = count;
      await tester.pumpWidget(_wrap(fixture,
          NotificationBellButton(key: ValueKey(count), onPressed: () {})));
      await tester.pumpAndSettle();
      if (label == null) {
        expect(find.text('0'), findsNothing);
      } else {
        expect(find.text(label), findsOneWidget, reason: '$count');
      }
    }
  });

  testWidgets('GPS accuracy 500 saved with consent, 501 not saved',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    for (final accuracy in ['500.0', '501.0']) {
      DeliveryLocationChoice? result;
      await tester.pumpWidget(MaterialApp(
        theme: customerTheme(),
        home: Scaffold(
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
                      'gpsAccuracyM': accuracy,
                      'gpsCapturedAt': '2026-12-28T00:00:00Z',
                    },
                  ),
                );
              },
              child: Text('Open $accuracy'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open $accuracy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use current location'));
      await tester.pumpAndSettle();
      if (accuracy == '500.0') {
        expect(find.byKey(const Key('gps-consent-switch')), findsOneWidget);
      }
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(result?.draft?.containsKey('latitude'), accuracy == '500.0',
          reason: accuracy);
    }
  });

  testWidgets('banner matrix 320px scales 1, 1.3, 2 no overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final scale in [1.0, 1.3, 2.0]) {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
              size: const Size(320, 700), textScaler: TextScaler.linear(scale)),
          child: const Scaffold(
              body: SingleChildScrollView(child: SplyzoReferenceBanner())),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'scale $scale');
      final trust = tester.widget<Text>(find.text('Verified suppliers'));
      expect(trust.style!.fontSize, greaterThanOrEqualTo(11));
      expect(trust.style!.color, Colors.white);
      final title = tester
          .widget<Text>(find.text('Building materials from trusted suppliers'));
      expect(title.style!.color, Colors.white);
    }
  });

  testWidgets('reorder conflict re-fetches and re-confirms once',
      (tester) async {
    final fixture = CustomerFixture()..reorderConflictOnce = true;
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    fixture.order['status'] = 'FULFILLED';
    fixture.order['paymentStatus'] = 'CAPTURED';
    await tester.pumpWidget(_wrap(fixture, OrderPage(id(9))));
    await tester.pumpAndSettle();
    await _reveal(tester, find.text('Review items for reorder'));
    await tester.tap(find.text('Review items for reorder'));
    await tester.pumpAndSettle();
    expect(find.text('Replace your cart?'), findsOneWidget);
    expect(find.textContaining('full cart will be removed'), findsOneWidget);
    await tester.tap(find.text('Replace cart'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your cart changed'), findsOneWidget);
    await tester.tap(find.text('Replace cart'));
    await tester.pumpAndSettle();
    expect(
        fixture.requests
            .where((r) => r.url.path == '/api/v2/orders/${id(9)}/reorder')
            .length,
        2);
    expect(
        fixture.requests
            .where((r) => r.url.path.startsWith('/api/v2/cart/lines')),
        isEmpty);
  });

  testWidgets('similar is address-scoped with address, public for guest',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    fixture.similar = [fixture.products.last];
    fixture.session.chooseAddress(fixture.address);
    await tester.pumpWidget(_wrap(fixture, SimilarMaterials(productId: id(2))));
    await tester.pumpAndSettle();
    final scoped =
        fixture.requests.lastWhere((r) => r.url.path.endsWith('/similar'));
    expect(scoped.url.path, '/api/v2/me/catalog/products/${id(2)}/similar');
    expect(scoped.url.queryParameters['addressId'], id(7));

    final guest = CustomerFixture();
    addTearDown(guest.dispose);
    guest.similar = [guest.products.last];
    guest.session.user = null;
    await tester.pumpWidget(_wrap(guest, SimilarMaterials(productId: id(2))));
    await tester.pumpAndSettle();
    final pub =
        guest.requests.lastWhere((r) => r.url.path.endsWith('/similar'));
    expect(pub.url.path, '/api/v2/catalog/products/${id(2)}/similar');
    expect(pub.headers['Authorization'], isNull);
  });

  test('address fingerprint bumps epoch on line2 and consent change', () {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    final epoch = fixture.session.addressEpoch;
    fixture.session.chooseAddress({...fixture.address});
    expect(fixture.session.addressEpoch, epoch);
    fixture.session.chooseAddress({...fixture.address, 'line2': 'Near gate'});
    expect(fixture.session.addressEpoch, epoch + 1);
    fixture.session.chooseAddress(
        {...fixture.address, 'line2': 'Near gate', 'gpsConsent': true});
    expect(fixture.session.addressEpoch, epoch + 2);
    expect(addressLocationFingerprint(null), '');
  });

  testWidgets('ActionButton busy retains label; status unknown neutral',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    final completer = Completer<void>();
    await tester.pumpWidget(_wrap(
        fixture,
        Column(children: [
          ActionButton('Place order', () => completer.future),
          const StatusPill('SOME_FUTURE_STATUS'),
          const StatusPill('PENDING'),
        ]),
        language: SplyzoLanguage.hindi));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Place order'));
    await tester.pump();
    expect(find.text('Place order'), findsOneWidget);
    expect(find.text('Please wait…'), findsNothing);
    final chips = tester
        .widgetList<SplyzoStatusChip>(find.byType(SplyzoStatusChip))
        .toList();
    expect(chips.first.tone, SplyzoStatusTone.neutral);
    expect(chips.first.label, 'स्थिति की सूचना');
    expect(chips.last.tone, SplyzoStatusTone.pending);
    completer.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('support earlier messages use before query param',
      (tester) async {
    final fixture = CustomerFixture()..supportPreviousCursor = 'cursor-1';
    addTearDown(fixture.dispose);
    await tester.pumpWidget(_wrap(fixture, ConversationPage(id(16))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load earlier messages'));
    await tester.pumpAndSettle();
    final request = fixture.requests
        .lastWhere((r) => r.url.path == '/api/v2/support/cases/${id(16)}');
    expect(request.url.queryParameters['before'], 'cursor-1');
  });

  testWidgets('language save false keeps first-launch picker with retry',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    final previousStore = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = _FailingPrefsStore();
    SharedPreferences.resetStatic();
    addTearDown(() {
      SharedPreferencesStorePlatform.instance = previousStore;
      SharedPreferences.resetStatic();
    });
    await tester.pumpWidget(SplyzoCustomerApp(
      session: fixture.session,
      promptForLanguage: true,
      promptForLocation: false,
      showLaunchArtwork: false,
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('first-launch-language-hi')), findsOneWidget);
    await tester.tap(find.byKey(const Key('first-launch-language-hi')));
    await tester.pumpAndSettle();
    // Picker stays open, error + retry shown, language reverted.
    expect(find.byKey(const Key('first-launch-language-hi')), findsOneWidget);
    expect(find.byKey(const Key('language-picker-retry')), findsOneWidget);
  });
}
