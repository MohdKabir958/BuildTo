import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:customer_app/v21/customer_checkout.dart';
import 'package:customer_app/v21/customer_workspace.dart';
import 'package:customer_app/v21/customer_sourcing.dart';
import 'customer_fixture.dart';
import 'customer_reference_ui_test.dart' show pumpCustomer;

Future<void> reveal(WidgetTester t, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty) {
    await t.scrollUntilVisible(target, 160,
        scrollable: find
            .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down)
            .first);
    await t.ensureVisible(target);
    await t.pumpAndSettle();
  }
}

void main() {
  testWidgets(
      'workspace groups paginated sites beneath their real projects at narrow width',
      (t) async {
    final f = CustomerFixture()..paginateWorkspace = true;
    addTearDown(f.dispose);
    f.projects = [
      {'id': id(91), 'name': 'Home build', 'status': 'ACTIVE'},
      {'id': id(92), 'name': 'Office build', 'status': 'ARCHIVED'},
    ];
    f.sites = [
      {
        'id': id(95),
        'name': 'Block A',
        'projectId': id(91),
        'active': true,
        'addressAvailable': true,
        'addressId': id(7)
      },
      {
        'id': id(96),
        'name': 'Office site',
        'projectId': id(92),
        'active': true,
        'addressAvailable': true,
        'addressId': id(7)
      },
      {
        'id': id(97),
        'name': 'Independent build',
        'active': true,
        'addressAvailable': false,
        'addressId': id(99)
      },
    ];
    await pumpCustomer(t, f, const ProjectsPage(),
        size: const Size(320, 680), textScale: 1.5);
    expect(find.text('1 active projects'), findsOneWidget);
    await reveal(t, find.text('Block A'));
    final home = find.byKey(ValueKey('workspace-project-${id(91)}'));
    expect(find.descendant(of: home, matching: find.text('Block A')),
        findsOneWidget);
    await reveal(t, find.text('Office site'));
    final office = find.byKey(ValueKey('workspace-project-${id(92)}'));
    expect(find.descendant(of: office, matching: find.text('Office site')),
        findsOneWidget);
    await reveal(t, find.text('Project not active'));
    await reveal(t, find.text('Independent build'));
    expect(f.requests.where((r) => r.url.path == '/api/v2/me/sites').length, 3);
    expect(
        f.requests.where((r) => r.url.path == '/api/v2/me/projects').length, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'first project and preselected child site can be created and reloaded',
      (t) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await pumpCustomer(t, f, const ProjectsPage());
    expect(find.text('Start your first project'), findsOneWidget);
    await t.tap(find.text('Create a project'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'New home');
    await reveal(t, find.text('Save project'));
    await t.tap(find.text('Save project'));
    await t.pumpAndSettle();
    await reveal(t, find.text('Add site'));
    await t.tap(find.text('Add site'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Main block');
    expect(find.text('New home'), findsOneWidget);
    await t.tap(find.byType(DropdownButtonFormField<String>).first);
    await t.pumpAndSettle();
    await t.tap(find.text('New home site').last);
    await t.pumpAndSettle();
    await reveal(t, find.text('Save site'));
    await t.tap(find.text('Save site'));
    await t.pumpAndSettle();
    expect(f.sites.single['projectId'], f.projects.single['id']);
    expect(f.sites.single['addressId'], f.address['id']);
    await reveal(t, find.text('Main block'));
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'editing and archiving use existing project and site endpoints without deletion',
      (t) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.projects = [
      {'id': id(91), 'name': 'Home build', 'status': 'ACTIVE'}
    ];
    f.sites = [
      {
        'id': id(95),
        'name': 'Block A',
        'projectId': id(91),
        'active': true,
        'addressAvailable': true,
        'addressId': id(7)
      }
    ];
    await pumpCustomer(t, f, const ProjectsPage());
    await reveal(t, find.text('Edit site'));
    await t.tap(find.text('Edit site'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Block B');
    await reveal(t, find.text('Save site'));
    await t.tap(find.text('Save site'));
    await t.pumpAndSettle();
    expect(f.sites.single['name'], 'Block B');
    await reveal(t, find.text('Edit project'));
    await t.tap(find.text('Edit project'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Renovation');
    await reveal(t, find.text('Save project'));
    await t.tap(find.text('Save project'));
    await t.pumpAndSettle();
    expect(f.projects.single['name'], 'Renovation');
    await reveal(t, find.text('Archive project'));
    await t.tap(find.text('Archive project'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    await t.tap(find.text('Confirm'));
    await t.pumpAndSettle();
    expect(f.projects.single['status'], 'ARCHIVED');
    expect(f.sites.single['projectId'], id(91));
    await reveal(t, find.text('Deactivate site'));
    await t.tap(find.text('Deactivate site'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    await t.tap(find.text('Confirm'));
    await t.pumpAndSettle();
    expect(f.sites.single['active'], false);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'missing site address can be relinked without dropping project association',
      (t) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.projects = [
      {'id': id(91), 'name': 'Home build', 'status': 'ACTIVE'}
    ];
    f.sites = [
      {
        'id': id(95),
        'name': 'Block A',
        'projectId': id(91),
        'active': true,
        'addressAvailable': false,
        'addressId': id(99)
      }
    ];
    await pumpCustomer(t, f, const ProjectsPage());
    await reveal(t, find.text('Relink address'));
    await t.tap(find.text('Relink address'));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButtonFormField<String>).first);
    await t.pumpAndSettle();
    await t.tap(find.text('New home site').last);
    await t.pumpAndSettle();
    await reveal(t, find.text('Save site'));
    await t.tap(find.text('Save site'));
    await t.pumpAndSettle();
    expect(f.sites.single['addressId'], id(7));
    expect(f.sites.single['projectId'], id(91));
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'checkout only links eligible named sites and removal invalidates preview',
      (t) async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    f.projects = [
      {'id': id(91), 'name': 'Home build', 'status': 'ACTIVE'},
      {'id': id(92), 'name': 'Archived', 'status': 'ARCHIVED'}
    ];
    f.sites = [
      {
        'id': id(95),
        'name': 'Block A',
        'projectId': id(91),
        'active': true,
        'addressAvailable': true,
        'addressId': id(7)
      },
      {
        'id': id(96),
        'name': 'Archived site',
        'projectId': id(92),
        'active': true,
        'addressAvailable': true,
        'addressId': id(7)
      },
      {
        'id': id(97),
        'name': 'Other address',
        'active': true,
        'addressAvailable': true,
        'addressId': id(99)
      },
    ];
    await pumpCustomer(t, f, const CheckoutPage(cartVersion: 3));
    await t.tap(find.text('New home site'));
    await t.pumpAndSettle();
    await reveal(t, find.text('Link a construction site (optional)'));
    await t.tap(find.text('Link a construction site (optional)'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    expect(find.text('Archived site'), findsNothing);
    expect(find.text('Other address'), findsNothing);
    await t.tap(find.text('Block A'));
    await t.pumpAndSettle();
    expect(find.text('Block A'), findsOneWidget);
    await reveal(t, find.text('Check delivery & final price'));
    await t.tap(find.text('Check delivery & final price'));
    await t.pumpAndSettle();
    final preview =
        f.requests.lastWhere((r) => r.url.path == '/api/v2/checkouts');
    expect(jsonDecode(preview.body)['siteId'], id(95));
    await reveal(t, find.text('Remove site link'));
    await t.tap(find.text('Remove site link'));
    await t.pumpAndSettle();
    await reveal(t, find.text('Check delivery & final price'));
    await t.tap(find.text('Check delivery & final price'));
    await t.pumpAndSettle();
    expect(
        jsonDecode(f.requests
                .lastWhere((r) => r.url.path == '/api/v2/checkouts')
                .body)
            .containsKey('siteId'),
        false);
    expect(t.takeException(), isNull);
  });

  for (final slug in ['privacy-policy', 'return-refund-policy']) {
    testWidgets('published $slug loads after unavailable response and retry',
        (t) async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      await pumpCustomer(t, f, ContentPage(slug, 'Policy'));
      expect(find.text('Policy unavailable'), findsOneWidget);
      f.policies[slug] = {
        'slug': slug,
        'title': 'Published policy',
        'body': 'Approved policy text.',
        'version': 3,
        'updatedAt': '2026-12-01T00:00:00Z'
      };
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(find.text('Approved policy text.'), findsOneWidget);
      expect(find.text('Version 3 · Updated 2026-12-01'), findsOneWidget);
      expect(
          f.requests.where((r) => r.url.path == '/api/v2/content/$slug').length,
          2);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
      'suggestions distinguishes service failure, empty history and real request status',
      (t) async {
    final f = CustomerFixture()..failSuggestions = true;
    addTearDown(f.dispose);
    await pumpCustomer(t, f, const SuggestionsPage());
    expect(find.text('Service temporarily unavailable'), findsOneWidget);
    expect(find.text('No suggestions yet'), findsNothing);
    f.failSuggestions = false;
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('No suggestions yet'), findsOneWidget);
    expect(find.text('Suggest a product'), findsOneWidget);
    f.suggestions = [
      {
        'id': id(98),
        'publicNumber': 'SRC-TEST',
        'materialName': 'Waterproof board',
        'status': 'UNDER_REVIEW',
        'originType': 'CUSTOMER',
        'originSupplierId': null,
        'customerName': 'Asha'
      }
    ];
    final refresh =
        t.state<RefreshIndicatorState>(find.byType(RefreshIndicator));
    refresh.show();
    await t.pumpAndSettle();
    expect(find.text('Waterproof board'), findsOneWidget);
    expect(find.textContaining('Under review'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
