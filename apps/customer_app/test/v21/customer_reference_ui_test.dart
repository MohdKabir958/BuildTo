import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_reference_auth.dart';
import 'package:customer_app/v21/customer_reference_home.dart';

import 'customer_fixture.dart';

Future<void> pumpCustomer(
  WidgetTester tester,
  CustomerFixture fixture,
  Widget child, {
  Size size = const Size(393, 852),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    CustomerScope(
      session: fixture.session,
      child: MaterialApp(
        theme: customerTheme(),
        home: Scaffold(body: SafeArea(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reference home displays native navy-orange sections from API', (
    tester,
  ) async {
    final fixture = CustomerFixture();
    fixture.session.chooseAddress(fixture.address);
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const SplyzoReferenceHome());
    expect(find.text('Splyzo'), findsOneWidget);
    expect(find.text('Nearby Suppliers'), findsOneWidget);
    expect(find.text('Shop by Category'), findsOneWidget);
    expect(find.byKey(Key('reference-category-${id(3)}')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Shree Shyam Enterprises'),
      150,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('reference-home-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Shree Shyam Enterprises'), findsOneWidget);
    expect(find.text('Open now'), findsOneWidget);
    expect(
      fixture.requests.any((r) =>
          r.url.path == '/api/v2/me/catalog/nearby-suppliers' &&
          r.url.queryParameters['addressId'] == fixture.address['id']),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reference home remains laid out at 320 pixel phone width', (
    tester,
  ) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(
      tester,
      fixture,
      const SplyzoReferenceHome(),
      size: const Size(320, 680),
    );
    expect(find.text('Nearby Suppliers'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nearby suppliers are scoped to the selected delivery address', (
    tester,
  ) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const NearbySupplierBrowser());
    expect(find.text('Choose your delivery address'), findsOneWidget);
    expect(
      fixture.requests.any((r) => r.url.path.contains('nearby-suppliers')),
      isFalse,
    );
    fixture.session.chooseAddress(fixture.address);
    await tester.pumpAndSettle();
    expect(find.text('Shree Shyam Enterprises'), findsOneWidget);
    fixture.session.chooseAddress({...fixture.address, 'id': id(77)});
    await tester.pumpAndSettle();
    expect(find.text('No matching suppliers'), findsOneWidget);
    expect(find.text('Shree Shyam Enterprises'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home categories reflect real records and honest empty states', (
    tester,
  ) async {
    final fixture = CustomerFixture();
    fixture.categories = [];
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const SplyzoReferenceHome());
    expect(find.text('No categories available yet.'), findsOneWidget);
    expect(find.byKey(Key('reference-category-${id(3)}')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed category request has retry rather than fake tiles', (
    tester,
  ) async {
    final fixture = CustomerFixture()..failCategories = true;
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const SplyzoReferenceHome());
    expect(find.text('Could not load categories.'), findsOneWidget);
    expect(find.text('No categories available yet.'), findsNothing);
    fixture.failCategories = false;
    await tester.ensureVisible(find.text('Try again'));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('reference-category-${id(3)}')), findsOneWidget);
  });

  testWidgets('category rail selects exact category and retains search', (
    tester,
  ) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(
      tester,
      fixture,
      const CustomerCategoryBrowser(),
      size: const Size(320, 680),
    );
    final key = ValueKey('category-rail-${id(5)}');
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'steel');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(
      fixture.requests.any(
        (r) =>
            r.url.path == '/api/v2/catalog/products' &&
            r.url.queryParameters['categoryId'] == id(5) &&
            r.url.queryParameters['search'] == 'steel',
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('auth entry switches to signup and requires accepted terms', (
    tester,
  ) async {
    final fixture = CustomerFixture();
    fixture.session.user = null;
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const SplyzoReferenceAuthScreen());
    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('auth-switch-mode')));
    await tester.tap(find.byKey(const Key('auth-switch-mode')));
    await tester.pumpAndSettle();
    expect(find.text('Create Account'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('auth-terms-checkbox')));
    await tester.tap(find.byKey(const Key('auth-terms-checkbox')));
    await tester.pumpAndSettle();
    final checkbox = tester.widget<Checkbox>(
      find.byKey(const Key('auth-terms-checkbox')),
    );
    expect(checkbox.value, isTrue);
    expect(tester.takeException(), isNull);
  });
}
