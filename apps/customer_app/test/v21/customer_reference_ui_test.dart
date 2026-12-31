import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_merchandising.dart';
import 'package:customer_app/v21/customer_reference_auth.dart';
import 'package:customer_app/v21/customer_reference_home.dart';

import 'customer_fixture.dart';

Future<void> pumpCustomer(
  WidgetTester tester,
  CustomerFixture fixture,
  Widget child, {
  Size size = const Size(393, 852),
  double textScale = 1,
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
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
    final logo = find.byKey(const Key('splyzo-customer-appbar-logo'));
    expect(logo, findsOneWidget);
    expect(
      (tester.widget<Image>(logo).image as AssetImage).assetName,
      'assets/images/splyzo_appbar_logo.webp',
    );
    expect(find.text('Nearby Suppliers'), findsOneWidget);
    expect(find.text('Shop by Category'), findsOneWidget);
    final categoryTile = find.byKey(Key('reference-category-${id(3)}'));
    expect(categoryTile, findsOneWidget);
    expect(
      find.descendant(
          of: categoryTile, matching: find.byType(CategoryThumbnail)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: categoryTile,
        matching: find.byKey(const ValueKey('category-photo-cement.webp')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: categoryTile, matching: find.byType(Icon)),
      findsNothing,
    );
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
    expect(find.byType(SupplierMaterialThumbnail), findsOneWidget);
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
    // The section is below the fold in the lazy home list at 320px.
    await tester.scrollUntilVisible(
      find.text('Nearby Suppliers'),
      150,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('reference-home-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Nearby Suppliers'), findsOneWidget);
    final logo = find.byKey(const Key('splyzo-customer-appbar-logo'));
    expect(logo, findsOneWidget);
    expect(tester.getRect(logo).right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'U06 narrow home at 200 percent text keeps address and touch target', (
    tester,
  ) async {
    final fixture = CustomerFixture();
    fixture.session.chooseAddress({
      ...fixture.address,
      'locality': 'Long construction site locality name',
    });
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const SplyzoReferenceHome(),
        size: const Size(320, 680), textScale: 2);
    final location = find.byKey(const Key('reference-location'));
    expect(tester.getSize(location).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(location).width, greaterThanOrEqualTo(48));
    expect(find.text('Long construction site locality name'), findsOneWidget);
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

  testWidgets(
      'C01 category navigation remains usable when default product feed fails',
      (
    tester,
  ) async {
    final fixture = CustomerFixture()..failProducts = true;
    addTearDown(fixture.dispose);
    await pumpCustomer(
        tester, fixture, const CustomerHome(categoriesOnly: true));
    expect(find.text('Cement & concrete'), findsWidgets);
    expect(
      fixture.requests.any((r) => r.url.path == '/api/v2/catalog/categories'),
      isTrue,
    );
    expect(
      fixture.requests.any((r) => r.url.path == '/api/v2/catalog/products'),
      isFalse,
    );
    expect(find.byKey(const PageStorageKey('customer-category-directory')),
        findsOneWidget);
    await tester.tap(find.byKey(ValueKey('category-directory-${id(3)}')));
    await tester.pumpAndSettle();
    final category = find.byKey(ValueKey('category-rail-${id(3)}'));
    expect(
      fixture.requests.any(
        (r) =>
            r.url.path == '/api/v2/catalog/products' &&
            r.url.queryParameters['categoryId'] == id(3),
      ),
      isTrue,
    );
    expect(category, findsOneWidget);
    expect(find.text('Service temporarily unavailable'), findsOneWidget);
    expect(find.text('UltraTech Cement 50 kg'), findsNothing);
    fixture.failProducts = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('UltraTech Cement 50 kg'), findsOneWidget);
    expect(category, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'directory starts below search without the redundant browse button', (
    tester,
  ) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const CustomerCategoryBrowser());
    expect(find.byKey(const PageStorageKey('customer-category-directory')),
        findsOneWidget);
    expect(
        fixture.requests.any((r) => r.url.path == '/api/v2/catalog/products'),
        isFalse);
    expect(find.text('Browse all materials'), findsNothing);
    final searchBottom = tester.getBottomLeft(find.byType(TextField)).dy;
    final firstGroupTop = tester.getTopLeft(find.text('Shop by Category')).dy;
    expect(firstGroupTop - searchBottom, inInclusiveRange(0, 20));
    await tester.enterText(find.byType(TextField), 'cement');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(
      fixture.requests.any(
        (r) =>
            r.url.path == '/api/v2/catalog/products' &&
            r.url.queryParameters['search'] == 'cement' &&
            !r.url.queryParameters.containsKey('categoryId'),
      ),
      isTrue,
    );
    expect(find.text('UltraTech Cement 50 kg'), findsOneWidget);
    // All materials remains available in the results rail, not as a directory
    // button; clearing search there still shows the unfiltered catalog.
    await tester.tap(find.byKey(const ValueKey('category-rail-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customer-category-rail')), findsOneWidget);
    expect(
      fixture.requests.any(
        (r) =>
            r.url.path == '/api/v2/catalog/products' &&
            !r.url.queryParameters.containsKey('categoryId') &&
            !r.url.queryParameters.containsKey('search'),
      ),
      isTrue,
    );
    expect(find.text('UltraTech Cement 50 kg'), findsOneWidget);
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
    await tester.tap(find.byKey(ValueKey('category-directory-${id(5)}')));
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

  testWidgets('category rail uses photos and two material cards at phone width',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(
      tester,
      fixture,
      const CustomerCategoryBrowser(),
      size: const Size(320, 680),
    );
    await tester.tap(find.byKey(ValueKey('category-directory-${id(3)}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-rail-all')));
    await tester.pumpAndSettle();
    final rail = find.byKey(const Key('customer-category-rail'));
    expect(
      find.descendant(of: rail, matching: find.byType(CategoryThumbnail)),
      findsWidgets,
    );
    expect(
      find.descendant(of: rail, matching: find.byType(Image)),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: rail,
        matching: find.byKey(const ValueKey('category-photo-cement.webp')),
      ),
      findsOneWidget,
    );
    expect(
        find.descendant(of: rail, matching: find.byType(Icon)), findsNothing);
    final cards = find.descendant(
      of: find.byKey(const Key('customer-category-products')),
      matching: find.byType(ProductCard),
    );
    expect(cards, findsNWidgets(2));
    final first = tester.getTopLeft(cards.at(0));
    final second = tester.getTopLeft(cards.at(1));
    expect(second.dy, first.dy);
    expect(second.dx, greaterThan(first.dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('directory groups children under actual admin categories',
      (tester) async {
    final fixture = CustomerFixture();
    fixture.categories = [
      {'id': id(30), 'name': 'Building materials'},
      {'id': id(3), 'name': 'Cement', 'parentId': id(30)},
      {'id': id(5), 'name': 'Steel', 'parentId': id(30)},
      {'id': id(31), 'name': 'Finishes'},
      {'id': id(13), 'name': 'Paint', 'parentId': id(31)},
    ];
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const CustomerCategoryBrowser());
    expect(find.text('Building materials'), findsOneWidget);
    expect(find.text('Finishes'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('category-directory-${id(3)}')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('category-rail-${id(5)}')), findsOneWidget);
    expect(find.byKey(ValueKey('category-rail-${id(13)}')), findsNothing);
    expect(find.byKey(ValueKey('category-rail-${id(30)}')), findsNothing);
    expect(find.byKey(const ValueKey('category-rail-all')), findsNothing);
    await tester.tap(find.byKey(const Key('category-directory-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('customer-category-directory')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('catalog pull refresh has one indicator and reloads both feeds',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const CustomerCategoryBrowser());
    await tester.tap(find.byKey(ValueKey('category-directory-${id(3)}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-rail-all')));
    await tester.pumpAndSettle();
    int requests(String path) =>
        fixture.requests.where((r) => r.url.path == path).length;
    final categories = requests('/api/v2/catalog/categories');
    final products = requests('/api/v2/catalog/products');
    expect(find.byType(RefreshIndicator), findsOneWidget);
    final indicator = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    indicator.show();
    await tester.pumpAndSettle();
    expect(requests('/api/v2/catalog/categories'), categories + 1);
    expect(requests('/api/v2/catalog/products'), products + 1);
    expect(find.text('UltraTech Cement 50 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('category photos survive a failed server image', (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(
      tester,
      fixture,
      const CategoryThumbnail(
        {
          'name': 'Steel & TMT',
          'imageUrl': '/api/v2/catalog/images/missing',
        },
        size: 64,
      ),
    );
    expect(
      find.byKey(const ValueKey('category-photo-steel.webp')),
      findsOneWidget,
    );
    expect(find.byType(Icon), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('category fallback uses matching bundled material photographs', () {
    expect(
        CategoryThumbnail.assetFor({'slug': 'cement-concrete'}), 'cement.webp');
    expect(CategoryThumbnail.assetFor({'name': 'Steel & TMT'}), 'steel.webp');
    expect(CategoryThumbnail.assetFor({'slug': 'waterproofing'}),
        'waterproofing.png');
    expect(CategoryThumbnail.assetFor({}), 'all.webp');
  });

  testWidgets('product details show tabs and rotate approved photos',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, ProductPage(fixture.products.first));
    expect(find.text('Photo 1 of 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Photo 2 of 2'), findsOneWidget);
    final specTab = find.widgetWithText(Tab, 'Specifications');
    // Supplier choice now comes before the information tabs.
    await tester.scrollUntilVisible(specTab, 250,
        scrollable: find
            .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down)
            .first);
    await tester.ensureVisible(specTab);
    await tester.tap(specTab);
    await tester.pumpAndSettle();
    expect(find.text('Cement grade'), findsOneWidget);
    final returnTab = find.widgetWithText(Tab, 'Return & exchange policy');
    await tester.ensureVisible(returnTab);
    await tester.tap(returnTab);
    await tester.pumpAndSettle();
    expect(find.text('Return & exchange policy'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gallery touch permanently pauses automatic movement',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, ProductPage(fixture.products.first));
    expect(find.text('Photo 1 of 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('approved-product-gallery')));
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Photo 1 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Next photo'));
    await tester.pumpAndSettle();
    expect(find.text('Photo 2 of 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Photo 2 of 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('three reviewed gallery images rotate and stop on interaction',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(
        tester,
        fixture,
        ProductGallery({
          ...fixture.products.first,
          'images': [
            {'id': id(24)},
            {'id': id(25)},
            {'id': id(26)},
          ],
        }));
    expect(find.text('Photo 1 of 3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Photo 2 of 3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Photo 3 of 3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Photo 1 of 3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('approved-product-gallery')));
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Photo 1 of 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sticky cart shows exact price and updated quantity at 320px',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, ProductPage(fixture.products.first),
        size: const Size(320, 680));
    final bar = find.byKey(const Key('sticky-product-actions'));
    final button = find.descendant(of: bar, matching: find.text('Add to cart'));
    expect(button.hitTestable(), findsOneWidget);
    expect(
        find.descendant(of: bar, matching: find.text('UltraTech Cement 50 kg')),
        findsOneWidget);
    expect(find.descendant(of: bar, matching: find.text('₹390 / bag')),
        findsOneWidget);
    final top = tester.getTopLeft(bar).dy;
    await tester.scrollUntilVisible(find.byTooltip('Increase quantity'), 180,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first);
    await tester.ensureVisible(find.byTooltip('Increase quantity'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Increase quantity').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Increase quantity'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: bar, matching: find.text('Quantity: 15')),
        findsOneWidget);
    expect(tester.getTopLeft(bar).dy, top);
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(fixture.cartItems.single['listingId'], id(12));
    expect(fixture.cartItems.single['quantity'], '15');
    expect(tester.takeException(), isNull);
  });

  testWidgets('sticky supplier chooser does not substitute unselected offers',
      (tester) async {
    final fixture = CustomerFixture()..multipleOffers = true;
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, ProductPage(fixture.products.first),
        size: const Size(320, 680), textScale: 1.5);
    final bar = find.byKey(const Key('sticky-product-actions'));
    expect(find.text('Add to cart'), findsNothing);
    final chooser =
        find.descendant(of: bar, matching: find.text('Choose supplier'));
    expect(chooser.hitTestable(), findsOneWidget);
    await tester.tap(chooser);
    await tester.pumpAndSettle();
    // Offer rows now carry fee/minimum/stock lines, so the second
    // supplier can start below the sheet fold at large text scales.
    final secondSupplier = find.byKey(ValueKey('sticky-offer-${id(26)}'));
    await tester.scrollUntilVisible(secondSupplier, 120,
        scrollable: find.descendant(
            of: find.byType(BottomSheet), matching: find.byType(Scrollable)));
    await tester.ensureVisible(secondSupplier);
    await tester.pumpAndSettle();
    await tester.tap(secondSupplier);
    await tester.pumpAndSettle();
    expect(find.descendant(of: bar, matching: find.text('₹395 / bag')),
        findsOneWidget);
    expect(find.descendant(of: bar, matching: find.text('Quantity: 5')),
        findsOneWidget);
    await tester
        .tap(find.descendant(of: bar, matching: find.text('Add to cart')));
    await tester.pumpAndSettle();
    expect(fixture.cartItems.single['listingId'], id(26));
    expect(fixture.cartItems.single['quantity'], '5');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'group browser retains its directory scroll and offers parent browsing',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    fixture.categories = [
      for (var i = 0; i < 8; i++) ...[
        {'id': id(100 + i), 'name': 'Group $i'},
        {'id': id(200 + i), 'name': 'Cement $i', 'parentId': id(100 + i)},
        {'id': id(300 + i), 'name': 'Steel $i', 'parentId': id(100 + i)},
      ],
    ];
    await pumpCustomer(tester, fixture, const CustomerCategoryBrowser(),
        size: const Size(320, 680));
    final directory =
        find.byKey(const PageStorageKey('customer-category-directory'));
    final leaf = find.byKey(ValueKey('category-directory-${id(207)}'));
    final scrollable =
        find.descendant(of: directory, matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(leaf, 220, scrollable: scrollable);
    await tester.ensureVisible(leaf);
    final offset = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(offset, greaterThan(0));
    await tester.tap(leaf);
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('category-rail-${id(107)}')), findsNothing);
    await tester.tap(find.byKey(const Key('category-group-all')));
    await tester.pumpAndSettle();
    expect(
        fixture.requests
            .any((r) => r.url.queryParameters['categoryId'] == id(107)),
        isTrue);
    await tester.tap(find.byKey(const Key('category-directory-back')));
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(offset, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('category product browser has a real sourcing action',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const CustomerCategoryBrowser());
    await tester.tap(find.byKey(ValueKey('category-directory-${id(3)}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('category-rail-all')));
    await tester.pumpAndSettle();
    final button = find.text('Suggest a product');
    final scroll = find.descendant(
      of: find.byKey(const Key('customer-category-products')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(button, 150, scrollable: scroll);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Suggest a product'), findsWidgets);
    expect(find.byType(TextField), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home does not truncate the published category grid at eight',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    fixture.categories = [
      for (var i = 0; i < 12; i++)
        {'id': id(100 + i), 'name': 'Category $i', 'displayOrder': i},
    ];
    await pumpCustomer(tester, fixture, const SplyzoReferenceHome());
    final last = find.byKey(Key('reference-category-${id(111)}'));
    await tester.scrollUntilVisible(last, 180,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('reference-home-scroll')),
              matching: find.byType(Scrollable),
            )
            .first);
    expect(last, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing category photo never repeats the all-materials photo',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(
        tester,
        fixture,
        const CategoryThumbnail(
          {'name': 'Unmapped category'},
          size: 64,
        ));
    expect(find.text('Photo pending'), findsOneWidget);
    expect(find.byKey(const ValueKey('category-photo-all.webp')), findsNothing);
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('exact variant and supplier selection never substitutes an offer',
      (
    tester,
  ) async {
    final fixture = CustomerFixture()
      ..multipleOptions = true
      ..multipleOffers = true;
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, ProductPage(fixture.products.first));
    expect(find.text('Photo 1 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Next photo'));
    await tester.pumpAndSettle();
    expect(find.text('Photo 2 of 2'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(ValueKey('physical-option-${id(22)}')));
    await tester.tap(find.byKey(ValueKey('physical-option-${id(22)}')));
    await tester.pumpAndSettle();
    expect(find.text('UltraTech Cement 25 kg'), findsWidgets);
    expect(find.text('Add to cart'), findsNothing);
    final offer = find.byKey(ValueKey('select-offer-${id(26)}'));
    await tester.scrollUntilVisible(
      offer,
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.tap(offer);
    await tester.pumpAndSettle();
    expect(
      fixture.requests.any(
        (r) => r.url.path == '/api/v2/catalog/products/${id(22)}/offers',
      ),
      isTrue,
    );
    await tester.scrollUntilVisible(
      find.text('Add to cart'),
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.ensureVisible(find.text('Add to cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to cart'));
    await tester.pumpAndSettle();
    expect(
      fixture.requests.any(
        (r) => r.url.path == '/api/v2/cart/lines/${id(26)}',
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('offer availability is rechecked before a cart write',
      (tester) async {
    final fixture = CustomerFixture()
      ..availabilitySupported = true
      ..offerCanAdd = false;
    fixture.session.chooseAddress(fixture.address);
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, ProductPage(fixture.products.first));
    final button = find.text('Add to cart');
    expect(button.hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Not enough stock'),
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    expect(find.text('Not enough stock'), findsOneWidget);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(fixture.cartItems, isEmpty);
    expect(
        fixture.requests
            .where((r) => r.url.path.endsWith('/availability'))
            .length,
        greaterThanOrEqualTo(2));
    expect(find.byKey(const Key('sticky-cart-error')), findsOneWidget);
    expect(button.hitTestable(), findsOneWidget);
    fixture.offerCanAdd = true;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(fixture.cartItems.single['listingId'], id(12));
  });

  testWidgets('old catalog still opens exact legacy supplier offers', (
    tester,
  ) async {
    final fixture = CustomerFixture()..exactCatalog = false;
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, ProductPage(fixture.products.first));
    expect(
      fixture.requests.any((r) => r.url.path == '/api/v2/catalog/listings'),
      isTrue,
    );
    expect(
      fixture.requests.any((r) => r.url.path.endsWith('/options')),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('featured feed uses exact address and area and no filler',
      (tester) async {
    final fixture = CustomerFixture()..featuredSupported = true;
    fixture.session.chooseAddress(fixture.address);
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture,
        const HomeFeedSection(kind: 'featured', title: 'Featured Products'));
    expect(find.text('No featured products available for this area right now.'),
        findsOneWidget);
    expect(
        fixture.requests.any((r) =>
            r.url.path == '/api/v2/me/home/featured' &&
            r.url.queryParameters['areaId'] == id(80) &&
            r.url.queryParameters['addressId'] == fixture.address['id']),
        isTrue);
    fixture.featured = [fixture.products.first];
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('UltraTech Cement 50 kg'), findsOneWidget);
  });

  testWidgets('best selling preserves server ranking without fabricated sales',
      (tester) async {
    final fixture = CustomerFixture()..bestSellingSupported = true;
    fixture.bestSelling = [fixture.products.last, fixture.products.first];
    fixture.session.chooseAddress(fixture.address);
    addTearDown(fixture.dispose);
    await pumpCustomer(
        tester,
        fixture,
        const HomeFeedSection(
            kind: 'best-selling', title: 'Best Selling Products'));
    expect(find.text('Based on verified delivered orders in the last 30 days.'),
        findsOneWidget);
    expect(find.text('TMT steel bars 12 mm'), findsOneWidget);
    expect(find.text('UltraTech Cement 50 kg'), findsOneWidget);
    expect(
        fixture.requests
            .any((r) => r.url.path == '/api/v2/me/home/best-selling'),
        isTrue);
    expect(tester.getTopLeft(find.text('TMT steel bars 12 mm')).dx,
        lessThan(tester.getTopLeft(find.text('UltraTech Cement 50 kg')).dx));
  });

  testWidgets(
      'similar materials use exact product route and exclude current product',
      (tester) async {
    final fixture = CustomerFixture();
    fixture.similar = [fixture.products.first, fixture.products.last];
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, SimilarMaterials(productId: id(2)));
    expect(find.text('Similar products'), findsOneWidget);
    expect(find.text('TMT steel bars 12 mm'), findsOneWidget);
    expect(find.text('UltraTech Cement 50 kg'), findsNothing);
    expect(
        fixture.requests.any(
            (r) => r.url.path == '/api/v2/catalog/products/${id(2)}/similar'),
        isTrue);
  });

  testWidgets('home products still load when categories fail', (tester) async {
    // Per-section honesty: a categories failure shows its own retry and
    // must not blank or delay the products section.
    final fixture = CustomerFixture()..failCategories = true;
    fixture.session.chooseAddress(fixture.address);
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const SplyzoReferenceHome());
    expect(find.text('Could not load categories.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('UltraTech Cement 50 kg'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const Key('reference-home-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('UltraTech Cement 50 kg'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home categories still load when products fail', (tester) async {
    // The reverse: products failure is named in its section, categories
    // remain usable, and empty is never faked for a failure.
    final fixture = CustomerFixture()..failProducts = true;
    fixture.session.chooseAddress(fixture.address);
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const SplyzoReferenceHome());
    expect(find.byKey(Key('reference-category-${id(3)}')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Could not load materials.'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const Key('reference-home-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Could not load materials.'), findsOneWidget);
    expect(
      find.text('Products and live prices will appear here.'),
      findsNothing,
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
