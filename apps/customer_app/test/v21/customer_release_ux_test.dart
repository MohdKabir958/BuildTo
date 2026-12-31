import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:customer_app/v21/customer_app.dart';
import 'package:customer_app/v21/customer_catalog.dart';
import 'package:customer_app/v21/customer_merchandising.dart';
import 'package:customer_app/v21/customer_reference_home.dart';
import 'customer_fixture.dart';
import 'customer_reference_ui_test.dart' show pumpCustomer;

void main() {
  testWidgets('launch artwork preserves whole image and fills tall viewport',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    var painted = false;
    await pumpCustomer(
        tester, fixture, SplyzoLaunchArtwork(onPainted: () => painted = true),
        size: const Size(320, 740));
    final artwork = find.byKey(const Key('splyzo-launch-artwork'));
    expect(tester.widget<Image>(artwork).fit, BoxFit.contain);
    expect(tester.getSize(artwork), const Size(320, 740));
    expect(find.byType(ImageFiltered), findsOneWidget);
    final image = tester.widget<Image>(artwork);
    image.frameBuilder!(tester.element(artwork), const SizedBox(), 0, false);
    expect(painted, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('launch artwork remains visible for two seconds after paint',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await tester.pumpWidget(SplyzoCustomerApp(
      session: fixture.session,
      showLaunchArtwork: true,
      promptForLocation: false,
    ));
    final artwork = find.byKey(const Key('splyzo-launch-artwork'));
    expect(artwork, findsOneWidget);
    // Explicitly deliver a decoded frame in the fake-time test environment.
    final image = tester.widget<Image>(artwork);
    image.frameBuilder!(tester.element(artwork), const SizedBox(), 0, false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1900));
    expect(artwork, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(artwork, findsNothing);
    expect(find.byType(CustomerShell), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android back: details, category results, directory, home',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const CustomerShell());
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    final directory = find.byKey(
      const PageStorageKey('customer-category-directory'),
    );
    expect(directory, findsOneWidget);
    await tester.tap(find.byKey(ValueKey('category-directory-${id(3)}')));
    await tester.pumpAndSettle();
    final rail = find.byKey(const Key('customer-category-rail'));
    expect(rail, findsOneWidget);
    await tester.tap(find.text('UltraTech Cement 50 kg').first);
    await tester.pumpAndSettle();
    expect(find.text('Material details'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(rail, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(directory, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SplyzoReferenceHome), findsOneWidget);
    expect(directory, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android back from search and nearby mode returns to directory',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const CustomerShell());
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'cement');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customer-category-rail')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final directory = find.byKey(
      const PageStorageKey('customer-category-directory'),
    );
    expect(directory, findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    await tester.tap(find.text('Nearby Suppliers'));
    await tester.pumpAndSettle();
    expect(find.byType(NearbySupplierBrowser), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(directory, findsOneWidget);
    expect(find.byType(SplyzoReferenceHome), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SplyzoReferenceHome), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android back from each other bottom tab returns to home',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, const CustomerShell());
    for (final tab in ['Cart', 'Orders', 'Profile']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(find.byType(SplyzoReferenceHome), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SplyzoReferenceHome), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('pushed category browser returns to its calling route',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await pumpCustomer(tester, fixture, Builder(builder: (context) {
      return TextButton(
        onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => const Scaffold(body: CustomerCategoryBrowser()),
        )),
        child: const Text('Open category directory'),
      );
    }));
    await tester.tap(find.text('Open category directory'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('category-directory-${id(3)}')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('customer-category-directory')),
        findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Open category directory'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('product photos use the exact published catalog image URL',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    final path = '/api/v2/catalog/images/${id(67)}';
    await pumpCustomer(
        tester,
        fixture,
        ProductPhoto({
          ...fixture.products.first,
          // Gallery-only proof: flat imageUrl is honoured only with an
          // explicit approved-gallery flag and no contradicting list.
          'hasApprovedPhoto': true,
          'imageUrl': path,
        }..remove('images')));
    final photo = tester.widget<Image>(find.byType(Image));
    expect((photo.image as NetworkImage).url,
        fixture.api.imageUri(path).toString());
    expect(photo.fit, BoxFit.contain);
    expect(tester.takeException(), isNull);
  });

  test('all 12 published category names have unique matching photo treatments',
      () {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    const names = [
      'Building Materials',
      'Cement & Concrete',
      'Steel & TMT Bars',
      'Bricks & Blocks',
      'Sand & Aggregates',
      'Plumbing & Electrical',
      'Plumbing & Pipes',
      'Electrical & Wiring',
      'Finishing & Hardware',
      'Paints & Finishes',
      'Tools & Hardware',
      'Waterproofing',
    ];
    final photos = CategoryThumbnail.uniquePhotos(fixture.api, [
      for (var i = 0; i < names.length; i++)
        {'id': id(100 + i), 'name': names[i]},
    ]);
    final assigned = photos.map(CategoryThumbnail.assetFor).toList();
    expect(assigned.every((v) => v.isNotEmpty), isTrue);
    expect(assigned.toSet().length, names.length);
    expect(
        CategoryThumbnail.assetFor({'name': 'Plywood block board'}), isEmpty);
    expect(CategoryThumbnail.assetFor({}), 'all.webp');
  });

  test(
      'duplicate server URL or fallback does not silently repeat material photo',
      () {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    final result = CategoryThumbnail.uniquePhotos(f.api, [
      {
        'id': id(91),
        'name': 'Cement',
        'imageUrl': '/api/v2/catalog/images/same'
      },
      {
        'id': id(92),
        'name': 'Cement & Concrete',
        'imageUrl': '/api/v2/catalog/images/same'
      },
      {'id': id(93), 'name': 'Steel & TMT'},
    ]);
    expect(result[1]['imageUrl'], isNull);
    expect(CategoryThumbnail.assetFor(result[1]), isEmpty);
    expect(CategoryThumbnail.assetFor(result[2]), 'steel.webp');
  });

  testWidgets(
      'unsupported merchandising shows explanatory section and refreshes capability',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    await pumpCustomer(tester, f,
        const HomeFeedSection(kind: 'featured', title: 'Featured Products'));
    expect(find.text('Featured Products'), findsOneWidget);
    expect(find.text('This section is not available on the current service.'),
        findsOneWidget);
    expect(f.requests.where((r) => r.url.path == '/api/v2/me/home/featured'),
        isEmpty);
    f.featuredSupported = true;
    f.featured = [f.products.first];
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('UltraTech Cement 50 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('daily deals feed uses server offer price, address and area',
      (tester) async {
    final f = CustomerFixture()..dealsSupported = true;
    addTearDown(f.dispose);
    f.session.chooseAddress(f.address);
    f.dailyDeals = [
      {
        'id': id(98),
        'name': 'Published cement deal',
        'supplierName': 'Supplier A',
        'dealPrice': '350.00',
        'referencePrice': '390.00',
        'unitCode': 'BAG',
        'minOrderQty': '10',
        'maxOrderQty': '30',
        'endsAt': DateTime.now().add(const Duration(days: 1)).toIso8601String(),
      }
    ];
    await pumpCustomer(
        tester,
        f,
        const SingleChildScrollView(
            child: HomeFeedSection(kind: 'deals', title: 'Deal of the Day')),
        size: const Size(320, 680),
        textScale: 1.5);
    expect(find.text('Published cement deal'), findsOneWidget);
    expect(find.text('₹350 / bag'), findsOneWidget);
    expect(find.text('Regular price: ₹390'), findsOneWidget);
    final request =
        f.requests.singleWhere((r) => r.url.path == '/api/v2/me/home/deals');
    expect(request.url.queryParameters['addressId'], f.address['id']);
    expect(request.url.queryParameters['areaId'], id(80));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'home always shows the three merchandising headings with no address',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await pumpCustomer(tester, f, const SplyzoReferenceHome(),
        size: const Size(320, 680), textScale: 1.5);
    final scroll = find
        .descendant(
            of: find.byKey(const Key('reference-home-scroll')),
            matching: find.byType(Scrollable))
        .first;
    for (final heading in [
      'Deal of the Day',
      'Featured Products',
      'Best Selling Products'
    ]) {
      await tester.scrollUntilVisible(find.text(heading), 160,
          scrollable: scroll);
      await tester.pumpAndSettle();
      expect(find.text(heading), findsOneWidget);
    }
    expect(f.requests.where((r) => r.url.path.startsWith('/api/v2/me/home/')),
        isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('category directory to subcategory to product details and back',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.categories = [
      {'id': id(90), 'name': 'Building Materials'},
      {'id': id(3), 'name': 'Cement & Concrete', 'parentId': id(90)},
      {'id': id(5), 'name': 'Steel & TMT Bars', 'parentId': id(90)},
    ];
    await pumpCustomer(tester, f, const CustomerCategoryBrowser());
    await tester.tap(find.byKey(ValueKey('category-directory-${id(3)}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customer-category-rail')), findsOneWidget);
    expect(find.byKey(ValueKey('category-rail-${id(3)}')), findsOneWidget);
    await tester.tap(find.text('UltraTech Cement 50 kg').first);
    await tester.pumpAndSettle();
    expect(find.text('Material details'), findsOneWidget);
    expect(find.byKey(const Key('sticky-product-actions')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customer-category-rail')), findsOneWidget);
    await tester.tap(find.byKey(const Key('category-directory-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('customer-category-directory')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('optional home announcement is absent when not published',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await pumpCustomer(tester, f, const PublishedHomeAnnouncement());
    expect(find.text('Read full announcement'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'published announcement renders actual content and opens full text',
      (tester) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.policies['home-promotion-banner'] = {
      'slug': 'home-promotion-banner',
      'title': 'Reviewed announcement',
      'body': 'Fixture content for the published announcement.',
      'version': 1,
    };
    await pumpCustomer(tester, f, const PublishedHomeAnnouncement(),
        size: const Size(320, 680), textScale: 1.5);
    expect(find.text('Reviewed announcement'), findsOneWidget);
    await tester.tap(find.text('Read full announcement'));
    await tester.pumpAndSettle();
    expect(find.text('Fixture content for the published announcement.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
