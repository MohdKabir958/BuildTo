import 'dart:convert';

import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_design.dart' show notice;
import 'package:customer_app/v21/customer_orders.dart' show confirm;
import 'package:customer_app/v21/customer_session.dart';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kraveo_ui/kraveo_ui.dart' show ClerkIdentity;

class ThrowingIdentity implements CustomerIdentity {
  final _identity = ValueNotifier<ClerkIdentity>(
    const ClerkIdentity(
      ready: true,
      signedIn: true,
      userId: 'user-1',
      sessionId: 'session-1',
    ),
  );
  int signOutCalls = 0;

  @override
  ValueListenable<ClerkIdentity> get identity => _identity;
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> authenticate({String mode = 'signInOrUp'}) async => true;
  @override
  Future<String?> token({bool forceRefresh = false}) async => 'token';
  @override
  Future<bool> signOut() async {
    signOutCalls++;
    throw StateError('remote sign-out failed');
  }
}

CustomerApi apiReturning(Object? data) => CustomerApi(
      origin: Uri.parse('https://api.splyzo.test'),
      token: () async => 'token',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'data': data, 'requestId': 'r'}),
          200,
        ),
      ),
    );

void main() {
  test('sign-out clears private state even when remote sign-out throws',
      () async {
    final auth = ThrowingIdentity();
    final session = CustomerSession(
      api: apiReturning(null),
      auth: auth,
    );
    addTearDown(session.dispose);
    session.user = {'id': 'user-1'};
    session.address = {'id': 'address-1'};
    session.homeAreaId = 'area-1';
    session.pendingCheckout = {'quoteId': 'q', 'key': 'k'};
    session.selectedDeals['listing-1'] = {'listingId': 'listing-1'};
    session.shoppingNotice =
        CustomerNotice.savedShoppingSelectionsCouldNotBeStored;

    await expectLater(
      session.signOut(),
      throwsA(isA<CustomerProblem>()),
    );

    expect(auth.signOutCalls, 1);
    expect(session.user, isNull);
    expect(session.address, isNull);
    expect(session.homeAreaId, isNull);
    expect(session.pendingCheckout, isNull);
    expect(session.selectedDeals, isEmpty);
    expect(session.shoppingNotice, isNull);
    expect(session.signedIn, isFalse);
  });

  test('allPages bare-array cap boundaries 99/100/101 and missing meta',
      () async {
    List<Map<String, String>> rows(int n) => [
          for (var i = 0; i < n; i++) {'id': 'row-$i'}
        ];

    final ok = apiReturning(rows(99));
    expect(await ok.allPages('/api/v2/me/addresses'), hasLength(99));

    for (final n in [100, 101]) {
      final capped = apiReturning(rows(n));
      await expectLater(
        capped.allPages('/api/v2/me/addresses'),
        throwsA(
          isA<CustomerProblem>().having(
            (e) => e.message,
            'message',
            contains('too long'),
          ),
        ),
        reason: 'bare array of $n must be truncated, never complete',
      );
    }

    final nonMap = apiReturning([
      {'id': 'a'},
      'junk',
    ]);
    await expectLater(
      nonMap.allPages('/api/v2/me/addresses'),
      throwsA(isA<CustomerProblem>()),
    );

    final missingMeta = apiReturning({
      'items': [
        {'id': 'a'}
      ],
    });
    await expectLater(
      missingMeta.allPages('/api/v2/me/addresses'),
      throwsA(isA<CustomerProblem>()),
    );
  });

  testWidgets('Hindi notice, confirm dialog and error render localized',
      (tester) async {
    final session =
        CustomerSession(api: apiReturning(null), auth: ThrowingIdentity());
    addTearDown(session.dispose);
    session.shoppingNotice =
        CustomerNotice.savedShoppingSelectionsCouldNotBeStored;
    await tester.pumpWidget(
      SplyzoLanguageScope(
        language: SplyzoLanguage.hindi,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  Text(session.shoppingNotice!.localized(context.splyzo)),
                  Text(const CustomerProblem.of(
                          CustomerProblemKind.thisListIsTooLongToLoad)
                      .localizedMessage(context.splyzo)),
                  ElevatedButton(
                    onPressed: () => confirm(
                      context,
                      context.splyzo.recoverPreviousCheckout,
                      context.splyzo.recoverCheckoutBody('₹100'),
                    ),
                    child: const Text('open'),
                  ),
                  ElevatedButton(
                    onPressed: () =>
                        notice(context, context.splyzo.savedToYourWishlist),
                    child: const Text('notice'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('सेव खरीद चुनाव'), findsOneWidget);
    expect(find.textContaining('बहुत लंबी'), findsOneWidget);
    await tester.tap(find.text('notice'));
    await tester.pump();
    expect(find.textContaining('पसंद सूची'), findsOneWidget);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('पिछला चेकआउट वापस लाएं?'), findsOneWidget);
    expect(find.textContaining('वही ऑर्डर मांग'), findsOneWidget);
    expect(find.text('वापस जाएं'), findsOneWidget);
    expect(find.text('पक्का करें'), findsOneWidget);
    expect(find.text('Go back'), findsNothing);
    expect(find.text('Confirm'), findsNothing);
  });

  test('Hinglish error does not show raw English kind text', () {
    const problem =
        CustomerProblem.of(CustomerProblemKind.signedOutOnThisDeviceButRemote);
    final text =
        problem.localizedMessage(const SplyzoStrings(SplyzoLanguage.hinglish));
    expect(text, contains('log out ho gaya'));
    expect(text, isNot(contains('Signed out on this device')));
    expect(problem.message, contains('Signed out on this device'));
  });
}
