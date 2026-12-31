import 'dart:convert';

import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_app.dart';
import 'package:customer_app/v21/customer_design.dart';
import 'package:customer_app/v21/customer_location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'customer_fixture.dart';

CustomerApi locationApi() => CustomerApi(
      origin: Uri.parse('https://api.splyzo.test'),
      token: () async => null,
      client: MockClient((request) async {
        expect(request.headers['Authorization'], isNull);
        final Data city = {'id': id(8), 'name': 'Hyderabad'};
        final Data area = {
          'id': id(80),
          'name': 'Jubilee Hills',
          'postalCodes': ['500033'],
        };
        final path = request.url.path;
        if (path == '/api/v2/delivery/areas') {
          expect(request.url.queryParameters['cityId'], id(8));
        }
        return http.Response(
          jsonEncode({
            'data': paged(path.endsWith('/cities') ? [city] : [area])
          }),
          200,
        );
      }),
    );

Future<void> showLocation(
  WidgetTester tester,
  CustomerApi api,
  LocationLookup lookup,
  ValueChanged<DeliveryLocationChoice?> selected,
) async {
  tester.view.physicalSize = const Size(430, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: customerTheme(),
    home: Scaffold(
      body: Builder(
          builder: (context) => TextButton(
                onPressed: () async {
                  selected(await showDialog<DeliveryLocationChoice>(
                    context: context,
                    builder: (_) => DeliveryLocationDialog(
                      api: api,
                      signedIn: true,
                      lookup: lookup,
                    ),
                  ));
                },
                child: const Text('Open location'),
              )),
    ),
  ));
  await tester.tap(find.text('Open location'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('first entry prompts once when no address is selected',
      (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    await tester.pumpWidget(SplyzoCustomerApp(
      session: fixture.session,
      promptForLocation: true,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Use your location?'), findsOneWidget);
    expect(find.text('Use current location'), findsOneWidget);
    expect(find.text('Search delivery location'), findsOneWidget);
    await tester.tap(find.text('Browse for now'));
    await tester.pumpAndSettle();
    fixture.session.chooseHomeArea(id(80));
    await tester.pumpAndSettle();
    expect(find.text('Use your location?'), findsNothing);
  });

  testWidgets('existing selected address skips startup prompt', (tester) async {
    final fixture = CustomerFixture();
    addTearDown(fixture.dispose);
    fixture.session.chooseAddress(fixture.address);
    await tester.pumpWidget(SplyzoCustomerApp(
      session: fixture.session,
      promptForLocation: true,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Use your location?'), findsNothing);
    expect(fixture.session.address?['id'], fixture.address['id']);
  });

  testWidgets('GPS supplies a draft and requires explicit confirmation',
      (tester) async {
    final api = locationApi();
    addTearDown(api.close);
    DeliveryLocationChoice? result;
    await showLocation(
        tester,
        api,
        () async => {
              'city': 'Hyderabad',
              'locality': 'Jubilee Hills',
              'postalCode': '500033',
            },
        (value) => result = value);
    await tester.tap(find.text('Use current location'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Jubilee Hills'), findsWidgets);
    expect(find.text('500033'), findsOneWidget);
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(result?.draft, {
      'cityId': id(8),
      'locality': 'Jubilee Hills',
      'postalCode': '500033',
    });
  });

  testWidgets('denied location opens manual selection with no fake address',
      (tester) async {
    final api = locationApi();
    addTearDown(api.close);
    DeliveryLocationChoice? result;
    await showLocation(tester, api, () async {
      throw const CustomerProblem('Location permission is unavailable.');
    }, (value) => result = value);
    await tester.tap(find.text('Use current location'));
    await tester.pumpAndSettle();
    expect(find.text('Location permission is unavailable.'), findsOneWidget);
    expect(find.text('Choose delivery location'), findsOneWidget);
    expect(result, isNull);
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Choose your city'), findsOneWidget);
  });
}
