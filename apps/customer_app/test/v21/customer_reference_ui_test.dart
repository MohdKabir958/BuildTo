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

  testWidgets('directory opens first and all materials supports search', (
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
    await tester.tap(find.byKey(const Key('category-directory-all')));
    await tester.pumpAndSettle();
    expect(
      fixture.requests.any((r) => r.url.path == '/api/v2/catalog/products'),
      isTrue,
    );
    expect(find.text('UltraTech Cement 50 kg'), findsOneWidget);
    expect(find.byKey(const ValueKey('category-rail-all')), findsOneWidget);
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
    await tester.tap(find.byKey(const Key('category-directory-all')));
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
    await tester.tap(find.byKey(const Key('category-directory-all')));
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
    expect(find.text('UltraTech Cement 25 kg'), findsOneWidget);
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
    await tester.scrollUntilVisible(
      button,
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
