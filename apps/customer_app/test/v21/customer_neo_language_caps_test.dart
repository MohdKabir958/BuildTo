import 'dart:convert';

import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_session.dart';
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
    session.shoppingNotice = 'private notice';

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
    List<Map<String, String>> rows(int n) =>
        [for (var i = 0; i < n; i++) {'id': 'row-$i'}];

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
}
