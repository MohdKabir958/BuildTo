import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kraveo_ui/kraveo_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('in.grozo/clerk_unit_fixture');
  late StreamController<dynamic> events;
  late ClerkSessions client;
  final calls = <MethodCall>[];
  const state = {
    'ready': true,
    'signedIn': true,
    'userId': 'user_FixtureA',
    'sessionId': 'sess_FixtureA',
    'name': 'Synthetic Tester',
    'email': 'synthetic@example.test',
  };
  setUp(() {
    events = StreamController<dynamic>.broadcast();
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'initialize':
        case 'authenticate':
          return state;
        case 'getToken':
          return 'fixture-only-token-${calls.length}';
        case 'signOut':
          return {'localCleared': true, 'remoteRevoked': false};
        case 'setActiveSession':
          return {
            ...state,
            'userId': 'user_FixtureB',
            'sessionId': 'sess_FixtureB',
          };
      }
      return null;
    });
    client = ClerkSessions(channel: channel, events: events.stream);
  });
  tearDown(() async {
    await client.dispose();
    await events.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  test(
    'initialization reads native identity without requesting a Grozo token',
    () async {
      await client.initialize();
      expect(client.identity.value.userId, 'user_FixtureA');
      expect(calls.map((c) => c.method), ['initialize']);
    },
  );
  test(
    'each token request reaches SDK and refresh flag is forwarded',
    () async {
      final first = await client.token();
      final second = await client.token(forceRefresh: true);
      expect(first, isNot(second));
      expect(calls.last.arguments, {'forceRefresh': true});
    },
  );
  test(
    'old-account in-flight token is discarded after native session switch',
    () async {
      await client.initialize();
      final pending = Completer<String>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'getToken' ? pending.future : state,
      );
      final future = client.token();
      await Future<void>.delayed(Duration.zero);
      events.add({
        ...state,
        'userId': 'user_FixtureB',
        'sessionId': 'sess_FixtureB',
      });
      await Future<void>.delayed(Duration.zero);
      pending.complete('old-account-token');
      expect(await future, isNull);
    },
  );
  test(
    'logout clears local identity without falsely claiming remote revocation',
    () async {
      await client.initialize();
      expect(await client.signOut(), isFalse);
      expect(client.identity.value.signedIn, isFalse);
      expect(await client.token(), isNull);
      expect(calls.last.method, 'signOut');
    },
  );
  test('native signed-in event cannot silently undo local logout', () async {
    await client.initialize();
    await client.signOut();
    events.add(state);
    await Future<void>.delayed(Duration.zero);
    expect(await client.token(), isNull);
    expect(client.identity.value.signedIn, isFalse);
  });
  test(
    'fresh identity probe cannot overwrite a newer native account event',
    () async {
      await client.initialize();
      final pending = Completer<Map<String, Object?>>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'session') return pending.future;
        return state;
      });
      final probe = client.refreshIdentity();
      await Future<void>.delayed(Duration.zero);
      events.add({
        ...state,
        'userId': 'user_FixtureB',
        'sessionId': 'sess_FixtureB',
      });
      await Future<void>.delayed(Duration.zero);
      pending.complete(state);
      await probe;
      expect(client.identity.value.userId, 'user_FixtureB');
    },
  );

  test(
    'late identity probe cannot restore a locally signed-out session',
    () async {
      await client.initialize();
      final pending = Completer<Map<String, Object?>>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'session') return pending.future;
        if (call.method == 'signOut') {
          return {'localCleared': true, 'remoteRevoked': true};
        }
        return state;
      });
      final probe = client.refreshIdentity();
      await Future<void>.delayed(Duration.zero);
      expect(await client.signOut(), isTrue);
      pending.complete(state);
      await probe;
      expect(client.identity.value.signedIn, isFalse);
      expect(await client.token(), isNull);
    },
  );

  test('account cleanup runs before native account selection', () async {
    await client.initialize();
    client.beforeAccountChange = () async {
      expect(calls.last.method, 'initialize');
    };
    await client.switchSession('sess_FixtureB');
    expect(client.identity.value.userId, 'user_FixtureB');
    expect(calls.last.arguments, {'sessionId': 'sess_FixtureB'});
  });
  test('cancellation is distinct from a successful sign-in', () async {
    await client.initialize();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'AUTH_CANCELLED'),
    );
    expect(await client.authenticate(), isFalse);
  });
  test(
    'SDK refresh outage remains an error rather than a fake signed-out response',
    () async {
      await client.initialize();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'TOKEN_UNAVAILABLE'),
      );
      await expectLater(client.token(), throwsA(isA<PlatformException>()));
      expect(client.identity.value.signedIn, isTrue);
    },
  );
  test('unsupported flow cannot invoke native authentication', () async {
    await expectLater(
      client.authenticate(mode: 'untrusted-browser'),
      throwsArgumentError,
    );
    expect(calls.where((c) => c.method == 'authenticate'), isEmpty);
  });
  test(
    'sign-out then late authenticate success cannot resurrect identity',
    () async {
      await client.initialize();
      final pendingAuth = Completer<Map<String, Object?>>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'authenticate') return pendingAuth.future;
        if (call.method == 'signOut') {
          return {'localCleared': true, 'remoteRevoked': true};
        }
        return state;
      });
      final auth = client.authenticate();
      await Future<void>.delayed(Duration.zero);
      expect(await client.signOut(), isTrue);
      expect(client.identity.value.signedIn, isFalse);
      // Native auth completes late with a signed-in snapshot.
      pendingAuth.complete(state);
      expect(await auth, isFalse);
      expect(client.identity.value.signedIn, isFalse);
      expect(client.identity.value.userId, isNull);
      expect(await client.token(), isNull);
    },
  );

  test(
    'sign-out throw still clears identity locally; reauth proceeds',
    () async {
      await client.initialize();
      var signOutThrows = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'signOut' && signOutThrows) {
          throw PlatformException(code: 'CLERK_UNAVAILABLE');
        }
        if (call.method == 'signOut') {
          return {'localCleared': true, 'remoteRevoked': false};
        }
        return state;
      });
      await expectLater(client.signOut(), throwsA(isA<PlatformException>()));
      expect(client.identity.value.signedIn, isFalse);
      expect(client.identity.value.userId, isNull);
      expect(await client.token(), isNull);
      // Explicit re-authentication after the local clear proceeds.
      signOutThrows = false;
      expect(await client.authenticate(), isTrue);
      expect(client.identity.value.userId, 'user_FixtureA');
    },
  );

  test(
    'reauth after revoke-false sign-out proceeds after local clear',
    () async {
      await client.initialize();
      expect(await client.signOut(), isFalse); // remoteRevoked: false
      expect(client.identity.value.signedIn, isFalse);
      expect(await client.authenticate(), isTrue);
      expect(client.identity.value.signedIn, isTrue);
    },
  );

  test('late authenticate success cannot undo a session switch', () async {
    await client.initialize();
    final pendingAuth = Completer<Map<String, Object?>>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'authenticate') return pendingAuth.future;
      if (call.method == 'setActiveSession') {
        return {
          ...state,
          'userId': 'user_FixtureB',
          'sessionId': 'sess_FixtureB',
        };
      }
      return state;
    });
    final auth = client.authenticate();
    await Future<void>.delayed(Duration.zero);
    await client.switchSession('sess_FixtureB');
    pendingAuth.complete(state); // stale account A success
    expect(await auth, isFalse);
    expect(client.identity.value.userId, 'user_FixtureB');
  });

  test('sign-out during switch discards late switch success', () async {
    await client.initialize();
    final pendingSwitch = Completer<Map<String, Object?>>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setActiveSession') return pendingSwitch.future;
      if (call.method == 'signOut') {
        return {'localCleared': true, 'remoteRevoked': true};
      }
      return state;
    });
    final switching = client.switchSession('sess_FixtureB');
    await Future<void>.delayed(Duration.zero);
    expect(await client.signOut(), isTrue);
    pendingSwitch.complete({
      ...state,
      'userId': 'user_FixtureB',
      'sessionId': 'sess_FixtureB',
    });
    await expectLater(switching, throwsStateError);
    expect(client.identity.value.signedIn, isFalse);
    expect(client.identity.value.userId, isNull);
  });

  test('identity snapshot without session carries no identity fields', () {
    final signedOut = ClerkIdentity.fromMap(const {
      'ready': true,
      'signedIn': false,
      'userId': 'user_FixtureA',
      'sessionId': 'sess_FixtureA',
      'name': 'Synthetic Tester',
      'email': 'synthetic@example.test',
    });
    expect(signedOut.signedIn, isFalse);
    expect(signedOut.userId, isNull);
    expect(signedOut.sessionId, isNull);
    expect(signedOut.name, isNull);
    expect(signedOut.email, isNull);
    final halfFormed = ClerkIdentity.fromMap(const {
      'ready': true,
      'signedIn': true,
      'userId': 'user_FixtureA',
      'sessionId': null,
    });
    expect(halfFormed.signedIn, isFalse);
    expect(halfFormed.userId, isNull);
  });

  testWidgets(
    'preview labels unavailable business operations and uses native auth',
    (tester) async {
      var continued = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ClerkEntryScreen(
            appName: 'Grozo Fixture',
            preview: true,
            client: client,
            onContinue: () async {
              continued++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('staging backend is not configured'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      await tester.ensureVisible(find.text('Continue with Clerk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue with Clerk'));
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.method == 'authenticate').length, 1);
      expect(continued, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
